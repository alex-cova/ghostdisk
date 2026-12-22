/*
 * C bridge between Swift and TestdiskEngine.
 */

#ifdef HAVE_CONFIG_H
#include <config.h>
#endif

#include <cstring>
#include <pthread.h>

#include "testdisk_bridge.h"
#include "testdisk_engine.hpp"
#include "types.h"
#include "common.h"

extern const arch_fnct_t arch_i386;
extern const arch_fnct_t arch_gpt;
extern const arch_fnct_t arch_humax;
extern const arch_fnct_t arch_mac;
extern const arch_fnct_t arch_none;
extern const arch_fnct_t arch_sun;
extern const arch_fnct_t arch_xbox;

struct testdisk_session {
  TestdiskEngine engine;
  pthread_t worker{};
  bool worker_active = false;
  int search_deep = 0;
};

static const arch_fnct_t *arch_list[] = {
  &arch_i386, &arch_gpt, &arch_humax, &arch_mac, &arch_none, &arch_sun, &arch_xbox
};

static void *search_thread_main(void *arg)
{
  testdisk_session_t *session = static_cast<testdisk_session_t *>(arg);
  session->engine.search(session->search_deep);
  session->engine.setRunning(false);
  return nullptr;
}

testdisk_session_t *testdisk_session_create(void)
{
  return new testdisk_session_t();
}

void testdisk_session_destroy(testdisk_session_t *session)
{
  if (session == NULL)
    return;
  session->engine.requestStop();
  testdisk_session_wait(session);
  delete session;
}

void testdisk_session_set_progress_callback(testdisk_session_t *session,
    testdisk_progress_fn callback, void *userdata)
{
  if (session)
    session->engine.setProgressCallback(callback, userdata);
}

void testdisk_session_set_log_callback(testdisk_session_t *session,
    testdisk_log_fn callback, void *userdata)
{
  if (session)
    session->engine.setLogCallback(callback, userdata);
}

void testdisk_session_set_read_only(testdisk_session_t *session, int read_only)
{
  if (session)
    session->engine.setReadOnly(read_only);
}

int testdisk_set_writable(testdisk_session_t *session, int writable)
{
  return session ? session->engine.setWritable(writable) : -1;
}

int testdisk_refresh_disks(testdisk_session_t *session)
{
  if (!session)
    return -1;
  return session->engine.refreshDisks();
}

int testdisk_disk_count(const testdisk_session_t *session)
{
  return session ? session->engine.diskCount() : 0;
}

int testdisk_disk_info(const testdisk_session_t *session, int index, testdisk_disk_info_t *out)
{
  return session ? session->engine.diskInfo(index, out) : -1;
}

int testdisk_select_disk(testdisk_session_t *session, int index)
{
  return session ? session->engine.selectDisk(index) : -1;
}

int testdisk_selected_disk_index(const testdisk_session_t *session)
{
  return session ? session->engine.selectedDiskIndex() : -1;
}

int testdisk_add_disk_image(testdisk_session_t *session, const char *path)
{
  return session ? session->engine.addDiskImage(path) : -1;
}

int testdisk_arch_count(void)
{
  return 7;
}

int testdisk_arch_name(int index, char *out, size_t out_len)
{
  if (out == NULL || out_len == 0 || index < 0 || index >= 7)
    return -1;
  snprintf(out, out_len, "%s", arch_list[index]->part_name_option != NULL ?
      arch_list[index]->part_name_option : arch_list[index]->part_name);
  return 0;
}

int testdisk_set_arch(testdisk_session_t *session, int index)
{
  return session ? session->engine.setArch(index) : -1;
}

int testdisk_selected_arch_index(const testdisk_session_t *session)
{
  return session ? session->engine.selectedArchIndex() : -1;
}

int testdisk_analyse(testdisk_session_t *session)
{
  return session ? session->engine.analyse() : -1;
}

int testdisk_backup_partitions(testdisk_session_t *session)
{
  return session ? session->engine.backupPartitions() : -1;
}

int testdisk_partition_count(const testdisk_session_t *session)
{
  return session ? session->engine.partitionCount() : 0;
}

int testdisk_partition_info(const testdisk_session_t *session, int index, testdisk_partition_info_t *out)
{
  return session ? session->engine.partitionInfo(index, out) : -1;
}

int testdisk_select_partition(testdisk_session_t *session, int index)
{
  return session ? session->engine.selectPartition(index) : -1;
}

int testdisk_selected_partition_index(const testdisk_session_t *session)
{
  return session ? session->engine.selectedPartitionIndex() : -1;
}

int testdisk_set_partition_status(testdisk_session_t *session, int index, int status)
{
  return session ? session->engine.setPartitionStatus(index, status) : -1;
}

int testdisk_part_type_count(testdisk_session_t *session)
{
  return session ? session->engine.partTypeCount() : 0;
}

int testdisk_part_type_info(testdisk_session_t *session, int index, int *value, char *name, size_t name_len)
{
  return session ? session->engine.partTypeInfo(index, value, name, name_len) : -1;
}

int testdisk_get_part_type(testdisk_session_t *session)
{
  return session ? session->engine.getPartType() : -1;
}

int testdisk_set_part_type(testdisk_session_t *session, int value)
{
  return session ? session->engine.setPartType(value) : -1;
}

int testdisk_start_search(testdisk_session_t *session, int deep)
{
  if (!session || session->engine.isRunning() || session->worker_active)
    return -1;
  testdisk_session_wait(session);
  session->search_deep = deep;
  session->engine.clearStop();
  session->engine.setLastStatus(0);
  session->engine.setRunning(true);
  /* Secondary threads get 512 KB by default; the engine expects a main-thread sized stack */
  pthread_attr_t attr;
  pthread_attr_init(&attr);
  pthread_attr_setstacksize(&attr, 8 * 1024 * 1024);
  const int err = pthread_create(&session->worker, &attr, search_thread_main, session);
  pthread_attr_destroy(&attr);
  if (err != 0) {
    session->engine.setRunning(false);
    session->engine.setLastStatus(-1);
    return -1;
  }
  session->worker_active = true;
  return 0;
}

void testdisk_request_stop(testdisk_session_t *session)
{
  if (session)
    session->engine.requestStop();
}

int testdisk_is_running(const testdisk_session_t *session)
{
  return session && session->engine.isRunning() ? 1 : 0;
}

void testdisk_session_wait(testdisk_session_t *session)
{
  if (!session || !session->worker_active)
    return;
  pthread_join(session->worker, NULL);
  session->worker_active = false;
}

int testdisk_search_live_count(void)
{
  return TestdiskEngine::liveCount();
}

int testdisk_search_live_info(int index, testdisk_partition_info_t *out, int *fits)
{
  return TestdiskEngine::liveInfo(index, out, fits);
}

double testdisk_search_progress(void)
{
  return TestdiskEngine::liveProgress();
}

int testdisk_last_status(const testdisk_session_t *session)
{
  return session ? session->engine.lastStatus() : -1;
}

int testdisk_write_partition_table(testdisk_session_t *session)
{
  return session ? session->engine.writePartitionTable() : -1;
}

int testdisk_write_mbr_code(testdisk_session_t *session)
{
  return session ? session->engine.writeMBRCode() : -1;
}

int testdisk_delete_partition_table(testdisk_session_t *session)
{
  return session ? session->engine.deletePartitionTable() : -1;
}

int testdisk_set_geometry(testdisk_session_t *session,
    uint32_t cylinders, uint32_t heads, uint32_t sectors, uint32_t sector_size)
{
  return session ? session->engine.setGeometry(cylinders, heads, sectors, sector_size) : -1;
}

void testdisk_set_options(testdisk_session_t *session, int dump, int align, int expert)
{
  if (session)
    session->engine.setOptions(dump, align, expert);
}

void testdisk_get_options(const testdisk_session_t *session, int *dump, int *align, int *expert)
{
  if (session)
    session->engine.getOptions(dump, align, expert);
}

int testdisk_boot_repair(testdisk_session_t *session, const char *action)
{
  return session ? session->engine.bootRepair(action) : -1;
}

int testdisk_find_superblock(testdisk_session_t *session)
{
  return session ? session->engine.findSuperblock() : -1;
}

int testdisk_superblock_count(const testdisk_session_t *session)
{
  return session ? session->engine.superblockCount() : 0;
}

int testdisk_superblock_info(const testdisk_session_t *session, int index, testdisk_partition_info_t *out)
{
  return session ? session->engine.superblockInfo(index, out) : -1;
}

int testdisk_list_files(testdisk_session_t *session, int include_deleted)
{
  return session ? session->engine.listFiles(include_deleted) : -1;
}

int testdisk_file_count(const testdisk_session_t *session)
{
  return session ? session->engine.fileCount() : 0;
}

int testdisk_file_info(const testdisk_session_t *session, int index, testdisk_file_info_t *out)
{
  return session ? session->engine.fileInfo(index, out) : -1;
}

int testdisk_enter_directory(testdisk_session_t *session, int file_index)
{
  return session ? session->engine.enterDirectory(file_index) : -1;
}

int testdisk_leave_directory(testdisk_session_t *session)
{
  return session ? session->engine.leaveDirectory() : -1;
}

int testdisk_copy_file(testdisk_session_t *session, int file_index, const char *destination)
{
  return session ? session->engine.copyFile(file_index, destination) : -1;
}

int testdisk_extract_file(testdisk_session_t *session, int file_index, const char *destination)
{
  return session ? session->engine.extractFile(file_index, destination) : -1;
}

void testdisk_copy_progress(unsigned int *files, uint64_t *bytes)
{
  TestdiskEngine::copyProgress(files, bytes);
}

int testdisk_copy_all(testdisk_session_t *session, const char *destination)
{
  return session ? session->engine.copyAll(destination) : -1;
}

int testdisk_copy_matching(testdisk_session_t *session, const char *pattern, const char *destination)
{
  return session ? session->engine.copyMatching(pattern, destination) : -1;
}

int testdisk_name_matches(const char *pattern, const char *name)
{
  return TestdiskEngine::patternMatches(pattern, name);
}

const char *testdisk_current_directory(const testdisk_session_t *session)
{
  return session ? session->engine.currentDirectory() : "/";
}

int testdisk_start_image(testdisk_session_t *session, const char *image_path)
{
  if (!session || image_path == NULL)
    return -1;
  return session->engine.createImage(image_path, 0);
}

int testdisk_start_whole_disk_image(testdisk_session_t *session, const char *image_path)
{
  if (!session || image_path == NULL)
    return -1;
  return session->engine.createImage(image_path, 1);
}

int testdisk_search_found(const testdisk_session_t *session)
{
  return session ? session->engine.searchFound() : 0;
}

const char *testdisk_version_string(void)
{
  return VERSION;
}

const char *testdisk_date_string(void)
{
  return TESTDISKDATE;
}

const char *testdisk_log_path(void)
{
  return TestdiskEngine::logPath();
}
