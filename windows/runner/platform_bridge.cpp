#include "platform_bridge.h"

#include <windows.h>
#include <bluetoothapis.h>
#include <netfw.h>
#include <objbase.h>
#include <oleauto.h>
#include <roapi.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <winstring.h>
#include <wlanapi.h>
#include <wrl/client.h>
#include <wrl/wrappers/corewrappers.h>

#include <windows.devices.radios.h>
#include <windows.foundation.collections.h>
#include <windows.networking.connectivity.h>
#include <windows.networking.networkoperators.h>

#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>

#include <vector>

namespace {

using Microsoft::WRL::ComPtr;
using Microsoft::WRL::Wrappers::HString;
using Microsoft::WRL::Wrappers::HStringReference;

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int len = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring wide(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      wide.data(), len);
  return wide;
}

std::string WideToUtf8(const wchar_t* wide, int len) {
  if (wide == nullptr || len <= 0) return std::string();
  const int utf8_len =
      WideCharToMultiByte(CP_UTF8, 0, wide, len, nullptr, 0, nullptr, nullptr);
  if (utf8_len <= 0) return std::string();
  std::string out(static_cast<size_t>(utf8_len), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide, len, out.data(), utf8_len, nullptr,
                      nullptr);
  return out;
}

std::string EscapeXml(const std::string& input) {
  std::string out;
  out.reserve(input.size());
  for (char c : input) {
    switch (c) {
      case '&':
        out += "&amp;";
        break;
      case '<':
        out += "&lt;";
        break;
      case '>':
        out += "&gt;";
        break;
      case '"':
        out += "&quot;";
        break;
      case '\'':
        out += "&apos;";
        break;
      default:
        out += c;
        break;
    }
  }
  return out;
}

std::string GetStringArg(const flutter::EncodableMap* args, const char* key) {
  if (!args) return "";
  auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) return "";
  if (const auto* val = std::get_if<std::string>(&it->second)) {
    return *val;
  }
  return "";
}

bool GetBoolArg(const flutter::EncodableMap* args, const char* key,
                bool fallback) {
  if (!args) return fallback;
  auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) return fallback;
  if (const auto* val = std::get_if<bool>(&it->second)) {
    return *val;
  }
  return fallback;
}

int GetIntArg(const flutter::EncodableMap* args, const char* key,
              int fallback) {
  if (!args) return fallback;
  auto it = args->find(flutter::EncodableValue(key));
  if (it == args->end()) return fallback;
  if (const auto* val = std::get_if<int32_t>(&it->second)) {
    return *val;
  }
  return fallback;
}

void QueryWlanState(bool* wifi_enabled, bool* supports_5ghz) {
  *wifi_enabled = false;
  *supports_5ghz = false;

  HANDLE client_handle = nullptr;
  DWORD negotiated_version = 0;
  if (WlanOpenHandle(2, nullptr, &negotiated_version, &client_handle) !=
      ERROR_SUCCESS) {
    return;
  }

  PWLAN_INTERFACE_INFO_LIST iface_list = nullptr;
  if (WlanEnumInterfaces(client_handle, nullptr, &iface_list) ==
          ERROR_SUCCESS &&
      iface_list != nullptr) {
    for (DWORD i = 0; i < iface_list->dwNumberOfItems; ++i) {
      const WLAN_INTERFACE_INFO& info = iface_list->InterfaceInfo[i];
      if (info.isState != wlan_interface_state_not_ready) {
        *wifi_enabled = true;
      }

      PWLAN_INTERFACE_CAPABILITY cap = nullptr;
      if (WlanGetInterfaceCapability(client_handle, &info.InterfaceGuid,
                                     nullptr, &cap) == ERROR_SUCCESS &&
          cap != nullptr) {
        for (DWORD p = 0; p < cap->dwNumberOfSupportedPhys; ++p) {
          const DOT11_PHY_TYPE phy = cap->dot11PhyTypes[p];
          // 802.11a (OFDM), 802.11ac (VHT), 802.11ax (HE) operate on 5 GHz.
          if (phy == dot11_phy_type_ofdm || phy == dot11_phy_type_vht ||
              phy == dot11_phy_type_he) {
            *supports_5ghz = true;
          }
        }
        WlanFreeMemory(cap);
      }
    }
    WlanFreeMemory(iface_list);
  }
  WlanCloseHandle(client_handle, nullptr);
}

bool QueryBluetoothRadioEnabled() {
  BLUETOOTH_FIND_RADIO_PARAMS params = {sizeof(BLUETOOTH_FIND_RADIO_PARAMS)};
  HANDLE radio_handle = nullptr;
  HBLUETOOTH_RADIO_FIND find_handle =
      BluetoothFindFirstRadio(&params, &radio_handle);
  if (find_handle != nullptr) {
    if (radio_handle != nullptr) {
      CloseHandle(radio_handle);
    }
    BluetoothFindRadioClose(find_handle);
    return true;
  }
  return false;
}

bool EnsureSingleFirewallRule(INetFwRules* rules, const wchar_t* exe_path,
                              const wchar_t* name, LONG protocol,
                              const wchar_t* port_str_raw,
                              bool create_if_missing) {
  struct ScopedBstr {
    explicit ScopedBstr(const wchar_t* text) : value(SysAllocString(text)) {}
    ~ScopedBstr() {
      if (value != nullptr) {
        SysFreeString(value);
      }
    }
    ScopedBstr(const ScopedBstr&) = delete;
    ScopedBstr& operator=(const ScopedBstr&) = delete;
    BSTR get() const { return value; }
    BSTR value = nullptr;
  };

  ScopedBstr rule_name(name);
  ComPtr<INetFwRule> existing;
  HRESULT hr = rules->Item(rule_name.get(), &existing);
  if (SUCCEEDED(hr) && existing) {
    return true;
  }
  if (!create_if_missing) {
    return false;
  }

  ComPtr<INetFwRule> new_rule;
  hr = CoCreateInstance(__uuidof(NetFwRule), nullptr, CLSCTX_ALL,
                        IID_PPV_ARGS(&new_rule));
  if (FAILED(hr) || !new_rule) {
    return false;
  }

  ScopedBstr app_path(exe_path);
  ScopedBstr port_str(port_str_raw);

  new_rule->put_Name(rule_name.get());
  new_rule->put_ApplicationName(app_path.get());
  new_rule->put_Protocol(protocol);
  new_rule->put_LocalPorts(port_str.get());
  new_rule->put_Direction(NET_FW_RULE_DIR_IN);
  new_rule->put_Action(NET_FW_ACTION_ALLOW);
  new_rule->put_Profiles(NET_FW_PROFILE2_PRIVATE | NET_FW_PROFILE2_PUBLIC);
  new_rule->put_Enabled(VARIANT_TRUE);

  hr = rules->Add(new_rule.Get());
  return SUCCEEDED(hr);
}

bool CheckOrCreateFirewallRule(int port, bool create_if_missing) {
  ComPtr<INetFwPolicy2> policy;
  HRESULT hr = CoCreateInstance(__uuidof(NetFwPolicy2), nullptr, CLSCTX_ALL,
                                IID_PPV_ARGS(&policy));
  if (FAILED(hr) || !policy) {
    return false;
  }

  ComPtr<INetFwRules> rules;
  hr = policy->get_Rules(&rules);
  if (FAILED(hr) || !rules) {
    return false;
  }

  wchar_t exe_path[MAX_PATH] = {};
  GetModuleFileNameW(nullptr, exe_path, MAX_PATH);
  const std::wstring tcp_port = std::to_wstring(port);

  const bool tcp_ok = EnsureSingleFirewallRule(
      rules.Get(), exe_path, L"NoCapSender Local Peer Transport",
      NET_FW_IP_PROTOCOL_TCP, tcp_port.c_str(), create_if_missing);
  const bool udp_ok = EnsureSingleFirewallRule(
      rules.Get(), exe_path, L"NoCapSender Discovery UDP",
      NET_FW_IP_PROTOCOL_UDP, L"48291", create_if_missing);
  return tcp_ok && udp_ok;
}

void AppendUnicodeCharInputs(std::vector<INPUT>* inputs, wchar_t ch) {
  INPUT down = {};
  down.type = INPUT_KEYBOARD;
  down.ki.wScan = ch;
  down.ki.dwFlags = KEYEVENTF_UNICODE;

  INPUT up = down;
  up.ki.dwFlags = KEYEVENTF_UNICODE | KEYEVENTF_KEYUP;

  inputs->push_back(down);
  inputs->push_back(up);
}

void AppendVirtualKeyInputs(std::vector<INPUT>* inputs, WORD vk) {
  INPUT down = {};
  down.type = INPUT_KEYBOARD;
  down.ki.wVk = vk;

  INPUT up = down;
  up.ki.dwFlags = KEYEVENTF_KEYUP;

  inputs->push_back(down);
  inputs->push_back(up);
}

}  // namespace

PlatformBridge::PlatformBridge(flutter::BinaryMessenger* messenger) {
  HRESULT hr = RoInitialize(RO_INIT_MULTITHREADED);
  com_initialized_ = SUCCEEDED(hr);

  method_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, "com.nocapsender/platform",
          &flutter::StandardMethodCodec::GetInstance());

  method_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleMethodCall(call, std::move(result)); });

  event_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, "com.nocapsender/platform_events",
          &flutter::StandardMethodCodec::GetInstance());

  auto handler = std::make_unique<
      flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
      [this](const flutter::EncodableValue*,
             std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&&
                 events)
          -> std::unique_ptr<
              flutter::StreamHandlerError<flutter::EncodableValue>> {
        event_sink_ = std::move(events);
        return nullptr;
      },
      [this](const flutter::EncodableValue*)
          -> std::unique_ptr<
              flutter::StreamHandlerError<flutter::EncodableValue>> {
        event_sink_.reset();
        return nullptr;
      });
  event_channel_->SetStreamHandler(std::move(handler));
}

PlatformBridge::~PlatformBridge() {
  StopMobileHotspot();
  if (com_initialized_) {
    RoUninitialize();
  }
}

void PlatformBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  const std::string& method = call.method_name();

  if (method == "getRadioStatus") {
    result->Success(flutter::EncodableValue(QueryRadioStatus()));
  } else if (method == "requestPermissionsAndRadios") {
    const bool open_panels = GetBoolArg(args, "openSystemPanels", true);
    result->Success(
        flutter::EncodableValue(RequestRadiosAndPermissions(open_panels)));
  } else if (method == "startBleAdvertising" ||
             method == "stopBleAdvertising" || method == "startBleScanning" ||
             method == "stopBleScanning") {
    result->Success();
  } else if (method == "startLocalHotspot") {
    const bool prefer_5ghz = GetBoolArg(args, "prefer5Ghz", true);
    const std::string ssid = GetStringArg(args, "ssid");
    const std::string passphrase = GetStringArg(args, "passphrase");
    result->Success(flutter::EncodableValue(
        StartMobileHotspot(prefer_5ghz, ssid, passphrase)));
  } else if (method == "stopLocalHotspot") {
    StopMobileHotspot();
    result->Success();
  } else if (method == "connectToWifiHotspot") {
    const std::string ssid = GetStringArg(args, "ssid");
    const std::string passphrase = GetStringArg(args, "passphrase");
    result->Success(
        flutter::EncodableValue(ConnectWifiProfile(ssid, passphrase)));
  } else if (method == "disconnectWifiHotspot") {
    DisconnectWifi();
    result->Success();
  } else if (method == "startWifiDirectGroup" ||
             method == "connectWifiDirectPeer") {
    result->Success(flutter::EncodableValue(false));
  } else if (method == "stopWifiDirect") {
    result->Success();
  } else if (method == "ensureFirewallRule") {
    const int port = GetIntArg(args, "port", 48290);
    result->Success(flutter::EncodableValue(EnsureFirewallInboundRule(port)));
  } else if (method == "injectKeystrokes") {
    const std::string text = GetStringArg(args, "text");
    InjectKeystrokes(text);
    result->Success();
  } else if (method == "openPath") {
    const std::string path = GetStringArg(args, "path");
    const std::wstring w_path = Utf8ToWide(path);
    const HINSTANCE res = ShellExecuteW(nullptr, L"open", w_path.c_str(),
                                        nullptr, nullptr, SW_SHOWNORMAL);
    result->Success(flutter::EncodableValue(reinterpret_cast<INT_PTR>(res) > 32));
  } else if (method == "getInitialSharedPayload") {
    result->Success(flutter::EncodableValue());
  } else if (method == "setMulticastLock" ||
             method == "bindToLocalWifiNetwork") {
    result->Success(flutter::EncodableValue(true));
  } else if (method == "openLocationSettings") {
    result->Success(flutter::EncodableValue(false));
  } else if (method == "openMobileHotspotSettings") {
    const HINSTANCE res = ShellExecuteW(
        nullptr, L"open", L"ms-settings:network-mobilehotspot", nullptr,
        nullptr, SW_SHOWNORMAL);
    result->Success(flutter::EncodableValue(reinterpret_cast<INT_PTR>(res) > 32));
  } else if (method == "saveFileToDownloads") {
    result->Success(flutter::EncodableValue());
  } else if (method == "isWindowsSendToInstalled") {
    result->Success(flutter::EncodableValue(IsWindowsSendToInstalled()));
  } else if (method == "setWindowsSendToEnabled") {
    const bool enabled = GetBoolArg(args, "enabled", false);
    result->Success(flutter::EncodableValue(SetWindowsSendToEnabled(enabled)));
  } else {
    result->NotImplemented();
  }
}

flutter::EncodableMap PlatformBridge::QueryRadioStatus() {
  bool wifi_enabled = false;
  bool supports_5ghz = false;
  QueryWlanState(&wifi_enabled, &supports_5ghz);

  const bool bt_enabled = QueryBluetoothRadioEnabled();
  const bool firewall_ready = CheckOrCreateFirewallRule(48290, false);

  return flutter::EncodableMap{
      {flutter::EncodableValue("wifiEnabled"),
       flutter::EncodableValue(wifi_enabled)},
      {flutter::EncodableValue("bluetoothEnabled"),
       flutter::EncodableValue(bt_enabled)},
      {flutter::EncodableValue("supports5Ghz"),
       flutter::EncodableValue(supports_5ghz)},
      {flutter::EncodableValue("permissionsGranted"),
       flutter::EncodableValue(true)},
      {flutter::EncodableValue("firewallReady"),
       flutter::EncodableValue(firewall_ready)},
  };
}

bool PlatformBridge::RequestRadiosAndPermissions(bool open_panels) {
  bool wifi_enabled = false;
  bool supports_5ghz = false;
  QueryWlanState(&wifi_enabled, &supports_5ghz);

  // Trigger WinRT RadioStatics access check if available.
  ComPtr<ABI::Windows::Devices::Radios::IRadioStatics> radio_statics;
  if (SUCCEEDED(RoGetActivationFactory(
          HStringReference(RuntimeClass_Windows_Devices_Radios_Radio).Get(),
          IID_PPV_ARGS(&radio_statics))) &&
      radio_statics) {
    ComPtr<ABI::Windows::Foundation::IAsyncOperation<
        ABI::Windows::Devices::Radios::RadioAccessStatus>>
        op;
    radio_statics->RequestAccessAsync(&op);
  }

  if (open_panels && !wifi_enabled) {
    ShellExecuteW(nullptr, L"open", L"ms-settings:network-wifi", nullptr, nullptr,
                  SW_SHOWNORMAL);
  }
  if (open_panels && !QueryBluetoothRadioEnabled()) {
    ShellExecuteW(nullptr, L"open", L"ms-settings:bluetooth", nullptr, nullptr,
                  SW_SHOWNORMAL);
  }
  return wifi_enabled;
}

namespace {

bool CreateTetheringManagerFromActiveProfile(
    ComPtr<ABI::Windows::Networking::NetworkOperators::
               INetworkOperatorTetheringManager>* out_manager) {
  ComPtr<ABI::Windows::Networking::Connectivity::INetworkInformationStatics>
      net_info;
  ComPtr<ABI::Windows::Networking::NetworkOperators::
             INetworkOperatorTetheringManagerStatics2>
      tether_statics;
  if (FAILED(RoGetActivationFactory(
          HStringReference(
              RuntimeClass_Windows_Networking_Connectivity_NetworkInformation)
              .Get(),
          IID_PPV_ARGS(&net_info))) ||
      !net_info ||
      FAILED(RoGetActivationFactory(
          HStringReference(
              RuntimeClass_Windows_Networking_NetworkOperators_NetworkOperatorTetheringManager)
              .Get(),
          IID_PPV_ARGS(&tether_statics))) ||
      !tether_statics) {
    return false;
  }

  ComPtr<ABI::Windows::Networking::Connectivity::IConnectionProfile> profile;
  if (SUCCEEDED(net_info->GetInternetConnectionProfile(&profile)) && profile) {
    if (SUCCEEDED(tether_statics->CreateFromConnectionProfile(
            profile.Get(), out_manager->GetAddressOf())) &&
        (*out_manager != nullptr)) {
      return true;
    }
  }

  // Offline fallback: iterate all local network connection profiles when there is
  // no active internet connection profile so LAN adapters can still host/inspect.
  ComPtr<ABI::Windows::Foundation::Collections::IVectorView<
      ABI::Windows::Networking::Connectivity::ConnectionProfile*>>
      profiles;
  if (SUCCEEDED(net_info->GetConnectionProfiles(&profiles)) && profiles) {
    unsigned int count = 0;
    if (SUCCEEDED(profiles->get_Size(&count))) {
      for (unsigned int i = 0; i < count; ++i) {
        ComPtr<ABI::Windows::Networking::Connectivity::IConnectionProfile>
            candidate;
        if (SUCCEEDED(profiles->GetAt(i, &candidate)) && candidate) {
          if (SUCCEEDED(tether_statics->CreateFromConnectionProfile(
                  candidate.Get(), out_manager->GetAddressOf())) &&
              (*out_manager != nullptr)) {
            return true;
          }
        }
      }
    }
  }
  return false;
}

}  // namespace

flutter::EncodableMap PlatformBridge::StartMobileHotspot(
    bool prefer_5ghz, const std::string& ssid, const std::string& passphrase) {
  bool wifi_enabled = false;
  bool supports_5ghz = false;
  QueryWlanState(&wifi_enabled, &supports_5ghz);

  std::string effective_ssid = ssid.empty() ? "DIRECT-NoCapSender" : ssid;
  std::string effective_pass =
      passphrase.empty() ? "NoCapSenderTemporaryKey24" : passphrase;
  const std::string band =
      (prefer_5ghz && supports_5ghz) ? "5GHz" : "2.4GHz";

  // Attempt WinRT NetworkOperatorTetheringManager configuration on Windows 10/11.
  // Never overwrite or take ownership of an already-active Windows Mobile Hotspot
  // so existing Internet Sharing stays completely uninterrupted.
  bool hotspot_usable = false;
  ComPtr<ABI::Windows::Networking::NetworkOperators::
             INetworkOperatorTetheringManager>
      manager;
  if (CreateTetheringManagerFromActiveProfile(&manager)) {
    ABI::Windows::Networking::NetworkOperators::TetheringOperationalState
        op_state = ABI::Windows::Networking::NetworkOperators::
            TetheringOperationalState_Unknown;
    manager->get_TetheringOperationalState(&op_state);

    if (op_state == ABI::Windows::Networking::NetworkOperators::
                        TetheringOperationalState_On) {
      hotspot_usable = true;
      ComPtr<ABI::Windows::Networking::NetworkOperators::
                 INetworkOperatorTetheringAccessPointConfiguration>
          existing_cfg;
      if (SUCCEEDED(
              manager->GetCurrentAccessPointConfiguration(&existing_cfg)) &&
          existing_cfg) {
        HString raw_ssid;
        HString raw_pass;
        if (SUCCEEDED(existing_cfg->get_Ssid(raw_ssid.GetAddressOf())) &&
            raw_ssid.IsValid()) {
          UINT32 len = 0;
          const wchar_t* buf = WindowsGetStringRawBuffer(raw_ssid.Get(), &len);
          const std::string cur_ssid = WideToUtf8(buf, static_cast<int>(len));
          if (!cur_ssid.empty()) effective_ssid = cur_ssid;
        }
        if (SUCCEEDED(existing_cfg->get_Passphrase(raw_pass.GetAddressOf())) &&
            raw_pass.IsValid()) {
          UINT32 len = 0;
          const wchar_t* buf = WindowsGetStringRawBuffer(raw_pass.Get(), &len);
          const std::string cur_pass = WideToUtf8(buf, static_cast<int>(len));
          if (!cur_pass.empty()) effective_pass = cur_pass;
        }
      }
    } else {
      ComPtr<ABI::Windows::Networking::NetworkOperators::
                 INetworkOperatorTetheringAccessPointConfiguration>
          config;
      if (SUCCEEDED(manager->GetCurrentAccessPointConfiguration(&config)) &&
          config) {
        const std::wstring w_ssid = Utf8ToWide(effective_ssid);
        const std::wstring w_pass = Utf8ToWide(effective_pass);
        config->put_Ssid(HStringReference(w_ssid.c_str()).Get());
        config->put_Passphrase(HStringReference(w_pass.c_str()).Get());
        ComPtr<ABI::Windows::Foundation::IAsyncAction> cfg_op;
        manager->ConfigureAccessPointAsync(config.Get(), &cfg_op);
      }
      ComPtr<ABI::Windows::Foundation::IAsyncOperation<
          ABI::Windows::Networking::NetworkOperators::
              NetworkOperatorTetheringOperationResult*>>
          start_op;
      if (SUCCEEDED(manager->StartTetheringAsync(&start_op)) && start_op) {
        hotspot_active_ = true;
        hotspot_usable = true;
      }
    }
  }

  if (!hotspot_usable) {
    return flutter::EncodableMap();
  }

  return flutter::EncodableMap{
      {flutter::EncodableValue("ssid"),
       flutter::EncodableValue(effective_ssid)},
      {flutter::EncodableValue("passphrase"),
       flutter::EncodableValue(effective_pass)},
      {flutter::EncodableValue("hostIp"),
       flutter::EncodableValue("192.168.137.1")},
      {flutter::EncodableValue("band"), flutter::EncodableValue(band)},
  };
}

void PlatformBridge::StopMobileHotspot() {
  if (!hotspot_active_) return;
  hotspot_active_ = false;
  ComPtr<ABI::Windows::Networking::NetworkOperators::
             INetworkOperatorTetheringManager>
      manager;
  if (CreateTetheringManagerFromActiveProfile(&manager)) {
    ComPtr<ABI::Windows::Foundation::IAsyncOperation<
        ABI::Windows::Networking::NetworkOperators::
            NetworkOperatorTetheringOperationResult*>>
        stop_op;
    manager->StopTetheringAsync(&stop_op);
  }
}

bool PlatformBridge::ConnectWifiProfile(const std::string& ssid,
                                        const std::string& passphrase) {
  if (ssid.empty() || passphrase.empty()) return false;

  HANDLE client = nullptr;
  DWORD ver = 0;
  if (WlanOpenHandle(2, nullptr, &ver, &client) != ERROR_SUCCESS) {
    return false;
  }

  bool connected = false;
  PWLAN_INTERFACE_INFO_LIST list = nullptr;
  if (WlanEnumInterfaces(client, nullptr, &list) == ERROR_SUCCESS &&
      list != nullptr && list->dwNumberOfItems > 0) {
    const GUID iface_guid = list->InterfaceInfo[0].InterfaceGuid;
    const std::string safe_ssid = EscapeXml(ssid);
    const std::string safe_pass = EscapeXml(passphrase);

    std::string xml =
        "<?xml version=\"1.0\"?>"
        "<WLANProfile "
        "xmlns=\"http://www.microsoft.com/networking/WLAN/profile/v1\">"
        "<name>" +
        safe_ssid + "</name><SSIDConfig><SSID><name>" + safe_ssid +
        "</name></SSID></SSIDConfig>"
        "<connectionType>ESS</connectionType>"
        "<connectionMode>manual</connectionMode>"
        "<MSM><security><authEncryption>"
        "<authentication>WPA2PSK</authentication>"
        "<encryption>AES</encryption>"
        "<useOneX>false</useOneX></authEncryption>"
        "<sharedKey><keyType>passPhrase</keyType>"
        "<protected>false</protected><keyMaterial>" +
        safe_pass +
        "</keyMaterial></sharedKey></security></MSM></WLANProfile>";

    const std::wstring w_xml = Utf8ToWide(xml);
    const std::wstring w_ssid = Utf8ToWide(ssid);
    DWORD reason_code = 0;
    if (WlanSetProfile(client, &iface_guid, 0, w_xml.c_str(), nullptr, TRUE,
                       nullptr, &reason_code) == ERROR_SUCCESS) {
      WLAN_CONNECTION_PARAMETERS conn_params = {};
      conn_params.wlanConnectionMode = wlan_connection_mode_profile;
      conn_params.strProfile = w_ssid.c_str();
      conn_params.dot11BssType = dot11_BSS_type_infrastructure;
      connected = (WlanConnect(client, &iface_guid, &conn_params, nullptr) ==
                   ERROR_SUCCESS);
      connected_temporary_wifi_ = connected;
    }
    WlanFreeMemory(list);
  }
  WlanCloseHandle(client, nullptr);
  return connected;
}

void PlatformBridge::DisconnectWifi() {
  if (!connected_temporary_wifi_) return;
  connected_temporary_wifi_ = false;
  HANDLE client = nullptr;
  DWORD ver = 0;
  if (WlanOpenHandle(2, nullptr, &ver, &client) != ERROR_SUCCESS) return;
  PWLAN_INTERFACE_INFO_LIST list = nullptr;
  if (WlanEnumInterfaces(client, nullptr, &list) == ERROR_SUCCESS &&
      list != nullptr) {
    for (DWORD i = 0; i < list->dwNumberOfItems; ++i) {
      WlanDisconnect(client, &list->InterfaceInfo[i].InterfaceGuid, nullptr);
    }
    WlanFreeMemory(list);
  }
  WlanCloseHandle(client, nullptr);
}

bool PlatformBridge::EnsureFirewallInboundRule(int port) {
  return CheckOrCreateFirewallRule(port, true);
}

void PlatformBridge::InjectKeystrokes(const std::string& utf8_text) {
  const std::wstring wide = Utf8ToWide(utf8_text);
  if (wide.empty()) return;

  std::vector<INPUT> inputs;
  inputs.reserve(wide.size() * 2);

  for (size_t i = 0; i < wide.size(); ++i) {
    const wchar_t ch = wide[i];
    if (ch == L'\r') {
      continue;
    } else if (ch == L'\n') {
      AppendVirtualKeyInputs(&inputs, VK_RETURN);
    } else if (ch == L'\b') {
      AppendVirtualKeyInputs(&inputs, VK_BACK);
    } else {
      AppendUnicodeCharInputs(&inputs, ch);
    }
  }

  if (!inputs.empty()) {
    SendInput(static_cast<UINT>(inputs.size()), inputs.data(), sizeof(INPUT));
  }
}

namespace {

std::wstring GetSendToShortcutPath() {
  PWSTR send_to_raw = nullptr;
  const HRESULT hr =
      SHGetKnownFolderPath(FOLDERID_SendTo, 0, nullptr, &send_to_raw);
  if (FAILED(hr) || send_to_raw == nullptr) {
    if (send_to_raw != nullptr) {
      CoTaskMemFree(send_to_raw);
    }
    return std::wstring();
  }
  std::wstring dir(send_to_raw);
  CoTaskMemFree(send_to_raw);
  if (dir.empty()) {
    return std::wstring();
  }
  if (dir.back() != L'\\' && dir.back() != L'/') {
    dir.push_back(L'\\');
  }
  dir += L"NoCapSender.lnk";
  return dir;
}

}  // namespace

bool PlatformBridge::IsWindowsSendToInstalled() {
  const std::wstring lnk_path = GetSendToShortcutPath();
  if (lnk_path.empty()) {
    return false;
  }
  const DWORD attrs = GetFileAttributesW(lnk_path.c_str());
  return (attrs != INVALID_FILE_ATTRIBUTES) &&
         ((attrs & FILE_ATTRIBUTE_DIRECTORY) == 0);
}

bool PlatformBridge::SetWindowsSendToEnabled(bool enabled) {
  const std::wstring lnk_path = GetSendToShortcutPath();
  if (lnk_path.empty()) {
    return false;
  }

  if (!enabled) {
    if (IsWindowsSendToInstalled()) {
      DeleteFileW(lnk_path.c_str());
    }
    return IsWindowsSendToInstalled();
  }

  std::vector<wchar_t> exe_buf(1024, L'\0');
  const DWORD exe_len = GetModuleFileNameW(
      nullptr, exe_buf.data(), static_cast<DWORD>(exe_buf.size()));
  if (exe_len == 0 || exe_len >= exe_buf.size()) {
    return IsWindowsSendToInstalled();
  }
  const std::wstring exe_path(exe_buf.data(), exe_len);
  const size_t sep_pos = exe_path.find_last_of(L"\\/");
  const std::wstring working_dir =
      (sep_pos != std::wstring::npos) ? exe_path.substr(0, sep_pos)
                                      : std::wstring();

  ComPtr<IShellLinkW> shell_link;
  HRESULT hr = CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&shell_link));
  if (hr == CO_E_NOTINITIALIZED) {
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    hr = CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER,
                          IID_PPV_ARGS(&shell_link));
  }
  if (FAILED(hr) || !shell_link) {
    return IsWindowsSendToInstalled();
  }

  shell_link->SetPath(exe_path.c_str());
  shell_link->SetDescription(L"Send files with NoCapSender");
  shell_link->SetIconLocation(exe_path.c_str(), 0);
  if (!working_dir.empty()) {
    shell_link->SetWorkingDirectory(working_dir.c_str());
  }

  ComPtr<IPersistFile> persist_file;
  if (SUCCEEDED(shell_link.As(&persist_file)) && persist_file) {
    persist_file->Save(lnk_path.c_str(), TRUE);
  }
  return IsWindowsSendToInstalled();
}
