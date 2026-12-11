import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/engine/connection/connection_manager.dart';
import 'package:nocapsender/engine/discovery/discovery_engine.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';

/// Device-agnostic controller for TextScreen streaming live keystrokes and
/// text blocks over verified ChaCha20-Poly1305 sessions to any peer device.
class TextController extends ChangeNotifier {
  TextController({required this._engine, required this._settings}) {
    _peersSub = _engine.discovery.peersStream.listen(_onPeersUpdated);
    _incomingTextSub = _engine.textBridge.receivedEventsStream.listen(
      _onIncomingTextEvent,
    );
  }

  final NoCapSenderEngine _engine;
  final SettingsController _settings;

  StreamSubscription<List<DiscoveredPeer>>? _peersSub;
  StreamSubscription<({String text, bool isFinalBlock})>? _incomingTextSub;
  final Map<String, DiscoveredPeer> _discoveredPeers =
      <String, DiscoveredPeer>{};

  VerifiedSession? _session;
  PeerDevice? _connectedPeer;
  String _text = '';
  String _incomingText = '';
  bool _isConnecting = false;
  bool _activeOnPage = false;

  PeerDevice? get connectedPeer => _connectedPeer;
  PeerDevice? get connectedPc => _connectedPeer;
  bool get isConnected => _session != null && !_session!.isClosed;
  bool get isConnecting => _isConnecting;
  String get text => _text;
  String get incomingText => _incomingText;
  int get characterCount => _text.length;
  List<PeerDevice> get discoveredPeers => _discoveredPeers.values
      .map(
        (p) => PeerDevice(
          id: p.fingerprint ?? p.deviceId,
          name: p.name,
          platform: p.platform,
          availability: p.isOnSameNetwork
              ? DeviceAvailability.sameNetwork
              : DeviceAvailability.ready,
          statusSubtitle: p.hostIp ?? 'Nearby device',
        ),
      )
      .toList(growable: false);
  List<PeerDevice> get discoveredWindowsPcs => discoveredPeers;

  Future<void> onEnterTextPage() async {
    if (_activeOnPage) return;
    _activeOnPage = true;
    if (!isConnected) {
      final port =
          _engine.connectionManager.listeningPort ??
          await _engine.connectionManager.startServer();
      await _engine.discovery.startDiscovery(
        tcpPort: port,
        supports5Ghz: _settings.supports5Ghz,
      );
    }
    notifyListeners();
  }

  Future<void> onLeaveTextPage() async {
    if (!_activeOnPage) return;
    _activeOnPage = false;
    await _engine.discovery.stopDiscovery();
    notifyListeners();
  }

  Future<bool> connectToPeer(String peerId) async {
    final peer = _discoveredPeers[peerId];
    if (peer == null) return false;
    _isConnecting = true;
    notifyListeners();
    try {
      final session = await _engine.connectionManager.connectToPeer(
        peer,
        preferredBand: _settings.hotspotBand,
      );
      _session = session;
      _connectedPeer = PeerDevice(
        id: session.peerId,
        name: peer.name,
        platform: peer.platform,
        availability: DeviceAvailability.connected,
        statusSubtitle: 'Encrypted ChaCha20-Poly1305 link',
      );
      await _engine.discovery.stopDiscovery(releaseWifiBinding: false);
      _isConnecting = false;
      notifyListeners();
      return true;
    } catch (_) {
      _isConnecting = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> connectToWindowsPeer(String peerId) => connectToPeer(peerId);

  Future<bool> connectViaQrString(String rawQr) async {
    _isConnecting = true;
    notifyListeners();
    try {
      final payload = await _engine.qrPairing.parseAndConnectHotspot(rawQr);
      final session = await _engine.connectionManager.connectViaQrPayload(
        payload,
      );
      _session = session;
      _connectedPeer = PeerDevice(
        id: session.peerId,
        name: payload.ssid,
        platform: DevicePlatform.android,
        availability: DeviceAvailability.connected,
        statusSubtitle: 'QR Verified \u2022 ${payload.band}',
      );
      await _engine.discovery.stopDiscovery(releaseWifiBinding: false);
      _isConnecting = false;
      notifyListeners();
      return true;
    } catch (_) {
      _isConnecting = false;
      notifyListeners();
      return false;
    }
  }

  /// Streams incremental live keystrokes (or backspace `\b`) when connected.
  Future<void> onTextChanged(String newValue) async {
    final prev = _text;
    _text = newValue;
    notifyListeners();

    final session = _session;
    if (session == null || session.isClosed) return;

    if (newValue.length > prev.length && newValue.startsWith(prev)) {
      final delta = newValue.substring(prev.length);
      await _engine.textBridge.sendLiveKeystroke(session, delta);
    } else if (newValue.length < prev.length && prev.startsWith(newValue)) {
      final deletedCount = prev.length - newValue.length;
      await _engine.textBridge.sendLiveKeystroke(session, '\b' * deletedCount);
    }
  }

  void clearText() {
    _text = '';
    notifyListeners();
  }

  void setSharedText(String value) {
    if (_text == value) return;
    _text = value;
    notifyListeners();
  }

  Future<bool> sendTextBlock() async {
    final session = _session;
    if (_text.trim().isEmpty || session == null || session.isClosed) {
      return false;
    }
    await _engine.textBridge.sendBlockText(session, _text);
    _text = '';
    notifyListeners();
    return true;
  }

  void _onPeersUpdated(List<DiscoveredPeer> peers) {
    _discoveredPeers.clear();
    for (final peer in peers) {
      _discoveredPeers[peer.fingerprint ?? peer.deviceId] = peer;
    }
    notifyListeners();
  }

  void _onIncomingTextEvent(({String text, bool isFinalBlock}) event) {
    if (event.isFinalBlock) {
      _incomingText = event.text;
      if (defaultTargetPlatform != TargetPlatform.windows) {
        unawaited(Clipboard.setData(ClipboardData(text: event.text)));
      }
    } else if (event.text == '\b') {
      if (_incomingText.isNotEmpty) {
        _incomingText = _incomingText.substring(0, _incomingText.length - 1);
      }
    } else {
      _incomingText += event.text;
    }
    notifyListeners();
  }

  void clearIncomingText() {
    _incomingText = '';
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_peersSub?.cancel());
    unawaited(_incomingTextSub?.cancel());
    super.dispose();
  }
}
