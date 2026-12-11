import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/engine/crypto/encrypted_frame_codec.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/crypto/session_handshake.dart';
import 'package:nocapsender/engine/discovery/discovery_engine.dart';
import 'package:nocapsender/engine/pairing/qr_pairing_service.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';

/// Link transport chosen by [ConnectionManager].
enum LinkNegotiationPath {
  existingSocket,
  sameNetworkTcp,
  wifiDirectP2p,
  temporaryHotspot5Ghz,
  temporaryHotspot24Ghz,
}

/// Structured error emitted when physical negotiation or cryptographic verification fails.
class ConnectionFailure implements Exception {
  const ConnectionFailure({
    required this.code,
    required this.message,
    this.canRetry = true,
    this.canFallbackToQr = true,
    this.canFallbackTo24Ghz = true,
    this.requiresLocation = false,
  });

  final String code;
  final String message;
  final bool canRetry;
  final bool canFallbackToQr;
  final bool canFallbackTo24Ghz;
  final bool requiresLocation;

  @override
  String toString() => 'ConnectionFailure($code): $message';
}

/// Connection lifecycle state emitted only AFTER cryptographic verification succeeds.
enum ConnectionStateKind {
  disconnected,
  negotiating,
  handshaking,
  connected,
  failed,
}

class ConnectionStatusEvent {
  const ConnectionStatusEvent({
    required this.state,
    this.session,
    this.failure,
  });

  final ConnectionStateKind state;
  final VerifiedSession? session;
  final ConnectionFailure? failure;
}

/// Authenticated, encrypted TCP session backed by ChaCha20-Poly1305 and zeroizable keys.
class VerifiedSession {
  VerifiedSession({
    required this.peerId,
    required this.peerName,
    required this.linkPath,
    required this.keys,
    required this._socket,
    required Stream<Uint8List> rawStream,
    Uint8List? initialRemainder,
    this.remoteHostIp,
  }) : _codec = EncryptedFrameCodec(keys) {
    _setupReader(rawStream, initialRemainder);
  }

  final String peerId;
  final String peerName;
  final LinkNegotiationPath linkPath;
  final ZeroizableSessionKeys keys;
  final Socket _socket;
  final String? remoteHostIp;
  final EncryptedFrameCodec _codec;
  late final EncryptedFrameStreamReader _reader;

  final StreamController<DecryptedFrame> _framesController =
      StreamController<DecryptedFrame>.broadcast();
  final StreamController<void> _closedController =
      StreamController<void>.broadcast();

  StreamSubscription<Uint8List>? _rawSub;
  Future<void> _writeChain = Future<void>.value();
  bool _closed = false;

  bool get isClosed => _closed;
  String get sasCode => keys.sasCode;
  String get remoteFingerprint => keys.remoteFingerprint;
  Stream<DecryptedFrame> get incomingFrames => _framesController.stream;
  Stream<void> get onClosed => _closedController.stream;

  void _setupReader(Stream<Uint8List> rawStream, Uint8List? initialRemainder) {
    _reader = EncryptedFrameStreamReader(_codec);

    Future<void> feed(Uint8List chunk) async {
      if (_closed || chunk.isEmpty) return;
      try {
        final decoded = await _reader.addChunk(chunk);
        for (final frame in decoded) {
          if (!_framesController.isClosed) {
            _framesController.add(frame);
          }
        }
      } catch (e, st) {
        if (!_framesController.isClosed) {
          _framesController.addError(e, st);
        }
        await close();
      }
    }

    var processing = Future<void>.value();
    if (initialRemainder != null && initialRemainder.isNotEmpty) {
      processing = processing.then((_) => feed(initialRemainder));
    }

    _rawSub = rawStream.listen(
      (chunk) {
        processing = processing.then((_) => feed(chunk));
      },
      onError: (Object err, StackTrace st) {
        if (!_framesController.isClosed) {
          _framesController.addError(err, st);
        }
        unawaited(close());
      },
      onDone: () => unawaited(close()),
    );
  }

  /// Encrypts and writes a frame serially so ChaCha20-Poly1305 counter ordering is preserved.
  Future<void> sendFrame(FrameType type, List<int> plaintext) {
    if (_closed) {
      return Future<void>.error(StateError('VerifiedSession is closed.'));
    }
    _writeChain = _writeChain.then((_) async {
      if (_closed) return;
      final packet = await _codec.encodeFrame(type, plaintext);
      _socket.add(packet);
      await _socket.flush();
    });
    return _writeChain;
  }

  Future<void> sendJson(FrameType type, Map<String, dynamic> data) =>
      sendFrame(type, utf8.encode(jsonEncode(data)));

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    keys.zeroize();
    await _rawSub?.cancel();
    try {
      await _socket.close();
    } catch (_) {
      _socket.destroy();
    }
    if (!_framesController.isClosed) {
      await _framesController.close();
    }
    if (!_closedController.isClosed) {
      _closedController.add(null);
      await _closedController.close();
    }
  }
}

/// Buffers a single-subscription socket stream for deterministic handshake + post-handshake framing.
class _HandshakeSocketReader {
  _HandshakeSocketReader(Socket socket) {
    _sub = socket.listen(
      (chunk) {
        _bytes.addAll(chunk);
        _signal();
      },
      onError: (Object err) {
        _error = err;
        _done = true;
        _signal();
      },
      onDone: () {
        _done = true;
        _signal();
      },
    );
  }

  final ListQueue<int> _bytes = ListQueue<int>();
  final StreamController<Uint8List> _downstream = StreamController<Uint8List>();
  late final StreamSubscription<Uint8List> _sub;
  Completer<void>? _waiter;
  Object? _error;
  bool _done = false;
  bool _handedOff = false;

  void _signal() {
    if (_handedOff) {
      if (_bytes.isNotEmpty) {
        final chunk = Uint8List.fromList(_bytes.toList());
        _bytes.clear();
        _downstream.add(chunk);
      }
      if (_error != null) {
        _downstream.addError(_error!);
        _error = null;
      }
      if (_done && !_downstream.isClosed) {
        _downstream.close();
      }
      return;
    }
    final w = _waiter;
    if (w != null && !w.isCompleted) {
      w.complete();
    }
  }

  Future<Uint8List> readExact(
    int count, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (_bytes.length < count) {
      if (_error != null) throw _error!;
      if (_done) {
        throw const SocketException(
          'Socket closed during cryptographic handshake.',
        );
      }
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('Handshake timed out waiting for peer.');
      }
      _waiter = Completer<void>();
      await _waiter!.future.timeout(remaining);
    }
    final out = Uint8List(count);
    for (var i = 0; i < count; i++) {
      out[i] = _bytes.removeFirst();
    }
    return out;
  }

  Future<Map<String, dynamic>> readLengthPrefixedJson() async {
    final lenBytes = await readExact(4);
    final len = ByteData.sublistView(lenBytes).getUint32(0, Endian.big);
    if (len <= 0 || len > 256 * 1024) {
      throw HandshakeException('Invalid handshake message length: $len');
    }
    final body = await readExact(len);
    return jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
  }

  static void writeLengthPrefixedJson(Socket socket, Map<String, dynamic> map) {
    final payload = utf8.encode(jsonEncode(map));
    final header = Uint8List(4);
    ByteData.sublistView(header).setUint32(0, payload.length, Endian.big);
    socket.add(header);
    socket.add(payload);
  }

  ({Stream<Uint8List> stream, Uint8List remainder})
  handOffToEncryptedSession() {
    _handedOff = true;
    final rem = _bytes.isEmpty
        ? Uint8List(0)
        : Uint8List.fromList(_bytes.toList());
    _bytes.clear();
    if (_done && !_downstream.isClosed) {
      _downstream.close();
    }
    return (stream: _downstream.stream, remainder: rem);
  }

  Future<void> disposeIfAborted() async {
    await _sub.cancel();
    if (!_downstream.isClosed) {
      await _downstream.close();
    }
  }
}

/// Manages link negotiation priority (Existing TCP -> Same-Network -> Wi-Fi Direct -> 5/2.4 GHz Hotspot)
/// and gates `Connected` emission strictly on successful X25519 + Ed25519 verification.
class ConnectionManager {
  ConnectionManager({
    required IdentityKeyStore identityStore,
    required this._platformBridge,
    required this._qrPairingService,
    HandshakeRateLimiter? rateLimiter,
    this.defaultPort = 48290,
  }) : _handshake = SessionHandshake(
         identityStore: identityStore,
         rateLimiter: rateLimiter,
       );

  final PlatformBridge _platformBridge;
  final QrPairingService _qrPairingService;
  final SessionHandshake _handshake;
  final int defaultPort;

  final StreamController<ConnectionStatusEvent> _statusController =
      StreamController<ConnectionStatusEvent>.broadcast();

  final Map<String, VerifiedSession> _activeSessions =
      <String, VerifiedSession>{};
  ServerSocket? _serverSocket;
  void Function(VerifiedSession session)? _onVerifiedSession;

  Stream<ConnectionStatusEvent> get statusStream => _statusController.stream;
  int? get listeningPort => _serverSocket?.port;

  /// Starts local TCP listener for incoming encrypted connections.
  Future<int> startServer({
    int? port,
    InternetAddress? bindAddress,
    void Function(VerifiedSession session)? onVerifiedSession,
  }) async {
    if (onVerifiedSession != null) {
      _onVerifiedSession = onVerifiedSession;
    }
    if (_serverSocket != null) return _serverSocket!.port;
    final bindPort = port ?? defaultPort;
    await _platformBridge.ensureFirewallRule(port: bindPort);

    final server = await ServerSocket.bind(
      bindAddress ?? InternetAddress.anyIPv4,
      bindPort,
      shared: bindPort != 0,
    );
    _serverSocket = server;
    server.listen((socket) {
      unawaited(_handleIncomingSocket(socket, _onVerifiedSession));
    });
    return server.port;
  }

  Future<void> stopServer() async {
    await _serverSocket?.close();
    _serverSocket = null;
  }

  Future<void> _handleIncomingSocket(
    Socket socket,
    void Function(VerifiedSession session)? onVerifiedSession,
  ) async {
    final reader = _HandshakeSocketReader(socket);
    final peerAddr = socket.remoteAddress.address;
    var receivedAnyBytes = false;
    try {
      final helloMap = await reader.readLengthPrefixedJson();
      receivedAnyBytes = true;
      final initiatorHello = HandshakeHelloMessage.fromJson(helloMap);

      final result = await _handshake.respondToInitiator(
        initiatorHello: initiatorHello,
        peerAddressKey: peerAddr,
        validateOneTimeToken: initiatorHello.oneTimeToken != null
            ? (tok) async => _qrPairingService.validateAndConsumeToken(tok)
            : null,
      );

      _HandshakeSocketReader.writeLengthPrefixedJson(
        socket,
        result.responderHello.toJson(),
      );
      await socket.flush();

      final handoff = reader.handOffToEncryptedSession();
      final session = VerifiedSession(
        peerId: result.keys.remoteFingerprint,
        peerName: peerAddr,
        linkPath: LinkNegotiationPath.sameNetworkTcp,
        keys: result.keys,
        socket: socket,
        rawStream: handoff.stream,
        initialRemainder: handoff.remainder,
        remoteHostIp: peerAddr,
      );
      _registerSession(session);
      _statusController.add(
        ConnectionStatusEvent(
          state: ConnectionStateKind.connected,
          session: session,
        ),
      );
      onVerifiedSession?.call(session);
    } catch (e) {
      await reader.disposeIfAborted();
      socket.destroy();
      if (!receivedAnyBytes) {
        // Non-invasive reachability probe or idle socket closed before handshake.
        return;
      }
      _statusController.add(
        ConnectionStatusEvent(
          state: ConnectionStateKind.failed,
          failure: ConnectionFailure(
            code: e is HandshakeRateLimitException
                ? 'RATE_LIMITED'
                : 'HANDSHAKE_FAILED',
            message: e.toString(),
          ),
        ),
      );
    }
  }

  /// Connects to [peer] using strict priority fallback and emits `Connected` ONLY after X25519 + Ed25519 succeeds.
  Future<VerifiedSession> connectToPeer(
    DiscoveredPeer peer, {
    HotspotBand preferredBand = HotspotBand.auto,
    String? oneTimeToken,
    String? expectedFingerprint,
  }) async {
    _statusController.add(
      const ConnectionStatusEvent(state: ConnectionStateKind.negotiating),
    );

    // 1. Reuse existing verified socket if active.
    final lookupId = peer.fingerprint ?? peer.deviceId;
    final existing = _activeSessions[lookupId];
    if (existing != null && !existing.isClosed) {
      _statusController.add(
        ConnectionStatusEvent(
          state: ConnectionStateKind.connected,
          session: existing,
        ),
      );
      return existing;
    }

    final radio = await _platformBridge.getRadioStatus();
    if (!radio.wifiEnabled) {
      const failure = ConnectionFailure(
        code: 'WIFI_DISABLED',
        message:
            'Wi-Fi is turned off. Enable Wi-Fi to connect to nearby devices.',
        canFallbackTo24Ghz: false,
      );
      _emitFailure(failure);
      throw failure;
    }

    // 2. Same-network direct TCP if reachable.
    if (peer.hostIp != null && peer.tcpPort != null) {
      try {
        return await _connectAndVerifyTcp(
          hostIp: peer.hostIp!,
          port: peer.tcpPort!,
          peerName: peer.name,
          linkPath: LinkNegotiationPath.sameNetworkTcp,
          oneTimeToken: oneTimeToken,
          expectedFingerprint: expectedFingerprint ?? peer.fingerprint,
        );
      } catch (e) {
        if (e is ConnectionFailure && e.code == 'HANDSHAKE_FAILED') rethrow;
        // Fall through to P2P / Hotspot negotiation if direct LAN TCP was unreachable.
      }
    }

    // 3. BLE-only peer without IP / P2P address requires QR pairing or shared Wi-Fi.
    if (peer.hostIp == null &&
        (peer.p2pAddress == null || peer.p2pAddress!.isEmpty)) {
      final failure = ConnectionFailure(
        code: 'BLE_REQUIRES_QR',
        message:
            '${peer.name} was detected via Bluetooth only without a Wi-Fi IP. '
            'Connect both devices to the same Wi-Fi/Hotspot or pair via QR.',
        canRetry: false,
        canFallbackToQr: true,
        canFallbackTo24Ghz: false,
        requiresLocation: !radio.locationEnabled,
      );
      _emitFailure(failure);
      throw failure;
    }

    // 4. Wi-Fi Direct P2P if peer supports it.
    if (peer.p2pAddress != null && peer.p2pAddress!.isNotEmpty) {
      final p2pOk = await _platformBridge.connectWifiDirectPeer(
        peerAddress: peer.p2pAddress!,
      );
      if (p2pOk && peer.tcpPort != null) {
        try {
          return await _connectAndVerifyTcp(
            hostIp: '192.168.49.1',
            port: peer.tcpPort!,
            peerName: peer.name,
            linkPath: LinkNegotiationPath.wifiDirectP2p,
            oneTimeToken: oneTimeToken,
            expectedFingerprint: expectedFingerprint ?? peer.fingerprint,
          );
        } catch (_) {}
      }
    }

    // 5. Automatic Temporary Hotspot negotiation (5 GHz preferred -> 2.4 GHz fallback).
    if (!radio.locationEnabled) {
      const failure = ConnectionFailure(
        code: 'LOCATION_DISABLED',
        message: 'Android Location Services must be turned on for direct Wi-Fi Hotspot/BLE discovery on Android 12 and below.',
        canRetry: true,
        canFallbackToQr: true,
        canFallbackTo24Ghz: false,
        requiresLocation: true,
      );
      _emitFailure(failure);
      throw failure;
    }

    final want5Ghz =
        preferredBand != HotspotBand.ghz24 &&
        radio.supports5Ghz &&
        peer.supports5Ghz;
    final hotspot = await _platformBridge.startLocalHotspot(
      prefer5Ghz: want5Ghz,
    );
    if (hotspot != null && peer.tcpPort != null) {
      final path = hotspot.band == '5GHz'
          ? LinkNegotiationPath.temporaryHotspot5Ghz
          : LinkNegotiationPath.temporaryHotspot24Ghz;
      try {
        return await _connectAndVerifyTcp(
          hostIp: hotspot.hostIp,
          port: peer.tcpPort!,
          peerName: peer.name,
          linkPath: path,
          oneTimeToken: oneTimeToken,
          expectedFingerprint: expectedFingerprint ?? peer.fingerprint,
        );
      } catch (e) {
        await _platformBridge.stopLocalHotspot();
        if (e is ConnectionFailure) rethrow;
      }
    }

    const failure = ConnectionFailure(
      code: 'LINK_NEGOTIATION_FAILED',
      message: 'Could not establish a direct Wi-Fi or 5 GHz hotspot link. Try QR pairing or switching to 2.4 GHz.',
    );
    _emitFailure(failure);
    throw failure;
  }

  /// Connects over TCP to a scanned QR hotspot target and completes token-bound handshake.
  Future<VerifiedSession> connectViaQrPayload(QrPairingPayload payload) async {
    return _connectAndVerifyTcp(
      hostIp: payload.hostIp,
      port: payload.port,
      peerName: payload.ssid,
      linkPath: payload.band == '5GHz'
          ? LinkNegotiationPath.temporaryHotspot5Ghz
          : LinkNegotiationPath.temporaryHotspot24Ghz,
      oneTimeToken: payload.oneTimeToken,
      expectedFingerprint: payload.pubKeyFingerprint,
    );
  }

  Future<VerifiedSession> _connectAndVerifyTcp({
    required String hostIp,
    required int port,
    required String peerName,
    required LinkNegotiationPath linkPath,
    String? oneTimeToken,
    String? expectedFingerprint,
  }) async {
    _statusController.add(
      const ConnectionStatusEvent(state: ConnectionStateKind.handshaking),
    );

    late final Socket socket;
    try {
      socket = await Socket.connect(
        hostIp,
        port,
        timeout: const Duration(seconds: 10),
      );
    } catch (e) {
      final failure = ConnectionFailure(
        code: 'TCP_CONNECT_FAILED',
        message:
            'Could not reach $hostIp:$port ($e). Check firewall or switch to 2.4 GHz.',
      );
      _emitFailure(failure);
      throw failure;
    }

    final reader = _HandshakeSocketReader(socket);
    try {
      final init = await _handshake.createInitiatorHello(
        oneTimeToken: oneTimeToken,
      );
      _HandshakeSocketReader.writeLengthPrefixedJson(
        socket,
        init.hello.toJson(),
      );
      await socket.flush();

      final respMap = await reader.readLengthPrefixedJson();
      final responderHello = HandshakeHelloMessage.fromJson(respMap);

      final keys = await _handshake.completeInitiator(
        initiatorHello: init.hello,
        initiatorEphemeralKeyPair: init.ephemeralKeyPair,
        responderHello: responderHello,
        peerAddressKey: hostIp,
        expectedFingerprint: expectedFingerprint,
      );

      final handoff = reader.handOffToEncryptedSession();
      final session = VerifiedSession(
        peerId: keys.remoteFingerprint,
        peerName: peerName,
        linkPath: linkPath,
        keys: keys,
        socket: socket,
        rawStream: handoff.stream,
        initialRemainder: handoff.remainder,
        remoteHostIp: hostIp,
      );
      _registerSession(session);
      _statusController.add(
        ConnectionStatusEvent(
          state: ConnectionStateKind.connected,
          session: session,
        ),
      );
      return session;
    } catch (e) {
      await reader.disposeIfAborted();
      socket.destroy();
      final failure = ConnectionFailure(
        code: 'HANDSHAKE_FAILED',
        message: 'Cryptographic verification failed: $e',
        canFallbackTo24Ghz: false,
      );
      _emitFailure(failure);
      throw failure;
    }
  }

  void _registerSession(VerifiedSession session) {
    _activeSessions[session.peerId] = session;
    session.onClosed.first.then((_) {
      _activeSessions.remove(session.peerId);
      if (_activeSessions.isEmpty) {
        unawaited(_platformBridge.bindToLocalWifiNetwork(false));
      }
    });
  }

  void _emitFailure(ConnectionFailure failure) {
    _statusController.add(
      ConnectionStatusEvent(
        state: ConnectionStateKind.failed,
        failure: failure,
      ),
    );
  }

  Future<void> dispose() async {
    for (final s in _activeSessions.values.toList()) {
      await s.close();
    }
    _activeSessions.clear();
    await stopServer();
    await _statusController.close();
  }
}
