/*
 * TestDisk engine orchestration for the macOS SwiftUI frontend.
 */

#ifdef HAVE_CONFIG_H
#include <config.h>
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <sys/stat.h>
#include <string>
#include <stdarg.h>
#include <regex.h>
#include <mutex>

#include "testdisk_engine.hpp"
#include "hdaccess.h"
#include "hdcache.h"
#include "fnctdsk.h"
#include "partauto.h"
#include "autoset.h"
#include "log.h"
#include "log_part.h"
#include "misc.h"
#include "intrf.h"
#include "savehdr.h"
#include "tmbrcode.h"
#include "tdelete.h"
#include "geometry.h"
#include "fat.h"
#include "fat1x.h"
#include "fat32.h"
#include "ntfs.h"
#include "tntfs.h"
#include "texfat.h"
#include "thfs.h"
#include "ext2_sb.h"
#include "ext2_sbn.h"
#include "adv.h"
#include "dirpart.h"
#include "fat_dir.h"
#include "ntfs_dir.h"
#include "ext2_dir.h"
#include "exfat_dir.h"
#include "rfs_dir.h"
#include "dimage.h"
#include "dir.h"
#include "list.h"
#include "partgpt.h"
#include "guid_cmp.h"
#include "guid_cpy.h"

extern const arch_fnct_t arch_none;
extern const arch_fnct_t arch_gpt;
extern const arch_fnct_t arch_humax;
extern const arch_fnct_t arch_i386;
extern const arch_fnct_t arch_mac;
extern const arch_fnct_t arch_sun;
extern const arch_fnct_t arch_xbox;
extern int need_to_stop;
extern "C" void (*search_part_found)(const partition_t *partition, int fits);
extern "C" void (*search_part_position)(uint64_t location, uint64_t location_max);
extern "C" const struct systypes_gtp gpt_sys_types[];
extern "C" list_part_t *search_part(disk_t *disk_car, const list_part_t *list_part_org, const int verbose, const int dump_ind, const int fast_mode, char **current_cmd);
extern "C" void align_structure(list_part_t *list_part, const disk_t *disk, const unsigned int align);

static char g_log_path[1024];
static TestdiskEngine *g_log_engine = NULL;

static const arch_fnct_t *arch_list[] = {
  &arch_i386, &arch_gpt, &arch_humax, &arch_mac, &arch_none, &arch_sun, &arch_xbox
};
static const int arch_list_count = 7;

static void engine_log_handler(const unsigned int level, const char *format, va_list ap)
{
  (void)level;
  if (g_log_engine == NULL || format == NULL)
    return;
  char message[1024];
  vsnprintf(message, sizeof(message), format, ap);
  g_log_engine->emitLog(message);
}

static int mkdir_p(const char *path)
{
  char tmp[1024];
  snprintf(tmp, sizeof(tmp), "%s", path);
  size_t len = strlen(tmp);
  if (len == 0)
    return -1;
  if (tmp[len - 1] == '/')
    tmp[len - 1] = '\0';
  for (char *p = tmp + 1; *p; p++) {
    if (*p == '/') {
      *p = '\0';
      if (mkdir(tmp, 0755) != 0 && errno != EEXIST)
        return -1;
      *p = '/';
    }
  }
  if (mkdir(tmp, 0755) != 0 && errno != EEXIST)
    return -1;
  return 0;
}

static void prepare_work_directory(void)
{
  const char *home = getenv("HOME");
  if (home == NULL || home[0] == '\0')
    home = ".";
  char dir[1024];
  snprintf(dir, sizeof(dir), "%s/Library/Application Support/PhotoRec", home);
  mkdir_p(dir);
  if (chdir(dir) != 0)
    return;
  snprintf(g_log_path, sizeof(g_log_path), "%s/testdisk.log", dir);
  int log_errno = 0;
  log_open("testdisk.log", TD_LOG_APPEND, &log_errno);
}

const char *TestdiskEngine::logPath()
{
  return g_log_path[0] != '\0' ? g_log_path : "testdisk.log";
}

TestdiskEngine::TestdiskEngine()
  : list_disk_(NULL),
    selected_disk_(NULL),
    list_part_(NULL),
    list_sb_(NULL),
    selected_partition_(NULL),
    selected_partition_index_(-1),
    dir_open_(0),
    include_deleted_(1),
    dump_(0),
    align_(1),
    expert_(0),
    running_(false),
    last_status_(0),
    progress_cb_(NULL),
    progress_ud_(NULL),
    log_cb_(NULL),
    log_ud_(NULL)
{
  memset(&dir_data_, 0, sizeof(dir_data_));
  TD_INIT_LIST_HEAD(&dir_list_.list);
  prepare_work_directory();
  g_log_engine = this;
  log_set_json_handler(engine_log_handler, 1);
}

TestdiskEngine::~TestdiskEngine()
{
  requestStop();
  closeDirectory();
  if (g_log_engine == this) {
    log_set_json_handler(NULL, 0);
    g_log_engine = NULL;
  }
  log_close();
  part_free_list(list_sb_);
  part_free_list(list_part_);
  delete_list_disk(list_disk_);
}

void TestdiskEngine::setProgressCallback(testdisk_progress_fn cb, void *userdata)
{
  progress_cb_ = cb;
  progress_ud_ = userdata;
}

void TestdiskEngine::setLogCallback(testdisk_log_fn cb, void *userdata)
{
  log_cb_ = cb;
  log_ud_ = userdata;
}

void TestdiskEngine::emitLog(const char *message)
{
  if (log_cb_ && message)
    log_cb_(message, log_ud_);
}

void TestdiskEngine::emitProgress()
{
  if (!progress_cb_)
    return;
  testdisk_progress_t p;
  memset(&p, 0, sizeof(p));
  if (selected_disk_ != NULL)
    p.disk_size_bytes = selected_disk_->disk_size;
  p.partitions_found = (unsigned int)partitionCount();
  p.running = isRunning() ? 1 : 0;
  progress_cb_(&p, progress_ud_);
}

void TestdiskEngine::requestStop()
{
  need_to_stop = 1;
}

void TestdiskEngine::clearStop()
{
  need_to_stop = 0;
}

void TestdiskEngine::setRunning(bool running)
{
  running_.store(running, std::memory_order_release);
}

void TestdiskEngine::setLastStatus(int status)
{
  last_status_.store(status, std::memory_order_release);
}

disk_t *TestdiskEngine::diskAt(int index) const
{
  int i = 0;
  for (list_disk_t *el = list_disk_; el != NULL; el = el->next, i++) {
    if (i == index)
      return el->disk;
  }
  return NULL;
}

partition_t *TestdiskEngine::partitionAt(int index) const
{
  int i = 0;
  for (list_part_t *el = list_part_; el != NULL; el = el->next, i++) {
    if (i == index)
      return el->part;
  }
  return NULL;
}

partition_t *TestdiskEngine::superblockAt(int index) const
{
  int i = 0;
  for (list_part_t *el = list_sb_; el != NULL; el = el->next, i++) {
    if (i == index)
      return el->part;
  }
  return NULL;
}

int TestdiskEngine::diskCount() const
{
  int count = 0;
  for (list_disk_t *el = list_disk_; el != NULL; el = el->next)
    count++;
  return count;
}

int TestdiskEngine::refreshDisks()
{
  const int verbose = 1;
  int testdisk_mode = (read_only_ ? TESTDISK_O_RDONLY : TESTDISK_O_RDWR) | TESTDISK_O_READAHEAD_8K;
  if (isRunning())
    return -1;
  closeDirectory();
  part_free_list(list_sb_);
  list_sb_ = NULL;
  part_free_list(list_part_);
  list_part_ = NULL;
  selected_partition_ = NULL;
  selected_partition_index_ = -1;
  delete_list_disk(list_disk_);
  list_disk_ = hd_parse(NULL, verbose, testdisk_mode);
  if (list_disk_ == NULL) {
    testdisk_mode = TESTDISK_O_RDONLY | TESTDISK_O_READAHEAD_8K;
    list_disk_ = hd_parse(NULL, verbose, testdisk_mode);
  }
  hd_update_all_geometry(list_disk_, verbose);
  for (list_disk_t *element = list_disk_; element != NULL; element = element->next)
    element->disk = new_diskcache(element->disk, testdisk_mode);
  if (list_disk_ != NULL)
    selectDisk(0);
  else
    selected_disk_ = NULL;
  return diskCount();
}

int TestdiskEngine::diskInfo(int index, testdisk_disk_info_t *out) const
{
  disk_t *disk = diskAt(index);
  if (disk == NULL || out == NULL)
    return -1;
  memset(out, 0, sizeof(*out));
  if (disk->description != NULL)
    snprintf(out->description, sizeof(out->description), "%s", disk->description(disk));
  if (disk->serial_no != NULL)
    snprintf(out->serial, sizeof(out->serial), "%s", disk->serial_no);
  if (disk->device != NULL)
    snprintf(out->device, sizeof(out->device), "%s", disk->device);
  out->size_bytes = disk->disk_size;
  out->sector_size = disk->sector_size;
  out->cylinders = (uint32_t)disk->geom.cylinders;
  out->heads = disk->geom.heads_per_cylinder;
  out->sectors = disk->geom.sectors_per_head;
  out->writable = (disk->access_mode & TESTDISK_O_RDWR) ? 1 : 0;
  if (disk->arch != NULL && disk->arch->part_name != NULL)
    snprintf(out->arch_name, sizeof(out->arch_name), "%s", disk->arch->part_name);
  return 0;
}

int TestdiskEngine::selectDisk(int index)
{
  disk_t *disk = diskAt(index);
  if (disk == NULL || isRunning())
    return -1;
  closeDirectory();
  selected_disk_ = disk;
  autodetect_arch(selected_disk_, NULL);
  autoset_unit(selected_disk_);
  return analyse();
}

int TestdiskEngine::selectedDiskIndex() const
{
  int i = 0;
  for (list_disk_t *el = list_disk_; el != NULL; el = el->next, i++) {
    if (el->disk == selected_disk_)
      return i;
  }
  return -1;
}

int TestdiskEngine::addDiskImage(const char *path)
{
  int testdisk_mode = (read_only_ ? TESTDISK_O_RDONLY : TESTDISK_O_RDWR) | TESTDISK_O_READAHEAD_8K;
  disk_t *new_disk = NULL;
  disk_t *d;
  if (path == NULL || isRunning())
    return -1;
  d = file_test_availability(path, 1, testdisk_mode);
  if (d == NULL) {
    testdisk_mode = TESTDISK_O_RDONLY | TESTDISK_O_READAHEAD_8K;
    d = file_test_availability(path, 1, testdisk_mode);
  }
  if (d == NULL)
    return -1;
  d = new_diskcache(d, testdisk_mode);
  list_disk_ = insert_new_disk_aux(list_disk_, d, &new_disk);
  if (new_disk == NULL)
    return -1;
  return selectDisk(diskCount() - 1);
}

/* Reopens the selected disk, keeping the partition list so that what was found
 * can still be written. Returns 0 if the disk now has the requested access. */
int TestdiskEngine::setWritable(int writable)
{
  if (selected_disk_ == NULL || selected_disk_->device == NULL || isRunning())
    return -1;
  const int mode = (writable ? TESTDISK_O_RDWR : TESTDISK_O_RDONLY) | TESTDISK_O_READAHEAD_8K;
  disk_t *disk = file_test_availability(selected_disk_->device, 1, mode);
  if (disk == NULL)
    return -1;
  disk = new_diskcache(disk, mode);
  disk_t *old = selected_disk_;
  disk->arch = old->arch;
  disk->arch_autodetected = old->arch_autodetected;
  disk->geom = old->geom;
  disk->unit = old->unit;
  closeDirectory();
  for (list_disk_t *el = list_disk_; el != NULL; el = el->next) {
    if (el->disk == old)
      el->disk = disk;
  }
  selected_disk_ = disk;
  old->clean(old);
  return ((disk->access_mode & TESTDISK_O_RDWR) != 0) == (writable != 0) ? 0 : -1;
}

int TestdiskEngine::setArch(int index)
{
  if (selected_disk_ == NULL || index < 0 || index >= arch_list_count || isRunning())
    return -1;
  selected_disk_->arch = arch_list[index];
  selected_disk_->arch_autodetected = arch_list[index];
  return analyse();
}

int TestdiskEngine::selectedArchIndex() const
{
  if (selected_disk_ == NULL || selected_disk_->arch == NULL)
    return 4;
  for (int i = 0; i < arch_list_count; i++) {
    if (selected_disk_->arch == arch_list[i])
      return i;
  }
  return 4;
}

int TestdiskEngine::analyse()
{
  if (selected_disk_ == NULL || selected_disk_->arch == NULL || isRunning())
    return -1;
  closeDirectory();
  part_free_list(list_sb_);
  list_sb_ = NULL;
  part_free_list(list_part_);
  list_part_ = selected_disk_->arch->read_part(selected_disk_, 1, 0);
  selected_partition_ = NULL;
  selected_partition_index_ = -1;
  if (list_part_ != NULL) {
    selected_partition_ = list_part_->part;
    selected_partition_index_ = 0;
  }
  log_all_partitions(selected_disk_, list_part_);
  return partitionCount();
}

int TestdiskEngine::backupPartitions()
{
  if (selected_disk_ == NULL || list_part_ == NULL)
    return -1;
  return partition_save(selected_disk_, list_part_, 1);
}

int TestdiskEngine::partitionCount() const
{
  int count = 0;
  for (list_part_t *el = list_part_; el != NULL; el = el->next)
    count++;
  return count;
}

void TestdiskEngine::fillPartition(const partition_t *part, int index, testdisk_partition_info_t *out) const
{
  memset(out, 0, sizeof(*out));
  out->index = index;
  out->order = part->order;
  out->flags = (char)get_partition_status(part);
  out->status = (int)part->status;
  out->upart_type = (int)part->upart_type;
  out->size_bytes = part->part_size;
  out->offset_bytes = part->part_offset;
  if (selected_disk_ != NULL && selected_disk_->arch != NULL && selected_disk_->arch->get_partition_typename != NULL) {
    const char *type_name = selected_disk_->arch->get_partition_typename(part);
    if (type_name != NULL)
      snprintf(out->type_name, sizeof(out->type_name), "%s", type_name);
  }
  snprintf(out->filesystem, sizeof(out->filesystem), "%s", arch_none.get_partition_typename(part));
  if (part->partname[0] != '\0' && part->fsname[0] != '\0')
    snprintf(out->label, sizeof(out->label), "[%s] [%s]", part->partname, part->fsname);
  else if (part->partname[0] != '\0')
    snprintf(out->label, sizeof(out->label), "[%s]", part->partname);
  else if (part->fsname[0] != '\0')
    snprintf(out->label, sizeof(out->label), "[%s]", part->fsname);
}

int TestdiskEngine::partitionInfo(int index, testdisk_partition_info_t *out) const
{
  partition_t *part = partitionAt(index);
  if (part == NULL || out == NULL)
    return -1;
  fillPartition(part, index, out);
  return 0;
}

int TestdiskEngine::selectPartition(int index)
{
  partition_t *part = partitionAt(index);
  if (part == NULL)
    return -1;
  closeDirectory();
  selected_partition_ = part;
  selected_partition_index_ = index;
  return 0;
}

int TestdiskEngine::selectedPartitionIndex() const
{
  return selected_partition_index_;
}

int TestdiskEngine::setPartitionStatus(int index, int status)
{
  partition_t *part = partitionAt(index);
  if (part == NULL)
    return -1;
  part->status = (status_type_t)status;
  return 0;
}

static int partitionUsesGPT(const disk_t *disk, const partition_t *part)
{
  if (part != NULL && part->arch == &arch_gpt)
    return 1;
  if (disk != NULL && disk->arch == &arch_gpt)
    return 1;
  return 0;
}

int TestdiskEngine::partTypeCount() const
{
  partition_t *part = selected_partition_;
  if (part == NULL)
    return 0;
  if (partitionUsesGPT(selected_disk_, part)) {
    int count = 0;
    while (gpt_sys_types[count].name != NULL)
      count++;
    return count;
  }
  if (part->arch == NULL || part->arch->set_part_type == NULL || part->arch->get_partition_typename == NULL)
    return 0;
  partition_t *tmp = partition_new(NULL);
  dup_partition_t(tmp, part);
  int count = 0;
  for (int i = 0; i <= 0xFF; i++) {
    if (part->arch->set_part_type(tmp, (unsigned int)i) == 0) {
      const char *name = part->arch->get_partition_typename(tmp);
      if (name != NULL)
        count++;
    }
  }
  free(tmp);
  return count;
}

int TestdiskEngine::partTypeInfo(int index, int *value, char *name, size_t name_len) const
{
  partition_t *part = selected_partition_;
  if (part == NULL || value == NULL || name == NULL || name_len == 0 || index < 0)
    return -1;
  name[0] = '\0';
  if (partitionUsesGPT(selected_disk_, part)) {
    if (gpt_sys_types[index].name == NULL)
      return -1;
    *value = index;
    snprintf(name, name_len, "%s", gpt_sys_types[index].name);
    return 0;
  }
  if (part->arch == NULL || part->arch->set_part_type == NULL || part->arch->get_partition_typename == NULL)
    return -1;
  partition_t *tmp = partition_new(NULL);
  dup_partition_t(tmp, part);
  int seen = 0;
  for (int i = 0; i <= 0xFF; i++) {
    if (part->arch->set_part_type(tmp, (unsigned int)i) == 0) {
      const char *type_name = part->arch->get_partition_typename(tmp);
      if (type_name == NULL)
        continue;
      if (seen == index) {
        *value = i;
        snprintf(name, name_len, "%02X %s", i, type_name);
        free(tmp);
        return 0;
      }
      seen++;
    }
  }
  free(tmp);
  return -1;
}

int TestdiskEngine::getPartType() const
{
  partition_t *part = selected_partition_;
  if (part == NULL)
    return -1;
  if (partitionUsesGPT(selected_disk_, part)) {
    for (int i = 0; gpt_sys_types[i].name != NULL; i++) {
      if (guid_cmp(part->part_type_gpt, gpt_sys_types[i].part_type) == 0)
        return i;
    }
    return -1;
  }
  if (part->arch == NULL || part->arch->get_part_type == NULL)
    return -1;
  return (int)part->arch->get_part_type(part);
}

int TestdiskEngine::setPartType(int value)
{
  partition_t *part = selected_partition_;
  if (part == NULL || value < 0)
    return -1;
  if (partitionUsesGPT(selected_disk_, part)) {
    if (gpt_sys_types[value].name == NULL)
      return -1;
    guid_cpy(&part->part_type_gpt, &gpt_sys_types[value].part_type);
    log_info("Change partition type:\n");
    log_partition(selected_disk_, part);
    return 0;
  }
  if (part->arch == NULL || part->arch->set_part_type == NULL)
    return -1;
  if (part->arch->set_part_type(part, (unsigned int)value) != 0)
    return -1;
  log_info("Change partition type:\n");
  log_partition(selected_disk_, part);
  return 0;
}

/* What the running search has found so far, read by the UI thread. */
static std::mutex g_live_mutex;
static std::vector<testdisk_partition_info_t> g_live_found;
static std::vector<int> g_live_fits;
static std::atomic<uint64_t> g_live_position(0);
static std::atomic<uint64_t> g_live_end(0);
static TestdiskEngine *g_search_engine = NULL;

static void note_position(uint64_t location, uint64_t location_max)
{
  g_live_position = location;
  g_live_end = location_max;
}

void TestdiskEngine::noteFound(const partition_t *part, int fits)
{
  testdisk_partition_info_t info;
  std::lock_guard<std::mutex> lock(g_live_mutex);
  fillPartition(part, (int)g_live_found.size(), &info);
  g_live_found.push_back(info);
  g_live_fits.push_back(fits);
}

static void note_found(const partition_t *part, int fits)
{
  if (g_search_engine != NULL)
    g_search_engine->noteFound(part, fits);
}

int TestdiskEngine::liveCount()
{
  std::lock_guard<std::mutex> lock(g_live_mutex);
  return (int)g_live_found.size();
}

int TestdiskEngine::liveInfo(int index, testdisk_partition_info_t *out, int *fits)
{
  std::lock_guard<std::mutex> lock(g_live_mutex);
  if (out == NULL || fits == NULL || index < 0 || index >= (int)g_live_found.size())
    return -1;
  *out = g_live_found[(size_t)index];
  *fits = g_live_fits[(size_t)index];
  return 0;
}

double TestdiskEngine::liveProgress()
{
  const uint64_t end = g_live_end;
  return end > 0 ? (double)g_live_position / (double)end : 0.0;
}

int TestdiskEngine::search(int deep)
{
  char *current_cmd = NULL;
  list_part_t *found;
  if (selected_disk_ == NULL)
    return -1;
  closeDirectory();
  clearStop();
  search_found_ = 0;
  log_info("\nsearch_part fast_mode=%d\n", deep ? 0 : 1);
  {
    std::lock_guard<std::mutex> lock(g_live_mutex);
    g_live_found.clear();
    g_live_fits.clear();
  }
  g_live_position = 0;
  g_live_end = 0;
  g_search_engine = this;
  search_part_found = note_found;
  search_part_position = note_position;
  found = search_part(selected_disk_, list_part_, 1, dump_, deep ? 0 : 1, &current_cmd);
  search_part_found = NULL;
  search_part_position = NULL;
  g_search_engine = NULL;
  if (found == NULL) {
    setLastStatus(need_to_stop ? 1 : 0);
    return partitionCount();
  }
  align_structure(found, selected_disk_, (unsigned int)align_);
  {
    list_part_t *element = found;
    while (element != NULL) {
      list_part_t *next = element->next;
      if (element->part->part_offset >= selected_disk_->disk_size) {
        if (element->prev != NULL)
          element->prev->next = element->next;
        if (element->next != NULL)
          element->next->prev = element->prev;
        if (found == element)
          found = element->next;
        free(element->part);
        free(element);
      } else if (element->part->part_offset + element->part->part_size > selected_disk_->disk_size) {
        element->part->part_size = selected_disk_->disk_size - element->part->part_offset;
      }
      element = next;
    }
  }
  if (found == NULL) {
    setLastStatus(need_to_stop ? 1 : 0);
    return partitionCount();
  }
  for (const list_part_t *element = found; element != NULL; element = element->next)
    search_found_++;
  if (selected_disk_->arch->init_structure != NULL)
    selected_disk_->arch->init_structure(selected_disk_, found, 1);
  part_free_list(list_part_);
  list_part_ = found;
  selected_partition_ = list_part_ != NULL ? list_part_->part : NULL;
  selected_partition_index_ = list_part_ != NULL ? 0 : -1;
  log_all_partitions(selected_disk_, list_part_);
  setLastStatus(need_to_stop ? 1 : 0);
  emitProgress();
  return partitionCount();
}

int TestdiskEngine::writePartitionTable()
{
  list_part_t *to_write;
  list_part_t *element;
  int res;
  if (selected_disk_ == NULL || selected_disk_->arch == NULL || selected_disk_->arch->write_part == NULL)
    return -1;
  to_write = NULL;
  for (element = list_part_; element != NULL; element = element->next) {
    if (element->part->status != STATUS_DELETED) {
      int insert_error = 0;
      partition_t *copy = partition_new(NULL);
      dup_partition_t(copy, element->part);
      to_write = insert_new_partition(to_write, copy, 0, &insert_error);
      if (insert_error > 0)
        free(copy);
    }
  }
  /* Clearing the table is a separate, explicit action. */
  if (to_write == NULL) {
    log_error("No partition to write.\n");
    return -4;
  }
  if (selected_disk_->arch->init_part_order != NULL)
    to_write = selected_disk_->arch->init_part_order(selected_disk_, to_write);
  if (selected_disk_->arch->test_structure != NULL && selected_disk_->arch->test_structure(to_write) != 0) {
    part_free_list(to_write);
    log_error("Invalid partition structure.\n");
    return -2;
  }
  /* search() already ran init_structure; running it again here would
   * overwrite the status chosen by the user. */
  res = selected_disk_->arch->write_part(selected_disk_, to_write, 0, 1);
  selected_disk_->sync(selected_disk_);
  part_free_list(to_write);
  if (res != 0)
    return -3;
  analyse();
  return 0;
}

int TestdiskEngine::writeMBRCode()
{
  if (selected_disk_ == NULL)
    return -1;
  return write_MBR_code(selected_disk_);
}

int TestdiskEngine::deletePartitionTable()
{
  int res;
  if (selected_disk_ == NULL)
    return -1;
  res = write_clean_table(selected_disk_);
  if (res == 0)
    analyse();
  return res;
}

int TestdiskEngine::setGeometry(uint32_t cylinders, uint32_t heads, uint32_t sectors, uint32_t sector_size)
{
  if (selected_disk_ == NULL || isRunning())
    return -1;
  if (sector_size >= 512)
    change_sector_size(selected_disk_, 0, sector_size);
  if (heads > 0)
    selected_disk_->geom.heads_per_cylinder = heads;
  if (sectors > 0)
    selected_disk_->geom.sectors_per_head = sectors;
  if (cylinders > 0)
    selected_disk_->geom.cylinders = cylinders;
  else
    set_cylinders_from_size_up(selected_disk_);
  return 0;
}

void TestdiskEngine::setOptions(int dump, int align, int expert)
{
  dump_ = dump ? 1 : 0;
  align_ = align ? 1 : 0;
  expert_ = expert ? 1 : 0;
}

void TestdiskEngine::getOptions(int *dump, int *align, int *expert) const
{
  if (dump)
    *dump = dump_;
  if (align)
    *align = align_;
  if (expert)
    *expert = (int)expert_;
}

char *TestdiskEngine::dupCmd(const char *cmd) const
{
  if (cmd == NULL)
    return NULL;
  return strdup(cmd);
}

/* The *_boot_sector() functions return success even when the requested action
 * is unknown or unavailable, so watch what actually reaches the disk. */
static int (*g_real_pwrite)(disk_t *, const void *, const unsigned int, const uint64_t) = NULL;
static unsigned int g_writes = 0;
static unsigned int g_write_errors = 0;

static int counting_pwrite(disk_t *disk, const void *buf, const unsigned int count, const uint64_t offset)
{
  const int res = g_real_pwrite(disk, buf, count, offset);
  g_writes++;
  if (res != (int)count)
    g_write_errors++;
  return res;
}

/* Returns 0 on success, 1 if nothing was written, -1 or -2 if the action
 * cannot run, -3 if a write failed. */
int TestdiskEngine::bootRepair(const char *action)
{
  char *cmd_storage;
  char *current_cmd;
  partition_t *part = selected_partition_;
  if (selected_disk_ == NULL || part == NULL || action == NULL)
    return -1;
  if (strcmp(action, "rebuildbs") == 0)
    cmd_storage = dupCmd("rebuildbs,noconfirm,write");
  else
    cmd_storage = dupCmd(action);
  current_cmd = cmd_storage;
  g_writes = 0;
  g_write_errors = 0;
  g_real_pwrite = selected_disk_->pwrite;
  selected_disk_->pwrite = counting_pwrite;
  if (part->upart_type == UP_FAT32 || is_part_fat32(part))
    fat32_boot_sector(selected_disk_, part, 1, dump_, expert_, &current_cmd);
  else if (part->upart_type == UP_FAT12 || part->upart_type == UP_FAT16 || is_part_fat(part))
    fat1x_boot_sector(selected_disk_, part, 1, dump_, expert_, &current_cmd);
  else if (part->upart_type == UP_NTFS || is_part_ntfs(part))
    ntfs_boot_sector(selected_disk_, part, 1, expert_, &current_cmd);
  else if (part->upart_type == UP_EXFAT)
    exFAT_boot_sector(selected_disk_, part, &current_cmd);
  else if (part->upart_type == UP_HFS || part->upart_type == UP_HFSP || part->upart_type == UP_HFSX)
    HFS_HFSP_boot_sector(selected_disk_, part, 1, &current_cmd);
  else {
    selected_disk_->pwrite = g_real_pwrite;
    free(cmd_storage);
    log_error("Boot repair is not available for this filesystem.\n");
    return -2;
  }
  selected_disk_->pwrite = g_real_pwrite;
  free(cmd_storage);
  if (g_write_errors > 0)
    return -3;
  if (g_writes == 0 && strcmp(action, "dump") != 0)
    return 1;
  return 0;
}

int TestdiskEngine::findSuperblock()
{
  char *cmd_storage;
  char *current_cmd;
  if (selected_disk_ == NULL || selected_partition_ == NULL)
    return -1;
  part_free_list(list_sb_);
  list_sb_ = search_superblock(selected_disk_, selected_partition_, 1, dump_);
  cmd_storage = dupCmd("");
  current_cmd = cmd_storage;
  interface_superblock(selected_disk_, list_sb_, &current_cmd);
  free(cmd_storage);
  return superblockCount();
}

int TestdiskEngine::superblockCount() const
{
  int count = 0;
  for (list_part_t *el = list_sb_; el != NULL; el = el->next)
    count++;
  return count;
}

int TestdiskEngine::superblockInfo(int index, testdisk_partition_info_t *out) const
{
  partition_t *part = superblockAt(index);
  if (part == NULL || out == NULL)
    return -1;
  fillPartition(part, index, out);
  return 0;
}

void TestdiskEngine::closeDirectory()
{
  if (dir_open_ && dir_data_.close != NULL)
    dir_data_.close(&dir_data_);
  delete_list_file(&dir_list_);
  TD_INIT_LIST_HEAD(&dir_list_.list);
  files_.clear();
  inode_stack_.clear();
  memset(&dir_data_, 0, sizeof(dir_data_));
  dir_open_ = 0;
}

int TestdiskEngine::openDirectory(int include_deleted)
{
  dir_partition_t res;
  partition_t *part = selected_partition_;
  if (selected_disk_ == NULL || part == NULL)
    return -1;
  closeDirectory();
  dir_data_.verbose = 1;
  dir_data_.local_dir = NULL;
  if (include_deleted)
    dir_data_.param |= FLAG_LIST_DELETED;
  if (is_part_fat(part))
    res = dir_partition_fat_init(selected_disk_, part, &dir_data_, 1);
  else if (is_part_ntfs(part)) {
    res = dir_partition_ntfs_init(selected_disk_, part, &dir_data_, 1, (int)expert_);
    if (res != DIR_PART_OK)
      res = dir_partition_exfat_init(selected_disk_, part, &dir_data_, 1);
  } else if (is_part_linux(part) || part->upart_type == UP_EXT2 || part->upart_type == UP_EXT3 || part->upart_type == UP_EXT4) {
    res = dir_partition_ext2_init(selected_disk_, part, &dir_data_, 1);
    if (res != DIR_PART_OK)
      res = dir_partition_reiser_init(selected_disk_, part, &dir_data_, 1);
  } else if (part->upart_type == UP_EXFAT)
    res = dir_partition_exfat_init(selected_disk_, part, &dir_data_, 1);
  else
    res = DIR_PART_ENOIMP;
  if (res != DIR_PART_OK) {
    log_error("Can't open filesystem for listing.\n");
    return -2;
  }
  dir_open_ = 1;
  inode_stack_.push_back(dir_data_.current_inode);
  return 0;
}

int TestdiskEngine::listFiles(int include_deleted)
{
  include_deleted_ = include_deleted;
  if (!dir_open_) {
    if (openDirectory(include_deleted) != 0)
      return -1;
  }
  delete_list_file(&dir_list_);
  TD_INIT_LIST_HEAD(&dir_list_.list);
  files_.clear();
  if (dir_data_.get_dir == NULL)
    return -1;
  dir_data_.get_dir(selected_disk_, selected_partition_, &dir_data_, dir_data_.current_inode, &dir_list_);
  {
    struct td_list_head *walker;
    td_list_for_each(walker, &dir_list_.list) {
      file_info_t *file = td_list_entry(walker, file_info_t, list);
      /* Some filesystems (FAT) always return deleted entries: filter here. */
      if (include_deleted_ || (file->status & FILE_STATUS_DELETED) == 0)
        files_.push_back(file);
    }
  }
  return (int)files_.size();
}

int TestdiskEngine::fileCount() const
{
  return (int)files_.size();
}

int TestdiskEngine::fileInfo(int index, testdisk_file_info_t *out) const
{
  if (out == NULL || index < 0 || index >= (int)files_.size())
    return -1;
  const file_info_t *file = files_[(size_t)index];
  memset(out, 0, sizeof(*out));
  if (file->name != NULL)
    snprintf(out->name, sizeof(out->name), "%s", file->name);
  out->size_bytes = file->st_size;
  out->inode = file->st_ino;
  out->mode = file->st_mode;
  out->is_dir = LINUX_S_ISDIR(file->st_mode) ? 1 : 0;
  out->is_deleted = (file->status & FILE_STATUS_DELETED) ? 1 : 0;
  return 0;
}

int TestdiskEngine::enterDirectory(int file_index)
{
  testdisk_file_info_t info;
  if (fileInfo(file_index, &info) != 0 || !info.is_dir)
    return -1;
  if (strcmp(info.name, ".") == 0)
    return listFiles(include_deleted_);
  if (strcmp(info.name, "..") == 0)
    return leaveDirectory();
  inode_stack_.push_back(info.inode);
  dir_data_.current_inode = info.inode;
  if (dir_data_.current_directory[0] != '\0' && strcmp(dir_data_.current_directory, "/") != 0)
    strncat(dir_data_.current_directory, "/", sizeof(dir_data_.current_directory) - strlen(dir_data_.current_directory) - 1);
  strncat(dir_data_.current_directory, info.name, sizeof(dir_data_.current_directory) - strlen(dir_data_.current_directory) - 1);
  return listFiles(include_deleted_);
}

int TestdiskEngine::leaveDirectory()
{
  char *slash;
  if (inode_stack_.size() <= 1)
    return listFiles(include_deleted_);
  inode_stack_.pop_back();
  dir_data_.current_inode = inode_stack_.back();
  slash = strrchr(dir_data_.current_directory, '/');
  if (slash != NULL && slash != dir_data_.current_directory)
    *slash = '\0';
  else
    snprintf(dir_data_.current_directory, sizeof(dir_data_.current_directory), "/");
  return listFiles(include_deleted_);
}

static regex_t g_name_filter;
static int g_name_filtering = 0;
/* Atomic: the UI reads them while the copy thread is running. */
static std::atomic<unsigned int> g_files_copied(0);
static std::atomic<uint64_t> g_bytes_copied(0);

static int compile_pattern(regex_t *regex, const char *pattern)
{
  return regcomp(regex, pattern, REG_EXTENDED | REG_ICASE | REG_NOSUB | REG_ENHANCED);
}

int TestdiskEngine::patternMatches(const char *pattern, const char *name)
{
  regex_t regex;
  if (pattern == NULL || name == NULL || compile_pattern(&regex, pattern) != 0)
    return -1;
  const int matches = regexec(&regex, name, 0, NULL, 0) == 0;
  regfree(&regex);
  return matches;
}

/* Copies matching files below the current directory, keeping their folders.
 * Returns the number copied, -1 on failure, -2 for a bad pattern, -3 if stopped. */
int TestdiskEngine::copyMatching(const char *pattern, const char *destination)
{
  if (pattern == NULL || compile_pattern(&g_name_filter, pattern) != 0)
    return -2;
  g_name_filtering = 1;
  const unsigned int before = g_files_copied;
  const int res = copyAll(destination);
  g_name_filtering = 0;
  regfree(&g_name_filter);
  if (res == 1)
    return -3;
  return res == 0 ? (int)(g_files_copied - before) : -1;
}

int TestdiskEngine::appendDirectoryName(const char *name)
{
  size_t len;
  if (name == NULL)
    return -1;
  if (dir_data_.current_directory[0] == '\0')
    snprintf(dir_data_.current_directory, sizeof(dir_data_.current_directory), "/");
  len = strlen(dir_data_.current_directory);
  if (strcmp(dir_data_.current_directory, "/") != 0) {
    if (len + 1 >= sizeof(dir_data_.current_directory))
      return -1;
    dir_data_.current_directory[len++] = '/';
    dir_data_.current_directory[len] = '\0';
  }
  if (len + strlen(name) >= sizeof(dir_data_.current_directory))
    return -1;
  strcat(dir_data_.current_directory, name);
  return 0;
}

int TestdiskEngine::copyListedEntry(const file_info_t *file)
{
  char saved[DIR_NAME_LEN];
  int res = 0;
  if (file == NULL || file->name == NULL || dir_data_.copy_file == NULL)
    return -1;
  if (strcmp(file->name, ".") == 0 || strcmp(file->name, "..") == 0)
    return 0;
  snprintf(saved, sizeof(saved), "%s",
      dir_data_.current_directory[0] != '\0' ? dir_data_.current_directory : "/");
  if (appendDirectoryName(file->name) != 0)
    return -1;
  if (LINUX_S_ISDIR(file->st_mode) && copy_visited_.count(file->st_ino) > 0) {
    log_info("Skipping %s: its contents were already copied.\n", dir_data_.current_directory);
  } else if (LINUX_S_ISDIR(file->st_mode)) {
    /* When filtering, folders are made only for the files that are copied. */
    if (!g_name_filtering) {
      char *created = mkdir_local(dir_data_.local_dir, dir_data_.current_directory);
      free(created);
    }
    res = copyDirectoryContents(file->st_ino);
  } else if (LINUX_S_ISREG(file->st_mode) &&
      (!g_name_filtering || regexec(&g_name_filter, file->name, 0, NULL, 0) == 0)) {
    res = dir_data_.copy_file(selected_disk_, selected_partition_, &dir_data_, file) == CP_OK ? 0 : -1;
    if (res == 0) {
      g_files_copied++;
      g_bytes_copied += file->st_size;
    }
  }
  snprintf(dir_data_.current_directory, sizeof(dir_data_.current_directory), "%s", saved);
  return res;
}

int TestdiskEngine::copyDirectoryContents(unsigned long inode)
{
  file_info_t list;
  struct td_list_head *walker;
  int failed = 0;
  if (dir_data_.get_dir == NULL)
    return -1;
  TD_INIT_LIST_HEAD(&list.list);
  copy_visited_.insert(inode);
  dir_data_.get_dir(selected_disk_, selected_partition_, &dir_data_, inode, &list);
  td_list_for_each(walker, &list.list) {
    const file_info_t *file = td_list_entry(walker, file_info_t, list);
    if (need_to_stop)
      break;
    if (!include_deleted_ && (file->status & FILE_STATUS_DELETED) != 0)
      continue;
    if (copyListedEntry(file) != 0)
      failed = 1;
  }
  delete_list_file(&list);
  return failed ? -1 : 0;
}

/* The current directory and its parents must not be entered again. */
void TestdiskEngine::startCopy()
{
  clearStop();
  copy_visited_.clear();
  copy_visited_.insert(inode_stack_.begin(), inode_stack_.end());
}

/* Returns 1 if the user stopped the copy. */
int TestdiskEngine::finishCopy(int res)
{
  const int stopped = need_to_stop;
  clearStop();
  listFiles(include_deleted_);
  return stopped ? 1 : res;
}

int TestdiskEngine::copyFile(int file_index, const char *destination)
{
  int res;
  if (!dir_open_ || destination == NULL || file_index < 0 || file_index >= (int)files_.size())
    return -1;
  if (dir_data_.copy_file == NULL)
    return -1;
  free(dir_data_.local_dir);
  dir_data_.local_dir = strdup(destination);
  startCopy();
  res = copyListedEntry(files_[(size_t)file_index]);
  return finishCopy(res);
}

void TestdiskEngine::copyProgress(unsigned int *files, uint64_t *bytes)
{
  if (files != NULL)
    *files = g_files_copied;
  if (bytes != NULL)
    *bytes = g_bytes_copied;
}

/* Copies one regular file for previewing, without re-reading the directory. */
int TestdiskEngine::extractFile(int file_index, const char *destination)
{
  if (!dir_open_ || destination == NULL || file_index < 0 || file_index >= (int)files_.size())
    return -1;
  if (dir_data_.copy_file == NULL || !LINUX_S_ISREG(files_[(size_t)file_index]->st_mode))
    return -1;
  free(dir_data_.local_dir);
  dir_data_.local_dir = strdup(destination);
  clearStop();
  return copyListedEntry(files_[(size_t)file_index]);
}

int TestdiskEngine::copyAll(const char *destination)
{
  int res;
  if (!dir_open_ || destination == NULL)
    return -1;
  free(dir_data_.local_dir);
  dir_data_.local_dir = strdup(destination);
  startCopy();
  res = copyDirectoryContents(dir_data_.current_inode);
  return finishCopy(res);
}

const char *TestdiskEngine::currentDirectory() const
{
  if (!dir_open_)
    return "/";
  return dir_data_.current_directory[0] != '\0' ? dir_data_.current_directory : "/";
}

static TestdiskEngine *g_image_engine = NULL;
static int g_image_stopped = 0;

static int image_progress(const uint64_t done, const uint64_t total)
{
  if (g_image_engine != NULL)
    g_image_engine->emitImageProgress(done < total ? done : total, total);
  g_image_stopped = need_to_stop;
  return need_to_stop;
}

void TestdiskEngine::emitImageProgress(uint64_t done, uint64_t total)
{
  if (!progress_cb_)
    return;
  testdisk_progress_t p;
  memset(&p, 0, sizeof(p));
  p.offset_bytes = done;
  p.disk_size_bytes = total;
  p.running = 1;
  progress_cb_(&p, progress_ud_);
}

/* Returns 0 on success, 1 if stopped, negative on failure. */
int TestdiskEngine::createImage(const char *image_path, int whole_disk)
{
  partition_t whole;
  const partition_t *part;
  if (selected_disk_ == NULL || image_path == NULL)
    return -1;
  if (!whole_disk && selected_partition_ != NULL)
    part = selected_partition_;
  else {
    memset(&whole, 0, sizeof(whole));
    whole.part_offset = 0;
    whole.part_size = selected_disk_->disk_size;
    part = &whole;
  }
  /* Renaming over the source would destroy it. */
  struct stat target;
  struct stat source;
  if (stat(image_path, &target) == 0) {
    if (!S_ISREG(target.st_mode) ||
        (selected_disk_->device != NULL && stat(selected_disk_->device, &source) == 0 &&
         source.st_dev == target.st_dev && source.st_ino == target.st_ino)) {
      log_error("Cannot write the image over %s.\n", image_path);
      return -1;
    }
  }
  /* disk_image() appends to a file that already has data, so give it a new one. */
  std::string partial = std::string(image_path) + ".XXXXXX";
  const int fd = mkstemp(&partial[0]);
  if (fd < 0) {
    log_error("Can't create file %s.\n", image_path);
    return -1;
  }
  fchmod(fd, 0644);
  close(fd);
  clearStop();
  g_image_stopped = 0;
  g_image_engine = this;
  disk_image_progress = image_progress;
  int res = disk_image(selected_disk_, part, partial.c_str());
  disk_image_progress = NULL;
  g_image_engine = NULL;
  /* A stopped image is incomplete: do not leave it under the chosen name. */
  if (g_image_stopped)
    res = 1;
  if (res == 0 && rename(partial.c_str(), image_path) != 0)
    res = -1;
  if (res != 0)
    unlink(partial.c_str());
  return res;
}
