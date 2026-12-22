/*
 * PhotoRec scan loop for the macOS SwiftUI frontend (from qpsearch.cpp).
 */

#ifdef HAVE_CONFIG_H
#include <config.h>
#endif

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#include "types.h"
#include "common.h"
#include "intrf.h"
#include "dir.h"
#include "fat.h"
#include "fat_dir.h"
#include "list.h"
#include "filegen.h"
#include "photorec.h"
#include "sessionp.h"
#include "log.h"
#include "file_tar.h"
#include "pnext.h"
#include "file_found.h"
#include "psearch.h"
#include "photorec_check_header.h"
#include "photorec_engine.hpp"

#define READ_SIZE 1024 * 512

pstatus_t PhotorecEngine::photorec_aux(alloc_data_t *list_search_space)
{
  uint64_t offset;
  unsigned char *buffer_start;
  unsigned char *buffer_olddata;
  unsigned char *buffer;
  time_t start_time;
  time_t previous_time;
  time_t next_checkpoint;
  pstatus_t ind_stop = PSTATUS_OK;
  unsigned int buffer_size;
  const unsigned int blocksize = params_->blocksize;
  const unsigned int read_size = (blocksize > 65536 ? blocksize : 65536);
  uint64_t offset_before_back = 0;
  unsigned int back = 0;
  pfstatus_t file_recovered_old = PFSTATUS_BAD;
  alloc_data_t *current_search_space;
  file_recovery_t file_recovery;
  memset(&file_recovery, 0, sizeof(file_recovery));
  reset_file_recovery(&file_recovery);
  file_recovery.blocksize = blocksize;
  buffer_size = blocksize + READ_SIZE;
  buffer_start = (unsigned char *)MALLOC(buffer_size);
  buffer_olddata = buffer_start;
  buffer = buffer_olddata + blocksize;
  start_time = time(NULL);
  previous_time = start_time;
  next_checkpoint = start_time + 5 * 60;
  memset(buffer_olddata, 0, blocksize);
  current_search_space = td_list_first_entry(&list_search_space->list, alloc_data_t, list);
  offset = set_search_start(params_, &current_search_space, list_search_space);
  if (options_->verbose > 0)
    info_list_search_space(list_search_space, current_search_space, params_->disk->sector_size, 0, options_->verbose);
  params_->disk->pread(params_->disk, buffer, READ_SIZE, offset);
  header_ignored(NULL);
  while (current_search_space != list_search_space) {
    pfstatus_t file_recovered = PFSTATUS_BAD;
    uint64_t old_offset = offset;
    data_check_t data_check_status = DC_SCAN;
    ind_stop = photorec_check_header(&file_recovery, params_, options_, list_search_space, buffer, &file_recovered, offset);
    if (file_recovery.file_stat != NULL) {
      if ((params_->status == STATUS_EXT2_ON || params_->status == STATUS_EXT2_ON_SAVE_EVERYTHING) &&
          file_recovery.file_size >= 12 * blocksize && ind_block(buffer, blocksize) != 0) {
        file_block_append(&file_recovery, list_search_space, &current_search_space, &offset, blocksize, 0);
        data_check_status = DC_CONTINUE;
        memcpy(buffer, buffer_olddata, blocksize);
      } else {
        if (file_recovery.handle != NULL) {
          if (fwrite(buffer, blocksize, 1, file_recovery.handle) < 1) {
            log_critical("Cannot write to file %s after %llu bytes: %s\n", file_recovery.filename,
                (long long unsigned)file_recovery.file_size, strerror(errno));
            if (errno == EFBIG)
              data_check_status = DC_STOP;
            else {
              ind_stop = PSTATUS_ENOSPC;
              params_->offset = file_recovery.location.start;
            }
          }
        }
        if (ind_stop == PSTATUS_OK) {
          file_block_append(&file_recovery, list_search_space, &current_search_space, &offset, blocksize, 1);
          if (file_recovery.data_check != NULL)
            data_check_status = file_recovery.data_check(buffer_olddata, 2 * blocksize, &file_recovery);
          else
            data_check_status = DC_CONTINUE;
          file_recovery.file_size += blocksize;
        }
      }
      if (data_check_status != DC_STOP && data_check_status != DC_ERROR && file_recovery.file_stat->file_hint->max_filesize > 0 &&
          file_recovery.file_size >= file_recovery.file_stat->file_hint->max_filesize)
        data_check_status = DC_STOP;
      if (data_check_status != DC_STOP && data_check_status != DC_ERROR && file_recovery.file_size + blocksize >= PHOTOREC_MAX_SIZE_32 &&
          is_fat(params_->partition))
        data_check_status = DC_STOP;
      if (data_check_status == DC_STOP || data_check_status == DC_ERROR) {
        if (data_check_status == DC_ERROR)
          file_recovery.file_size = 0;
        file_recovered = file_finish2(&file_recovery, params_, options_->paranoid, list_search_space);
        if (options_->lowmem > 0)
          forget(list_search_space, current_search_space);
      }
    }
    if (ind_stop != PSTATUS_OK) {
      file_recovery_aborted(&file_recovery, params_, list_search_space);
      free(buffer_start);
      return ind_stop;
    }
    if (file_recovered == PFSTATUS_BAD) {
      if (data_check_status == DC_SCAN) {
        if (file_recovered_old == PFSTATUS_OK) {
          offset_before_back = offset;
          if (back < 5 && get_prev_file_header(list_search_space, &current_search_space, &offset) == 0)
            back++;
          else {
            back = 0;
            get_prev_location_smart(list_search_space, &current_search_space, &offset, file_recovery.location.start);
          }
        } else {
          get_next_sector(list_search_space, &current_search_space, &offset, blocksize);
          if (offset > offset_before_back)
            back = 0;
        }
      }
    } else if (file_recovered == PFSTATUS_OK_TRUNCATED) {
      offset_before_back = offset;
      if (back < 5 && get_prev_file_header(list_search_space, &current_search_space, &offset) == 0)
        back++;
      else {
        back = 0;
        get_prev_location_smart(list_search_space, &current_search_space, &offset, file_recovery.location.start);
      }
    }
    if (current_search_space == list_search_space) {
      file_recovered = file_finish2(&file_recovery, params_, options_->paranoid, list_search_space);
      if (file_recovered != PFSTATUS_BAD)
        get_prev_location_smart(list_search_space, &current_search_space, &offset, file_recovery.location.start);
      if (options_->lowmem > 0)
        forget(list_search_space, current_search_space);
    }
    buffer_olddata += blocksize;
    buffer += blocksize;
    if (file_recovered != PFSTATUS_BAD || old_offset + blocksize != offset || buffer + read_size > buffer_start + buffer_size) {
      if (file_recovered != PFSTATUS_BAD)
        memset(buffer_start, 0, blocksize);
      else
        memcpy(buffer_start, buffer_olddata, blocksize);
      buffer_olddata = buffer_start;
      buffer = buffer_olddata + blocksize;
      params_->disk->pread(params_->disk, buffer, READ_SIZE, offset);
      if (ind_stop == PSTATUS_OK) {
        const time_t current_time = time(NULL);
        if (current_time > previous_time) {
          previous_time = current_time;
          params_->offset = offset;
          emitProgress();
          if (stopRequested()) {
            file_recovery_aborted(&file_recovery, params_, list_search_space);
            free(buffer_start);
            return PSTATUS_STOP;
          }
          if (current_time >= next_checkpoint)
            next_checkpoint = regular_session_save(list_search_space, params_, options_, current_time);
        }
      }
    }
    file_recovered_old = file_recovered;
  }
  free(buffer_start);
  return ind_stop;
}