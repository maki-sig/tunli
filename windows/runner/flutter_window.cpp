#include "flutter_window.h"

#include <optional>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  flutter::MethodChannel<flutter::EncodableValue>(
      flutter_controller_->engine()->messenger(), "com.tunli.import/folders",
      &flutter::StandardMethodCodec::GetInstance())
      .SetMethodCallHandler([](const auto& call, auto result) {
        if (call.method_name() == "localDrives") {
          flutter::EncodableList roots;
          const DWORD drives = GetLogicalDrives();
          for (int index = 0; index < 26; ++index) {
            if (!(drives & (1u << index))) continue;
            wchar_t root[] = {static_cast<wchar_t>(L'A' + index), L':', L'\\', 0};
            const UINT type = GetDriveTypeW(root);
            if (type == DRIVE_FIXED || type == DRIVE_REMOVABLE) {
              roots.emplace_back(std::string{static_cast<char>('A' + index), ':', '\\'});
            }
          }
          result->Success(flutter::EncodableValue(roots));
        } else if (call.method_name() == "isScanDirectory") {
          const auto* path = std::get_if<std::string>(call.arguments());
          if (!path) {
            result->Error("invalid_path");
            return;
          }
          const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                               path->c_str(), -1, nullptr, 0);
          std::wstring wide_path(size, L'\0');
          if (size > 0) {
            MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path->c_str(), -1,
                                wide_path.data(), size);
          }
          const DWORD attrs = GetFileAttributesW(wide_path.c_str());
          result->Success(flutter::EncodableValue(
              attrs != INVALID_FILE_ATTRIBUTES &&
              (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0 &&
              (attrs & FILE_ATTRIBUTE_REPARSE_POINT) == 0));
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
