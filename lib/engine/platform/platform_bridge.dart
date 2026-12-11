import 'dart:async';

import 'package:flutter/services.dart';

/// Hardware radio & permission snapshot returned by the native platform bridge.
class RadioStatus {
  const RadioStatus({
    required this.wifiEnabled,
    required this.bluetoothEnabled,
    required this.supports5Ghz,
    required this.permissionsGranted,
    this.firewallReady = true,
    this.locationEnabled = true,
  });

  final bool wifiEnabled;
  final bool bluetoothEnabled;
  final bool supports5Ghz;
  final bool permissionsGranted;
  final bool firewallReady;
  final bool locationEnabled;

  bool get isReady => wifiEnabled && permissionsGranted && locationEnabled;

  factory RadioStatus.fromMap(Map<Object?, Object?> map) {
    return RadioStatus(
      wifiEnabled: map['wifiEnabled'] as bool? ?? false,
      bluetoothEnabled: map['bluetoothEnabled'] as bool? ?? false,
      supports5Ghz: map['supports5Ghz'] as bool? ?? false,
      permissionsGranted: map['permissionsGranted'] as bool? ?? false,
      firewallReady: map['firewallReady'] as bool? ?? true,
      locationEnabled: map['locationEnabled'] as bool? ?? true,
    );
  }
}

/// Active local hotspot details returned by native Android/Windows hotspot hosts.
class HotspotInfo {
  const HotspotInfo({
    required this.ssid,
    required this.passphrase,
    required this.hostIp,
    required this.band,
  });

  final String ssid;
  final String passphrase;
  final String hostIp;
  final String band; // '5GHz' or '2.4GHz'

  factory HotspotInfo.fromMap(Map<Object?, Object?> map) {
    return HotspotInfo(
      ssid: map['ssid'] as String? ?? '',
      passphrase: map['passphrase'] as String? ?? '',
      hostIp: map['hostIp'] as String? ?? '192.168.49.1',
      band: map['band'] as String? ?? '2.4GHz',
    );
  }
}

/// BLE advertisement frame decoded from a nearby peer during on-demand discovery.
class BlePeerDiscoveryEvent {
  const BlePeerDiscoveryEvent({
    required this.address,
    required this.deviceName,
    required this.truncatedPubKeyHash,
    required this.supports5Ghz,
    required this.rssi,
  });

  final String address;
  final String deviceName;
  final Uint8List truncatedPubKeyHash;
  final bool supports5Ghz;
  final int rssi;

  factory BlePeerDiscoveryEvent.fromMap(Map<Object?, Object?> map) {
    final rawHash = map['truncatedPubKeyHash'];
    final hashBytes = rawHash is Uint8List
        ? rawHash
        : rawHash is List<Object?>
        ? Uint8List.fromList(rawHash.cast<int>())
        : Uint8List(0);
    return BlePeerDiscoveryEvent(
      address: map['address'] as String? ?? '',
      deviceName: map['deviceName'] as String? ?? 'Nearby Device',
      truncatedPubKeyHash: hashBytes,
      supports5Ghz: map['supports5Ghz'] as bool? ?? false,
      rssi: map['rssi'] as int? ?? -70,
    );
  }
}

/// Incoming files/text shared from OS file managers, galleries, or CLI args.
class SharedIncomingPayload {
  const SharedIncomingPayload({this.paths = const <String>[], this.text = ''});

  final List<String> paths;
  final String text;

  bool get isEmpty => paths.isEmpty && text.trim().isEmpty;

  factory SharedIncomingPayload.fromMap(Map<Object?, Object?> map) {
    final rawPaths = map['paths'];
    final paths = rawPaths is List<Object?>
        ? rawPaths.whereType<String>().where((p) => p.isNotEmpty).toList()
        : const <String>[];
    final text = map['text'] as String? ?? '';
    return SharedIncomingPayload(paths: paths, text: text);
  }
}

/// Clean interface over the native `com.nocapsender/platform` MethodChannel & EventChannel.
abstract interface class PlatformBridge {
  Future<RadioStatus> getRadioStatus();
  Future<bool> requestPermissionsAndRadios({bool openSystemPanels = true});

  Future<void> startBleAdvertising({
    required Uint8List truncatedPubKeyHash,
    required bool supports5Ghz,
  });
  Future<void> stopBleAdvertising();

  Future<void> startBleScanning();
  Future<void> stopBleScanning();
  Stream<BlePeerDiscoveryEvent> get bleDiscoveryEvents;

  Future<HotspotInfo?> startLocalHotspot({
    required bool prefer5Ghz,
    String? ssid,
    String? passphrase,
  });
  Future<void> stopLocalHotspot();

  Future<bool> connectToWifiHotspot({
    required String ssid,
    required String passphrase,
    bool bindLocalOnly = true,
  });
  Future<void> disconnectWifiHotspot();

  Future<bool> startWifiDirectGroup({required bool prefer5Ghz});
  Future<bool> connectWifiDirectPeer({required String peerAddress});
  Future<void> stopWifiDirect();

  Future<bool> ensureFirewallRule({required int port});

  /// Injects live keystrokes / text blocks into the active OS window (Windows SendInput).
  Future<void> injectKeystrokes({
    required String text,
    bool isFinalBlock = false,
  });

  /// Opens a received file or destination folder using the OS shell / chooser.
  Future<bool> openPath(String path);

  /// Acquires or releases Android Wi-Fi MulticastLock during LAN discovery.
  Future<void> setMulticastLock(bool enabled);

  /// Stream of QR payloads scanned from the native Android camera PlatformView.
  Stream<String> get qrScanEvents;

  /// Opens OS Location settings (needed on Android <= 12 for LocalOnlyHotspot/BLE).
  Future<bool> openLocationSettings();

  /// Opens OS Mobile Hotspot settings as manual fallback when programmatic AP is blocked.
  Future<bool> openMobileHotspotSettings();

  /// Binds process sockets strictly to active Wi-Fi/hotspot interface on Android.
  Future<bool> bindToLocalWifiNetwork(bool enable);

  /// Exports a received file via Android MediaStore Downloads (API 29+) or public Downloads.
  Future<String?> saveFileToDownloads({
    required String tempPath,
    required String fileName,
    String mimeType = 'application/octet-stream',
  });

  /// Returns any cold-start shared files/text sent to the app on launch (Android).
  Future<SharedIncomingPayload?> getInitialSharedPayload();

  /// Broadcast stream of incoming share intents while the app is running (Android).
  Stream<SharedIncomingPayload> get shareIntentEvents;

  /// Returns whether NoCapSender is registered in `%APPDATA%\Microsoft\Windows\SendTo`.
  Future<bool> isWindowsSendToInstalled();

  /// Creates or removes the `NoCapSender.lnk` shortcut in Windows SendTo menu.
  Future<bool> setWindowsSendToEnabled(bool enabled);
}

/// Production MethodChannel/EventChannel bridge (`com.nocapsender/platform`).
class MethodChannelPlatformBridge implements PlatformBridge {
  MethodChannelPlatformBridge({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ?? const MethodChannel('com.nocapsender/platform'),
       _eventChannel =
           eventChannel ??
           const EventChannel('com.nocapsender/platform_events');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  Stream<dynamic>? _rawEventStream;
  Stream<BlePeerDiscoveryEvent>? _cachedBleStream;
  Stream<SharedIncomingPayload>? _cachedShareStream;
  Stream<String>? _cachedQrScanStream;

  Stream<dynamic> get _rawEvents {
    _rawEventStream ??= _eventChannel.receiveBroadcastStream();
    return _rawEventStream!;
  }

  @override
  Future<RadioStatus> getRadioStatus() async {
    final res = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'getRadioStatus',
    );
    if (res == null) {
      return const RadioStatus(
        wifiEnabled: false,
        bluetoothEnabled: false,
        supports5Ghz: false,
        permissionsGranted: false,
      );
    }
    return RadioStatus.fromMap(res);
  }

  @override
  Future<bool> requestPermissionsAndRadios({
    bool openSystemPanels = true,
  }) async {
    final res = await _methodChannel.invokeMethod<bool>(
      'requestPermissionsAndRadios',
      <String, Object?>{'openSystemPanels': openSystemPanels},
    );
    return res ?? false;
  }

  @override
  Future<void> startBleAdvertising({
    required Uint8List truncatedPubKeyHash,
    required bool supports5Ghz,
  }) {
    return _methodChannel.invokeMethod<void>(
      'startBleAdvertising',
      <String, Object?>{
        'truncatedPubKeyHash': truncatedPubKeyHash,
        'supports5Ghz': supports5Ghz,
      },
    );
  }

  @override
  Future<void> stopBleAdvertising() =>
      _methodChannel.invokeMethod<void>('stopBleAdvertising');

  @override
  Future<void> startBleScanning() =>
      _methodChannel.invokeMethod<void>('startBleScanning');

  @override
  Future<void> stopBleScanning() =>
      _methodChannel.invokeMethod<void>('stopBleScanning');

  @override
  Stream<BlePeerDiscoveryEvent> get bleDiscoveryEvents {
    _cachedBleStream ??= _rawEvents
        .where((event) {
          return event is Map && event['type'] == 'blePeerFound';
        })
        .map(
          (event) =>
              BlePeerDiscoveryEvent.fromMap(event as Map<Object?, Object?>),
        );
    return _cachedBleStream!;
  }

  @override
  Future<HotspotInfo?> startLocalHotspot({
    required bool prefer5Ghz,
    String? ssid,
    String? passphrase,
  }) async {
    final res = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'startLocalHotspot',
      <String, Object?>{
        'prefer5Ghz': prefer5Ghz,
        'ssid': ?ssid,
        'passphrase': ?passphrase,
      },
    );
    return res == null ? null : HotspotInfo.fromMap(res);
  }

  @override
  Future<void> stopLocalHotspot() =>
      _methodChannel.invokeMethod<void>('stopLocalHotspot');

  @override
  Future<bool> connectToWifiHotspot({
    required String ssid,
    required String passphrase,
    bool bindLocalOnly = true,
  }) async {
    final res = await _methodChannel.invokeMethod<bool>(
      'connectToWifiHotspot',
      <String, Object?>{
        'ssid': ssid,
        'passphrase': passphrase,
        'bindLocalOnly': bindLocalOnly,
      },
    );
    return res ?? false;
  }

  @override
  Future<void> disconnectWifiHotspot() =>
      _methodChannel.invokeMethod<void>('disconnectWifiHotspot');

  @override
  Future<bool> startWifiDirectGroup({required bool prefer5Ghz}) async {
    final res = await _methodChannel.invokeMethod<bool>(
      'startWifiDirectGroup',
      <String, Object?>{'prefer5Ghz': prefer5Ghz},
    );
    return res ?? false;
  }

  @override
  Future<bool> connectWifiDirectPeer({required String peerAddress}) async {
    final res = await _methodChannel.invokeMethod<bool>(
      'connectWifiDirectPeer',
      <String, Object?>{'peerAddress': peerAddress},
    );
    return res ?? false;
  }

  @override
  Future<void> stopWifiDirect() =>
      _methodChannel.invokeMethod<void>('stopWifiDirect');

  @override
  Future<bool> ensureFirewallRule({required int port}) async {
    final res = await _methodChannel.invokeMethod<bool>(
      'ensureFirewallRule',
      <String, Object?>{'port': port},
    );
    return res ?? true;
  }

  @override
  Future<void> injectKeystrokes({
    required String text,
    bool isFinalBlock = false,
  }) {
    return _methodChannel.invokeMethod<void>(
      'injectKeystrokes',
      <String, Object?>{'text': text, 'isFinalBlock': isFinalBlock},
    );
  }

  @override
  Future<bool> openPath(String path) async {
    final res = await _methodChannel.invokeMethod<bool>(
      'openPath',
      <String, Object?>{'path': path},
    );
    return res ?? false;
  }

  @override
  Future<void> setMulticastLock(bool enabled) async {
    try {
      await _methodChannel.invokeMethod<void>(
        'setMulticastLock',
        <String, Object?>{'enabled': enabled},
      );
    } catch (_) {}
  }

  @override
  Stream<String> get qrScanEvents {
    _cachedQrScanStream ??= _rawEvents
        .where((event) => event is Map && event['type'] == 'qrScanned')
        .map((event) => (event as Map<Object?, Object?>)['code'])
        .where((code) => code is String && code.isNotEmpty)
        .cast<String>();
    return _cachedQrScanStream!;
  }

  @override
  Future<bool> openLocationSettings() async {
    try {
      final res = await _methodChannel.invokeMethod<bool>(
        'openLocationSettings',
      );
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openMobileHotspotSettings() async {
    try {
      final res = await _methodChannel.invokeMethod<bool>(
        'openMobileHotspotSettings',
      );
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> bindToLocalWifiNetwork(bool enable) async {
    try {
      final res = await _methodChannel.invokeMethod<bool>(
        'bindToLocalWifiNetwork',
        <String, Object?>{'enable': enable},
      );
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> saveFileToDownloads({
    required String tempPath,
    required String fileName,
    String mimeType = 'application/octet-stream',
  }) async {
    try {
      return await _methodChannel.invokeMethod<String>(
        'saveFileToDownloads',
        <String, Object?>{
          'tempPath': tempPath,
          'fileName': fileName,
          'mimeType': mimeType,
        },
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<SharedIncomingPayload?> getInitialSharedPayload() async {
    final res = await _methodChannel.invokeMethod<Map<Object?, Object?>>(
      'getInitialSharedPayload',
    );
    if (res == null) return null;
    final payload = SharedIncomingPayload.fromMap(res);
    return payload.isEmpty ? null : payload;
  }

  @override
  Stream<SharedIncomingPayload> get shareIntentEvents {
    _cachedShareStream ??= _rawEvents
        .where((event) => event is Map && event['type'] == 'shareIntent')
        .map(
          (event) =>
              SharedIncomingPayload.fromMap(event as Map<Object?, Object?>),
        )
        .where((payload) => !payload.isEmpty);
    return _cachedShareStream!;
  }

  @override
  Future<bool> isWindowsSendToInstalled() async {
    final res = await _methodChannel.invokeMethod<bool>(
      'isWindowsSendToInstalled',
    );
    return res ?? false;
  }

  @override
  Future<bool> setWindowsSendToEnabled(bool enabled) async {
    final res = await _methodChannel.invokeMethod<bool>(
      'setWindowsSendToEnabled',
      <String, Object?>{'enabled': enabled},
    );
    return res ?? false;
  }
}

/// Test double for headless unit/integration tests without native platform channels.
class MockPlatformBridge implements PlatformBridge {
  MockPlatformBridge({
    this.radioStatus = const RadioStatus(
      wifiEnabled: true,
      bluetoothEnabled: true,
      supports5Ghz: true,
      permissionsGranted: true,
      firewallReady: true,
    ),
    this.wifiDirectSucceeds = false,
    this.hotspotSucceeds = true,
    this.connectSucceeds = true,
  });

  RadioStatus radioStatus;
  bool wifiDirectSucceeds;
  bool hotspotSucceeds;
  bool connectSucceeds;

  final StreamController<BlePeerDiscoveryEvent> _bleController =
      StreamController<BlePeerDiscoveryEvent>.broadcast();
  final StreamController<SharedIncomingPayload> _shareController =
      StreamController<SharedIncomingPayload>.broadcast();
  final StreamController<String> _qrScanController =
      StreamController<String>.broadcast();
  final List<String> injectedTexts = <String>[];
  final List<String> openedPaths = <String>[];
  bool isBleAdvertising = false;
  bool isBleScanning = false;
  bool isMulticastLocked = false;
  bool isWifiNetworkBound = false;
  bool locationSettingsOpened = false;
  bool hotspotSettingsOpened = false;
  final List<String> downloadedFiles = <String>[];
  HotspotInfo? activeHotspot;
  SharedIncomingPayload? initialSharedPayload;
  bool windowsSendToEnabled = false;

  void emitBlePeer(BlePeerDiscoveryEvent event) => _bleController.add(event);

  void emitShareIntent(SharedIncomingPayload payload) =>
      _shareController.add(payload);

  void emitQrScanned(String code) => _qrScanController.add(code);

  @override
  Future<RadioStatus> getRadioStatus() async => radioStatus;

  @override
  Future<bool> requestPermissionsAndRadios({
    bool openSystemPanels = true,
  }) async => radioStatus.permissionsGranted;

  @override
  Future<void> startBleAdvertising({
    required Uint8List truncatedPubKeyHash,
    required bool supports5Ghz,
  }) async {
    isBleAdvertising = true;
  }

  @override
  Future<void> stopBleAdvertising() async {
    isBleAdvertising = false;
  }

  @override
  Future<void> startBleScanning() async {
    isBleScanning = true;
  }

  @override
  Future<void> stopBleScanning() async {
    isBleScanning = false;
  }

  @override
  Stream<BlePeerDiscoveryEvent> get bleDiscoveryEvents => _bleController.stream;

  @override
  Future<HotspotInfo?> startLocalHotspot({
    required bool prefer5Ghz,
    String? ssid,
    String? passphrase,
  }) async {
    if (!hotspotSucceeds) return null;
    activeHotspot = HotspotInfo(
      ssid: ssid ?? 'DIRECT-NoCap-Test',
      passphrase: passphrase ?? 'Passphrase1234567890abcd',
      hostIp: '127.0.0.1',
      band: prefer5Ghz && radioStatus.supports5Ghz ? '5GHz' : '2.4GHz',
    );
    return activeHotspot;
  }

  @override
  Future<void> stopLocalHotspot() async {
    activeHotspot = null;
  }

  @override
  Future<bool> connectToWifiHotspot({
    required String ssid,
    required String passphrase,
    bool bindLocalOnly = true,
  }) async => connectSucceeds;

  @override
  Future<void> disconnectWifiHotspot() async {}

  @override
  Future<bool> startWifiDirectGroup({required bool prefer5Ghz}) async =>
      wifiDirectSucceeds;

  @override
  Future<bool> connectWifiDirectPeer({required String peerAddress}) async =>
      wifiDirectSucceeds;

  @override
  Future<void> stopWifiDirect() async {}

  @override
  Future<bool> ensureFirewallRule({required int port}) async =>
      radioStatus.firewallReady;

  @override
  Future<void> injectKeystrokes({
    required String text,
    bool isFinalBlock = false,
  }) async {
    injectedTexts.add(text);
  }

  @override
  Future<bool> openPath(String path) async {
    openedPaths.add(path);
    return true;
  }

  @override
  Future<void> setMulticastLock(bool enabled) async {
    isMulticastLocked = enabled;
  }

  @override
  Stream<String> get qrScanEvents => _qrScanController.stream;

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsOpened = true;
    return true;
  }

  @override
  Future<bool> openMobileHotspotSettings() async {
    hotspotSettingsOpened = true;
    return true;
  }

  @override
  Future<bool> bindToLocalWifiNetwork(bool enable) async {
    isWifiNetworkBound = enable;
    return true;
  }

  @override
  Future<String?> saveFileToDownloads({
    required String tempPath,
    required String fileName,
    String mimeType = 'application/octet-stream',
  }) async {
    downloadedFiles.add(fileName);
    return tempPath;
  }

  @override
  Future<SharedIncomingPayload?> getInitialSharedPayload() async {
    final payload = initialSharedPayload;
    initialSharedPayload = null;
    if (payload == null || payload.isEmpty) return null;
    return payload;
  }

  @override
  Stream<SharedIncomingPayload> get shareIntentEvents =>
      _shareController.stream;

  @override
  Future<bool> isWindowsSendToInstalled() async => windowsSendToEnabled;

  @override
  Future<bool> setWindowsSendToEnabled(bool enabled) async {
    windowsSendToEnabled = enabled;
    return windowsSendToEnabled;
  }

  Future<void> dispose() async {
    await _bleController.close();
    await _shareController.close();
    await _qrScanController.close();
  }
}
