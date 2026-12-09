import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';

/// Thrown when cryptographic authentication or handshake verification fails.
class HandshakeException implements Exception {
  HandshakeException(this.message);
  final String message;

  @override
  String toString() => 'HandshakeException: $message';
}

/// Thrown when a peer exceeds the maximum allowed failed cryptographic handshakes.
class HandshakeRateLimitException implements Exception {
  HandshakeRateLimitException({
    required this.peerKey,
    required this.retryAfter,
  });

  final String peerKey;
  final Duration retryAfter;

  @override
  String toString() =>
      'HandshakeRateLimitException(peer=$peerKey, retryAfter=${retryAfter.inSeconds}s)';
}

/// Tracks and rate-limits peers after 3 failed cryptographic handshakes.
class HandshakeRateLimiter {
  HandshakeRateLimiter({
    this.maxFailures = 3,
    this.lockoutDuration = const Duration(minutes: 2),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final int maxFailures;
  final Duration lockoutDuration;
  final DateTime Function() _clock;
  final Map<String, _FailureRecord> _records = <String, _FailureRecord>{};

  void checkAllowed(String peerKey) {
    final rec = _records[peerKey];
    if (rec == null) return;
    final lockedUntil = rec.lockedUntil;
    if (lockedUntil != null) {
      final now = _clock();
      if (now.isBefore(lockedUntil)) {
        throw HandshakeRateLimitException(
          peerKey: peerKey,
          retryAfter: lockedUntil.difference(now),
        );
      }
      _records.remove(peerKey);
    }
  }

  void recordFailure(String peerKey) {
    final current = _records[peerKey];
    final nextCount = (current?.count ?? 0) + 1;
    final lockUntil = nextCount >= maxFailures
        ? _clock().add(lockoutDuration)
        : null;
    _records[peerKey] = _FailureRecord(
      count: nextCount,
      lockedUntil: lockUntil,
    );
  }

  void recordSuccess(String peerKey) {
    _records.remove(peerKey);
  }
}

class _FailureRecord {
  const _FailureRecord({required this.count, this.lockedUntil});
  final int count;
  final DateTime? lockedUntil;
}

/// Zeroizable symmetric session keys derived from X25519 + HKDF-SHA256.
class ZeroizableSessionKeys {
  ZeroizableSessionKeys({
    required Uint8List sendKeyBytes,
    required Uint8List receiveKeyBytes,
    required this.sasCode,
    required this.transcriptHash,
    required this.remotePublicKeyBytes,
    required this.remoteFingerprint,
  }) : _sendKeyBytes = Uint8List.fromList(sendKeyBytes),
       _receiveKeyBytes = Uint8List.fromList(receiveKeyBytes);

  final Uint8List _sendKeyBytes;
  final Uint8List _receiveKeyBytes;
  final String sasCode;
  final Uint8List transcriptHash;
  final Uint8List remotePublicKeyBytes;
  final String remoteFingerprint;
  bool _zeroized = false;

  bool get isZeroized => _zeroized;

  SecretKey get sendSecretKey {
    _ensureActive();
    return SecretKey(_sendKeyBytes);
  }

  SecretKey get receiveSecretKey {
    _ensureActive();
    return SecretKey(_receiveKeyBytes);
  }

  Uint8List get sendKeyBytesView {
    _ensureActive();
    return _sendKeyBytes;
  }

  Uint8List get receiveKeyBytesView {
    _ensureActive();
    return _receiveKeyBytes;
  }

  void _ensureActive() {
    if (_zeroized) {
      throw StateError('Session keys have been zeroized.');
    }
  }

  /// Overwrites both directional symmetric keys in RAM immediately on disconnect.
  void zeroize() {
    if (_zeroized) return;
    _sendKeyBytes.fillRange(0, _sendKeyBytes.length, 0);
    _receiveKeyBytes.fillRange(0, _receiveKeyBytes.length, 0);
    _zeroized = true;
  }
}

/// Wire message exchanged during the ephemeral X25519 + Ed25519 handshake.
class HandshakeHelloMessage {
  const HandshakeHelloMessage({
    required this.role,
    required this.ephemeralPublicKey,
    required this.identityPublicKey,
    required this.nonce,
    required this.timestampMs,
    required this.signature,
    this.oneTimeToken,
  });

  final String role; // 'initiator' or 'responder'
  final Uint8List ephemeralPublicKey;
  final Uint8List identityPublicKey;
  final Uint8List nonce;
  final int timestampMs;
  final Uint8List signature;
  final String? oneTimeToken;

  Uint8List unsignedTranscriptBytes() {
    final parts = <String>[
      role,
      base64Encode(ephemeralPublicKey),
      base64Encode(identityPublicKey),
      base64Encode(nonce),
      timestampMs.toString(),
      oneTimeToken ?? '',
    ];
    return Uint8List.fromList(utf8.encode(parts.join('|')));
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'role': role,
    'ephemeralPublicKey': base64Encode(ephemeralPublicKey),
    'identityPublicKey': base64Encode(identityPublicKey),
    'nonce': base64Encode(nonce),
    'timestampMs': timestampMs,
    'signature': base64Encode(signature),
    if (oneTimeToken != null) 'oneTimeToken': oneTimeToken,
  };

  factory HandshakeHelloMessage.fromJson(Map<String, dynamic> json) {
    return HandshakeHelloMessage(
      role: json['role'] as String,
      ephemeralPublicKey: base64Decode(json['ephemeralPublicKey'] as String),
      identityPublicKey: base64Decode(json['identityPublicKey'] as String),
      nonce: base64Decode(json['nonce'] as String),
      timestampMs: json['timestampMs'] as int,
      signature: base64Decode(json['signature'] as String),
      oneTimeToken: json['oneTimeToken'] as String?,
    );
  }
}

/// Implements single-use X25519 ECDH + Ed25519 authentication + HKDF-SHA256 + 6-digit SAS.
class SessionHandshake {
  SessionHandshake({
    required this._identityStore,
    HandshakeRateLimiter? rateLimiter,
  }) : _rateLimiter = rateLimiter ?? HandshakeRateLimiter();

  static final X25519 _x25519 = X25519();
  static final Sha256 _sha256 = Sha256();
  static final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 64);
  static final Random _csprng = Random.secure();

  final IdentityKeyStore _identityStore;
  final HandshakeRateLimiter _rateLimiter;

  /// Creates an initiator Hello message along with the single-use ephemeral keypair in RAM.
  Future<({HandshakeHelloMessage hello, SimpleKeyPair ephemeralKeyPair})>
  createInitiatorHello({String? oneTimeToken}) async {
    final ephPair = await _x25519.newKeyPair();
    final ephPub = await ephPair.extractPublicKey();
    final nonce = _randomBytes(16);
    final ts = DateTime.now().millisecondsSinceEpoch;

    final unsigned = HandshakeHelloMessage(
      role: 'initiator',
      ephemeralPublicKey: Uint8List.fromList(ephPub.bytes),
      identityPublicKey: Uint8List.fromList(_identityStore.publicKey.bytes),
      nonce: nonce,
      timestampMs: ts,
      signature: Uint8List(0),
      oneTimeToken: oneTimeToken,
    );
    final sig = await _identityStore.sign(unsigned.unsignedTranscriptBytes());

    return (
      hello: HandshakeHelloMessage(
        role: unsigned.role,
        ephemeralPublicKey: unsigned.ephemeralPublicKey,
        identityPublicKey: unsigned.identityPublicKey,
        nonce: unsigned.nonce,
        timestampMs: unsigned.timestampMs,
        signature: Uint8List.fromList(sig.bytes),
        oneTimeToken: oneTimeToken,
      ),
      ephemeralKeyPair: ephPair,
    );
  }

  /// Responder verifies initiator Hello, generates ephemeral X25519, derives keys & SAS.
  Future<({HandshakeHelloMessage responderHello, ZeroizableSessionKeys keys})>
  respondToInitiator({
    required HandshakeHelloMessage initiatorHello,
    required String peerAddressKey,
    String? expectedFingerprint,
    Future<bool> Function(String token)? validateOneTimeToken,
  }) async {
    _rateLimiter.checkAllowed(peerAddressKey);

    try {
      if (initiatorHello.role != 'initiator') {
        throw HandshakeException('Invalid initiator role.');
      }
      if (initiatorHello.ephemeralPublicKey.length != 32 ||
          initiatorHello.identityPublicKey.length != 32) {
        throw HandshakeException('Invalid public key length.');
      }
      final sigOk = await _identityStore.verify(
        message: initiatorHello.unsignedTranscriptBytes(),
        signatureBytes: initiatorHello.signature,
        remotePublicKeyBytes: initiatorHello.identityPublicKey,
      );
      if (!sigOk) {
        throw HandshakeException(
          'Initiator Ed25519 signature verification failed.',
        );
      }

      final remoteFp = await IdentityKeyStore.computeFingerprint(
        initiatorHello.identityPublicKey,
      );
      if (expectedFingerprint != null && remoteFp != expectedFingerprint) {
        throw HandshakeException('Initiator fingerprint mismatch.');
      }

      if (validateOneTimeToken != null) {
        final tok = initiatorHello.oneTimeToken;
        if (tok == null || !(await validateOneTimeToken(tok))) {
          throw HandshakeException('Invalid or expired pairing token.');
        }
      }

      final ephPair = await _x25519.newKeyPair();
      final ephPub = await ephPair.extractPublicKey();
      final nonce = _randomBytes(16);
      final ts = DateTime.now().millisecondsSinceEpoch;

      final unsignedResp = HandshakeHelloMessage(
        role: 'responder',
        ephemeralPublicKey: Uint8List.fromList(ephPub.bytes),
        identityPublicKey: Uint8List.fromList(_identityStore.publicKey.bytes),
        nonce: nonce,
        timestampMs: ts,
        signature: Uint8List(0),
      );
      final sig = await _identityStore.sign(
        unsignedResp.unsignedTranscriptBytes(),
      );
      final responderHello = HandshakeHelloMessage(
        role: unsignedResp.role,
        ephemeralPublicKey: unsignedResp.ephemeralPublicKey,
        identityPublicKey: unsignedResp.identityPublicKey,
        nonce: unsignedResp.nonce,
        timestampMs: unsignedResp.timestampMs,
        signature: Uint8List.fromList(sig.bytes),
      );

      final keys = await _deriveSessionKeys(
        localEphemeralPair: ephPair,
        remoteEphemeralPubBytes: initiatorHello.ephemeralPublicKey,
        initiatorHello: initiatorHello,
        responderHello: responderHello,
        isInitiator: false,
        remoteIdentityPubBytes: initiatorHello.identityPublicKey,
        remoteFingerprint: remoteFp,
      );

      await _zeroizeKeyPair(ephPair);
      _rateLimiter.recordSuccess(peerAddressKey);
      return (responderHello: responderHello, keys: keys);
    } catch (_) {
      _rateLimiter.recordFailure(peerAddressKey);
      rethrow;
    }
  }

  /// Initiator verifies responder Hello and derives matching directional session keys & SAS.
  Future<ZeroizableSessionKeys> completeInitiator({
    required HandshakeHelloMessage initiatorHello,
    required SimpleKeyPair initiatorEphemeralKeyPair,
    required HandshakeHelloMessage responderHello,
    required String peerAddressKey,
    String? expectedFingerprint,
  }) async {
    _rateLimiter.checkAllowed(peerAddressKey);
    try {
      if (responderHello.role != 'responder') {
        throw HandshakeException('Invalid responder role.');
      }
      if (responderHello.ephemeralPublicKey.length != 32 ||
          responderHello.identityPublicKey.length != 32) {
        throw HandshakeException('Invalid responder public key length.');
      }

      final sigOk = await _identityStore.verify(
        message: responderHello.unsignedTranscriptBytes(),
        signatureBytes: responderHello.signature,
        remotePublicKeyBytes: responderHello.identityPublicKey,
      );
      if (!sigOk) {
        throw HandshakeException(
          'Responder Ed25519 signature verification failed.',
        );
      }

      final remoteFp = await IdentityKeyStore.computeFingerprint(
        responderHello.identityPublicKey,
      );
      if (expectedFingerprint != null && remoteFp != expectedFingerprint) {
        throw HandshakeException('Responder fingerprint mismatch.');
      }

      final keys = await _deriveSessionKeys(
        localEphemeralPair: initiatorEphemeralKeyPair,
        remoteEphemeralPubBytes: responderHello.ephemeralPublicKey,
        initiatorHello: initiatorHello,
        responderHello: responderHello,
        isInitiator: true,
        remoteIdentityPubBytes: responderHello.identityPublicKey,
        remoteFingerprint: remoteFp,
      );

      await _zeroizeKeyPair(initiatorEphemeralKeyPair);
      _rateLimiter.recordSuccess(peerAddressKey);
      return keys;
    } catch (_) {
      await _zeroizeKeyPair(initiatorEphemeralKeyPair);
      _rateLimiter.recordFailure(peerAddressKey);
      rethrow;
    }
  }

  Future<ZeroizableSessionKeys> _deriveSessionKeys({
    required SimpleKeyPair localEphemeralPair,
    required Uint8List remoteEphemeralPubBytes,
    required HandshakeHelloMessage initiatorHello,
    required HandshakeHelloMessage responderHello,
    required bool isInitiator,
    required Uint8List remoteIdentityPubBytes,
    required String remoteFingerprint,
  }) async {
    final remoteEphPub = SimplePublicKey(
      remoteEphemeralPubBytes,
      type: KeyPairType.x25519,
    );
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: localEphemeralPair,
      remotePublicKey: remoteEphPub,
    );
    final sharedBytes = Uint8List.fromList(await sharedSecret.extractBytes());

    final transcriptInput = <int>[
      ...initiatorHello.unsignedTranscriptBytes(),
      ...initiatorHello.signature,
      ...responderHello.unsignedTranscriptBytes(),
      ...responderHello.signature,
    ];
    final transcriptDigest = await _sha256.hash(transcriptInput);
    final transcriptHash = Uint8List.fromList(transcriptDigest.bytes);

    final okm = await _hkdf.deriveKey(
      secretKey: SecretKey(sharedBytes),
      nonce: transcriptHash,
      info: utf8.encode('NoCapSender-v1-SessionKeys'),
    );
    final okmBytes = Uint8List.fromList(await okm.extractBytes());
    sharedBytes.fillRange(0, sharedBytes.length, 0);

    final i2rKey = okmBytes.sublist(0, 32);
    final r2iKey = okmBytes.sublist(32, 64);

    final sasDigest = await _sha256.hash(<int>[
      ...utf8.encode('SAS'),
      ...transcriptHash,
    ]);
    final sasNum =
        ((sasDigest.bytes[0] << 24) |
            (sasDigest.bytes[1] << 16) |
            (sasDigest.bytes[2] << 8) |
            sasDigest.bytes[3]) &
        0x7FFFFFFF;
    final rawSas = (sasNum % 1000000).toString().padLeft(6, '0');
    final formattedSas = '${rawSas.substring(0, 3)} ${rawSas.substring(3)}';

    final sessionKeys = ZeroizableSessionKeys(
      sendKeyBytes: isInitiator ? i2rKey : r2iKey,
      receiveKeyBytes: isInitiator ? r2iKey : i2rKey,
      sasCode: formattedSas,
      transcriptHash: transcriptHash,
      remotePublicKeyBytes: remoteIdentityPubBytes,
      remoteFingerprint: remoteFingerprint,
    );

    okmBytes.fillRange(0, okmBytes.length, 0);
    return sessionKeys;
  }

  Future<void> _zeroizeKeyPair(SimpleKeyPair pair) async {
    pair.destroy();
  }

  static Uint8List _randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _csprng.nextInt(256);
    }
    return out;
  }
}
