import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';

/// Peer discovered over LAN UDP multicast/mDNS or BLE advertisement.
class DiscoveredPeer {
  const DiscoveredPeer({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.supports5Ghz,
    required this.discoveredViaBle,
    this.hostIp,
    this.tcpPort,
    this.publicKeyBytes,
    this.fingerprint,
    this.bleAddress,
    this.truncatedPubKeyHash,
    this.p2pAddress,
  });

  final String deviceId;
  final String name;
  final DevicePlatform platform;
  final bool supports5Ghz;
  final bool discoveredViaBle;
  final String? hostIp;
  final int? tcpPort;
  final Uint8List? publicKeyBytes;
  final String? fingerprint;
  final String? bleAddress;
  final Uint8List? truncatedPubKeyHash;
  final String? p2pAddress;

  bool get isOnSameNetwork => hostIp != null && tcpPort != null;
}

/// Emitted immediately when a peer responds on the same local Wi-Fi or hotspot subnet.
class SameNetworkPeerFound {
  const SameNetworkPeerFound(this.peer);
  final DiscoveredPeer peer;
}

/// On-demand LAN multicast + BLE discovery engine.
///
/// Scanning runs ONLY while explicitly started (Send/Receive/Text) and stops
/// immediately on disconnect, navigation exit, or verified link establishment.
class DiscoveryEngine {
  DiscoveryEngine({
    required this._identityStore,
    required this._platformBridge,
    this.deviceId = 'local-device',
    this.deviceName = 'NoCapSender',
    this.localPlatform = DevicePlatform.windows,
    this.multicastGroup = '239.255.77.77',
    this.discoveryPort = 48291,
    this.enableLanSocket = true,
  });

  final IdentityKeyStore _identityStore;
  final PlatformBridge _platformBridge;
  final String deviceId;
  final String deviceName;
  final DevicePlatform localPlatform;
  final String multicastGroup;
  final int discoveryPort;
  final bool enableLanSocket;

  final StreamController<List<DiscoveredPeer>> _peersController =
      StreamController<List<DiscoveredPeer>>.broadcast();
  final StreamController<SameNetworkPeerFound> _sameNetworkController =
      StreamController<SameNetworkPeerFound>.broadcast();

  final Map<String, DiscoveredPeer> _peers = <String, DiscoveredPeer>{};
  RawDatagramSocket? _udpSocket;
  Timer? _announceTimer;
  StreamSubscription<BlePeerDiscoveryEvent>? _bleSub;
  bool _isScanning = false;
  int _advertisedTcpPort = 48290;
  bool _supports5Ghz = true;

  bool get isScanning => _isScanning;
  List<DiscoveredPeer> get currentPeers =>
      List<DiscoveredPeer>.unmodifiable(_peers.values);

  Stream<List<DiscoveredPeer>> get peersStream => _peersController.stream;
  Stream<SameNetworkPeerFound> get sameNetworkPeerFoundStream =>
      _sameNetworkController.stream;

  /// Starts on-demand LAN multicast + BLE scanning and advertising.
  Future<void> startDiscovery({
    required int tcpPort,
    required bool supports5Ghz,
    bool enableUdpSocket = true,
  }) async {
    if (_isScanning) return;
    _isScanning = true;
    _advertisedTcpPort = tcpPort;
    _supports5Ghz = supports5Ghz;
    _peers.clear();

    // 1. Start BLE beacon & scanner via native platform bridge.
    final bleTag = await IdentityKeyStore.computeTruncatedBleTag(
      _identityStore.publicKey.bytes,
    );
    await _platformBridge.startBleAdvertising(
      truncatedPubKeyHash: bleTag,
      supports5Ghz: supports5Ghz,
    );
    await _platformBridge.startBleScanning();
    _bleSub = _platformBridge.bleDiscoveryEvents.listen(_onBlePeerEvent);

    // 2. Start local-only UDP multicast LAN discovery socket.
    if (enableUdpSocket && enableLanSocket) {
      await _bindAndStartLanDiscovery();
    }
  }

  /// Stops all BLE advertising/scanning and UDP multicast discovery immediately.
  Future<void> stopDiscovery() async {
    if (!_isScanning) return;
    _isScanning = false;

    _announceTimer?.cancel();
    _announceTimer = null;

    await _bleSub?.cancel();
    _bleSub = null;

    _udpSocket?.close();
    _udpSocket = null;

    await _platformBridge.stopBleAdvertising();
    await _platformBridge.stopBleScanning();
  }

  Future<void> _bindAndStartLanDiscovery() async {
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
      socket.broadcastEnabled = true;
      try {
        socket.joinMulticast(InternetAddress(multicastGroup));
      } catch (_) {
        // Fallback to subnet broadcast if multicast join is unsupported on adapter.
      }
      _udpSocket = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        unawaited(
          handleIncomingLanPacket(
            datagram.data,
            senderIp: datagram.address.address,
          ),
        );
      });

      await broadcastPresenceOnce();
      _announceTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(broadcastPresenceOnce()),
      );
    } catch (_) {
      // Headless/restricted environments continue gracefully with BLE or manual QR.
    }
  }

  /// Builds a signed LAN discovery announcement packet.
  Future<Uint8List> buildSignedAnnouncementPacket() async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final pubKeyB64 = base64Encode(_identityStore.publicKey.bytes);
    final payload = <String, dynamic>{
      'deviceId': deviceId,
      'name': deviceName,
      'platform': localPlatform.name,
      'tcpPort': _advertisedTcpPort,
      'supports5Ghz': _supports5Ghz,
      'pubKey': pubKeyB64,
      'ts': ts,
    };
    final canonical = utf8.encode(
      '$deviceId|$deviceName|${localPlatform.name}|$_advertisedTcpPort|$_supports5Ghz|$pubKeyB64|$ts',
    );
    final sig = await _identityStore.sign(canonical);
    payload['sig'] = base64Encode(sig.bytes);
    return Uint8List.fromList(utf8.encode(jsonEncode(payload)));
  }

  Future<void> broadcastPresenceOnce() async {
    final socket = _udpSocket;
    if (socket == null || !_isScanning) return;
    final packet = await buildSignedAnnouncementPacket();
    try {
      socket.send(packet, InternetAddress(multicastGroup), discoveryPort);
    } catch (_) {}
  }

  /// Validates and ingests an incoming signed LAN discovery packet.
  Future<DiscoveredPeer?> handleIncomingLanPacket(
    Uint8List rawBytes, {
    required String senderIp,
  }) async {
    try {
      final decoded = jsonDecode(utf8.decode(rawBytes)) as Map<String, dynamic>;
      final peerDeviceId = decoded['deviceId'] as String;
      final peerName = decoded['name'] as String;
      final platformName = decoded['platform'] as String;
      final tcpPort = decoded['tcpPort'] as int;
      final supports5Ghz = decoded['supports5Ghz'] as bool;
      final pubKeyB64 = decoded['pubKey'] as String;
      final ts = decoded['ts'] as int;
      final sigB64 = decoded['sig'] as String;

      final pubKeyBytes = base64Decode(pubKeyB64);
      final sigBytes = base64Decode(sigB64);

      if (pubKeyBytes.length == 32 &&
          _identityStore.publicKey.bytes.length == 32) {
        final selfFp = _identityStore.fingerprint;
        final peerFp = await IdentityKeyStore.computeFingerprint(pubKeyBytes);
        if (peerFp == selfFp) return null; // Ignore self announcements.
      }

      final canonical = utf8.encode(
        '$peerDeviceId|$peerName|$platformName|$tcpPort|$supports5Ghz|$pubKeyB64|$ts',
      );
      final valid = await _identityStore.verify(
        message: canonical,
        signatureBytes: sigBytes,
        remotePublicKeyBytes: pubKeyBytes,
      );
      if (!valid) return null;

      final fp = await IdentityKeyStore.computeFingerprint(pubKeyBytes);
      final platform = platformName == DevicePlatform.windows.name
          ? DevicePlatform.windows
          : DevicePlatform.android;

      final isNewLanPeer = !(_peers[fp]?.isOnSameNetwork ?? false);
      final peer = DiscoveredPeer(
        deviceId: peerDeviceId,
        name: peerName,
        platform: platform,
        supports5Ghz: supports5Ghz,
        discoveredViaBle: false,
        hostIp: senderIp,
        tcpPort: tcpPort,
        publicKeyBytes: Uint8List.fromList(pubKeyBytes),
        fingerprint: fp,
      );
      _peers[fp] = peer;
      _peersController.add(currentPeers);

      if (isNewLanPeer) {
        _sameNetworkController.add(SameNetworkPeerFound(peer));
      }
      return peer;
    } catch (_) {
      return null;
    }
  }

  void _onBlePeerEvent(BlePeerDiscoveryEvent event) {
    final key = 'ble:${event.address}';
    final existing = _peers[key];
    _peers[key] = DiscoveredPeer(
      deviceId: existing?.deviceId ?? key,
      name: event.deviceName,
      platform: DevicePlatform.android,
      supports5Ghz: event.supports5Ghz,
      discoveredViaBle: true,
      bleAddress: event.address,
      truncatedPubKeyHash: event.truncatedPubKeyHash,
      hostIp: existing?.hostIp,
      tcpPort: existing?.tcpPort,
      publicKeyBytes: existing?.publicKeyBytes,
      fingerprint: existing?.fingerprint,
    );
    _peersController.add(currentPeers);
  }

  /// Checks local interfaces and returns non-loopback IPv4 Wi-Fi/LAN addresses.
  static Future<List<InternetAddress>> getLocalWifiAddresses() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final result = <InternetAddress>[];
    for (final iface in interfaces) {
      final lower = iface.name.toLowerCase();
      // Exclude cellular/mobile data interfaces on Android (rmnet/ccmni/pdp).
      if (lower.contains('rmnet') ||
          lower.contains('ccmni') ||
          lower.contains('pdp')) {
        continue;
      }
      result.addAll(iface.addresses);
    }
    return result;
  }

  Future<void> dispose() async {
    await stopDiscovery();
    await _peersController.close();
    await _sameNetworkController.close();
  }
}
