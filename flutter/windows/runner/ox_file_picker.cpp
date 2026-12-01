#include "ox_windows.h"

#include <flutter/standard_method_codec.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <filesystem>

namespace ox {
namespace {
using Microsoft::WRL::ComPtr;

std::string FilePath(IShellItem *item) {
  PWSTR path = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &path)))
    return {};
  const auto text = Utf8(path);
  CoTaskMemFree(path);
  return text;
}

std::wstring Extensions(const Value *args, bool images) {
  if (images)
    return L"*.png;*.jpg;*.jpeg;*.webp;*.gif;*.bmp";
  std::wstring filter;
  if (const auto *extensions = Field<List>(args, "extensions")) {
    for (const auto &entry : *extensions) {
      const auto *word = std::get_if<std::string>(&entry);
      if (!word || word->empty() ||
          word->find_first_not_of("abcdefghijklmnopqrstuvwxyz"
                                  "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789") !=
              std::string::npos) {
        continue;
      }
      if (!filter.empty())
        filter += L";";
      filter += L"*." + Wide(*word);
    }
  }
  return filter;
}

void PickFile(HWND window, const flutter::MethodCall<Value> &call,
              std::unique_ptr<flutter::MethodResult<Value>> result) {
  const auto &method = call.method_name();
  const bool saving = method == "saveFile";
  const bool directory = method == "pickDirectory";
  const bool images = method == "pickImages" || method == "pickWallpaper";
  if (!saving && !directory && !images && method != "pickFiles") {
    result->NotImplemented();
    return;
  }
  const auto *args = call.arguments();
  const auto *allow_multiple = Field<bool>(args, "allowMultiple");
  const bool multiple =
      !saving && !directory && allow_multiple && *allow_multiple;
  ComPtr<IFileDialog> dialog;
  auto status =
      CoCreateInstance(saving ? CLSID_FileSaveDialog : CLSID_FileOpenDialog,
                       nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog));
  auto fail = [&] {
    result->Error("PICKER_ERROR", u8"无法打开系统文件选择器。");
  };
  if (FAILED(status)) {
    fail();
    return;
  }
  FILEOPENDIALOGOPTIONS options = 0;
  dialog->GetOptions(&options);
  options |= FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR | FOS_PATHMUSTEXIST;
  if (directory)
    options |= FOS_PICKFOLDERS;
  if (multiple)
    options |= FOS_ALLOWMULTISELECT;
  dialog->SetOptions(options);
  if (saving) {
    const auto name = Wide(Text(args, "suggestedName"));
    if (!name.empty())
      dialog->SetFileName(std::filesystem::path(name).filename().c_str());
  }
  const auto filter = Extensions(args, images);
  if (!filter.empty() && !directory) {
    const COMDLG_FILTERSPEC types[] = {
        {images ? L"图片" : L"支持的文件", filter.c_str()}};
    dialog->SetFileTypes(1, types);
  }
  status = dialog->Show(window);
  if (status == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
    result->Success();
    return;
  }
  if (FAILED(status)) {
    fail();
    return;
  }
  List paths;
  if (multiple) {
    ComPtr<IFileOpenDialog> open;
    ComPtr<IShellItemArray> files;
    DWORD count = 0;
    if (FAILED(dialog.As(&open)) || FAILED(open->GetResults(&files)) ||
        FAILED(files->GetCount(&count))) {
      fail();
      return;
    }
    for (DWORD i = 0; i < count; ++i) {
      ComPtr<IShellItem> item;
      if (FAILED(files->GetItemAt(i, &item)))
        continue;
      const auto path = FilePath(item.Get());
      if (!path.empty())
        paths.emplace_back(path);
    }
  } else {
    ComPtr<IShellItem> item;
    if (FAILED(dialog->GetResult(&item))) {
      fail();
      return;
    }
    const auto path = FilePath(item.Get());
    if (path.empty()) {
      fail();
      return;
    }
    if (saving) {
      result->Success(Value(path));
      return;
    }
    if (method == "pickWallpaper") {
      result->Success(Value(Map{{Value("path"), Value(path)}}));
      return;
    }
    paths.emplace_back(path);
  }
  result->Success(Value(paths));
}
} // namespace

void RegisterFilePicker(flutter::BinaryMessenger *messenger, HWND window) {
  flutter::MethodChannel<Value> channel(
      messenger, "orionekox/file_picker",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(
      [window, shown = false](const auto &call, auto result) mutable {
        if (shown) {
          result->Error("PICKER_BUSY", u8"文件选择器已打开。");
          return;
        }
        shown = true;
        PickFile(window, call, std::move(result));
        shown = false;
      });
}
} // namespace ox
