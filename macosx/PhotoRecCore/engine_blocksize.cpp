/*
 * Blocksize detection for the macOS SwiftUI frontend (from qphbs.cpp).
 */

#ifdef HAVE_CONFIG_H
#include <config.h>
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "types.h"
#include "common.h"
#include "intrf.h"
#include "list.h"
#include "filegen.h"
#include "log.h"
#include "file_tar.h"
#include "pnext.h"
#include "file_found.h"
#include "photorec_engine.hpp"

#define READ_SIZE 1024 * 512
extern const file_hint_t file_hint_tar;
extern file_check_list_t file_check_list;

static inline void file_recovery_cpy(file_recovery_t *dst, file_recovery_t *src)
{
  memcpy(dst, src, sizeof(*dst));
  dst->location.list.prev = &dst->location.list;
  dst->location.list.next = &dst->location.list;
}

pstatus_t PhotorecEngine::photorec_find_blocksize(alloc_data_t *list_search_space)
{
  uint64_t offset = 0;
  unsigned char *buffer_start;
  unsigned char *buffer_olddata;
  unsigned char *buffer;
  time_t previous_time;
  unsigned int buffer_size;
  const unsigned int blocksize = params_->blocksize;
  const unsigned int read_size = (blocksize > 65536 ? blocksize : 65536);
  alloc_data_t *current_search_space;
  file_recovery_t file_recovery;

  params_->file_nbr = 0;
  reset_file_recovery(&file_recovery);
  file_recovery.blocksize = blocksize;
  buffer_size = blocksize + READ_SIZE;
  buffer_start = (unsigned char *)MALLOC(buffer_size);
  buffer_olddata = buffer_start;
  buffer = buffer_olddata + blocksize;
  previous_time = time(NULL);
  memset(buffer_olddata, 0, blocksize);
  current_search_space = td_list_entry(list_search_space->list.next, alloc_data_t, list);
  if (current_search_space != list_search_space)
    offset = current_search_space->start;
  params_->offset = offset;
  emitProgress();
  params_->disk->pread(params_->disk, buffer, READ_SIZE, offset);
  while (current_search_space != list_search_space) {
    if (stopRequested()) {
      free(buffer_start);
      return PSTATUS_STOP;
    }
    uint64_t old_offset = offset;
    {
      file_recovery_t file_recovery_new;
      if (file_recovery.file_stat != NULL && file_recovery.file_stat->file_hint == &file_hint_tar &&
          is_valid_tar_header((const struct tar_posix_header *)(buffer - 0x200))) {
      } else {
        const struct td_list_head *tmpl;
        file_recovery_new.file_stat = NULL;
        td_list_for_each(tmpl, &file_check_list.list) {
          const struct td_list_head *tmp;
          const file_check_list_t *tmp2 = td_list_entry_const(tmpl, const file_check_list_t, list);
          td_list_for_each(tmp, &tmp2->file_checks[buffer[tmp2->offset]].list) {
            const file_check_t *file_check = td_list_entry_const(tmp, const file_check_t, list);
            if ((file_check->length == 0 || memcmp(buffer + file_check->offset, file_check->value, file_check->length) == 0) &&
                file_check->header_check(buffer, read_size, 1, &file_recovery, &file_recovery_new) != 0) {
              file_recovery_new.file_stat = file_check->file_stat;
              break;
            }
          }
          if (file_recovery_new.file_stat != NULL)
            break;
        }
        if (file_recovery_new.file_stat != NULL && file_recovery_new.file_stat->file_hint != NULL) {
          current_search_space = file_found(current_search_space, offset, file_recovery_new.file_stat);
          params_->file_nbr++;
          file_recovery_cpy(&file_recovery, &file_recovery_new);
        }
      }
    }
    if (file_recovery.file_stat != NULL) {
      data_check_t res = DC_CONTINUE;
      if (file_recovery.data_check != NULL)
        res = file_recovery.data_check(buffer_olddata, 2 * blocksize, &file_recovery);
      file_recovery.file_size += blocksize;
      if (res == DC_STOP || res == DC_ERROR)
        reset_file_recovery(&file_recovery);
    }
    if (file_recovery.file_stat != NULL && file_recovery.file_stat->file_hint->max_filesize > 0 &&
        file_recovery.file_size >= file_recovery.file_stat->file_hint->max_filesize)
      reset_file_recovery(&file_recovery);

    if (params_->file_nbr >= 10)
      current_search_space = list_search_space;
    else
      get_next_sector(list_search_space, &current_search_space, &offset, blocksize);
    if (current_search_space == list_search_space)
      reset_file_recovery(&file_recovery);
    else
      params_->offset = offset;
    buffer_olddata += blocksize;
    buffer += blocksize;
    if (old_offset + blocksize != offset || buffer + read_size > buffer_start + buffer_size) {
      memcpy(buffer_start, buffer_olddata, blocksize);
      buffer_olddata = buffer_start;
      buffer = buffer_olddata + blocksize;
      params_->disk->pread(params_->disk, buffer, READ_SIZE, offset);
      time_t current_time = time(NULL);
      if (current_time > previous_time) {
        previous_time = current_time;
        emitProgress();
        if (stopRequested()) {
          free(buffer_start);
          return PSTATUS_STOP;
        }
      }
    }
  }
  free(buffer_start);
  return PSTATUS_OK;
}