import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nocapsender/engine/crypto/file_sanitizer.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/pairing/qr_pairing_service.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';
import 'package:path/path.dart' as p;

void main() {
  group('QrPairingService', () {
    test(
      'generates 24-char WPA passphrase, enforces 120s TTL & single-use token',
      () async {
        final identity = IdentityKeyStore(storage: InMemoryKeyStorageBackend());
        await identity.loadOrCreateIdentity();
        final bridge = MockPlatformBridge();
        var now = DateTime(2026, 12, 8, 22, 0, 0);

        final qrService = QrPairingService(
          identityStore: identity,
          platformBridge: bridge,
          clock: () => now,
        );

        final payload = await qrService.createHotspotQrSession(
          tcpPort: 48290,
          prefer5Ghz: true,
        );

        expect(payload.passphrase.length, 24);
        expect(payload.band, '5GHz');
        expect(payload.pubKeyFingerprint, identity.fingerprint);

        final rawQr = payload.toQrString();
        final parsed = await qrService.parseAndConnectHotspot(rawQr);
        expect(parsed.oneTimeToken, payload.oneTimeToken);

        // Single-use token succeeds once, then rejects replay
        expect(qrService.validateAndConsumeToken(parsed.oneTimeToken), isTrue);
        expect(qrService.validateAndConsumeToken(parsed.oneTimeToken), isFalse);

        // Advance clock past 120s TTL -> must reject expired QR payload
        now = now.add(const Duration(seconds: 121));
        await expectLater(
          () => qrService.parseAndConnectHotspot(rawQr),
          throwsA(isA<QrPairingException>()),
        );
      },
    );

    test('falls back to LAN-direct QR without fake SSID when native hotspot is unavailable', () async {
      final identity = IdentityKeyStore(storage: InMemoryKeyStorageBackend());
      await identity.loadOrCreateIdentity();
      final bridge = MockPlatformBridge(
        hotspotSucceeds: false,
        connectSucceeds: false,
      );
      final qrService = QrPairingService(
        identityStore: identity,
        platformBridge: bridge,
      );

      final payload = await qrService.createHotspotQrSession(
        tcpPort: 48290,
        prefer5Ghz: true,
        overrideHostIp: '192.168.43.1',
      );
      expect(payload.isLanDirect, isTrue);
      expect(payload.ssid, isEmpty);
      expect(payload.hostIp, '192.168.43.1');

      // connectToWifiHotspot is skipped for LAN-direct QR even if connectSucceeds=false.
      final parsed = await qrService.parseAndConnectHotspot(
        payload.toQrString(),
      );
      expect(parsed.hostIp, '192.168.43.1');
    });
  });

  group('FileSanitizer', () {
    test(
      'strips traversal, drive letters, and confines target within saveDir',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'nocap_sanitizer_',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        final safe1 = FileSanitizer.resolveSandboxedTarget(
          saveDirectory: tempDir.path,
          rawFilename: '../../etc/passwd',
        );
        expect(p.dirname(safe1.path), p.normalize(tempDir.path));
        expect(p.basename(safe1.path), 'passwd');

        final safe2 = FileSanitizer.resolveSandboxedTarget(
          saveDirectory: tempDir.path,
          rawFilename: r'C:\Windows\System32\..\..\evil?.txt',
        );
        expect(p.dirname(safe2.path), p.normalize(tempDir.path));
        expect(p.basename(safe2.path), 'evil_.txt');

        expect(
          () => FileSanitizer.sanitizeFilename('bad\x00file.txt'),
          throwsA(isA<UnsafeFilenameException>()),
        );
        expect(
          () => FileSanitizer.sanitizeFilename('..'),
          throwsA(isA<UnsafeFilenameException>()),
        );
      },
    );
  });
}
