import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/discovery/discovery_engine.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';

/// Thrown when a QR pairing payload is malformed, expired, or its one-time token was reused.
class QrPairingException implements Exception {
  QrPairingException(this.message);
  final String message;

  @override
  String toString() => 'QrPairingException: $message';
}

/// Hardened QR pairing payload with 120s TTL and single-use token.
class QrPairingPayload {
  const QrPairingPayload({
    required this.ssid,
    required this.passphrase,
    required this.hostIp,
    required this.port,
    required this.pubKeyFingerprint,
    required this.oneTimeToken,
    required this.expiresAtMs,
    this.band = '5GHz',
  });

  final String ssid;
  final String passphrase;
  final String hostIp;
  final int port;
  final String pubKeyFingerprint;
  final String oneTimeToken;
  final int expiresAtMs;
  final String band;

  bool get isLanDirect => ssid.isEmpty;

  bool isExpired({DateTime? now}) {
    final currentMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    return currentMs > expiresAtMs;
  }

  String toQrString() {
    final jsonStr = jsonEncode(<String, dynamic>{
      'ssid': ssid,
      'passphrase': passphrase,
      'hostIp': hostIp,
      'port': port,
      'pubKeyFingerprint': pubKeyFingerprint,
      'oneTimeToken': oneTimeToken,
      'expiresAt': expiresAtMs,
      'band': band,
    });
    return 'nocapsender://pair?d=${base64Url.encode(utf8.encode(jsonStr))}';
  }

  factory QrPairingPayload.parse(String rawQr) {
    try {
      String jsonText = rawQr.trim();
      if (jsonText.startsWith('nocapsender://')) {
        final uri = Uri.parse(jsonText);
        final encoded = uri.queryParameters['d'];
        if (encoded == null || encoded.isEmpty) {
          throw QrPairingException('Missing QR payload data parameter.');
        }
        jsonText = utf8.decode(base64Url.decode(encoded));
      }
      final map = jsonDecode(jsonText) as Map<String, dynamic>;
      return QrPairingPayload(
        ssid: map['ssid'] as String,
        passphrase: map['passphrase'] as String,
        hostIp: map['hostIp'] as String,
        port: map['port'] as int,
        pubKeyFingerprint: map['pubKeyFingerprint'] as String,
        oneTimeToken: map['oneTimeToken'] as String,
        expiresAtMs: map['expiresAt'] as int,
        band: map['band'] as String? ?? '5GHz',
      );
    } catch (e) {
      if (e is QrPairingException) rethrow;
      throw QrPairingException('Malformed NoCapSender QR payload.');
    }
  }
}

/// Generates ephemeral 24-char WPA hotspot QR payloads and validates single-use tokens.
class QrPairingService {
  QrPairingService({
    required this._identityStore,
    required this._platformBridge,
    this.ttl = const Duration(seconds: 120),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static final Random _csprng = Random.secure();
  static const String _passphraseAlphabet =
      'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%^&*';

  final IdentityKeyStore _identityStore;
  final PlatformBridge _platformBridge;
  final Duration ttl;
  final DateTime Function() _clock;

  final Map<String, int> _activeOneTimeTokens = <String, int>{};

  /// Generates a CSPRNG 24-character WPA2/WPA3 passphrase.
  static String generateCspRngPassphrase({int length = 24}) {
    final sb = StringBuffer();
    for (var i = 0; i < length; i++) {
      sb.write(
        _passphraseAlphabet[_csprng.nextInt(_passphraseAlphabet.length)],
      );
    }
    return sb.toString();
  }

  /// Generates a CSPRNG 128-bit URL-safe one-time pairing token.
  static String generateOneTimeToken() {
    final bytes = List<int>.generate(16, (_) => _csprng.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// Starts an ephemeral local hotspot and creates a 120-second single-use QR payload.
  Future<QrPairingPayload> createHotspotQrSession({
    required int tcpPort,
    required bool prefer5Ghz,
    bool startNativeHotspot = true,
    String? overrideHostIp,
  }) async {
    final generatedPass = generateCspRngPassphrase(length: 24);
    final generatedSsid = 'NoCap-${_identityStore.fingerprint.substring(0, 6)}';

    HotspotInfo? hotspot;
    if (startNativeHotspot) {
      try {
        hotspot = await _platformBridge.startLocalHotspot(
          prefer5Ghz: prefer5Ghz,
          ssid: generatedSsid,
          passphrase: generatedPass,
        );
      } catch (_) {
        hotspot = null;
      }
    }

    String? localWifiIp;
    if (overrideHostIp == null && hotspot == null) {
      try {
        final addrs = await DiscoveryEngine.getLocalWifiAddresses();
        if (addrs.isNotEmpty) {
          localWifiIp = addrs.first.address;
        }
      } catch (_) {}
    }

    final token = generateOneTimeToken();
    final expiresAtMs = _clock().add(ttl).millisecondsSinceEpoch;
    _activeOneTimeTokens[token] = expiresAtMs;

    return QrPairingPayload(
      ssid: hotspot?.ssid.isNotEmpty == true ? hotspot!.ssid : '',
      passphrase: hotspot?.ssid.isNotEmpty == true ? hotspot!.passphrase : '',
      hostIp: overrideHostIp ?? hotspot?.hostIp ?? localWifiIp ?? '127.0.0.1',
      port: tcpPort,
      pubKeyFingerprint: _identityStore.fingerprint,
      oneTimeToken: token,
      expiresAtMs: expiresAtMs,
      band:
          hotspot?.band ??
          (localWifiIp != null
              ? 'Wi-Fi / LAN'
              : (prefer5Ghz ? '5GHz' : '2.4GHz')),
    );
  }

  /// Validates and atomically consumes a single-use token during incoming QR handshake.
  bool validateAndConsumeToken(String token) {
    final expiresAtMs = _activeOneTimeTokens.remove(token);
    if (expiresAtMs == null) return false;
    return _clock().millisecondsSinceEpoch <= expiresAtMs;
  }

  /// Parses scanned QR data, rejects expired payloads, and joins the temporary hotspot.
  Future<QrPairingPayload> parseAndConnectHotspot(
    String rawQr, {
    bool joinWifiHotspot = true,
  }) async {
    final payload = QrPairingPayload.parse(rawQr);
    if (payload.isExpired(now: _clock())) {
      throw QrPairingException(
        'QR pairing code has expired (120s TTL exceeded).',
      );
    }

    if (joinWifiHotspot && !payload.isLanDirect) {
      final alreadyReachable = await _isAlreadyReachableOnLan(
        payload.hostIp,
        payload.port,
      );
      if (!alreadyReachable) {
        final joined = await _platformBridge.connectToWifiHotspot(
          ssid: payload.ssid,
          passphrase: payload.passphrase,
          bindLocalOnly: true,
        );
        if (!joined) {
          throw QrPairingException(
            'Failed to join temporary hotspot "${payload.ssid}".',
          );
        }
      }
    }

    return payload;
  }

  Future<bool> _isAlreadyReachableOnLan(String hostIp, int port) async {
    try {
      final localAddrs = await DiscoveryEngine.getLocalWifiAddresses();
      final targetPrefix = _ipv4Prefix(hostIp);
      final sameSubnet =
          targetPrefix != null &&
          localAddrs.any((a) => _ipv4Prefix(a.address) == targetPrefix);
      if (!sameSubnet) return false;

      final probe = await Socket.connect(
        hostIp,
        port,
        timeout: const Duration(milliseconds: 800),
      );
      await probe.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  static String? _ipv4Prefix(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}';
  }
}
