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
#include <ctype.h>
#include <algorithm>
#include <random>
#include <utility>
#include <vector>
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
          if (current_time >= next_checkpoint_)
            saveCheckpoint(list_search_space);
        }
      }
    }
    file_recovered_old = file_recovered;
  }
  free(buffer_start);
  return ind_stop;
}

/* Pieces smaller than this would cut too many files in two. */
#define MIN_PIECE_SIZE (64ULL * 1024 * 1024)

static alloc_data_t *first_area(const alloc_data_t *list)
{
  return td_list_entry(list->list.next, alloc_data_t, list);
}

static alloc_data_t *last_area(const alloc_data_t *list)
{
  return td_list_entry(list->list.prev, alloc_data_t, list);
}

static void move_area(alloc_data_t *area, alloc_data_t *to)
{
  td_list_del(&area->list);
  td_list_add_tail(&area->list, &to->list);
}

static void move_all(alloc_data_t *from, alloc_data_t *to)
{
  while (!td_list_empty(&from->list))
    move_area(first_area(from), to);
}

static std::vector<alloc_data_t *> areas_of(const alloc_data_t *list)
{
  std::vector<alloc_data_t *> areas;
  struct td_list_head *walker = NULL;
  td_list_for_each(walker, &list->list)
    areas.push_back(td_list_entry(walker, alloc_data_t, list));
  return areas;
}

/* Moves the leading ascending run of `from` to `to`: one area of the disk that
 * is read in one go. */
static void take_run(alloc_data_t *from, alloc_data_t *to)
{
  uint64_t previous = 0;
  while (!td_list_empty(&from->list) && first_area(from)->start >= previous) {
    previous = first_area(from)->start;
    move_area(first_area(from), to);
  }
}

/* Puts the areas back in disk order and joins the ones that were cut apart. */
static void restore_disk_order(alloc_data_t *list)
{
  std::vector<alloc_data_t *> areas = areas_of(list);
  std::sort(areas.begin(), areas.end(),
      [](const alloc_data_t *a, const alloc_data_t *b) { return a->start < b->start; });
  for (alloc_data_t *area : areas)
    move_area(area, list);
  alloc_data_t *previous = NULL;
  for (alloc_data_t *area : areas) {
    if (previous != NULL && previous->end + 1 == area->start && area->file_stat == NULL && previous->data == area->data) {
      previous->end = area->end;
      td_list_del(&area->list);
      free(area);
    } else
      previous = area;
  }
}

void PhotorecEngine::setScanOrder(bool random, double start)
{
  if (isRunning())
    return;
  random_order_ = random;
  start_fraction_ = start > 0 && start < 1 ? start : 0;
}

void PhotorecEngine::scanMap(uint8_t out[PHOTOREC_MAP_BLOCKS]) const
{
  std::lock_guard<std::mutex> lock(map_mutex_);
  memcpy(out, map_, sizeof(map_));
}

/* Cuts a list in disk order into pieces and puts them in the chosen order. */
void PhotorecEngine::applyScanOrder(alloc_data_t *list_search_space)
{
  if ((!random_order_ && start_fraction_ <= 0) || td_list_empty(&list_search_space->list))
    return;
  const uint64_t blocksize = params_->blocksize;
  const uint64_t base = first_area(list_search_space)->start;
  const uint64_t part_offset = params_->partition->part_offset;
  const uint64_t part_size = params_->partition->part_size;
  std::vector<double> fractions;
  if (random_order_) {
    const uint64_t pieces = std::min<uint64_t>(PHOTOREC_MAP_BLOCKS, part_size / MIN_PIECE_SIZE);
    for (uint64_t i = 1; i < pieces; i++)
      fractions.push_back((double)i / pieces);
  } else
    fractions.push_back(start_fraction_);
  /* Cuts fall on block boundaries, so file headers are still found. */
  std::vector<uint64_t> cuts;
  for (const double fraction : fractions) {
    const uint64_t target = part_offset + (uint64_t)(fraction * part_size);
    if (target <= base)
      continue;
    const uint64_t cut = base + (target - base) / blocksize * blocksize;
    if (cut > base && (cuts.empty() || cut > cuts.back()))
      cuts.push_back(cut);
  }
  std::vector<std::vector<alloc_data_t *>> pieces(1);
  size_t next_cut = 0;
  for (alloc_data_t *area : areas_of(list_search_space)) {
    for (;;) {
      while (next_cut < cuts.size() && area->start >= cuts[next_cut]) {
        pieces.emplace_back();
        next_cut++;
      }
      if (next_cut >= cuts.size() || area->end < cuts[next_cut])
        break;
      alloc_data_t *head = (alloc_data_t *)MALLOC(sizeof(*head));
      *head = *area;
      head->end = cuts[next_cut] - 1;
      area->start = cuts[next_cut];
      area->file_stat = NULL;
      td_list_add_tail(&head->list, &area->list);
      pieces.back().push_back(head);
    }
    pieces.back().push_back(area);
  }
  if (random_order_) {
    std::mt19937 generator{std::random_device{}()};
    std::shuffle(pieces.begin(), pieces.end(), generator);
  } else if (pieces.size() > 1)
    std::swap(pieces[0], pieces[1]);
  for (const auto &piece : pieces)
    for (alloc_data_t *area : piece)
      move_area(area, list_search_space);
  log_info("Scan order: %s, %u pieces\n", random_order_ ? "random" : "from a position", (unsigned int)pieces.size());
}

/* The periodic save must include the areas waiting their turn. */
void PhotorecEngine::saveCheckpoint(alloc_data_t *list_search_space)
{
  struct td_list_head *last = list_search_space->list.prev;
  move_all(&pending_, list_search_space);
  next_checkpoint_ = regular_session_save(list_search_space, params_, options_, time(NULL));
  while (list_search_space->list.prev != last) {
    alloc_data_t *area = last_area(list_search_space);
    td_list_del(&area->list);
    td_list_add(&area->list, &pending_.list);
  }
}

/* Reads the list in the order it is in, one ascending run at a time. Where the
 * list steps back to an earlier position is where the scan jumps. */
pstatus_t PhotorecEngine::scanInOrder(alloc_data_t *list_search_space)
{
  pstatus_t ind_stop = PSTATUS_OK;
  if (apply_order_) {
    apply_order_ = false;
    applyScanOrder(list_search_space);
  }
  alloc_data_t waiting;
  TD_INIT_LIST_HEAD(&waiting.list);
  move_all(list_search_space, &waiting);
  take_run(&waiting, list_search_space);
  move_all(&waiting, &pending_);
  current_list_ = list_search_space;
  segment_reached_ = 0;
  /* A resumed scan carries its position, in sectors, at the end of the saved command. */
  if (params_->offset == PH_INVALID_OFFSET && params_->cmd_run != NULL) {
    skip_comma_in_command(&params_->cmd_run);
    if (isdigit((unsigned char)*params_->cmd_run)) {
      uint64_t sector = 0;
      while (isdigit((unsigned char)*params_->cmd_run))
        sector = sector * 10 + (*params_->cmd_run++ - '0');
      params_->offset = sector * params_->disk->sector_size;
    }
  }
  params_->cmd_run = NULL;
  while (!td_list_empty(&list_search_space->list)) {
    /* Carry on from the saved position, or the first unread area after it;
     * otherwise, and for every later run, begin at the start of the run. */
    uint64_t resume_at = PH_INVALID_OFFSET;
    for (const alloc_data_t *area : areas_of(list_search_space))
      if (params_->offset != PH_INVALID_OFFSET && params_->offset <= area->end) {
        resume_at = std::max<uint64_t>(params_->offset, area->start);
        break;
      }
    params_->offset = resume_at != PH_INVALID_OFFSET ? resume_at : first_area(list_search_space)->start;
    emitProgress();
    ind_stop = stopRequested() ? PSTATUS_STOP : photorec_aux(list_search_space);
    if (ind_stop != PSTATUS_OK || td_list_empty(&pending_.list))
      break;
    move_all(list_search_space, &done_);
    take_run(&pending_, list_search_space);
    params_->offset = PH_INVALID_OFFSET;
    segment_reached_ = 0;
  }
  current_list_ = NULL;
  if (ind_stop == PSTATUS_OK) {
    if (!td_list_empty(&done_.list)) {
      move_all(&done_, list_search_space);
      restore_disk_order(list_search_space);
    }
    std::lock_guard<std::mutex> lock(map_mutex_);
    memset(map_, 1, sizeof(map_));
    scanned_bytes_ = params_->partition->part_size;
  } else {
    /* Stopped or interrupted: keep what is unread, in scan order, to carry on from. */
    move_all(&pending_, list_search_space);
  }
  return ind_stop;
}

/* Works out which parts of the partition have been read. */
void PhotorecEngine::updateCoverage()
{
  const uint64_t part_offset = params_->partition->part_offset;
  const uint64_t part_end = part_offset + params_->partition->part_size;
  std::vector<std::pair<uint64_t, uint64_t>> unread;
  if (params_->status == STATUS_FIND_OFFSET) {
    unread.emplace_back(std::max<uint64_t>(params_->offset, part_offset), part_end);
  } else if (current_list_ != NULL) {
    if (params_->offset != PH_INVALID_OFFSET)
      segment_reached_ = std::max<uint64_t>(segment_reached_, params_->offset);
    if (!td_list_empty(&current_list_->list))
      unread.emplace_back(std::max<uint64_t>(segment_reached_, first_area(current_list_)->start), last_area(current_list_)->end + 1);
    uint64_t previous = 0;
    bool new_run = true;
    for (const alloc_data_t *area : areas_of(&pending_)) {
      new_run = new_run || area->start < previous;
      if (new_run)
        unread.emplace_back(area->start, area->end + 1);
      else
        unread.back().second = area->end + 1;
      new_run = false;
      previous = area->start;
    }
  } else
    return;
  uint64_t left = 0;
  for (const auto &range : unread)
    if (range.second > range.first)
      left += range.second - range.first;
  std::lock_guard<std::mutex> lock(map_mutex_);
  scanned_bytes_ = params_->partition->part_size - std::min<uint64_t>(left, params_->partition->part_size);
  const double square = (double)params_->partition->part_size / PHOTOREC_MAP_BLOCKS;
  for (int i = 0; i < PHOTOREC_MAP_BLOCKS; i++) {
    const uint64_t middle = part_offset + (uint64_t)((i + 0.5) * square);
    map_[i] = 1;
    for (const auto &range : unread)
      if (range.first <= middle && middle < range.second)
        map_[i] = 0;
  }
}
