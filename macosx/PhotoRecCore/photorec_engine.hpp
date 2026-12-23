#ifndef PHOTOREC_ENGINE_HPP
#define PHOTOREC_ENGINE_HPP

#include "config.h"
#include "types.h"
#include "common.h"
#include "filegen.h"
#include "photorec.h"
#include "photorec_bridge.h"

#include <atomic>
#include <condition_variable>
#include <mutex>
#include <string>
#include <vector>

class PhotorecEngine {
public:
  PhotorecEngine();
  ~PhotorecEngine();

  PhotorecEngine(const PhotorecEngine &) = delete;
  PhotorecEngine &operator=(const PhotorecEngine &) = delete;

  int refreshDisks();
  list_disk_t *disks() const { return list_disk_; }
  disk_t *selectedDisk() const { return selected_disk_; }
  partition_t *selectedPartition() const { return selected_partition_; }
  list_part_t *partitions() const { return list_part_; }
  int selectedDiskIndex() const;
  int selectedPartitionIndex() const;
  partition_t *visiblePartition(int index) const;
  int visiblePartitionCount() const;

  int selectDisk(int index);
  int selectPartition(int index);
  int addDiskImage(const char *path);

  void setKeepExtensions(const char *comma_separated);
  void setIgnoreExtensions(const char *comma_separated);
  void setMinimumSize(uint64_t bytes);
  void updateKeepFilter();
  void setScanOrder(bool random, double start);
  void scanMap(uint8_t out[PHOTOREC_MAP_BLOCKS]) const;
  int fileFormatCount() const;
  int fileFormatInfo(int index, photorec_file_format_t *out) const;
  int fileFormatSetEnabled(int index, int enabled);
  void fileFormatsClear();
  void fileFormatsRestoreDefaults();
  int fileFormatsSave() const;
  int fileFormatsLoad();

  int fileStatCount() const;
  int fileStatInfo(int index, photorec_file_stat_t *out) const;

  int savedSessionAvailable() const;
  int savedSessionInfo(char *device, size_t device_len, unsigned int *partition_order);
  void discardSavedSession();

  void setProgressCallback(photorec_progress_fn cb, void *userdata);
  void setLogCallback(photorec_log_fn cb, void *userdata);
  void requestStop();
  void clearStop();
  void setRunning(bool running);
  bool isRunning() const { return running_.load(std::memory_order_acquire); }
  bool isPaused() const { return paused_.load(std::memory_order_acquire); }
  int lastStatus() const { return last_status_.load(std::memory_order_acquire); }
  void setLastStatus(int status);
  int continueRecovery(const char *destination_directory);

  int startRecovery(const char *destination_directory, int mode_ext2, int free_space_only, int resume);

  pstatus_t photorec_find_blocksize(alloc_data_t *list_search_space);
  pstatus_t photorec_aux(alloc_data_t *list_search_space);

  struct ph_param *params() { return params_; }
  struct ph_options *options() { return options_; }
  bool stopRequested() const { return stop_requested_.load(std::memory_order_acquire); }

  static const char *logPath();
  void emitLog(const char *message);

private:
  void selectDisk(disk_t *disk);
  int runPhotorec(alloc_data_t *list_search_space, int resume);
  void emitProgress();
  pstatus_t scanInOrder(alloc_data_t *list_search_space);
  void applyScanOrder(alloc_data_t *list_search_space);
  void saveCheckpoint(alloc_data_t *list_search_space);
  void updateCoverage();
  void refreshStatsSnapshot();
  bool waitForDestinationRetry(pstatus_t reason);
  int prepareResume(alloc_data_t *list_search_space);
  int applySavedCommand(char *cmd);
  int setDestination(const char *destination_directory);
  static int partitionIsVisible(const partition_t *part);
  static int partitionUsesExt2Mode(const partition_t *part);
  static int partitionSupportsFreeSpace(const partition_t *part);
  static void fillPartitionLabel(const partition_t *part, char *out, size_t out_len);

  list_disk_t *list_disk_;
  disk_t *selected_disk_;
  list_part_t *list_part_;
  partition_t *selected_partition_;
  struct ph_param *params_;
  struct ph_options *options_;
  std::atomic<bool> stop_requested_;
  std::atomic<bool> running_;
  std::atomic<bool> paused_;
  std::atomic<int> last_status_;
  photorec_progress_fn progress_cb_;
  void *progress_ud_;
  photorec_log_fn log_cb_;
  void *log_ud_;
  mutable std::mutex stats_mutex_;
  std::vector<photorec_file_stat_t> stats_;
  std::mutex pause_mutex_;
  std::condition_variable pause_cv_;
  std::string pending_destination_;
  bool continue_ready_;
  bool continue_cancel_;
  char *saved_cmd_;

  bool random_order_ = false;
  double start_fraction_ = 0;
  /* Set by the block size pass, so only a scan that has not begun is reordered. */
  bool apply_order_ = false;
  /* Areas still to be read after the current one, in scan order. */
  alloc_data_t pending_;
  /* What is left of the areas already read. */
  alloc_data_t done_;
  alloc_data_t *current_list_ = nullptr;
  uint64_t segment_reached_ = 0;
  time_t next_checkpoint_ = 0;
  mutable std::mutex map_mutex_;
  uint8_t map_[PHOTOREC_MAP_BLOCKS] = {};
  uint64_t scanned_bytes_ = 0;
};

#endif
