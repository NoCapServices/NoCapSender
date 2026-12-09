import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Backend abstraction for persisting long-term identity seeds.
abstract interface class KeyStorageBackend {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Hardware-backed secure storage using Android Keystore & Windows DPAPI/Credential Locker.
class SecureKeyStorageBackend implements KeyStorageBackend {
  SecureKeyStorageBackend({FlutterSecureStorage? storage})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(encryptedSharedPreferences: true),
            wOptions: WindowsOptions(),
          );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Pure in-memory storage backend for headless unit/integration tests.
class InMemoryKeyStorageBackend implements KeyStorageBackend {
  final Map<String, String> _store = <String, String>{};

  @override
  Future<String?> read(String key) async => _store[key];

  @override
  Future<void> write(String key, String value) async {
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _store.remove(key);
  }
}

/// Thrown when a previously pinned peer presents a conflicting Ed25519 public key.
class KeyPinningMismatchException implements Exception {
  KeyPinningMismatchException({
    required this.peerId,
    required this.expectedFingerprint,
    required this.actualFingerprint,
  });

  final String peerId;
  final String expectedFingerprint;
  final String actualFingerprint;

  @override
  String toString() =>
      'KeyPinningMismatchException(peer=$peerId, expected=$expectedFingerprint, actual=$actualFingerprint)';
}

/// Pinned peer identity record (TOFU - Trust On First Use).
class PinnedPeerIdentity {
  const PinnedPeerIdentity({
    required this.peerId,
    required this.displayName,
    required this.publicKeyBytes,
    required this.fingerprint,
  });

  final String peerId;
  final String displayName;
  final Uint8List publicKeyBytes;
  final String fingerprint;
}

/// Generates and manages the device's 256-bit Ed25519 signing identity and TOFU peer pins.
class IdentityKeyStore {
  IdentityKeyStore({KeyStorageBackend? storage})
    : _storage = storage ?? SecureKeyStorageBackend();

  static const String _seedStorageKey = 'nocapsender.identity.ed25519.seed';
  static final Ed25519 _ed25519 = Ed25519();
  static final Sha256 _sha256 = Sha256();

  final KeyStorageBackend _storage;
  SimpleKeyPair? _keyPair;
  SimplePublicKey? _publicKey;
  String? _fingerprint;

  SimplePublicKey get publicKey {
    final pk = _publicKey;
    if (pk == null) {
      throw StateError(
        'IdentityKeyStore not initialized. Call loadOrCreateIdentity() first.',
      );
    }
    return pk;
  }

  String get fingerprint {
    final fp = _fingerprint;
    if (fp == null) {
      throw StateError(
        'IdentityKeyStore not initialized. Call loadOrCreateIdentity() first.',
      );
    }
    return fp;
  }

  /// Loads the persisted Ed25519 keypair or generates and stores a new 256-bit seed.
  Future<void> loadOrCreateIdentity() async {
    if (_keyPair != null) return;

    final existingBase64 = await _storage.read(_seedStorageKey);
    late final SimpleKeyPair pair;
    if (existingBase64 != null && existingBase64.isNotEmpty) {
      final seed = base64Decode(existingBase64);
      pair = await _ed25519.newKeyPairFromSeed(seed);
    } else {
      pair = await _ed25519.newKeyPair();
      final seed = await pair.extractPrivateKeyBytes();
      await _storage.write(_seedStorageKey, base64Encode(seed));
    }

    _keyPair = pair;
    _publicKey = await pair.extractPublicKey();
    _fingerprint = await computeFingerprint(_publicKey!.bytes);
  }

  /// Signs [message] with this device's long-term Ed25519 private key.
  Future<Signature> sign(List<int> message) async {
    final pair = _keyPair;
    if (pair == null) {
      throw StateError('IdentityKeyStore not initialized.');
    }
    return _ed25519.sign(message, keyPair: pair);
  }

  /// Verifies an Ed25519 [signature] over [message] using [remotePublicKey].
  Future<bool> verify({
    required List<int> message,
    required List<int> signatureBytes,
    required List<int> remotePublicKeyBytes,
  }) async {
    if (remotePublicKeyBytes.length != 32 || signatureBytes.length != 64) {
      return false;
    }
    final pk = SimplePublicKey(remotePublicKeyBytes, type: KeyPairType.ed25519);
    final sig = Signature(signatureBytes, publicKey: pk);
    return _ed25519.verify(message, signature: sig);
  }

  /// Computes a canonical uppercase hex SHA-256 fingerprint of an Ed25519 public key.
  static Future<String> computeFingerprint(List<int> publicKeyBytes) async {
    final digest = await _sha256.hash(publicKeyBytes);
    final buffer = StringBuffer();
    for (final b in digest.bytes) {
      buffer.write(b.toRadixString(16).padLeft(2, '0').toUpperCase());
    }
    return buffer.toString();
  }

  /// Computes a compact 8-byte truncated Ed25519 hash for BLE advertising payloads.
  static Future<Uint8List> computeTruncatedBleTag(
    List<int> publicKeyBytes,
  ) async {
    final digest = await _sha256.hash(publicKeyBytes);
    return Uint8List.fromList(digest.bytes.sublist(0, 8));
  }
}

/// TOFU (Trust On First Use) registry identifying trusted peers strictly by Ed25519 fingerprint.
class TrustedPeerRegistry {
  final Map<String, PinnedPeerIdentity> _byFingerprint =
      <String, PinnedPeerIdentity>{};
  final Map<String, String> _peerIdToFingerprint = <String, String>{};

  List<PinnedPeerIdentity> get trustedPeers =>
      List<PinnedPeerIdentity>.unmodifiable(_byFingerprint.values);

  bool isFingerprintTrusted(String fingerprint) =>
      _byFingerprint.containsKey(fingerprint);

  PinnedPeerIdentity? getByFingerprint(String fingerprint) =>
      _byFingerprint[fingerprint];

  /// Pins a peer on first trust, throwing if an existing peerId changes its public key.
  Future<PinnedPeerIdentity> pinPeer({
    required String peerId,
    required String displayName,
    required List<int> publicKeyBytes,
  }) async {
    final fp = await IdentityKeyStore.computeFingerprint(publicKeyBytes);
    final existingFp = _peerIdToFingerprint[peerId];
    if (existingFp != null && existingFp != fp) {
      throw KeyPinningMismatchException(
        peerId: peerId,
        expectedFingerprint: existingFp,
        actualFingerprint: fp,
      );
    }

    final pinned = PinnedPeerIdentity(
      peerId: peerId,
      displayName: displayName,
      publicKeyBytes: Uint8List.fromList(publicKeyBytes),
      fingerprint: fp,
    );
    _byFingerprint[fp] = pinned;
    _peerIdToFingerprint[peerId] = fp;
    return pinned;
  }

  /// Verifies a peer's presented Ed25519 key matches any pinned key for [peerId] or [fingerprint].
  Future<bool> verifyPresentedKey({
    required String peerId,
    required List<int> publicKeyBytes,
  }) async {
    final fp = await IdentityKeyStore.computeFingerprint(publicKeyBytes);
    final existingFp = _peerIdToFingerprint[peerId];
    if (existingFp != null && existingFp != fp) {
      throw KeyPinningMismatchException(
        peerId: peerId,
        expectedFingerprint: existingFp,
        actualFingerprint: fp,
      );
    }
    final pinned = _byFingerprint[fp];
    if (pinned == null) return false;
    if (pinned.publicKeyBytes.length != publicKeyBytes.length) return false;
    var diff = 0;
    for (var i = 0; i < publicKeyBytes.length; i++) {
      diff |= pinned.publicKeyBytes[i] ^ publicKeyBytes[i];
    }
    return diff == 0;
  }

  void revokeByFingerprint(String fingerprint) {
    final removed = _byFingerprint.remove(fingerprint);
    if (removed != null) {
      _peerIdToFingerprint.remove(removed.peerId);
    }
  }
}
