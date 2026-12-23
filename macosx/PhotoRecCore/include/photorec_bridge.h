/*
    photorec_bridge.h — C API for the SwiftUI macOS frontend.
    Wraps the PhotoRec recovery engine (GPLv2).
*/

#ifndef PHOTOREC_BRIDGE_H
#define PHOTOREC_BRIDGE_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PHOTOREC_BRIDGE_VERSION "1.1"

typedef struct photorec_session photorec_session_t;

typedef struct {
  char description[512];
  char serial[128];
  char device[512];
} photorec_disk_info_t;

typedef struct {
  int order;
  char flags;
  char type_name[128];
  char filesystem[64];
  char label[256];
  uint64_t size_bytes;
  uint64_t offset_bytes;
  int upart_type;
  int mode_ext2;
  int free_space_supported;
} photorec_partition_info_t;

typedef struct {
  uint64_t offset_bytes;
  uint64_t partition_offset_bytes;
  uint64_t partition_size_bytes;
  unsigned int files_recovered;
  unsigned int pass;
  int status;
  int paused;
  unsigned int sector_size;
  /* Bytes of the partition this pass has covered, in whatever order. */
  uint64_t scanned_bytes;
} photorec_progress_t;

/* Squares of the block map returned by photorec_scan_map. */
#define PHOTOREC_MAP_BLOCKS 600

typedef struct {
  char extension[16];
  char description[128];
  int enabled;
  int enable_by_default;
} photorec_file_format_t;

typedef struct {
  char extension[32];
  unsigned int recovered;
} photorec_file_stat_t;

typedef void (*photorec_progress_fn)(const photorec_progress_t *progress, void *userdata);
typedef void (*photorec_log_fn)(const char *message, void *userdata);

photorec_session_t *photorec_session_create(void);
void photorec_session_destroy(photorec_session_t *session);

void photorec_session_set_progress_callback(photorec_session_t *session,
    photorec_progress_fn callback, void *userdata);
void photorec_session_set_log_callback(photorec_session_t *session,
    photorec_log_fn callback, void *userdata);

/* Returns number of disks, or negative on error. */
int photorec_refresh_disks(photorec_session_t *session);
int photorec_disk_count(const photorec_session_t *session);
int photorec_disk_info(const photorec_session_t *session, int index,
    photorec_disk_info_t *out);
int photorec_selected_disk_index(const photorec_session_t *session);

/* Open raw disk image; keeps the current disk list and selects the new disk. */
int photorec_add_disk_image(photorec_session_t *session, const char *path);

int photorec_select_disk(photorec_session_t *session, int index);
int photorec_partition_count(const photorec_session_t *session);
int photorec_partition_info(const photorec_session_t *session, int index,
    photorec_partition_info_t *out);
int photorec_select_partition(photorec_session_t *session, int index);
int photorec_selected_partition_index(const photorec_session_t *session);

/* Keep only recovered files with these extensions ("jpg,docx"); others are
 * deleted as soon as they are identified. NULL or "" keeps everything. */
void photorec_set_keep_extensions(photorec_session_t *session, const char *comma_separated);

/* Recovered files with these extensions ("exe,dll") are deleted, even if they
 * are also in the keep list. NULL or "" ignores nothing. */
void photorec_set_ignore_extensions(photorec_session_t *session, const char *comma_separated);

/* Recovered files with these extensions ("exe,dll") are deleted, even if they
 * are also in the keep list. NULL or "" ignores nothing. */
void photorec_set_ignore_extensions(photorec_session_t *session, const char *comma_separated);

/* The order the next new scan reads the partition in. A resumed scan keeps the
 * order it was saved with.
 * random: 1 = read pieces of the partition in random order
 * start: otherwise, begin this far in (0 to 1), then come back for the rest */
void photorec_set_scan_order(photorec_session_t *session, int random, double start);

/* Sets out[i] to 1 if square i of PHOTOREC_MAP_BLOCKS has been read. */
void photorec_scan_map(photorec_session_t *session, uint8_t out[PHOTOREC_MAP_BLOCKS]);

/* Recovered files smaller than this are deleted. 0 keeps every size. */
void photorec_set_minimum_size(photorec_session_t *session, uint64_t bytes);

int photorec_file_format_count(const photorec_session_t *session);
int photorec_file_format_info(const photorec_session_t *session, int index,
    photorec_file_format_t *out);
int photorec_file_format_set_enabled(photorec_session_t *session, int index, int enabled);
void photorec_file_formats_clear(photorec_session_t *session);
void photorec_file_formats_restore_defaults(photorec_session_t *session);
int photorec_file_formats_save(photorec_session_t *session);
int photorec_file_formats_load(photorec_session_t *session);

int photorec_file_stat_count(const photorec_session_t *session);
int photorec_file_stat_info(const photorec_session_t *session, int index,
    photorec_file_stat_t *out);

int photorec_saved_session_available(const photorec_session_t *session);
int photorec_saved_session_info(photorec_session_t *session,
    char *device, size_t device_len, unsigned int *partition_order);
void photorec_discard_saved_session(photorec_session_t *session);

/*
 * mode_ext2: 1 = ext2/ext3/ext4 filesystem option
 * free_space_only: 1 = unallocated space only, 0 = whole partition
 * resume: 1 = continue from photorec.ses when it matches the selected disk
 */
int photorec_start_recovery(photorec_session_t *session,
    const char *destination_directory,
    int mode_ext2,
    int free_space_only,
    int resume);

void photorec_request_stop(photorec_session_t *session);
int photorec_is_running(const photorec_session_t *session);
int photorec_is_paused(const photorec_session_t *session);

/* Continue after EACCES/ENOSPC. Pass NULL to cancel recovery. */
int photorec_continue_recovery(photorec_session_t *session,
    const char *destination_directory);

/* Block until the background recovery thread finishes. */
void photorec_session_wait(photorec_session_t *session);

/* Last recovery result: 0 ok, >0 pstatus_t, <0 errno-style error */
int photorec_last_status(const photorec_session_t *session);

const char *photorec_version_string(void);
const char *photorec_date_string(void);
const char *photorec_log_path(void);

#ifdef __cplusplus
}
#endif

#endif /* PHOTOREC_BRIDGE_H */
