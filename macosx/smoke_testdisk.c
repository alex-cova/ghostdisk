/*
 * smoke_testdisk.c: analyse a FAT disk image, list and copy a file,
 * then recover the partition after the table is cleared.
 */

#include "testdisk_bridge.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int find_named_file(testdisk_session_t *session, const char *name)
{
  const int count = testdisk_file_count(session);
  for (int i = 0; i < count; i++) {
    testdisk_file_info_t info;
    if (testdisk_file_info(session, i, &info) != 0)
      continue;
    if (strcasecmp(info.name, name) == 0)
      return i;
  }
  return -1;
}

static int find_fat_partition(testdisk_session_t *session)
{
  const int count = testdisk_partition_count(session);
  for (int i = 0; i < count; i++) {
    testdisk_partition_info_t info;
    if (testdisk_partition_info(session, i, &info) != 0)
      continue;
    if (strstr(info.filesystem, "FAT") != NULL || strstr(info.type_name, "FAT") != NULL)
      return i;
  }
  return count > 0 ? 0 : -1;
}

int main(int argc, char **argv)
{
  testdisk_session_t *session;
  testdisk_disk_info_t disk;
  testdisk_partition_info_t part;
  int fat_index;
  int file_index;
  int search_count;

  if (argc != 4) {
    fprintf(stderr, "usage: %s DISK_IMAGE DESTINATION IMAGE_OUT\n", argv[0]);
    return 2;
  }

  session = testdisk_session_create();
  if (!session) {
    fprintf(stderr, "could not create TestDisk session\n");
    return 1;
  }

  if (testdisk_add_disk_image(session, argv[1]) < 0) {
    fprintf(stderr, "could not open disk image %s\n", argv[1]);
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_disk_info(session, testdisk_selected_disk_index(session), &disk) != 0) {
    fprintf(stderr, "could not read disk info\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_analyse(session) < 0) {
    fprintf(stderr, "analyse failed\n");
    testdisk_session_destroy(session);
    return 1;
  }

  fat_index = find_fat_partition(session);
  if (fat_index < 0 || testdisk_partition_info(session, fat_index, &part) != 0) {
    fprintf(stderr, "analyse did not find a FAT partition\n");
    testdisk_session_destroy(session);
    return 1;
  }
  testdisk_select_partition(session, fat_index);

  if (testdisk_boot_repair(session, "dump") != 0) {
    fprintf(stderr, "boot sector dump failed\n");
    testdisk_session_destroy(session);
    return 1;
  }

  testdisk_set_options(session, 0, 1, 0);
  {
    int dump = 1, align = 0, expert = 1;
    testdisk_get_options(session, &dump, &align, &expert);
    if (dump != 0 || align != 1 || expert != 0) {
      fprintf(stderr, "TestDisk options were not stored\n");
      testdisk_session_destroy(session);
      return 1;
    }
  }

  if (testdisk_set_geometry(session, disk.cylinders, disk.heads, disk.sectors, disk.sector_size) != 0) {
    fprintf(stderr, "could not apply disk geometry\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_backup_partitions(session) != 0) {
    fprintf(stderr, "could not back up the partition list\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_list_files(session, 1) < 0) {
    fprintf(stderr, "could not list files on the FAT partition\n");
    testdisk_session_destroy(session);
    return 1;
  }

  file_index = find_named_file(session, "HELLO.TXT");
  if (file_index < 0)
    file_index = find_named_file(session, "hello.txt");
  if (file_index < 0) {
    fprintf(stderr, "HELLO.TXT was not listed\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_copy_file(session, file_index, argv[2]) != 0) {
    fprintf(stderr, "could not copy HELLO.TXT\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_start_image(session, argv[3]) != 0) {
    fprintf(stderr, "could not create a partition image\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (!disk.writable) {
    fprintf(stderr, "disk image was opened read only\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_delete_partition_table(session) != 0) {
    fprintf(stderr, "could not delete the partition table\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_start_search(session, 0) != 0) {
    fprintf(stderr, "could not start Quick Search\n");
    testdisk_session_destroy(session);
    return 1;
  }
  testdisk_session_wait(session);
  search_count = testdisk_partition_count(session);
  fat_index = find_fat_partition(session);
  if (fat_index < 0) {
    fprintf(stderr, "Quick Search did not recover the FAT partition (%d listed)\n", search_count);
    testdisk_session_destroy(session);
    return 1;
  }
  testdisk_select_partition(session, fat_index);
  if (testdisk_partition_info(session, fat_index, &part) != 0) {
    fprintf(stderr, "could not read the recovered FAT partition\n");
    testdisk_session_destroy(session);
    return 1;
  }
  if (part.status == 0 && testdisk_set_partition_status(session, fat_index, 2) != 0) {
    fprintf(stderr, "could not mark the recovered FAT partition as bootable\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_write_partition_table(session) != 0) {
    fprintf(stderr, "could not write the recovered partition table\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_analyse(session) < 0 || find_fat_partition(session) < 0) {
    fprintf(stderr, "the written partition table did not restore the FAT partition\n");
    testdisk_session_destroy(session);
    return 1;
  }

  if (testdisk_write_mbr_code(session) != 0) {
    fprintf(stderr, "could not write MBR code\n");
    testdisk_session_destroy(session);
    return 1;
  }

  testdisk_session_destroy(session);
  printf("TestDisk smoke operations completed\n");
  return 0;
}
