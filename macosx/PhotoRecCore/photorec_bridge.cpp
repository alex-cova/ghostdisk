/*
 * C bridge between Swift and PhotorecEngine.
 */

#ifdef HAVE_CONFIG_H
#include <config.h>
#endif

#include <time.h>
#include <cstring>
#include <cstdio>
#include <cstdlib>
#include <pthread.h>

#include "photorec_bridge.h"
#include "types.h"
#include "common.h"
#include "fnctdsk.h"
#include "partauto.h"
#include "intrf.h"
#include "photorec_engine.hpp"

extern const arch_fnct_t arch_none;

struct photorec_session {
  PhotorecEngine engine;
  pthread_t worker{};
  bool worker_active = false;
};

struct recovery_thread_args {
  photorec_session_t *session;
  char *destination;
  int mode_ext2;
  int free_space_only;
  int resume;
};

static void *recovery_thread_main(void *arg)
{
  recovery_thread_args *args = static_cast<recovery_thread_args *>(arg);
  args->session->engine.startRecovery(args->destination, args->mode_ext2, args->free_space_only, args->resume);
  free(args->destination);
  delete args;
  return nullptr;
}

static int partition_supports_free_space(const partition_t *part)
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

static void fill_partition_label(const partition_t *part, char *out, size_t out_len)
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

photorec_session_t *photorec_session_create(void)
{
  return new photorec_session_t();
}

void photorec_session_destroy(photorec_session_t *session)
{
  if (session == NULL)
    return;
  session->engine.requestStop();
  photorec_session_wait(session);
  delete session;
}

void photorec_session_set_progress_callback(photorec_session_t *session, photorec_progress_fn callback, void *userdata)
{
  if (session)
    session->engine.setProgressCallback(callback, userdata);
}

void photorec_session_set_log_callback(photorec_session_t *session, photorec_log_fn callback, void *userdata)
{
  if (session)
    session->engine.setLogCallback(callback, userdata);
}

int photorec_refresh_disks(photorec_session_t *session)
{
  if (!session)
    return -1;
  if (session->engine.refreshDisks() < 0)
    return -1;
  int count = 0;
  for (list_disk_t *el = session->engine.disks(); el != NULL; el = el->next)
    count++;
  return count;
}

int photorec_disk_count(const photorec_session_t *session)
{
  if (!session)
    return 0;
  int count = 0;
  for (list_disk_t *el = session->engine.disks(); el != NULL; el = el->next)
    count++;
  return count;
}

int photorec_disk_info(const photorec_session_t *session, int index, photorec_disk_info_t *out)
{
  if (!session || !out)
    return -1;
  int i = 0;
  for (list_disk_t *el = session->engine.disks(); el != NULL; el = el->next, i++) {
    if (i != index)
      continue;
    disk_t *disk = el->disk;
    snprintf(out->description, sizeof(out->description), "%s", disk->description_short(disk));
    if (disk->serial_no != NULL)
      snprintf(out->serial, sizeof(out->serial), "%s", disk->serial_no);
    else
      out->serial[0] = '\0';
    if (disk->device != NULL)
      snprintf(out->device, sizeof(out->device), "%s", disk->device);
    else
      out->device[0] = '\0';
    return 0;
  }
  return -1;
}

int photorec_selected_disk_index(const photorec_session_t *session)
{
  if (!session)
    return -1;
  return session->engine.selectedDiskIndex();
}

int photorec_add_disk_image(photorec_session_t *session, const char *path)
{
  if (!session || !path)
    return -1;
  return session->engine.addDiskImage(path);
}

int photorec_select_disk(photorec_session_t *session, int index)
{
  if (!session)
    return -1;
  return session->engine.selectDisk(index);
}

int photorec_partition_count(const photorec_session_t *session)
{
  if (!session)
    return 0;
  return session->engine.visiblePartitionCount();
}

int photorec_partition_info(const photorec_session_t *session, int index, photorec_partition_info_t *out)
{
  if (!session || !out)
    return -1;
  partition_t *part = session->engine.visiblePartition(index);
  if (part == NULL)
    return -1;
  memset(out, 0, sizeof(*out));
  out->order = part->order;
  out->flags = (char)get_partition_status(part);
  if (part->order == NO_ORDER && part->status == STATUS_DELETED)
    out->flags = ' ';
  const char *type_name = NULL;
  if (part->arch != NULL)
    type_name = part->arch->get_partition_typename(part);
  if (type_name != NULL)
    snprintf(out->type_name, sizeof(out->type_name), "%s", type_name);
  else
    snprintf(out->type_name, sizeof(out->type_name), "Unknown");
  if (part->upart_type > 0)
    snprintf(out->filesystem, sizeof(out->filesystem), "%s", arch_none.get_partition_typename(part));
  fill_partition_label(part, out->label, sizeof(out->label));
  out->size_bytes = part->part_size;
  out->offset_bytes = part->part_offset;
  out->upart_type = (int)part->upart_type;
  out->mode_ext2 = (part->upart_type == UP_EXT2 || part->upart_type == UP_EXT3 || part->upart_type == UP_EXT4) ? 1 : 0;
  out->free_space_supported = partition_supports_free_space(part);
  return 0;
}

int photorec_select_partition(photorec_session_t *session, int index)
{
  if (!session)
    return -1;
  return session->engine.selectPartition(index);
}

int photorec_selected_partition_index(const photorec_session_t *session)
{
  if (!session)
    return -1;
  return session->engine.selectedPartitionIndex();
}

void photorec_set_keep_extensions(photorec_session_t *session, const char *comma_separated)
{
  if (session)
    session->engine.setKeepExtensions(comma_separated);
}

void photorec_set_ignore_extensions(photorec_session_t *session, const char *comma_separated)
{
  if (session)
    session->engine.setIgnoreExtensions(comma_separated);
}

void photorec_set_scan_order(photorec_session_t *session, int random, double start)
{
  if (session)
    session->engine.setScanOrder(random != 0, start);
}

void photorec_scan_map(photorec_session_t *session, uint8_t out[PHOTOREC_MAP_BLOCKS])
{
  if (session)
    session->engine.scanMap(out);
}

void photorec_set_minimum_size(photorec_session_t *session, uint64_t bytes)
{
  if (session)
    session->engine.setMinimumSize(bytes);
}

int photorec_file_format_count(const photorec_session_t *session)
{
  if (!session)
    return 0;
  return session->engine.fileFormatCount();
}

int photorec_file_format_info(const photorec_session_t *session, int index, photorec_file_format_t *out)
{
  if (!session)
    return -1;
  return session->engine.fileFormatInfo(index, out);
}

int photorec_file_format_set_enabled(photorec_session_t *session, int index, int enabled)
{
  if (!session)
    return -1;
  return session->engine.fileFormatSetEnabled(index, enabled);
}

void photorec_file_formats_clear(photorec_session_t *session)
{
  if (session)
    session->engine.fileFormatsClear();
}

void photorec_file_formats_restore_defaults(photorec_session_t *session)
{
  if (session)
    session->engine.fileFormatsRestoreDefaults();
}

int photorec_file_formats_save(photorec_session_t *session)
{
  if (!session)
    return -1;
  return session->engine.fileFormatsSave();
}

int photorec_file_formats_load(photorec_session_t *session)
{
  if (!session)
    return -1;
  return session->engine.fileFormatsLoad();
}

int photorec_file_stat_count(const photorec_session_t *session)
{
  if (!session)
    return 0;
  return session->engine.fileStatCount();
}

int photorec_file_stat_info(const photorec_session_t *session, int index, photorec_file_stat_t *out)
{
  if (!session)
    return -1;
  return session->engine.fileStatInfo(index, out);
}

int photorec_saved_session_available(const photorec_session_t *session)
{
  if (!session)
    return 0;
  return session->engine.savedSessionAvailable();
}

int photorec_saved_session_info(photorec_session_t *session, char *device, size_t device_len, unsigned int *partition_order)
{
  if (!session)
    return -1;
  return session->engine.savedSessionInfo(device, device_len, partition_order);
}

void photorec_discard_saved_session(photorec_session_t *session)
{
  if (session)
    session->engine.discardSavedSession();
}

int photorec_start_recovery(photorec_session_t *session, const char *destination_directory, int mode_ext2, int free_space_only, int resume)
{
  if (!session || !destination_directory || session->engine.isRunning() || session->worker_active)
    return -1;
  photorec_session_wait(session);
  recovery_thread_args *args = new recovery_thread_args();
  args->session = session;
  args->destination = strdup(destination_directory);
  args->mode_ext2 = mode_ext2;
  args->free_space_only = free_space_only;
  args->resume = resume;
  if (args->destination == NULL) {
    delete args;
    return -1;
  }
  session->engine.setLastStatus(0);
  session->engine.clearStop();
  session->engine.setRunning(true);
  /* Secondary threads get 512 KB by default; the engine expects a main-thread sized stack */
  pthread_attr_t attr;
  pthread_attr_init(&attr);
  pthread_attr_setstacksize(&attr, 8 * 1024 * 1024);
  const int err = pthread_create(&session->worker, &attr, recovery_thread_main, args);
  pthread_attr_destroy(&attr);
  if (err != 0) {
    session->engine.setRunning(false);
    session->engine.setLastStatus(-1);
    free(args->destination);
    delete args;
    return -1;
  }
  session->worker_active = true;
  return 0;
}

void photorec_request_stop(photorec_session_t *session)
{
  if (session)
    session->engine.requestStop();
}

int photorec_is_running(const photorec_session_t *session)
{
  return session && session->engine.isRunning() ? 1 : 0;
}

int photorec_is_paused(const photorec_session_t *session)
{
  return session && session->engine.isPaused() ? 1 : 0;
}

int photorec_continue_recovery(photorec_session_t *session, const char *destination_directory)
{
  if (!session)
    return -1;
  return session->engine.continueRecovery(destination_directory);
}

void photorec_session_wait(photorec_session_t *session)
{
  if (session && session->worker_active) {
    pthread_join(session->worker, NULL);
    session->worker_active = false;
  }
}

int photorec_last_status(const photorec_session_t *session)
{
  if (!session)
    return -1;
  return session->engine.lastStatus();
}

const char *photorec_version_string(void)
{
  return VERSION;
}

const char *photorec_date_string(void)
{
  return TESTDISKDATE;
}

const char *photorec_log_path(void)
{
  return PhotorecEngine::logPath();
}
