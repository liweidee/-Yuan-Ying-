#include "file_actions_bridge.h"

#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <shellapi.h>

#include <string>

FileActionsBridge::FileActionsBridge(flutter::BinaryMessenger* messenger,
                                     HWND window) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.asterlink.app/file_actions",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this, window](const auto& call, auto result) {
    const std::string& method = call.method_name();
    if (method != "openWith" && method != "openDirectory" &&
        method != "revealFile") {
      result->NotImplemented();
      return;
    }
    if (method == "openWith" && choosing_) {
      result->Error("busy", "请先关闭当前应用选择窗口");
      return;
    }
    const auto* args = call.arguments()
                           ? std::get_if<flutter::EncodableMap>(call.arguments())
                           : nullptr;
    const std::string* path = nullptr;
    if (args) {
      const auto entry = args->find(flutter::EncodableValue("path"));
      if (entry != args->end()) {
        path = std::get_if<std::string>(&entry->second);
      }
    }
    if (!path || path->empty() || path->find('\0') != std::string::npos) {
      result->Error("location", "无法识别文件位置");
      return;
    }
    const int count =
        MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path->data(),
                            static_cast<int>(path->size()), nullptr, 0);
    if (count <= 0) {
      result->Error("location", "文件路径编码无效");
      return;
    }
    std::wstring location(count, L'\0');
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path->data(),
                        static_cast<int>(path->size()), location.data(), count);
    const DWORD attributes = GetFileAttributesW(location.c_str());
    if (attributes == INVALID_FILE_ATTRIBUTES) {
      result->Error("missing", "文件或目录不存在，或当前无法访问");
      return;
    }
    if (method == "openDirectory") {
      if ((attributes & FILE_ATTRIBUTE_DIRECTORY) == 0) {
        result->Error("location", "下载目录不存在或无法访问");
        return;
      }
      const HINSTANCE opened = ShellExecuteW(window, L"open", location.c_str(),
                                            nullptr, nullptr, SW_SHOWNORMAL);
      if (reinterpret_cast<INT_PTR>(opened) <= 32) {
        result->Error("open_directory", "无法打开下载目录，请检查系统文件管理器");
      } else {
        result->Success();
      }
      return;
    }
    if (method == "revealFile") {
      if ((attributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
        result->Error("location", "无法定位文件夹中的文件");
        return;
      }
      PIDLIST_ABSOLUTE item = ILCreateFromPathW(location.c_str());
      if (!item) {
        result->Error("missing", "无法定位文件所在文件夹");
        return;
      }
      const HRESULT status = SHOpenFolderAndSelectItems(item, 0, nullptr, 0);
      ILFree(item);
      if (SUCCEEDED(status)) {
        result->Success();
      } else {
        result->Error("reveal", "无法打开文件所在文件夹");
      }
      return;
    }
    if ((attributes & FILE_ATTRIBUTE_DIRECTORY) != 0) {
      result->Error("missing", "文件不存在或无法访问");
      return;
    }
    OPENASINFO options{};
    options.pcszFile = location.c_str();
    // 只执行一次，不悄悄修改用户的默认文件关联。
    options.oaifInFlags = OAIF_EXEC;
    choosing_ = true;
    const HRESULT status = SHOpenWithDialog(window, &options);
    choosing_ = false;
    if (SUCCEEDED(status) || status == HRESULT_FROM_WIN32(ERROR_CANCELLED) ||
        status == E_ABORT) {
      result->Success();
    } else {
      result->Error("open_with", "无法打开应用选择窗口，请检查文件和系统设置");
    }
  });
}

FileActionsBridge::~FileActionsBridge() {
  channel_->SetMethodCallHandler(nullptr);
}
