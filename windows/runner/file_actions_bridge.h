#ifndef RUNNER_FILE_ACTIONS_BRIDGE_H_
#define RUNNER_FILE_ACTIONS_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

// 网盘已下载文件的系统目录打开、定位和“打开方式”选择器。
//
// 目录由 ShellExecuteW 直接交给系统文件管理器，文件定位使用 Shell 文件夹
// API；“打开方式”仅调用 SHOpenWithDialog 执行一次，不更改默认文件关联。
// 命令通过 Flutter MethodChannel 传入，避免根据 explorer 进程退出码把已经
// 成功打开的目录误报为失败。
class FileActionsBridge {
 public:
  FileActionsBridge(flutter::BinaryMessenger* messenger, HWND window);
  ~FileActionsBridge();

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool choosing_ = false;
};

#endif  // RUNNER_FILE_ACTIONS_BRIDGE_H_
