/*
 * PhotoRec engine orchestration for the macOS SwiftUI frontend.
 */

#ifdef HAVE_CONFIG_H
#include <config.h>
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <ctype.h>
#include <sys/stat.h>
#include <stdarg.h>
#include <string>
#include "photorec_bridge.h"
#include "types.h"
#include "common.h"
#include "hdaccess.h"
#include "hdcache.h"
#include "fnctdsk.h"
#include "filegen.h"
#include "partauto.h"
#include "log.h"
#include "log_part.h"
#include "misc.h"
#include "photorec.h"
#include "phcfg.h"
#include "sessionp.h"
#include "list.h"
#include "intrf.h"
#include "pdisksel.h"
#include "poptions.h"
#include "chgarch.h"
#include "autoset.h"
#include "photorec_engine.hpp"

extern const arch_fnct_t arch_none;
extern file_enable_t array_file_enable[];

static char g_log_path[1024];
static PhotorecEngine *g_log_engine = NULL;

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
  snprintf(g_log_path, sizeof(g_log_path), "%s/photorec.log", dir);
  int log_errno = 0;
  log_open("photorec.log", TD_LOG_APPEND, &log_errno);
}

/* Lower-case extensions, as ",jpg,png,". An empty g_keep keeps everything. */
static std::string g_keep;
/* Extensions never kept, even when g_keep lists them. */
static std::string g_ignore;
/* Recovered files smaller than this many bytes are not kept. */
static uint64_t g_min_size = 0;

static std::string extension_list(const char *comma_separated)
{
  std::string list;
  if (comma_separated != NULL && comma_separated[0] != '\0') {
    list = ",";
    for (const char *c = comma_separated; *c != '\0'; c++)
      list += (char)tolower((unsigned char)*c);
    list += ",";
  }
  return list;
}

static int keep_wanted_extension(const char *filename)
{
  if (g_min_size > 0) {
    struct stat info;
    if (stat(filename, &info) == 0 && (uint64_t)info.st_size < g_min_size)
      return 0;
  }
  const char *slash = strrchr(filename, '/');
  const char *name = slash != NULL ? slash + 1 : filename;
  /* Without an extension, the last "_" suffix is the type: PhotoRec can name
   * a program "f0018162_bootmgr_exe". */
  const char *mark = strrchr(name, '.');
  if (mark == NULL)
    mark = strrchr(name, '_');
  const std::string extension = extension_list(mark != NULL ? mark + 1 : NULL);
  if (extension.empty())
    return g_keep.empty();
  if (g_ignore.find(extension) != std::string::npos)
    return 0;
  return g_keep.empty() || g_keep.find(extension) != std::string::npos;
}

void PhotorecEngine::setKeepExtensions(const char *comma_separated)
{
  if (isRunning())
    return;
  g_keep = extension_list(comma_separated);
  updateKeepFilter();
}

void PhotorecEngine::setIgnoreExtensions(const char *comma_separated)
{
  if (isRunning())
    return;
  g_ignore = extension_list(comma_separated);
  updateKeepFilter();
}

void PhotorecEngine::setMinimumSize(uint64_t bytes)
{
  if (isRunning())
    return;
  g_min_size = bytes;
  updateKeepFilter();
}

void PhotorecEngine::updateKeepFilter()
{
  photorec_keep_file = g_keep.empty() && g_ignore.empty() && g_min_size == 0 ? NULL : keep_wanted_extension;
}

const char *PhotorecEngine::logPath()
{
  return g_log_path[0] != '\0' ? g_log_path : "photorec.log";
}

PhotorecEngine::PhotorecEngine()
  : list_disk_(NULL),
    selected_disk_(NULL),
    list_part_(NULL),
    selected_partition_(NULL),
    stop_requested_(false),
    running_(false),
    paused_(false),
    last_status_(0),
    progress_cb_(NULL),
    progress_ud_(NULL),
    log_cb_(NULL),
    log_ud_(NULL),
    continue_ready_(false),
    continue_cancel_(false),
    saved_cmd_(NULL)
{
  prepare_work_directory();
  g_log_engine = this;
  log_set_json_handler(engine_log_handler, 1);

  params_ = (struct ph_param *)MALLOC(sizeof(*params_));
  memset(params_, 0, sizeof(*params_));
  options_ = (struct ph_options *)MALLOC(sizeof(*options_));
  options_->paranoid = 1;
  options_->keep_corrupted_file = 0;
  options_->mode_ext2 = 0;
  options_->expert = 0;
  options_->lowmem = 0;
  options_->verbose = 0;
  options_->list_file_format = array_file_enable;
  reset_array_file_enable(options_->list_file_format);
  file_options_load(options_->list_file_format);
}

PhotorecEngine::~PhotorecEngine()
{
  requestStop();
  photorec_keep_file = NULL;
  g_keep.clear();
  g_ignore.clear();
  g_min_size = 0;
  if (g_log_engine == this) {
    log_set_json_handler(NULL, 0);
    g_log_engine = NULL;
  }
  log_close();
  free(saved_cmd_);
  part_free_list(list_part_);
  delete_list_disk(list_disk_);
  free(params_);
  free(options_);
}

void PhotorecEngine::setProgressCallback(photorec_progress_fn cb, void *userdata)
{
  progress_cb_ = cb;
  progress_ud_ = userdata;
}

void PhotorecEngine::setLogCallback(photorec_log_fn cb, void *userdata)
{
  log_cb_ = cb;
  log_ud_ = userdata;
}

void PhotorecEngine::emitLog(const char *message)
{
  if (log_cb_ && message)
    log_cb_(message, log_ud_);
}

int PhotorecEngine::partitionIsVisible(const partition_t *part)
{
  return part != NULL && part->status != STATUS_EXT_IN_EXT;
}

int PhotorecEngine::partitionUsesExt2Mode(const partition_t *part)
{
  return part != NULL &&
    (part->upart_type == UP_EXT2 || part->upart_type == UP_EXT3 || part->upart_type == UP_EXT4);
}

int PhotorecEngine::partitionSupportsFreeSpace(const partition_t *part)
{
  if (part == NULL)
    return 0;
  switch (part->upart_type) {
    case UP_EXFAT:
    case UP_FAT12:
    case UP_FAT16:
    case UP_FAT32:
#if defined(HAVE_LIBNTFS) || defined(HAVE_LIBNTFS3G)
    case UP_NTFS:
#endif
#ifdef HAVE_LIBEXT2FS
    case UP_EXT2:
    case UP_EXT3:
    case UP_EXT4:
#endif
      return 1;
    default:
      return 0;
  }
}

void PhotorecEngine::fillPartitionLabel(const partition_t *part, char *out, size_t out_len)
{
  out[0] = '\0';
  if (part == NULL || out_len == 0)
    return;
  if (part->partname[0] != '\0' && part->fsname[0] != '\0')
    snprintf(out, out_len, "[%s] [%s]", part->partname, part->fsname);
  else if (part->partname[0] != '\0')
    snprintf(out, out_len, "[%s]", part->partname);
  else if (part->fsname[0] != '\0')
    snprintf(out, out_len, "[%s]", part->fsname);
}

void PhotorecEngine::refreshStatsSnapshot()
{
  std::lock_guard<std::mutex> lock(stats_mutex_);
  stats_.clear();
  if (params_->file_stats == NULL)
    return;
  unsigned int nbr = 0;
  while (params_->file_stats[nbr].file_hint != NULL)
    nbr++;
  if (nbr == 0)
    return;
  file_stat_t *sorted = (file_stat_t *)MALLOC(nbr * sizeof(file_stat_t));
  memcpy(sorted, params_->file_stats, nbr * sizeof(file_stat_t));
  qsort(sorted, nbr, sizeof(file_stat_t), sorfile_stat_ts);
  unsigned int others = 0;
  unsigned int shown = 0;
  for (unsigned int i = 0; i < nbr && sorted[i].recovered > 0; i++) {
    if (shown < 10) {
      photorec_file_stat_t row;
      memset(&row, 0, sizeof(row));
      if (sorted[i].file_hint->extension != NULL)
        snprintf(row.extension, sizeof(row.extension), "%s", sorted[i].file_hint->extension);
      else
        snprintf(row.extension, sizeof(row.extension), "unknown");
      row.recovered = sorted[i].recovered;
      stats_.push_back(row);
      shown++;
    } else {
      others += sorted[i].recovered;
    }
  }
  if (others > 0) {
    photorec_file_stat_t row;
    memset(&row, 0, sizeof(row));
    snprintf(row.extension, sizeof(row.extension), "others");
    row.recovered = others;
    stats_.push_back(row);
  }
  free(sorted);
}

void PhotorecEngine::emitProgress()
{
  refreshStatsSnapshot();
  if (!progress_cb_ || params_->partition == NULL)
    return;
  photorec_progress_t p;
  memset(&p, 0, sizeof(p));
  updateCoverage();
  p.offset_bytes = params_->offset;
  p.scanned_bytes = scanned_bytes_;
  p.partition_offset_bytes = params_->partition->part_offset;
  p.partition_size_bytes = params_->partition->part_size;
  p.sector_size = params_->disk != NULL ? params_->disk->sector_size : 512;
  p.files_recovered = params_->file_nbr;
  p.pass = params_->pass;
  p.status = (int)params_->status;
  p.paused = paused_.load(std::memory_order_acquire) ? 1 : 0;
  progress_cb_(&p, progress_ud_);
}

void PhotorecEngine::requestStop()
{
  stop_requested_.store(true, std::memory_order_release);
  {
    std::lock_guard<std::mutex> lock(pause_mutex_);
    continue_cancel_ = true;
    continue_ready_ = true;
  }
  pause_cv_.notify_all();
}

void PhotorecEngine::clearStop()
{
  stop_requested_.store(false, std::memory_order_release);
}

void PhotorecEngine::setRunning(bool running)
{
  running_.store(running, std::memory_order_release);
}

void PhotorecEngine::setLastStatus(int status)
{
  last_status_.store(status, std::memory_order_release);
}

int PhotorecEngine::refreshDisks()
{
  const int verbose = 1;
  const int testdisk_mode = TESTDISK_O_RDONLY | TESTDISK_O_READAHEAD_32K;
  if (isRunning())
    return -1;
  part_free_list(list_part_);
  list_part_ = NULL;
  selected_partition_ = NULL;
  delete_list_disk(list_disk_);
  list_disk_ = hd_parse(NULL, verbose, testdisk_mode);
  hd_update_all_geometry(list_disk_, verbose);
  for (list_disk_t *element = list_disk_; element != NULL; element = element->next)
    element->disk = new_diskcache(element->disk, testdisk_mode);
  if (list_disk_ != NULL)
    selectDisk(list_disk_->disk);
  else
    selected_disk_ = NULL;
  return list_disk_ == NULL ? 0 : 1;
}

void PhotorecEngine::selectDisk(disk_t *disk)
{
  if (disk == NULL)
    return;
  selected_disk_ = disk;
  selected_partition_ = NULL;
  autodetect_arch(selected_disk_, &arch_none);
  part_free_list(list_part_);
  list_part_ = init_list_part(selected_disk_, NULL);
  if (list_part_ != NULL) {
    if (list_part_->next == NULL)
      selected_partition_ = list_part_->part;
    else if (list_part_->next->next == NULL)
      selected_partition_ = list_part_->next->part;
  }
  log_all_partitions(selected_disk_, list_part_);
}

int PhotorecEngine::selectDisk(int index)
{
  int i = 0;
  for (list_disk_t *el = list_disk_; el != NULL; el = el->next, i++) {
    if (i == index) {
      selectDisk(el->disk);
      return 0;
    }
  }
  return -1;
}

int PhotorecEngine::selectedDiskIndex() const
{
  int i = 0;
  for (list_disk_t *el = list_disk_; el != NULL; el = el->next, i++) {
    if (el->disk == selected_disk_)
      return i;
  }
  return -1;
}

partition_t *PhotorecEngine::visiblePartition(int index) const
{
  int i = 0;
  for (list_part_t *tmp = list_part_; tmp != NULL; tmp = tmp->next) {
    if (!partitionIsVisible(tmp->part))
      continue;
    if (i == index)
      return tmp->part;
    i++;
  }
  return NULL;
}

int PhotorecEngine::visiblePartitionCount() const
{
  int count = 0;
  for (list_part_t *tmp = list_part_; tmp != NULL; tmp = tmp->next) {
    if (partitionIsVisible(tmp->part))
      count++;
  }
  return count;
}

int PhotorecEngine::selectPartition(int index)
{
  partition_t *part = visiblePartition(index);
  if (part == NULL)
    return -1;
  selected_partition_ = part;
  return 0;
}

int PhotorecEngine::selectedPartitionIndex() const
{
  int i = 0;
  for (list_part_t *tmp = list_part_; tmp != NULL; tmp = tmp->next) {
    if (!partitionIsVisible(tmp->part))
      continue;
    if (tmp->part == selected_partition_)
      return i;
    i++;
  }
  return visiblePartitionCount() > 0 ? 0 : -1;
}

int PhotorecEngine::addDiskImage(const char *path)
{
  const int testdisk_mode = TESTDISK_O_RDONLY | TESTDISK_O_READAHEAD_32K;
  disk_t *new_disk = NULL;
  disk_t *d;
  if (isRunning())
    return -1;
  d = file_test_availability(path, options_->verbose, testdisk_mode);
  if (d == NULL)
    return -1;
  d = new_diskcache(d, testdisk_mode);
  list_disk_ = insert_new_disk_aux(list_disk_, d, &new_disk);
  if (new_disk == NULL)
    return -1;
  selectDisk(new_disk);
  return 0;
}

int PhotorecEngine::fileFormatCount() const
{
  int count = 0;
  for (file_enable_t *file_enable = options_->list_file_format;
       file_enable->file_hint != NULL; file_enable++)
    count++;
  return count;
}

int PhotorecEngine::fileFormatInfo(int index, photorec_file_format_t *out) const
{
  if (out == NULL || index < 0)
    return -1;
  int i = 0;
  for (file_enable_t *file_enable = options_->list_file_format;
       file_enable->file_hint != NULL; file_enable++, i++) {
    if (i != index)
      continue;
    memset(out, 0, sizeof(*out));
    if (file_enable->file_hint->extension != NULL)
      snprintf(out->extension, sizeof(out->extension), "%s", file_enable->file_hint->extension);
    if (file_enable->file_hint->description != NULL)
      snprintf(out->description, sizeof(out->description), "%s", file_enable->file_hint->description);
    out->enabled = file_enable->enable ? 1 : 0;
    out->enable_by_default = file_enable->file_hint->enable_by_default ? 1 : 0;
    return 0;
  }
  return -1;
}

int PhotorecEngine::fileFormatSetEnabled(int index, int enabled)
{
  if (isRunning() || index < 0)
    return -1;
  int i = 0;
  for (file_enable_t *file_enable = options_->list_file_format;
       file_enable->file_hint != NULL; file_enable++, i++) {
    if (i == index) {
      file_enable->enable = enabled ? 1 : 0;
      return 0;
    }
  }
  return -1;
}

void PhotorecEngine::fileFormatsClear()
{
  if (isRunning())
    return;
  for (file_enable_t *file_enable = options_->list_file_format;
       file_enable->file_hint != NULL; file_enable++)
    file_enable->enable = 0;
}

void PhotorecEngine::fileFormatsRestoreDefaults()
{
  if (isRunning())
    return;
  reset_array_file_enable(options_->list_file_format);
}

int PhotorecEngine::fileFormatsSave() const
{
  return file_options_save(options_->list_file_format);
}

int PhotorecEngine::fileFormatsLoad()
{
  if (isRunning())
    return -1;
  return file_options_load(options_->list_file_format);
}

int PhotorecEngine::fileStatCount() const
{
  std::lock_guard<std::mutex> lock(stats_mutex_);
  return (int)stats_.size();
}

int PhotorecEngine::fileStatInfo(int index, photorec_file_stat_t *out) const
{
  if (out == NULL)
    return -1;
  std::lock_guard<std::mutex> lock(stats_mutex_);
  if (index < 0 || index >= (int)stats_.size())
    return -1;
  *out = stats_[(size_t)index];
  return 0;
}

int PhotorecEngine::savedSessionAvailable() const
{
  FILE *f = fopen("photorec.ses", "rb");
  if (f == NULL)
    return 0;
  int c = fgetc(f);
  fclose(f);
  return c == '#' ? 1 : 0;
}

int PhotorecEngine::savedSessionInfo(char *device, size_t device_len, unsigned int *partition_order)
{
  char *saved_device = NULL;
  char *saved_cmd = NULL;
  alloc_data_t list_search_space;
  TD_INIT_LIST_HEAD(&list_search_space.list);
  if (session_load(&saved_device, &saved_cmd, &list_search_space) < 0 ||
      saved_device == NULL || saved_cmd == NULL || td_list_empty(&list_search_space.list)) {
    free(saved_device);
    free(saved_cmd);
    free_list_search_space(&list_search_space);
    return -1;
  }
  if (device != NULL && device_len > 0)
    snprintf(device, device_len, "%s", saved_device);
  if (partition_order != NULL) {
    *partition_order = 0;
    char *cmd = saved_cmd;
    skip_comma_in_command(&cmd);
    disk_t *disk = selected_disk_ != NULL ? selected_disk_ : (list_disk_ != NULL ? list_disk_->disk : NULL);
    if (disk != NULL)
      change_arch_type_cli(disk, 0, &cmd);
    skip_comma_in_command(&cmd);
    if (cmd != NULL && isdigit((unsigned char)cmd[0]))
      *partition_order = (unsigned int)get_int_from_command(&cmd);
  }
  free(saved_device);
  free(saved_cmd);
  free_list_search_space(&list_search_space);
  return 0;
}

void PhotorecEngine::discardSavedSession()
{
  rename("photorec.ses", "photorec.se2");
}

int PhotorecEngine::setDestination(const char *destination_directory)
{
  if (destination_directory == NULL)
    return -1;
  char *recup_path = NULL;
  if (asprintf(&recup_path, "%s/%s", destination_directory, DEFAULT_RECUP_DIR) < 0)
    return -ENOMEM;
  free(params_->recup_dir);
  params_->recup_dir = recup_path;
  return 0;
}

int PhotorecEngine::applySavedCommand(char *cmd)
{
  if (cmd == NULL)
    return -1;
  params_->cmd_run = cmd;
  change_arch_type_cli(selected_disk_, options_->verbose, &params_->cmd_run);
  if (list_part_ != NULL)
    part_free_list(list_part_);
  list_part_ = init_list_part(selected_disk_, NULL);
  while (params_->cmd_run != NULL && params_->cmd_run[0] != '\0') {
    skip_comma_in_command(&params_->cmd_run);
    if (params_->cmd_run[0] == '\0')
      break;
    if (check_command(&params_->cmd_run, "search", 6) == 0)
      break;
    if (check_command(&params_->cmd_run, "options", 7) == 0) {
      interface_options_photorec_cli(options_, &params_->cmd_run);
    } else if (check_command(&params_->cmd_run, "fileopt", 7) == 0) {
      int keep_asking = 1;
      while (keep_asking) {
        keep_asking = 0;
        skip_comma_in_command(&params_->cmd_run);
        if (params_->cmd_run[0] == '\0')
          break;
        if (check_command(&params_->cmd_run, "everything", 10) == 0) {
          int enable_status = 0;
          skip_comma_in_command(&params_->cmd_run);
          if (check_command(&params_->cmd_run, "enable", 6) == 0)
            enable_status = 1;
          else if (check_command(&params_->cmd_run, "disable", 7) == 0)
            enable_status = 0;
          else
            break;
          for (file_enable_t *file_enable = options_->list_file_format;
               file_enable->file_hint != NULL; file_enable++)
            file_enable->enable = enable_status;
          keep_asking = 1;
        } else {
          const char *extension = params_->cmd_run;
          unsigned int cmd_length = 0;
          while (extension[cmd_length] != '\0' && extension[cmd_length] != ',')
            cmd_length++;
          unsigned int tmp = cmd_length;
          while (extension[tmp] == ',')
            tmp++;
          int enable = -1;
          if (strncmp(&extension[tmp], "enable", 6) == 0) {
            enable = 1;
            tmp += 6;
          } else if (strncmp(&extension[tmp], "disable", 7) == 0) {
            enable = 0;
            tmp += 7;
          }
          if (enable < 0)
            break;
          int matched = 0;
          for (file_enable_t *file_enable = options_->list_file_format;
               file_enable->file_hint != NULL; file_enable++) {
            if (file_enable->file_hint->extension != NULL &&
                strlen(file_enable->file_hint->extension) == cmd_length &&
                strncmp(extension, file_enable->file_hint->extension, cmd_length) == 0) {
              file_enable->enable = enable;
              matched = 1;
            }
          }
          if (matched) {
            params_->cmd_run += tmp;
            keep_asking = 1;
          }
        }
      }
    } else if (check_command(&params_->cmd_run, "blocksize,", 10) == 0) {
      params_->blocksize = (unsigned int)get_int_from_command(&params_->cmd_run);
    } else if (check_command(&params_->cmd_run, "wholespace", 10) == 0) {
      params_->carve_free_space_only = 0;
    } else if (check_command(&params_->cmd_run, "freespace", 9) == 0) {
      params_->carve_free_space_only = 1;
    } else if (isdigit((unsigned char)params_->cmd_run[0])) {
      const unsigned int order = (unsigned int)get_int_from_command(&params_->cmd_run);
      for (list_part_t *element = list_part_; element != NULL; element = element->next) {
        if (element->part->order == order) {
          selected_partition_ = element->part;
          break;
        }
      }
    } else {
      break;
    }
  }
  params_->disk = selected_disk_;
  params_->partition = selected_partition_;
  return selected_partition_ != NULL ? 0 : -1;
}

int PhotorecEngine::prepareResume(alloc_data_t *list_search_space)
{
  char *saved_device = NULL;
  char *saved_cmd = NULL;
  if (session_load(&saved_device, &saved_cmd, list_search_space) < 0 ||
      saved_device == NULL || saved_cmd == NULL || td_list_empty(&list_search_space->list)) {
    free(saved_device);
    free(saved_cmd);
    return -1;
  }
  disk_t *disk = photorec_disk_selection_cli(saved_device, list_disk_, list_search_space);
  free(saved_device);
  if (disk == NULL) {
    free(saved_cmd);
    return -1;
  }
  selectDisk(disk);
  free(saved_cmd_);
  saved_cmd_ = saved_cmd;
  if (applySavedCommand(saved_cmd_) < 0)
    return -1;
  return 0;
}

bool PhotorecEngine::waitForDestinationRetry(pstatus_t reason)
{
  setLastStatus((int)reason);
  paused_.store(true, std::memory_order_release);
  emitProgress();
  std::unique_lock<std::mutex> lock(pause_mutex_);
  continue_ready_ = false;
  continue_cancel_ = false;
  pending_destination_.clear();
  pause_cv_.wait(lock, [this] {
    return continue_ready_ || stopRequested();
  });
  const bool cancel = continue_cancel_ || stopRequested() || pending_destination_.empty();
  std::string dest = pending_destination_;
  paused_.store(false, std::memory_order_release);
  lock.unlock();
  if (cancel)
    return false;
  if (setDestination(dest.c_str()) < 0)
    return false;
  params_->dir_num = photorec_mkdir(params_->recup_dir, params_->dir_num);
  setLastStatus(0);
  return true;
}

int PhotorecEngine::continueRecovery(const char *destination_directory)
{
  if (!isPaused())
    return -1;
  {
    std::lock_guard<std::mutex> lock(pause_mutex_);
    if (destination_directory == NULL || destination_directory[0] == '\0') {
      continue_cancel_ = true;
      pending_destination_.clear();
    } else {
      continue_cancel_ = false;
      pending_destination_ = destination_directory;
    }
    continue_ready_ = true;
  }
  pause_cv_.notify_all();
  return 0;
}

int PhotorecEngine::runPhotorec(alloc_data_t *list_search_space, int resume)
{
  pstatus_t ind_stop = PSTATUS_OK;
  const unsigned int blocksize_is_known = params_->blocksize;
  params_reset(params_, options_);
  if (resume && params_->cmd_run != NULL && params_->cmd_run[0] != '\0') {
    skip_comma_in_command(&params_->cmd_run);
    if (check_command(&params_->cmd_run, "status=unformat", 15) == 0)
      params_->status = STATUS_UNFORMAT;
    else if (check_command(&params_->cmd_run, "status=find_offset", 18) == 0)
      params_->status = STATUS_FIND_OFFSET;
    else if (check_command(&params_->cmd_run, "status=ext2_on_bf", 17) == 0)
      params_->status = STATUS_EXT2_ON_BF;
    else if (check_command(&params_->cmd_run, "status=ext2_on_save_everything", 30) == 0)
      params_->status = STATUS_EXT2_ON_SAVE_EVERYTHING;
    else if (check_command(&params_->cmd_run, "status=ext2_on", 14) == 0)
      params_->status = STATUS_EXT2_ON;
    else if (check_command(&params_->cmd_run, "status=ext2_off_bf", 18) == 0)
      params_->status = STATUS_EXT2_OFF_BF;
    else if (check_command(&params_->cmd_run, "status=ext2_off_save_everything", 31) == 0)
      params_->status = STATUS_EXT2_OFF_SAVE_EVERYTHING;
    else if (check_command(&params_->cmd_run, "status=ext2_off", 15) == 0)
      params_->status = STATUS_EXT2_OFF;
  }
  params_->dir_num = photorec_mkdir(params_->recup_dir, params_->dir_num);
  TD_INIT_LIST_HEAD(&pending_.list);
  TD_INIT_LIST_HEAD(&done_.list);
  apply_order_ = false;
  next_checkpoint_ = time(NULL) + 5 * 60;
  {
    std::lock_guard<std::mutex> lock(map_mutex_);
    memset(map_, 0, sizeof(map_));
    scanned_bytes_ = 0;
  }
  for (params_->pass = 0; params_->status != STATUS_QUIT; params_->pass++) {
    if (stopRequested()) {
      ind_stop = PSTATUS_STOP;
      params_->status = STATUS_QUIT;
      break;
    }
    switch (params_->status) {
      case STATUS_UNFORMAT:
        break;
      case STATUS_FIND_OFFSET: {
        uint64_t start_offset = 0;
        apply_order_ = true;
        if (blocksize_is_known > 0) {
          ind_stop = PSTATUS_OK;
          if (!td_list_empty(&list_search_space->list))
            start_offset = (td_list_entry(list_search_space->list.next, alloc_data_t, list))->start % params_->blocksize;
          update_blocksize(params_->blocksize, list_search_space, start_offset);
        } else {
          ind_stop = photorec_find_blocksize(list_search_space);
          if (ind_stop == PSTATUS_OK) {
            params_->blocksize = find_blocksize(list_search_space, params_->disk->sector_size, &start_offset);
            update_blocksize(params_->blocksize, list_search_space, start_offset);
          }
        }
        break;
      }
      case STATUS_EXT2_ON_BF:
      case STATUS_EXT2_OFF_BF:
        break;
      default:
        ind_stop = scanInOrder(list_search_space);
        break;
    }
    session_save(list_search_space, params_, options_);
    if (ind_stop == PSTATUS_EACCES || ind_stop == PSTATUS_ENOSPC) {
      if (!waitForDestinationRetry(ind_stop)) {
        params_->status = STATUS_QUIT;
        ind_stop = PSTATUS_STOP;
      } else {
        ind_stop = PSTATUS_OK;
        continue;
      }
    }
    if (ind_stop == PSTATUS_OK) {
      status_inc(params_, options_);
      if (params_->status == STATUS_QUIT)
        unlink("photorec.ses");
    } else if (ind_stop == PSTATUS_STOP) {
      params_->status = STATUS_QUIT;
    }
    update_stats(params_->file_stats, list_search_space);
    emitProgress();
  }
  refreshStatsSnapshot();
  free_search_space(list_search_space);
  free_search_space(&done_);
  free_header_check();
  free(params_->file_stats);
  params_->file_stats = NULL;
  params_->cmd_run = NULL;
  free(saved_cmd_);
  saved_cmd_ = NULL;
  setLastStatus((int)ind_stop);
  return 0;
}

int PhotorecEngine::startRecovery(const char *destination_directory, int mode_ext2, int free_space_only, int resume)
{
  if (selected_disk_ == NULL || selected_partition_ == NULL || destination_directory == NULL) {
    setLastStatus(-1);
    setRunning(false);
    return -1;
  }

  {
    std::lock_guard<std::mutex> lock(stats_mutex_);
    stats_.clear();
  }

  if (setDestination(destination_directory) < 0) {
    setLastStatus(-ENOMEM);
    setRunning(false);
    return -ENOMEM;
  }
  params_->carve_free_space_only = free_space_only ? 1 : 0;
  params_->disk = selected_disk_;
  params_->partition = selected_partition_;
  params_->blocksize = 0;
  params_->cmd_run = NULL;
  options_->mode_ext2 = mode_ext2 ? 1 : 0;
  log_partition(selected_disk_, selected_partition_);

  alloc_data_t list_search_space;
  TD_INIT_LIST_HEAD(&list_search_space.list);
  int resumed = 0;
  if (resume) {
    if (prepareResume(&list_search_space) == 0) {
      resumed = 1;
    } else {
      free_list_search_space(&list_search_space);
      TD_INIT_LIST_HEAD(&list_search_space.list);
    }
  }
  if (!resumed) {
    init_search_space(&list_search_space, params_->disk, params_->partition);
    if (params_->carve_free_space_only > 0)
      params_->blocksize = remove_used_space(params_->disk, params_->partition, &list_search_space);
  }

  setRunning(true);
  runPhotorec(&list_search_space, resumed);
  setRunning(false);
  paused_.store(false, std::memory_order_release);
  free(params_->recup_dir);
  params_->recup_dir = NULL;
  return lastStatus();
}
