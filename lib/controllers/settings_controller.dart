import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';
import 'package:nocapsender/engine/platform/hardware_guard.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted Settings & Hardware Radio controller bound to [NoCapSenderEngine].
class SettingsController extends ChangeNotifier {
  SettingsController({required NoCapSenderEngine engine, this._prefs})
    : _engine = engine,
      _hardwareGuard = HardwareGuard(engine.platformBridge);

  static const String _kHotspotBand = 'nocapsender.hotspot_band';
  static const String _kSaveLocation = 'nocapsender.save_location';
  static const String _kTrustedSend = 'nocapsender.trusted_send';
  static const String _kUnknownSend = 'nocapsender.unknown_send';
  static const String _kTrustedReceive = 'nocapsender.trusted_receive';
  static const String _kUnknownReceive = 'nocapsender.unknown_receive';
  static const String _kRememberDevices = 'nocapsender.remember_devices';
  static const String _kRequireConfirmNew = 'nocapsender.require_confirm_new';
  static const String _kAutoOpen = 'nocapsender.auto_open';
  static const String _kSenderSubfolders = 'nocapsender.sender_subfolders';
  static const String _kOverwriteDupes = 'nocapsender.overwrite_dupes';
  static const String _kSavedPeers = 'nocapsender.saved_peers';

  final NoCapSenderEngine _engine;
  final HardwareGuard _hardwareGuard;
  SharedPreferences? _prefs;

  HotspotBand _hotspotBand = HotspotBand.ghz5;
  String _saveLocation = '';
  SendPermissionPolicy _trustedSendPolicy = SendPermissionPolicy.allowed;
  SendPermissionPolicy _unknownSendPolicy = SendPermissionPolicy.askEveryTime;
  ReceivePermissionPolicy _trustedReceivePolicy =
      ReceivePermissionPolicy.trustedDevices;
  ReceivePermissionPolicy _unknownReceivePolicy =
      ReceivePermissionPolicy.askEveryTransfer;
  bool _rememberPairedDevices = true;
  bool _requireConfirmationForNewDevices = true;
  bool _autoOpenReceived = false;
  bool _createSenderSubfolders = true;
  bool _overwriteDuplicates = false;
  bool _windowsSendToEnabled = false;

  RadioStatus _radioStatus = const RadioStatus(
    wifiEnabled: true,
    bluetoothEnabled: true,
    supports5Ghz: true,
    permissionsGranted: true,
    firewallReady: true,
  );
  bool _needsWirelessApproval = false;
  bool _startupCheckDone = false;

  final List<PeerDevice> _savedDevices = <PeerDevice>[];
  final Map<String, String> _deviceIdToFingerprint = <String, String>{};
  final Map<String, ({String hostIp, int tcpPort})> _deviceEndpoints =
      <String, ({String hostIp, int tcpPort})>{};

  HotspotBand get hotspotBand => _hotspotBand;
  String get saveLocation => _saveLocation;
  SendPermissionPolicy get trustedSendPolicy => _trustedSendPolicy;
  SendPermissionPolicy get unknownSendPolicy => _unknownSendPolicy;
  ReceivePermissionPolicy get trustedReceivePolicy => _trustedReceivePolicy;
  ReceivePermissionPolicy get unknownReceivePolicy => _unknownReceivePolicy;
  bool get rememberPairedDevices => _rememberPairedDevices;
  bool get requireConfirmationForNewDevices =>
      _requireConfirmationForNewDevices;
  bool get autoOpenReceived => _autoOpenReceived;
  bool get createSenderSubfolders => _createSenderSubfolders;
  bool get overwriteDuplicates => _overwriteDuplicates;
  bool get isWindowsSendToEnabled => _windowsSendToEnabled;
  RadioStatus get radioStatus => _radioStatus;
  bool get supports5Ghz => _radioStatus.supports5Ghz;
  bool get locationEnabled => _radioStatus.locationEnabled;
  bool get wirelessEnabled =>
      _radioStatus.wifiEnabled && _radioStatus.bluetoothEnabled;
  bool get needsWirelessApproval => _needsWirelessApproval;
  List<PeerDevice> get savedDevices =>
      List<PeerDevice>.unmodifiable(_savedDevices);

  String? fingerprintForDevice(String deviceId) =>
      _deviceIdToFingerprint[deviceId];

  ({String hostIp, int tcpPort})? endpointForDevice(String deviceId) =>
      _deviceEndpoints[deviceId];

  Future<bool> openLocationSettings() =>
      _engine.platformBridge.openLocationSettings();

  Future<bool> openMobileHotspotSettings() =>
      _engine.platformBridge.openMobileHotspotSettings();

  Future<void> load() async {
    _prefs ??= await SharedPreferences.getInstance();

    _saveLocation =
        _prefs!.getString(_kSaveLocation) ?? await _defaultSaveLocation();

    final bandName = _prefs!.getString(_kHotspotBand);
    if (bandName != null) {
      _hotspotBand = HotspotBand.values.firstWhere(
        (b) => b.name == bandName,
        orElse: () => HotspotBand.ghz5,
      );
    }

    _trustedSendPolicy = _enumByName(
      SendPermissionPolicy.values,
      _prefs!.getString(_kTrustedSend),
      SendPermissionPolicy.allowed,
    );
    _unknownSendPolicy = _enumByName(
      SendPermissionPolicy.values,
      _prefs!.getString(_kUnknownSend),
      SendPermissionPolicy.askEveryTime,
    );
    _trustedReceivePolicy = _enumByName(
      ReceivePermissionPolicy.values,
      _prefs!.getString(_kTrustedReceive),
      ReceivePermissionPolicy.trustedDevices,
    );
    _unknownReceivePolicy = _enumByName(
      ReceivePermissionPolicy.values,
      _prefs!.getString(_kUnknownReceive),
      ReceivePermissionPolicy.askEveryTransfer,
    );

    _rememberPairedDevices = _prefs!.getBool(_kRememberDevices) ?? true;
    _requireConfirmationForNewDevices =
        _prefs!.getBool(_kRequireConfirmNew) ?? true;
    _autoOpenReceived = _prefs!.getBool(_kAutoOpen) ?? false;
    _createSenderSubfolders = _prefs!.getBool(_kSenderSubfolders) ?? true;
    _overwriteDuplicates = _prefs!.getBool(_kOverwriteDupes) ?? false;

    await _loadSavedPeers();
    _syncTrustEngine();
    await refreshWindowsSendToStatus();
    notifyListeners();
  }

  Future<void> refreshWindowsSendToStatus() async {
    try {
      _windowsSendToEnabled = await _engine.platformBridge
          .isWindowsSendToInstalled();
    } catch (_) {
      _windowsSendToEnabled = false;
    }
  }

  Future<bool> setWindowsSendToEnabled(bool enabled) async {
    try {
      _windowsSendToEnabled = await _engine.platformBridge
          .setWindowsSendToEnabled(enabled);
    } catch (_) {
      _windowsSendToEnabled = false;
    }
    notifyListeners();
    return _windowsSendToEnabled;
  }

  /// Called on app launch to inspect Wi-Fi, Bluetooth, 5 GHz hardware, and permissions.
  Future<void> checkStartupRadiosAndPermissions() async {
    try {
      _radioStatus = await _hardwareGuard.checkRadiosAndPermissions();
    } catch (_) {
      return;
    }

    // Dynamically disable 5 GHz if hardware does not support it.
    if (!_radioStatus.supports5Ghz && _hotspotBand == HotspotBand.ghz5) {
      _hotspotBand = HotspotBand.ghz24;
      await _prefs?.setString(_kHotspotBand, _hotspotBand.name);
    }

    if (!_startupCheckDone) {
      _startupCheckDone = true;
      _needsWirelessApproval =
          !_radioStatus.wifiEnabled ||
          !_radioStatus.bluetoothEnabled ||
          !_radioStatus.permissionsGranted ||
          !_radioStatus.locationEnabled;
    }
    notifyListeners();
  }

  void dismissWirelessPrompt() {
    if (!_needsWirelessApproval) return;
    _needsWirelessApproval = false;
    notifyListeners();
  }

  Future<bool> grantWirelessApproval() async {
    _needsWirelessApproval = false;
    final ok = await _hardwareGuard.requestEnableRadiosAndPermissions(
      openSystemPanels: true,
    );
    _radioStatus = await _hardwareGuard.checkRadiosAndPermissions();
    if (!_radioStatus.supports5Ghz && _hotspotBand == HotspotBand.ghz5) {
      _hotspotBand = HotspotBand.ghz24;
    }
    notifyListeners();
    return ok;
  }

  Future<void> setHotspotBand(HotspotBand band) async {
    if (band == HotspotBand.ghz5 && !supports5Ghz) return;
    if (_hotspotBand == band) return;
    _hotspotBand = band;
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setString(
      _kHotspotBand,
      band.name,
    );
  }

  Future<void> setSaveLocation(String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty || trimmed == _saveLocation) return;
    _saveLocation = trimmed;
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setString(
      _kSaveLocation,
      trimmed,
    );
  }

  Future<void> setTrustedSendPolicy(SendPermissionPolicy policy) async {
    if (_trustedSendPolicy == policy) return;
    _trustedSendPolicy = policy;
    _syncTrustEngine();
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setString(
      _kTrustedSend,
      policy.name,
    );
  }

  Future<void> setUnknownSendPolicy(SendPermissionPolicy policy) async {
    if (_unknownSendPolicy == policy) return;
    _unknownSendPolicy = policy;
    _syncTrustEngine();
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setString(
      _kUnknownSend,
      policy.name,
    );
  }

  Future<void> setTrustedReceivePolicy(ReceivePermissionPolicy policy) async {
    if (_trustedReceivePolicy == policy) return;
    _trustedReceivePolicy = policy;
    _syncTrustEngine();
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setString(
      _kTrustedReceive,
      policy.name,
    );
  }

  Future<void> setUnknownReceivePolicy(ReceivePermissionPolicy policy) async {
    if (_unknownReceivePolicy == policy) return;
    _unknownReceivePolicy = policy;
    _syncTrustEngine();
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setString(
      _kUnknownReceive,
      policy.name,
    );
  }

  Future<void> setRememberPairedDevices(bool value) async {
    if (_rememberPairedDevices == value) return;
    _rememberPairedDevices = value;
    _syncTrustEngine();
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setBool(
      _kRememberDevices,
      value,
    );
  }

  Future<void> setRequireConfirmationForNewDevices(bool value) async {
    if (_requireConfirmationForNewDevices == value) return;
    _requireConfirmationForNewDevices = value;
    _syncTrustEngine();
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setBool(
      _kRequireConfirmNew,
      value,
    );
  }

  Future<void> setAutoOpenReceived(bool value) async {
    if (_autoOpenReceived == value) return;
    _autoOpenReceived = value;
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setBool(
      _kAutoOpen,
      value,
    );
  }

  Future<void> setCreateSenderSubfolders(bool value) async {
    if (_createSenderSubfolders == value) return;
    _createSenderSubfolders = value;
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setBool(
      _kSenderSubfolders,
      value,
    );
  }

  Future<void> setOverwriteDuplicates(bool value) async {
    if (_overwriteDuplicates == value) return;
    _overwriteDuplicates = value;
    notifyListeners();
    await (_prefs ??= await SharedPreferences.getInstance()).setBool(
      _kOverwriteDupes,
      value,
    );
  }

  /// Pins a verified peer by its Ed25519 public key and persists to disk.
  Future<void> savePinnedPeer({
    required String peerId,
    required String displayName,
    required DevicePlatform platform,
    required Uint8List publicKeyBytes,
    String? lastHostIp,
    int? tcpPort,
  }) async {
    if (!_rememberPairedDevices) return;
    final pinned = await _engine.trustedPeers.pinPeer(
      peerId: peerId,
      displayName: displayName,
      publicKeyBytes: publicKeyBytes,
    );
    _deviceIdToFingerprint[pinned.peerId] = pinned.fingerprint;
    if (lastHostIp != null && lastHostIp.isNotEmpty) {
      _deviceEndpoints[pinned.peerId] = (
        hostIp: lastHostIp,
        tcpPort: tcpPort ?? 48290,
      );
    }
    final ep = _deviceEndpoints[pinned.peerId];

    final idx = _savedDevices.indexWhere((d) => d.id == pinned.peerId);
    final device = PeerDevice(
      id: pinned.peerId,
      name: pinned.displayName,
      platform: platform,
      isTrusted: true,
      availability: DeviceAvailability.ready,
      statusSubtitle: ep != null
          ? 'Last IP ${ep.hostIp} \u2022 Ed25519 ${pinned.fingerprint.substring(0, 6)}...'
          : 'Ed25519 ${pinned.fingerprint.substring(0, 8)}...',
      lastHostIp: ep?.hostIp,
      lastTcpPort: ep?.tcpPort,
    );
    if (idx >= 0) {
      _savedDevices[idx] = device;
    } else {
      _savedDevices.add(device);
    }
    notifyListeners();
    await _persistSavedPeers();
  }

  /// Updates persisted last-known LAN endpoint for a saved/pinned peer.
  Future<void> updateSavedPeerEndpoint({
    required String peerIdOrFingerprint,
    required String hostIp,
    int tcpPort = 48290,
  }) async {
    final idx = _savedDevices.indexWhere(
      (d) =>
          d.id == peerIdOrFingerprint ||
          _deviceIdToFingerprint[d.id] == peerIdOrFingerprint,
    );
    if (idx < 0) return;
    final targetId = _savedDevices[idx].id;
    final existing = _deviceEndpoints[targetId];
    if (existing != null &&
        existing.hostIp == hostIp &&
        existing.tcpPort == tcpPort) {
      return;
    }
    _deviceEndpoints[targetId] = (hostIp: hostIp, tcpPort: tcpPort);
    final fp = _deviceIdToFingerprint[targetId] ?? targetId;
    _savedDevices[idx] = _savedDevices[idx].copyWith(
      lastHostIp: hostIp,
      lastTcpPort: tcpPort,
      statusSubtitle:
          'Last IP $hostIp \u2022 Ed25519 ${fp.substring(0, fp.length >= 6 ? 6 : fp.length)}...',
    );
    notifyListeners();
    await _persistSavedPeers();
  }

  Future<void> revokeDevice(String deviceId) async {
    final fp = _deviceIdToFingerprint.remove(deviceId);
    _deviceEndpoints.remove(deviceId);
    if (fp != null) {
      _engine.trustedPeers.revokeByFingerprint(fp);
    }
    _savedDevices.removeWhere((d) => d.id == deviceId);
    notifyListeners();
    await _persistSavedPeers();
  }

  void _syncTrustEngine() {
    _engine.trustEngine
      ..sendPolicyForTrusted = _trustedSendPolicy
      ..sendPolicyForUnknown = _unknownSendPolicy
      ..receivePolicyForTrusted = _trustedReceivePolicy
      ..receivePolicyForUnknown = _unknownReceivePolicy
      ..rememberPairedDevices = _rememberPairedDevices
      ..requireConfirmationForNewDevices = _requireConfirmationForNewDevices;
  }

  Future<void> _loadSavedPeers() async {
    final raw = _prefs!.getStringList(_kSavedPeers);
    if (raw == null) return;
    _savedDevices.clear();
    _deviceIdToFingerprint.clear();
    _deviceEndpoints.clear();
    for (final entry in raw) {
      try {
        final m = jsonDecode(entry) as Map<String, dynamic>;
        final pubBytes = base64Decode(m['pubKey'] as String);
        final peerId = m['id'] as String;
        final name = m['name'] as String;
        final lastHostIp = m['lastHostIp'] as String?;
        final tcpPort = m['tcpPort'] as int?;
        final platform = m['platform'] == DevicePlatform.windows.name
            ? DevicePlatform.windows
            : DevicePlatform.android;
        final pinned = await _engine.trustedPeers.pinPeer(
          peerId: peerId,
          displayName: name,
          publicKeyBytes: pubBytes,
        );
        _deviceIdToFingerprint[peerId] = pinned.fingerprint;
        if (lastHostIp != null && lastHostIp.isNotEmpty) {
          _deviceEndpoints[peerId] = (
            hostIp: lastHostIp,
            tcpPort: tcpPort ?? 48290,
          );
        }
        _savedDevices.add(
          PeerDevice(
            id: peerId,
            name: name,
            platform: platform,
            isTrusted: true,
            availability: DeviceAvailability.ready,
            statusSubtitle: lastHostIp != null && lastHostIp.isNotEmpty
                ? 'Last IP $lastHostIp \u2022 Ed25519 ${pinned.fingerprint.substring(0, 6)}...'
                : 'Ed25519 ${pinned.fingerprint.substring(0, 8)}...',
            lastHostIp: lastHostIp,
            lastTcpPort: tcpPort ?? 48290,
          ),
        );
      } catch (_) {}
    }
  }

  Future<void> _persistSavedPeers() async {
    _prefs ??= await SharedPreferences.getInstance();
    final encoded = <String>[];
    for (final dev in _savedDevices) {
      final fp = _deviceIdToFingerprint[dev.id];
      final pinned = fp == null
          ? null
          : _engine.trustedPeers.getByFingerprint(fp);
      if (pinned == null) continue;
      final ep = _deviceEndpoints[dev.id];
      encoded.add(
        jsonEncode(<String, dynamic>{
          'id': dev.id,
          'name': dev.name,
          'platform': dev.platform.name,
          'pubKey': base64Encode(pinned.publicKeyBytes),
          if (ep != null) 'lastHostIp': ep.hostIp,
          if (ep != null) 'tcpPort': ep.tcpPort,
        }),
      );
    }
    await _prefs!.setStringList(_kSavedPeers, encoded);
  }

  Future<String> _defaultSaveLocation() async {
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) {
        return p.join(downloads.path, 'NoCapSender');
      }
      final docs = await getApplicationDocumentsDirectory();
      return p.join(docs.path, 'NoCapSender');
    } catch (_) {
      return p.join(Directory.systemTemp.path, 'NoCapSender');
    }
  }

  static T _enumByName<T extends Enum>(
    List<T> values,
    String? name,
    T fallback,
  ) {
    if (name == null) return fallback;
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }
}
