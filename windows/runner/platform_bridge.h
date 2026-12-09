#ifndef RUNNER_PLATFORM_BRIDGE_H_
#define RUNNER_PLATFORM_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

/// Native Windows C++ / WinRT bridge for `com.nocapsender/platform`:
/// - WinRT / WLAN radio status & activation
/// - 5 GHz-preferred Mobile Hotspot & Wi-Fi client connection
/// - Windows Firewall rule inspection
/// - Win32 SendInput low-latency Unicode/Return/Backspace keystroke injection
class PlatformBridge {
 public:
  explicit PlatformBridge(flutter::BinaryMessenger* messenger);
  ~PlatformBridge();

  PlatformBridge(const PlatformBridge&) = delete;
  PlatformBridge& operator=(const PlatformBridge&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableMap QueryRadioStatus();
  bool RequestRadiosAndPermissions(bool open_panels);
  flutter::EncodableMap StartMobileHotspot(bool prefer_5ghz,
                                           const std::string& ssid,
                                           const std::string& passphrase);
  void StopMobileHotspot();
  bool ConnectWifiProfile(const std::string& ssid,
                          const std::string& passphrase);
  void DisconnectWifi();
  bool EnsureFirewallInboundRule(int port);
  void InjectKeystrokes(const std::string& utf8_text);
  bool IsWindowsSendToInstalled();
  bool SetWindowsSendToEnabled(bool enabled);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      method_channel_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>>
      event_channel_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> event_sink_;

  bool hotspot_active_ = false;
  bool connected_temporary_wifi_ = false;
  bool com_initialized_ = false;
};

#endif  // RUNNER_PLATFORM_BRIDGE_H_
