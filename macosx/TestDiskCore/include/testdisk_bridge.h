/*
    testdisk_bridge.h — C API for the SwiftUI macOS TestDisk frontend.
    Wraps the TestDisk partition and filesystem engine (GPLv2).
*/

#ifndef TESTDISK_BRIDGE_H
#define TESTDISK_BRIDGE_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TESTDISK_BRIDGE_VERSION "1.0"

typedef struct testdisk_session testdisk_session_t;

typedef struct {
  char description[512];
  char serial[128];
  char device[512];
  uint64_t size_bytes;
  uint32_t sector_size;
  uint32_t cylinders;
  uint32_t heads;
  uint32_t sectors;
  int writable;
  char arch_name[64];
} testdisk_disk_info_t;

typedef struct {
  int index;
  int order;
  char flags;
  char type_name[128];
  char filesystem[64];
  char label[256];
  uint64_t size_bytes;
  uint64_t offset_bytes;
  int upart_type;
  int status;
} testdisk_partition_info_t;

typedef struct {
  char name[512];
  uint64_t size_bytes;
  uint32_t inode;
  uint32_t mode;
  int is_dir;
  int is_deleted;
} testdisk_file_info_t;

typedef struct {
  uint64_t offset_bytes;
  uint64_t disk_size_bytes;
  unsigned int partitions_found;
  int running;
} testdisk_progress_t;

typedef void (*testdisk_progress_fn)(const testdisk_progress_t *progress, void *userdata);
typedef void (*testdisk_log_fn)(const char *message, void *userdata);

testdisk_session_t *testdisk_session_create(void);
void testdisk_session_destroy(testdisk_session_t *session);

void testdisk_session_set_progress_callback(testdisk_session_t *session,
    testdisk_progress_fn callback, void *userdata);
void testdisk_session_set_log_callback(testdisk_session_t *session,
    testdisk_log_fn callback, void *userdata);

/* Open disks and images added from now on read-only. */
void testdisk_session_set_read_only(testdisk_session_t *session, int read_only);

/* Reopen the selected disk writable or read-only, keeping the partition list. */
int testdisk_set_writable(testdisk_session_t *session, int writable);

int testdisk_refresh_disks(testdisk_session_t *session);
int testdisk_disk_count(const testdisk_session_t *session);
int testdisk_disk_info(const testdisk_session_t *session, int index,
    testdisk_disk_info_t *out);
int testdisk_select_disk(testdisk_session_t *session, int index);
int testdisk_selected_disk_index(const testdisk_session_t *session);
int testdisk_add_disk_image(testdisk_session_t *session, const char *path);

int testdisk_arch_count(void);
int testdisk_arch_name(int index, char *out, size_t out_len);
int testdisk_set_arch(testdisk_session_t *session, int index);
int testdisk_selected_arch_index(const testdisk_session_t *session);

int testdisk_analyse(testdisk_session_t *session);
int testdisk_backup_partitions(testdisk_session_t *session);
int testdisk_partition_count(const testdisk_session_t *session);
int testdisk_partition_info(const testdisk_session_t *session, int index,
    testdisk_partition_info_t *out);
int testdisk_select_partition(testdisk_session_t *session, int index);
int testdisk_selected_partition_index(const testdisk_session_t *session);
int testdisk_set_partition_status(testdisk_session_t *session, int index, int status);
int testdisk_part_type_count(testdisk_session_t *session);
int testdisk_part_type_info(testdisk_session_t *session, int index, int *value, char *name, size_t name_len);
int testdisk_get_part_type(testdisk_session_t *session);
int testdisk_set_part_type(testdisk_session_t *session, int value);

int testdisk_start_search(testdisk_session_t *session, int deep);
void testdisk_request_stop(testdisk_session_t *session);
int testdisk_is_running(const testdisk_session_t *session);
void testdisk_session_wait(testdisk_session_t *session);
int testdisk_last_status(const testdisk_session_t *session);
/* While a search runs: partitions found so far (fits is 0 for one that ends past
 * the disk) and the fraction of the disk searched. Safe to call from any thread. */
int testdisk_search_live_count(void);
int testdisk_search_live_info(int index, testdisk_partition_info_t *out, int *fits);
double testdisk_search_progress(void);
/* Partitions found by the last search. 0 means the table was left as it was. */
int testdisk_search_found(const testdisk_session_t *session);

int testdisk_write_partition_table(testdisk_session_t *session);
int testdisk_write_mbr_code(testdisk_session_t *session);
int testdisk_delete_partition_table(testdisk_session_t *session);

int testdisk_set_geometry(testdisk_session_t *session,
    uint32_t cylinders, uint32_t heads, uint32_t sectors, uint32_t sector_size);

void testdisk_set_options(testdisk_session_t *session, int dump, int align, int expert);
void testdisk_get_options(const testdisk_session_t *session, int *dump, int *align, int *expert);

int testdisk_boot_repair(testdisk_session_t *session, const char *action);
int testdisk_find_superblock(testdisk_session_t *session);
int testdisk_superblock_count(const testdisk_session_t *session);
int testdisk_superblock_info(const testdisk_session_t *session, int index,
    testdisk_partition_info_t *out);

int testdisk_list_files(testdisk_session_t *session, int include_deleted);
int testdisk_file_count(const testdisk_session_t *session);
int testdisk_file_info(const testdisk_session_t *session, int index,
    testdisk_file_info_t *out);
int testdisk_enter_directory(testdisk_session_t *session, int file_index);
int testdisk_leave_directory(testdisk_session_t *session);
int testdisk_copy_file(testdisk_session_t *session, int file_index, const char *destination);
int testdisk_copy_all(testdisk_session_t *session, const char *destination);
/* Copy one regular file below destination, for previewing it. 0 on success. */
int testdisk_extract_file(testdisk_session_t *session, int file_index, const char *destination);
/* Files and bytes copied since launch. Safe to call while a copy is running. */
void testdisk_copy_progress(unsigned int *files, uint64_t *bytes);
const char *testdisk_current_directory(const testdisk_session_t *session);
/* Copy files below the current directory whose name matches an extended regular
 * expression. Returns how many, -1 on failure, -2 bad pattern, -3 if stopped. */
int testdisk_copy_matching(testdisk_session_t *session, const char *pattern, const char *destination);
/* 1 if the name matches, 0 if not, -1 if the pattern is not valid. */
int testdisk_name_matches(const char *pattern, const char *name);

/* Images block until done and report offset_bytes of disk_size_bytes through the
 * progress callback. Return 0, 1 if stopped by testdisk_request_stop, or < 0. */
int testdisk_start_image(testdisk_session_t *session, const char *image_path);
int testdisk_start_whole_disk_image(testdisk_session_t *session, const char *image_path);

const char *testdisk_version_string(void);
const char *testdisk_date_string(void);
const char *testdisk_log_path(void);

#ifdef __cplusplus
}
#endif

#endif /* TESTDISK_BRIDGE_H */
