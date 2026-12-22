#ifndef TESTDISK_ENGINE_HPP
#define TESTDISK_ENGINE_HPP

#include <set>
#include "config.h"
#include "types.h"
#include "common.h"
#include "dir_common.h"
#include "testdisk_bridge.h"

#include <atomic>
#include <string>
#include <vector>

class TestdiskEngine {
public:
  TestdiskEngine();
  ~TestdiskEngine();

  TestdiskEngine(const TestdiskEngine &) = delete;
  TestdiskEngine &operator=(const TestdiskEngine &) = delete;

  void setReadOnly(int read_only) { read_only_ = read_only != 0; }
  int refreshDisks();
  int setWritable(int writable);
  int diskCount() const;
  int diskInfo(int index, testdisk_disk_info_t *out) const;
  int selectDisk(int index);
  int selectedDiskIndex() const;
  int addDiskImage(const char *path);

  int setArch(int index);
  int selectedArchIndex() const;

  int analyse();
  int backupPartitions();
  int partitionCount() const;
  int partitionInfo(int index, testdisk_partition_info_t *out) const;
  int selectPartition(int index);
  int selectedPartitionIndex() const;
  int setPartitionStatus(int index, int status);
  int partTypeCount() const;
  int partTypeInfo(int index, int *value, char *name, size_t name_len) const;
  int getPartType() const;
  int setPartType(int value);

  int search(int deep);
  void noteFound(const partition_t *part, int fits);
  static int liveCount();
  static int liveInfo(int index, testdisk_partition_info_t *out, int *fits);
  static double liveProgress();
  int writePartitionTable();
  int writeMBRCode();
  int deletePartitionTable();
  int setGeometry(uint32_t cylinders, uint32_t heads, uint32_t sectors, uint32_t sector_size);

  void setOptions(int dump, int align, int expert);
  void getOptions(int *dump, int *align, int *expert) const;

  int bootRepair(const char *action);
  int findSuperblock();
  int superblockCount() const;
  int superblockInfo(int index, testdisk_partition_info_t *out) const;

  int listFiles(int include_deleted);
  int fileCount() const;
  int fileInfo(int index, testdisk_file_info_t *out) const;
  int enterDirectory(int file_index);
  int leaveDirectory();
  int copyFile(int file_index, const char *destination);
  int copyAll(const char *destination);
  int extractFile(int file_index, const char *destination);
  static void copyProgress(unsigned int *files, uint64_t *bytes);
  int copyMatching(const char *pattern, const char *destination);
  static int patternMatches(const char *pattern, const char *name);
  const char *currentDirectory() const;

  void startCopy();
  int finishCopy(int res);
  int createImage(const char *image_path, int whole_disk);
  int searchFound() const { return search_found_; }

  void setProgressCallback(testdisk_progress_fn cb, void *userdata);
  void setLogCallback(testdisk_log_fn cb, void *userdata);
  void requestStop();
  void clearStop();
  void setRunning(bool running);
  bool isRunning() const { return running_.load(std::memory_order_acquire); }
  int lastStatus() const { return last_status_.load(std::memory_order_acquire); }
  void setLastStatus(int status);
  void emitLog(const char *message);
  void emitProgress();
  void emitImageProgress(uint64_t done, uint64_t total);

  static const char *logPath();

private:
  disk_t *diskAt(int index) const;
  partition_t *partitionAt(int index) const;
  partition_t *superblockAt(int index) const;
  void closeDirectory();
  int openDirectory(int include_deleted);
  int appendDirectoryName(const char *name);
  int copyListedEntry(const file_info_t *file);
  int copyDirectoryContents(unsigned long inode);
  void fillPartition(const partition_t *part, int index, testdisk_partition_info_t *out) const;
  int runCmd(int (*fn)(disk_t *, partition_t *, char **), const char *cmd);
  char *dupCmd(const char *cmd) const;

  list_disk_t *list_disk_;
  disk_t *selected_disk_;
  list_part_t *list_part_;
  list_part_t *list_sb_;
  partition_t *selected_partition_;
  int selected_partition_index_;
  dir_data_t dir_data_;
  int dir_open_;
  int include_deleted_;
  file_info_t dir_list_;
  std::vector<file_info_t *> files_;
  std::vector<unsigned long> inode_stack_;
  bool read_only_ = false;
  int search_found_ = 0;
  std::set<unsigned long> copy_visited_;
  int dump_;
  int align_;
  unsigned int expert_;
  std::atomic<bool> running_;
  std::atomic<int> last_status_;
  testdisk_progress_fn progress_cb_;
  void *progress_ud_;
  testdisk_log_fn log_cb_;
  void *log_ud_;
};

#endif
