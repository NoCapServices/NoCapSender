import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/domain/models/transfer_model.dart';
import 'package:nocapsender/engine/crypto/file_sanitizer.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/discovery/discovery_engine.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';
import 'package:nocapsender/engine/transfer/transfer_engine.dart';
import 'package:nocapsender/engine/trust/trust_and_permission_engine.dart';
import 'package:path/path.dart' as p;

void main() {
  group('DiscoveryEngine & Trust Gate', () {
    test(
      'verifies signed discovery packets and emits SameNetworkPeerFound',
      () async {
        final senderEngine = NoCapSenderEngine.create(
          keyStorage: InMemoryKeyStorageBackend(),
          platformBridge: MockPlatformBridge(),
          deviceId: 'android-1',
          deviceName: 'Pixel 9 Pro',
          localPlatform: DevicePlatform.android,
        );
        final receiverEngine = NoCapSenderEngine.create(
          keyStorage: InMemoryKeyStorageBackend(),
          platformBridge: MockPlatformBridge(),
          deviceId: 'win-1',
          deviceName: 'Alex-PC',
          localPlatform: DevicePlatform.windows,
        );
        await senderEngine.initialize();
        await receiverEngine.initialize();

        await senderEngine.discovery.startDiscovery(
          tcpPort: 48290,
          supports5Ghz: true,
          enableUdpSocket: false,
        );
        final packet = await senderEngine.discovery
            .buildSignedAnnouncementPacket();

        SameNetworkPeerFound? foundEvent;
        final sub = receiverEngine.discovery.sameNetworkPeerFoundStream.listen(
          (ev) => foundEvent = ev,
        );

        final peer = await receiverEngine.discovery.handleIncomingLanPacket(
          packet,
          senderIp: '192.168.1.44',
        );
        await Future<void>.delayed(Duration.zero);

        expect(peer, isNotNull);
        expect(peer!.name, 'Pixel 9 Pro');
        expect(foundEvent?.peer.hostIp, '192.168.1.44');

        // Start discovery acquires MulticastLock; stop discovery releases it and BLE flags cleanly
        expect(
          (senderEngine.platformBridge as MockPlatformBridge).isMulticastLocked,
          isTrue,
        );
        await senderEngine.discovery.stopDiscovery();
        expect(senderEngine.discovery.isScanning, isFalse);
        expect(
          (senderEngine.platformBridge as MockPlatformBridge).isMulticastLocked,
          isFalse,
        );

        await sub.cancel();
        await senderEngine.dispose();
        await receiverEngine.dispose();
      },
    );
  });

  group('Loopback Encrypted Transfer & Text Bridge', () {
    test('streams multi-file 128KB chunks over ChaCha20-Poly1305 with SHA-256 verification and live SendInput text', () async {
      final tempRoot = await Directory.systemTemp.createTemp('nocap_loopback_');
      addTearDown(() => tempRoot.delete(recursive: true));

      final srcDir = Directory(p.join(tempRoot.path, 'src'))..createSync();
      final saveDir = Directory(p.join(tempRoot.path, 'dst'))..createSync();

      // Create 2 files: 320 KB (spans 3 x 128 KB chunks) + 45 KB
      final fileA = File(p.join(srcDir.path, 'large_sample.bin'));
      final fileB = File(p.join(srcDir.path, 'notes.txt'));
      final dataA = Uint8List.fromList(
        List<int>.generate(320 * 1024, (i) => (i * 31) & 0xFF),
      );
      final dataB = Uint8List.fromList(
        List<int>.generate(45 * 1024, (i) => (i + 65) & 0x7F),
      );
      await fileA.writeAsBytes(dataA);
      await fileB.writeAsBytes(dataB);

      final expectedShaA = await FileSanitizer.computeFileSha256(fileA);
      final expectedShaB = await FileSanitizer.computeFileSha256(fileB);

      final winBridge = MockPlatformBridge();
      final androidBridge = MockPlatformBridge();

      final receiverEngine = NoCapSenderEngine.create(
        keyStorage: InMemoryKeyStorageBackend(),
        platformBridge: winBridge,
        deviceId: 'win-host',
        deviceName: 'Windows-PC',
        localPlatform: DevicePlatform.windows,
        enableLanDiscoverySocket: false,
      );
      final senderEngine = NoCapSenderEngine.create(
        keyStorage: InMemoryKeyStorageBackend(),
        platformBridge: androidBridge,
        deviceId: 'android-sender',
        deviceName: 'Pixel-Phone',
        localPlatform: DevicePlatform.android,
        enableLanDiscoverySocket: false,
      );
      await receiverEngine.initialize();
      await senderEngine.initialize();

      // Trust sender on receiver so autoAccept runs or approve via stream
      final reqSub = receiverEngine.transferEngine.incomingRequestStream.listen(
        (req) => req.approve(),
      );

      final port = await receiverEngine.connectionManager.startServer(
        port: 0,
        bindAddress: InternetAddress.loopbackIPv4,
        onVerifiedSession: (session) {
          receiverEngine.transferEngine.attachReceiver(
            session: session,
            saveDirectory: saveDir.path,
          );
          receiverEngine.textBridge.attachWindowsReceiver(session);
        },
      );

      final receiverDoneCompleter = Completer<TransferProgressSnapshot>();
      final recvProgressSub = receiverEngine.transferEngine.progressStream
          .listen((snap) {
            if (snap.direction == TransferDirection.incoming &&
                snap.status == TransferStatus.completed &&
                !receiverDoneCompleter.isCompleted) {
              receiverDoneCompleter.complete(snap);
            }
          });

      final session = await senderEngine.connectionManager.connectToPeer(
        DiscoveredPeer(
          deviceId: 'win-host',
          name: 'Windows-PC',
          platform: DevicePlatform.windows,
          supports5Ghz: true,
          discoveredViaBle: false,
          hostIp: '127.0.0.1',
          tcpPort: port,
          fingerprint: receiverEngine.identityStore.fingerprint,
        ),
      );

      // 1. Stream multi-file encrypted transfer
      final sendSnap = await senderEngine.transferEngine.sendFiles(
        session: session,
        files: <File>[fileA, fileB],
      );
      expect(sendSnap.status, TransferStatus.completed);
      expect(sendSnap.bytesTransferred, dataA.length + dataB.length);

      final recvSnap = await receiverDoneCompleter.future.timeout(
        const Duration(seconds: 10),
      );
      expect(recvSnap.savedFiles.length, 2);
      expect(
        await FileSanitizer.computeFileSha256(recvSnap.savedFiles[0]),
        expectedShaA,
      );
      expect(
        await FileSanitizer.computeFileSha256(recvSnap.savedFiles[1]),
        expectedShaB,
      );

      // 2. Stream encrypted live & block text -> Windows SendInput mock
      await senderEngine.textBridge.sendLiveKeystroke(session, 'Hi');
      await senderEngine.textBridge.sendBlockText(session, ' from Android\n');
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (winBridge.injectedTexts.length < 2 &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(winBridge.injectedTexts, <String>['Hi', ' from Android\n']);

      // 3. Enforce TrustAndPermissionEngine rejection when policy is manualOnly
      receiverEngine.trustEngine.receivePolicyForUnknown =
          ReceivePermissionPolicy.manualOnly;
      final eval = await receiverEngine.trustEngine.evaluateIncomingTransfer(
        peerId: 'unknown-peer',
        remotePublicKey: Uint8List.fromList(
          senderEngine.identityStore.publicKey.bytes,
        ),
        sasCode: session.sasCode,
      );
      expect(eval.outcome, TrustOutcome.reject);

      await recvProgressSub.cancel();
      await reqSub.cancel();
      await session.close();
      expect(session.keys.isZeroized, isTrue);
      await senderEngine.dispose();
      await receiverEngine.dispose();
    });
  });
}
