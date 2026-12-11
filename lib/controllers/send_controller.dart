import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:nocapsender/controllers/history_controller.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/domain/models/file_item_model.dart';
import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/domain/models/transfer_model.dart';
import 'package:nocapsender/engine/connection/connection_manager.dart';
import 'package:nocapsender/engine/crypto/file_sanitizer.dart';
import 'package:nocapsender/engine/discovery/discovery_engine.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';
import 'package:nocapsender/engine/pairing/qr_pairing_service.dart';
import 'package:nocapsender/engine/transfer/transfer_engine.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path/path.dart' as p;

/// Wired controller for SendScreen backed by file pickers, DiscoveryEngine,
/// QrPairingService, ConnectionManager, and TransferEngine.
class SendController extends ChangeNotifier {
  SendController({
    required this._engine,
    required this._settings,
    required this._history,
  }) {
    _progressSub = _engine.transferEngine.progressStream.listen(_onProgress);
  }

  final NoCapSenderEngine _engine;
  final SettingsController _settings;
  final HistoryController _history;

  final List<SelectedFileItem> _selectedFiles = <SelectedFileItem>[];
  final List<PeerDevice> _nearbyDevices = <PeerDevice>[];
  final Map<String, DiscoveredPeer> _discoveredById =
      <String, DiscoveredPeer>{};

  StreamSubscription<List<DiscoveredPeer>>? _peersSub;
  StreamSubscription<SameNetworkPeerFound>? _sameNetSub;
  StreamSubscription<TransferProgressSnapshot>? _progressSub;

  String? _selectedDeviceId;
  VerifiedSession? _verifiedSession;
  String? _lastConnectionError;
  bool _isConnecting = false;
  bool _showNearbyAndQr = false;
  bool _isDropzoneActive = false;
  bool _activeOnPage = false;
  DiscoveredPeer? _pendingSameNetworkPeer;
  ActiveTransfer? _outgoingTransfer;
  String? _activeTransferId;
  int _fileCounter = 0;

  List<SelectedFileItem> get selectedFiles =>
      List<SelectedFileItem>.unmodifiable(_selectedFiles);
  List<PeerDevice> get nearbyDevices =>
      List<PeerDevice>.unmodifiable(_nearbyDevices);
  String? get selectedDeviceId => _selectedDeviceId;
  VerifiedSession? get verifiedSession => _verifiedSession;
  String? get lastConnectionError => _lastConnectionError;
  bool get isConnecting => _isConnecting;
  bool get isSessionVerified =>
      _verifiedSession != null && !_verifiedSession!.isClosed;
  bool get showNearbyAndQr => _showNearbyAndQr;
  bool get isScanning => _engine.discovery.isScanning;
  bool get isDropzoneActive => _isDropzoneActive;
  DiscoveredPeer? get pendingSameNetworkPeer => _pendingSameNetworkPeer;
  ActiveTransfer? get outgoingTransfer => _outgoingTransfer;

  int get totalSelectedBytes =>
      _selectedFiles.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  String get formattedTotalSelectedSize => formatByteSize(totalSelectedBytes);

  void toggleNearbyAndQr([bool? value]) {
    _showNearbyAndQr = value ?? !_showNearbyAndQr;
    notifyListeners();
  }

  void setDropzoneActive(bool active) {
    if (_isDropzoneActive == active) return;
    _isDropzoneActive = active;
    notifyListeners();
  }

  void consumeSameNetworkPopup() {
    _pendingSameNetworkPeer = null;
    notifyListeners();
  }

  /// Starts on-demand discovery when user enters Send page.
  Future<void> onEnterSendPage() async {
    if (_activeOnPage) return;
    _activeOnPage = true;

    _peersSub ??= _engine.discovery.peersStream.listen(_onPeersUpdated);
    _sameNetSub ??= _engine.discovery.sameNetworkPeerFoundStream.listen((
      event,
    ) {
      if (_verifiedSession == null && _pendingSameNetworkPeer == null) {
        _pendingSameNetworkPeer = event.peer;
        notifyListeners();
      }
    });

    if (!isSessionVerified) {
      final port =
          _engine.connectionManager.listeningPort ??
          await _engine.connectionManager.startServer();
      await _engine.discovery.startDiscovery(
        tcpPort: port,
        supports5Ghz: _settings.supports5Ghz,
      );
      notifyListeners();
    }
  }

  /// Stops discovery immediately when user leaves Send page.
  Future<void> onLeaveSendPage() async {
    if (!_activeOnPage) return;
    _activeOnPage = false;
    await _engine.discovery.stopDiscovery();
    notifyListeners();
  }

  Future<void> refreshNearbyDevices() async {
    await _engine.discovery.stopDiscovery();
    final port =
        _engine.connectionManager.listeningPort ??
        await _engine.connectionManager.startServer();
    await _engine.discovery.startDiscovery(
      tcpPort: port,
      supports5Ghz: _settings.supports5Ghz,
    );
    await _engine.discovery.broadcastPresenceOnce(includeSubnetSweep: true);
    notifyListeners();
  }

  /// Directly connects to a peer IP address when multicast/broadcast is filtered.
  Future<bool> connectByIp(String hostIp, {int port = 48290}) async {
    final trimmed = hostIp.trim();
    if (trimmed.isEmpty) return false;
    _isConnecting = true;
    notifyListeners();
    try {
      final peer = DiscoveredPeer(
        deviceId: 'manual-$trimmed',
        name: trimmed,
        platform: DevicePlatform.android,
        supports5Ghz: true,
        discoveredViaBle: false,
        hostIp: trimmed,
        tcpPort: port,
      );
      final session = await _engine.connectionManager.connectToPeer(
        peer,
        preferredBand: _settings.hotspotBand,
      );
      _verifiedSession = session;
      _selectedDeviceId = session.peerId;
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

  /// Opens real OS file picker for the tapped category and hashes chosen files.
  Future<void> pickFilesForCategory(FileCategory category) async {
    final (FileType type, List<String>? extensions) = switch (category) {
      FileCategory.photos => (FileType.image, null),
      FileCategory.videos => (FileType.video, null),
      FileCategory.documents => (
        FileType.custom,
        <String>['pdf', 'doc', 'docx', 'txt', 'csv', 'xlsx', 'pptx', 'md'],
      ),
      FileCategory.other => (FileType.any, null),
    };

    final result = await FilePicker.pickFiles(
      allowMultiple: true,
      type: type,
      allowedExtensions: extensions,
    );
    if (result == null || result.files.isEmpty) return;

    final paths = result.files
        .map((f) => f.path)
        .whereType<String>()
        .where((path) => path.isNotEmpty)
        .toList(growable: false);
    await addFilesFromPaths(paths, defaultCategory: category);
  }

  /// Ingests files from drag-and-drop, file picker, or clipboard paste, computing size & SHA-256.
  Future<void> addFilesFromPaths(
    List<String> paths, {
    FileCategory? defaultCategory,
  }) async {
    for (final rawPath in paths) {
      final file = File(rawPath);
      if (!await file.exists()) continue;
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) continue;

      final sha = await FileSanitizer.computeFileSha256(file);
      final name = p.basename(file.path);
      final category = defaultCategory ?? _inferCategory(name);
      _fileCounter++;
      _selectedFiles.add(
        SelectedFileItem(
          id: 'sel-$_fileCounter-${file.path.hashCode}',
          name: name,
          category: category,
          sizeBytes: stat.size,
          path: file.path,
          sha256: sha,
        ),
      );
    }
    notifyListeners();
  }

  /// Reads files or PNG image data from OS clipboard (`Ctrl+V`).
  Future<bool> pasteFromClipboard() async {
    final files = await Pasteboard.files();
    if (files.isNotEmpty) {
      await addFilesFromPaths(files);
      return true;
    }

    final imgBytes = await Pasteboard.image;
    if (imgBytes != null && imgBytes.isNotEmpty) {
      final tmpDir = await Directory.systemTemp.createTemp('nocap_clip_');
      final clipFile = File(
        p.join(
          tmpDir.path,
          'Clipboard_${DateTime.now().millisecondsSinceEpoch}.png',
        ),
      );
      await clipFile.writeAsBytes(imgBytes);
      await addFilesFromPaths(<String>[
        clipFile.path,
      ], defaultCategory: FileCategory.photos);
      return true;
    }
    return false;
  }

  void removeSelectedFile(String id) {
    _selectedFiles.removeWhere((f) => f.id == id);
    notifyListeners();
  }

  /// Selects a peer and runs priority link negotiation + X25519/Ed25519 verification.
  Future<bool> selectAndConnectPeer(String deviceId) async {
    if (_selectedDeviceId == deviceId && isSessionVerified) {
      return true;
    }
    _selectedDeviceId = deviceId;
    _verifiedSession = null;
    _lastConnectionError = null;
    _isConnecting = true;
    notifyListeners();

    var peer = _resolveDiscoveredPeer(deviceId);
    if (peer == null) {
      final savedEndpoint = _settings.endpointForDevice(deviceId);
      final savedDevice = _settings.savedDevices
          .where((d) => d.id == deviceId)
          .firstOrNull;
      if (savedEndpoint != null) {
        peer = DiscoveredPeer(
          deviceId: deviceId,
          name: savedDevice?.name ?? 'Saved Device',
          platform: savedDevice?.platform ?? DevicePlatform.android,
          supports5Ghz: true,
          discoveredViaBle: false,
          hostIp: savedEndpoint.hostIp,
          tcpPort: savedEndpoint.tcpPort,
          fingerprint: _settings.fingerprintForDevice(deviceId) ?? deviceId,
        );
      }
    }

    if (peer == null) {
      _isConnecting = false;
      _lastConnectionError = 'No recent IP address saved for this device yet. Tap Refresh or pair via QR.';
      notifyListeners();
      return false;
    }

    try {
      final session = await _engine.connectionManager.connectToPeer(
        peer,
        preferredBand: _settings.hotspotBand,
        expectedFingerprint:
            _settings.fingerprintForDevice(deviceId) ?? peer.fingerprint,
      );
      _verifiedSession = session;
      if (session.remoteHostIp != null) {
        await _settings.updateSavedPeerEndpoint(
          peerIdOrFingerprint: session.peerId,
          hostIp: session.remoteHostIp!,
          tcpPort: peer.tcpPort ?? 48290,
        );
      }
      await _engine.discovery.stopDiscovery(releaseWifiBinding: false);
      _isConnecting = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isConnecting = false;
      _lastConnectionError = e is ConnectionFailure ? e.message : e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<QrPairingPayload> createShowQrSession() async {
    final port =
        _engine.connectionManager.listeningPort ??
        await _engine.connectionManager.startServer();
    return _engine.qrPairing.createHotspotQrSession(
      tcpPort: port,
      prefer5Ghz:
          _settings.hotspotBand != HotspotBand.ghz24 && _settings.supports5Ghz,
    );
  }

  Future<bool> connectViaQrString(String rawQr) async {
    _isConnecting = true;
    notifyListeners();
    try {
      final payload = await _engine.qrPairing.parseAndConnectHotspot(rawQr);
      final session = await _engine.connectionManager.connectViaQrPayload(
        payload,
      );
      _verifiedSession = session;
      _selectedDeviceId = session.peerId;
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

  /// Streams queued files in 128 KB ChaCha20-Poly1305 chunks over the verified session.
  Future<void> sendFiles(String peerDisplayName) async {
    final session = _verifiedSession;
    if (session == null || session.isClosed || _selectedFiles.isEmpty) return;

    final fileObjs = _selectedFiles
        .where((item) => item.path != null)
        .map((item) => File(item.path!))
        .toList(growable: false);
    if (fileObjs.isEmpty) return;

    final txId = 'tx-out-${DateTime.now().millisecondsSinceEpoch}';
    _activeTransferId = txId;
    _outgoingTransfer = ActiveTransfer(
      id: txId,
      direction: TransferDirection.outgoing,
      peerName: peerDisplayName,
      fileCount: fileObjs.length,
      totalBytes: totalSelectedBytes,
      transferredBytes: 0,
      speedMBps: 0,
      etaSeconds: 0,
      status: TransferStatus.inProgress,
    );
    notifyListeners();

    final summary = _selectedFiles.length == 1
        ? _selectedFiles.first.name
        : '${_selectedFiles.first.name} + ${_selectedFiles.length - 1} more';

    final result = await _engine.transferEngine.sendFiles(
      session: session,
      files: fileObjs,
      transferId: txId,
    );

    await _history.addEntry(
      TransferHistoryEntry(
        id: result.transferId,
        direction: TransferDirection.outgoing,
        summary: summary,
        fileCount: result.fileCount,
        totalBytes: result.totalBytes,
        peerName: peerDisplayName,
        timestampLabel: HistoryController.formatTimestamp(DateTime.now()),
        status: result.status,
      ),
    );
  }

  void cancelActiveTransfer() {
    final txId = _activeTransferId;
    if (txId != null) {
      _engine.transferEngine.cancelTransfer(txId);
    }
    _outgoingTransfer = null;
    _activeTransferId = null;
    notifyListeners();
  }

  void dismissCompletedTransfer() {
    _outgoingTransfer = null;
    _activeTransferId = null;
    notifyListeners();
  }

  DiscoveredPeer? _resolveDiscoveredPeer(String deviceId) {
    final direct = _discoveredById[deviceId];
    if (direct != null) return direct;
    final fp = _settings.fingerprintForDevice(deviceId);
    if (fp != null) {
      for (final p in _discoveredById.values) {
        if (p.fingerprint == fp) return p;
      }
    }
    return null;
  }

  void _onPeersUpdated(List<DiscoveredPeer> peers) {
    _nearbyDevices.clear();
    _discoveredById.clear();
    for (final peer in peers) {
      final id = peer.fingerprint ?? peer.deviceId;
      _discoveredById[id] = peer;
      if (peer.hostIp != null) {
        unawaited(
          _settings.updateSavedPeerEndpoint(
            peerIdOrFingerprint: id,
            hostIp: peer.hostIp!,
            tcpPort: peer.tcpPort ?? 48290,
          ),
        );
      }
      final bleOnly = peer.hostIp == null && peer.discoveredViaBle;
      _nearbyDevices.add(
        PeerDevice(
          id: id,
          name: peer.name,
          platform: peer.platform,
          availability: peer.isOnSameNetwork
              ? DeviceAvailability.sameNetwork
              : bleOnly
              ? DeviceAvailability.bluetoothNearby
              : DeviceAvailability.ready,
          statusSubtitle: peer.isOnSameNetwork
              ? 'Same Wi-Fi \u2022 ${peer.hostIp}'
              : bleOnly
              ? 'Bluetooth Nearby (Tap to Pair via QR)'
              : 'Nearby \u2022 ${peer.supports5Ghz ? '5 GHz' : '2.4 GHz'}',
          isBleOnly: bleOnly,
          lastHostIp: peer.hostIp,
          lastTcpPort: peer.tcpPort,
        ),
      );
    }
    notifyListeners();
  }

  void _onProgress(TransferProgressSnapshot snap) {
    if (snap.direction != TransferDirection.outgoing ||
        snap.transferId != _activeTransferId) {
      return;
    }
    _outgoingTransfer = ActiveTransfer(
      id: snap.transferId,
      direction: TransferDirection.outgoing,
      peerName: _outgoingTransfer?.peerName ?? 'Peer',
      fileCount: snap.fileCount,
      totalBytes: snap.totalBytes,
      transferredBytes: snap.bytesTransferred,
      speedMBps: snap.speedMBps,
      etaSeconds: snap.etaSeconds,
      status: snap.status,
    );
    notifyListeners();
  }

  static FileCategory _inferCategory(String filename) {
    final ext = p.extension(filename).toLowerCase();
    if (<String>{
      '.png',
      '.jpg',
      '.jpeg',
      '.webp',
      '.gif',
      '.heic',
    }.contains(ext)) {
      return FileCategory.photos;
    }
    if (<String>{'.mp4', '.mov', '.mkv', '.avi', '.webm'}.contains(ext)) {
      return FileCategory.videos;
    }
    if (<String>{
      '.pdf',
      '.doc',
      '.docx',
      '.txt',
      '.md',
      '.csv',
      '.xlsx',
    }.contains(ext)) {
      return FileCategory.documents;
    }
    return FileCategory.other;
  }

  @override
  void dispose() {
    unawaited(_peersSub?.cancel());
    unawaited(_sameNetSub?.cancel());
    unawaited(_progressSub?.cancel());
    super.dispose();
  }
}
