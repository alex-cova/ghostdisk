/*
 * smoke_recovery.c — recover a JPEG from a small disk image via the C bridge.
 */

#include "photorec_bridge.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int find_disk_index(photorec_session_t *session, const char *path)
{
  const int count = photorec_disk_count(session);
  for (int i = 0; i < count; i++) {
    photorec_disk_info_t info;
    if (photorec_disk_info(session, i, &info) != 0)
      continue;
    if (strcmp(info.device, path) == 0)
      return i;
  }
  return -1;
}

int main(int argc, char **argv)
{
  if (argc != 3) {
    fprintf(stderr, "usage: %s DISK_IMAGE DESTINATION\n", argv[0]);
    return 2;
  }

  photorec_session_t *session = photorec_session_create();
  if (!session) {
    fprintf(stderr, "could not create PhotoRec session\n");
    return 1;
  }

  if (photorec_refresh_disks(session) < 0) {
    fprintf(stderr, "could not refresh disks\n");
    photorec_session_destroy(session);
    return 1;
  }

  if (photorec_add_disk_image(session, argv[1]) != 0) {
    fprintf(stderr, "could not open disk image %s\n", argv[1]);
    photorec_session_destroy(session);
    return 1;
  }

  const int disk_index = find_disk_index(session, argv[1]);
  if (disk_index < 0 || photorec_select_disk(session, disk_index) != 0) {
    fprintf(stderr, "could not select disk image\n");
    photorec_session_destroy(session);
    return 1;
  }

  if (photorec_partition_count(session) < 1 || photorec_select_partition(session, 0) != 0) {
    fprintf(stderr, "could not select a partition\n");
    photorec_session_destroy(session);
    return 1;
  }

  if (photorec_start_recovery(session, argv[2], 0, 0, 0) != 0) {
    fprintf(stderr, "could not start recovery\n");
    photorec_session_destroy(session);
    return 1;
  }

  while (photorec_is_running(session))
    usleep(100000);

  photorec_session_wait(session);
  const int status = photorec_last_status(session);
  photorec_session_destroy(session);

  if (status != 0) {
    fprintf(stderr, "recovery finished with status %d\n", status);
    return 1;
  }

  return 0;
}
