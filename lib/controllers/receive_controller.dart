import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nocapsender/controllers/history_controller.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/domain/models/transfer_model.dart';
import 'package:nocapsender/engine/connection/connection_manager.dart';
import 'package:nocapsender/engine/discovery/discovery_engine.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';
import 'package:nocapsender/engine/pairing/qr_pairing_service.dart';
import 'package:nocapsender/engine/transfer/transfer_engine.dart';
import 'package:path/path.dart' as p;

/// Wired controller for ReceiveScreen backed by DiscoveryEngine, QrPairingService,
/// TrustAndPermissionEngine, and TransferEngine.
class ReceiveController extends ChangeNotifier {
  ReceiveController({
    required this._engine,
    required this._settings,
    required this._history,
  }) {
    _peersSub = _engine.discovery.peersStream.listen(_onPeersUpdated);
    _requestSub = _engine.transferEngine.incomingRequestStream.listen(
      _onIncomingRequest,
    );
    _progressSub = _engine.transferEngine.progressStream.listen(_onProgress);
  }

  final NoCapSenderEngine _engine;
  final SettingsController _settings;
  final HistoryController _history;

  final List<PeerDevice> _nearbyDevices = <PeerDevice>[];
  final Map<String, VerifiedSession> _verifiedSessions =
      <String, VerifiedSession>{};
  final List<StreamSubscription<dynamic>> _sessionSubs =
      <StreamSubscription<dynamic>>[];

  StreamSubscription<List<DiscoveredPeer>>? _peersSub;
  StreamSubscription<IncomingTransferRequest>? _requestSub;
  StreamSubscription<TransferProgressSnapshot>? _progressSub;

  bool _isVisible = false;
  bool _activeOnPage = false;
  ActiveTransfer? _incomingTransfer;
  IncomingTransferRequest? _pendingRequest;
  List<File> _lastSavedFiles = const <File>[];
  List<String> _localIps = const <String>[];
  String? _activeTxId;

  bool get isVisible => _isVisible;
  bool get isScanning => _engine.discovery.isScanning;
  List<PeerDevice> get nearbyDevices =>
      List<PeerDevice>.unmodifiable(_nearbyDevices);
  List<String> get localIps => List<String>.unmodifiable(_localIps);
  ActiveTransfer? get incomingTransfer => _incomingTransfer;
  IncomingTransferRequest? get pendingRequest => _pendingRequest;
  List<File> get lastSavedFiles => List<File>.unmodifiable(_lastSavedFiles);

  /// Activates local TCP listener, device visibility, and on-demand discovery.
  Future<void> onEnterReceivePage() async {
    if (_activeOnPage) return;
    _activeOnPage = true;
    _isVisible = true;

    final port = await _engine.connectionManager.startServer(
      onVerifiedSession: _attachSessionHandlers,
    );
    await _engine.discovery.startDiscovery(
      tcpPort: port,
      supports5Ghz: _settings.supports5Ghz,
    );
    await _refreshLocalIps();
    notifyListeners();
  }

  Future<void> _refreshLocalIps() async {
    try {
      final addrs = await DiscoveryEngine.getLocalWifiAddresses();
      _localIps = addrs.map((a) => a.address).toList(growable: false);
    } catch (_) {
      _localIps = const <String>[];
    }
  }

  Future<void> onLeaveReceivePage() async {
    if (!_activeOnPage) return;
    _activeOnPage = false;
    _isVisible = false;
    await _engine.discovery.stopDiscovery();
    notifyListeners();
  }

  Future<void> toggleVisibility() async {
    if (_isVisible) {
      _isVisible = false;
      await _engine.discovery.stopDiscovery();
    } else {
      _isVisible = true;
      final port = await _engine.connectionManager.startServer(
        onVerifiedSession: _attachSessionHandlers,
      );
      await _engine.discovery.startDiscovery(
        tcpPort: port,
        supports5Ghz: _settings.supports5Ghz,
      );
    }
    notifyListeners();
  }

  Future<void> refreshNearbyDevices() async {
    if (!_engine.discovery.isScanning) {
      final port = await _engine.connectionManager.startServer(
        onVerifiedSession: _attachSessionHandlers,
      );
      await _engine.discovery.startDiscovery(
        tcpPort: port,
        supports5Ghz: _settings.supports5Ghz,
      );
    } else {
      await _engine.discovery.broadcastPresenceOnce(includeSubnetSweep: true);
    }
    await _refreshLocalIps();
    notifyListeners();
  }

  Future<QrPairingPayload> createShowQrSession() async {
    final port = await _engine.connectionManager.startServer(
      onVerifiedSession: _attachSessionHandlers,
    );
    return _engine.qrPairing.createHotspotQrSession(
      tcpPort: port,
      prefer5Ghz:
          _settings.hotspotBand != HotspotBand.ghz24 && _settings.supports5Ghz,
    );
  }

  Future<bool> connectViaQrString(String rawQr) async {
    try {
      final payload = await _engine.qrPairing.parseAndConnectHotspot(rawQr);
      final session = await _engine.connectionManager.connectViaQrPayload(
        payload,
      );
      _attachSessionHandlers(session);
      await _engine.discovery.stopDiscovery();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Responds to an incoming transfer approval prompt, optionally pinning the Ed25519 key.
  Future<void> respondToIncomingRequest({
    required bool accept,
    required bool trustDevice,
  }) async {
    final req = _pendingRequest;
    if (req == null) return;
    _pendingRequest = null;

    if (accept && trustDevice) {
      final session = _verifiedSessions[req.peerId];
      if (session != null) {
        final discoveredPlatform = _engine.discovery.currentPeers
            .where((p) => (p.fingerprint ?? p.deviceId) == req.peerId)
            .map((p) => p.platform)
            .firstOrNull;
        await _settings.savePinnedPeer(
          peerId: req.peerId,
          displayName: req.peerName,
          platform: discoveredPlatform ?? DevicePlatform.android,
          publicKeyBytes: session.keys.remotePublicKeyBytes,
        );
      }
    }

    if (accept) {
      _activeTxId = req.transferId;
      _incomingTransfer = ActiveTransfer(
        id: req.transferId,
        direction: TransferDirection.incoming,
        peerName: req.peerName,
        fileCount: req.files.length,
        totalBytes: req.totalBytes,
        transferredBytes: 0,
        speedMBps: 0,
        etaSeconds: 0,
        status: TransferStatus.inProgress,
      );
      req.approve();
    } else {
      req.reject();
      _incomingTransfer = null;
    }
    notifyListeners();
  }

  void cancelActiveTransfer() {
    final txId = _activeTxId;
    if (txId != null) {
      _engine.transferEngine.cancelTransfer(txId);
    }
    _incomingTransfer = null;
    _activeTxId = null;
    notifyListeners();
  }

  void dismissCompletedTransfer() {
    _incomingTransfer = null;
    _activeTxId = null;
    notifyListeners();
  }

  Future<void> openReceivedFile(File file) =>
      _engine.platformBridge.openPath(file.path);

  Future<void> openSaveFolder() =>
      _engine.platformBridge.openPath(_settings.saveLocation);

  void _attachSessionHandlers(VerifiedSession session) {
    _verifiedSessions[session.peerId] = session;
    final saveDir = _settings.createSenderSubfolders
        ? p.join(_settings.saveLocation, session.peerName)
        : _settings.saveLocation;

    _sessionSubs.add(
      _engine.transferEngine.attachReceiver(
        session: session,
        saveDirectory: saveDir,
        overwriteDuplicates: _settings.overwriteDuplicates,
      ),
    );
    _sessionSubs.add(_engine.textBridge.attachReceiver(session));
  }

  void _onIncomingRequest(IncomingTransferRequest req) {
    _pendingRequest = req;
    _activeTxId = req.transferId;
    _incomingTransfer = ActiveTransfer(
      id: req.transferId,
      direction: TransferDirection.incoming,
      peerName: req.peerName,
      fileCount: req.files.length,
      totalBytes: req.totalBytes,
      transferredBytes: 0,
      speedMBps: 0,
      etaSeconds: 0,
      status: TransferStatus.awaitingApproval,
    );
    notifyListeners();
  }

  void _onProgress(TransferProgressSnapshot snap) {
    if (snap.direction != TransferDirection.incoming) return;
    _activeTxId = snap.transferId;
    final peerName = _incomingTransfer?.peerName ?? 'Peer';
    _incomingTransfer = ActiveTransfer(
      id: snap.transferId,
      direction: TransferDirection.incoming,
      peerName: peerName,
      fileCount: snap.fileCount,
      totalBytes: snap.totalBytes,
      transferredBytes: snap.bytesTransferred,
      speedMBps: snap.speedMBps,
      etaSeconds: snap.etaSeconds,
      status: snap.status,
    );

    if (snap.status == TransferStatus.completed ||
        snap.status == TransferStatus.failed ||
        snap.status == TransferStatus.cancelled) {
      _lastSavedFiles = snap.savedFiles;
      final summary = snap.savedFiles.isEmpty
          ? '${snap.fileCount} incoming files'
          : snap.savedFiles.length == 1
          ? p.basename(snap.savedFiles.first.path)
          : '${p.basename(snap.savedFiles.first.path)} + ${snap.savedFiles.length - 1} more';
      unawaited(
        _history.addEntry(
          TransferHistoryEntry(
            id: snap.transferId,
            direction: TransferDirection.incoming,
            summary: summary,
            fileCount: snap.fileCount,
            totalBytes: snap.totalBytes,
            peerName: peerName,
            timestampLabel: HistoryController.formatTimestamp(DateTime.now()),
            status: snap.status,
          ),
        ),
      );
      if (snap.status == TransferStatus.completed &&
          _settings.autoOpenReceived &&
          snap.savedFiles.length == 1) {
        unawaited(openReceivedFile(snap.savedFiles.first));
      }
    }
    notifyListeners();
  }

  void _onPeersUpdated(List<DiscoveredPeer> peers) {
    _nearbyDevices.clear();
    for (final peer in peers) {
      _nearbyDevices.add(
        PeerDevice(
          id: peer.fingerprint ?? peer.deviceId,
          name: peer.name,
          platform: peer.platform,
          availability: DeviceAvailability.ready,
          statusSubtitle: peer.isOnSameNetwork
              ? 'Same Wi-Fi \u2022 ${peer.hostIp}'
              : 'Nearby BLE',
        ),
      );
    }
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_peersSub?.cancel());
    unawaited(_requestSub?.cancel());
    unawaited(_progressSub?.cancel());
    for (final s in _sessionSubs) {
      unawaited(s.cancel());
    }
    super.dispose();
  }
}
