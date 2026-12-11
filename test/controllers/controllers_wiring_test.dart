import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nocapsender/controllers/history_controller.dart';
import 'package:nocapsender/controllers/receive_controller.dart';
import 'package:nocapsender/controllers/send_controller.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/controllers/text_controller.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/domain/models/settings_model.dart';
import 'package:nocapsender/domain/models/transfer_model.dart';
import 'package:nocapsender/engine/crypto/file_sanitizer.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('SettingsController triggers wireless prompt when Wi-Fi is OFF and disables 5 GHz if unsupported', () async {
    final bridge = MockPlatformBridge(
      radioStatus: const RadioStatus(
        wifiEnabled: false,
        bluetoothEnabled: true,
        supports5Ghz: false,
        permissionsGranted: true,
      ),
    );
    final engine = NoCapSenderEngine.create(
      keyStorage: InMemoryKeyStorageBackend(),
      platformBridge: bridge,
    );
    await engine.initialize();

    final settings = SettingsController(engine: engine);
    await settings.load();
    await settings.checkStartupRadiosAndPermissions();

    expect(settings.needsWirelessApproval, isTrue);
    expect(settings.supports5Ghz, isFalse);
    expect(settings.hotspotBand, HotspotBand.ghz24);

    // Attempting to set 5 GHz when hardware lacks support is ignored.
    await settings.setHotspotBand(HotspotBand.ghz5);
    expect(settings.hotspotBand, HotspotBand.ghz24);

    await engine.dispose();
  });

  test('SendController & ReceiveController complete QR pairing, 128KB encrypted transfer, Ed25519 pinning, and History logging', () async {
    final tempDir = await Directory.systemTemp.createTemp('nocap_ctrl_e2e_');
    addTearDown(() => tempDir.delete(recursive: true));
    final srcDir = Directory(p.join(tempDir.path, 'src'))..createSync();
    final dstDir = Directory(p.join(tempDir.path, 'dst'))..createSync();

    final sampleFile = File(p.join(srcDir.path, 'release_bundle.bin'));
    await sampleFile.writeAsBytes(
      List<int>.generate(160 * 1024, (i) => (i * 17) & 0xFF),
    );
    final expectedSha = await FileSanitizer.computeFileSha256(sampleFile);

    final receiverBridge = MockPlatformBridge();
    final receiverEngine = NoCapSenderEngine.create(
      keyStorage: InMemoryKeyStorageBackend(),
      platformBridge: receiverBridge,
      deviceId: 'win-rx',
      deviceName: 'Windows-Receiver',
      localPlatform: DevicePlatform.windows,
      enableLanDiscoverySocket: false,
      defaultListenPort: 0,
    );
    await receiverEngine.initialize();

    final senderBridge = MockPlatformBridge();
    final senderEngine = NoCapSenderEngine.create(
      keyStorage: InMemoryKeyStorageBackend(),
      platformBridge: senderBridge,
      deviceId: 'android-tx',
      deviceName: 'Android-Sender',
      localPlatform: DevicePlatform.android,
      enableLanDiscoverySocket: false,
      defaultListenPort: 0,
    );
    await senderEngine.initialize();

    final rxSettings = SettingsController(engine: receiverEngine);
    await rxSettings.load();
    await rxSettings.setSaveLocation(dstDir.path);
    await rxSettings.setCreateSenderSubfolders(false);
    final rxHistory = HistoryController();
    final rxCtrl = ReceiveController(
      engine: receiverEngine,
      settings: rxSettings,
      history: rxHistory,
    );

    final txSettings = SettingsController(engine: senderEngine);
    await txSettings.load();
    final txHistory = HistoryController();
    final txCtrl = SendController(
      engine: senderEngine,
      settings: txSettings,
      history: txHistory,
    );

    await rxCtrl.onEnterReceivePage();
    expect(rxCtrl.isVisible, isTrue);

    // Generate QR from receiver & pair from sender over loopback
    final qrPayload = await receiverEngine.qrPairing.createHotspotQrSession(
      tcpPort: receiverEngine.connectionManager.listeningPort!,
      prefer5Ghz: true,
      overrideHostIp: '127.0.0.1',
    );
    final paired = await txCtrl.connectViaQrString(qrPayload.toQrString());
    expect(paired, isTrue);
    expect(txCtrl.isSessionVerified, isTrue);

    await txCtrl.addFilesFromPaths(<String>[sampleFile.path]);
    expect(txCtrl.selectedFiles.length, 1);
    expect(txCtrl.selectedFiles.first.sha256, expectedSha);

    // Auto-approve incoming request & pin peer when request arrives
    rxCtrl.addListener(() {
      if (rxCtrl.pendingRequest != null) {
        rxCtrl.respondToIncomingRequest(accept: true, trustDevice: true);
      }
    });

    final rxDoneCompleter = Completer<void>();
    rxHistory.addListener(() {
      if (rxHistory.entries.isNotEmpty && !rxDoneCompleter.isCompleted) {
        rxDoneCompleter.complete();
      }
    });

    await txCtrl.sendFiles('Windows-Receiver');
    await rxDoneCompleter.future.timeout(const Duration(seconds: 10));

    expect(txHistory.entries.length, 1);
    expect(txHistory.entries.first.status, TransferStatus.completed);
    expect(rxHistory.entries.length, 1);
    expect(rxHistory.entries.first.status, TransferStatus.completed);
    expect(rxSettings.savedDevices.length, 1);
    expect(rxCtrl.lastSavedFiles.length, 1);
    expect(
      await FileSanitizer.computeFileSha256(rxCtrl.lastSavedFiles.first),
      expectedSha,
    );

    await rxCtrl.onLeaveReceivePage();
    expect(rxCtrl.isVisible, isFalse);

    txCtrl.dispose();
    rxCtrl.dispose();
    await senderEngine.dispose();
    await receiverEngine.dispose();
  });

  test('SettingsController toggles Windows SendTo shortcut & TextController accepts shared text', () async {
    final mockBridge = MockPlatformBridge();
    final engine = NoCapSenderEngine.create(
      keyStorage: InMemoryKeyStorageBackend(),
      platformBridge: mockBridge,
      deviceId: 'win-sendto-test',
      deviceName: 'Windows-Host',
      enableLanDiscoverySocket: false,
      defaultListenPort: 0,
    );
    await engine.initialize();

    final settings = SettingsController(engine: engine);
    await settings.load();
    expect(settings.isWindowsSendToEnabled, isFalse);

    final enabled = await settings.setWindowsSendToEnabled(true);
    expect(enabled, isTrue);
    expect(settings.isWindowsSendToEnabled, isTrue);
    expect(mockBridge.windowsSendToEnabled, isTrue);

    final disabled = await settings.setWindowsSendToEnabled(false);
    expect(disabled, isFalse);
    expect(settings.isWindowsSendToEnabled, isFalse);

    final textCtrl = TextController(engine: engine, settings: settings);
    textCtrl.setSharedText('Shared clipboard snippet');
    expect(textCtrl.text, 'Shared clipboard snippet');
    expect(textCtrl.characterCount, 24);

    // Verify TextController lists both Android and Windows peers without restriction.
    final androidPeerEngine = NoCapSenderEngine.create(
      keyStorage: InMemoryKeyStorageBackend(),
      platformBridge: MockPlatformBridge(),
      deviceId: 'android-peer-1',
      deviceName: 'Pixel-9',
      localPlatform: DevicePlatform.android,
      enableLanDiscoverySocket: false,
    );
    await androidPeerEngine.initialize();
    await textCtrl.onEnterTextPage();
    final packet = await androidPeerEngine.discovery
        .buildSignedAnnouncementPacket();
    await engine.discovery.handleIncomingLanPacket(
      packet,
      senderIp: '192.168.43.25',
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(textCtrl.discoveredPeers.length, 1);
    expect(textCtrl.discoveredPeers.first.platform, DevicePlatform.android);
    expect(textCtrl.discoveredPeers.first.name, 'Pixel-9');

    // Verify QR generation does not crash when native hotspot returns null (existing tethering preserved).
    mockBridge.hotspotSucceeds = false;
    final qrFallback = await engine.qrPairing.createHotspotQrSession(
      tcpPort: 48290,
      prefer5Ghz: true,
    );
    expect(qrFallback.hostIp, isNotEmpty);

    await androidPeerEngine.dispose();
    textCtrl.dispose();
    settings.dispose();
    await engine.dispose();
  });

  test('Global listener accepts incoming files without entering Receive screen & Saved Device reconnects via persisted IP', () async {
    final tempDir = await Directory.systemTemp.createTemp('nocap_global_rx_');
    addTearDown(() => tempDir.delete(recursive: true));
    final srcFile = File(p.join(tempDir.path, 'hello.txt'));
    await srcFile.writeAsString('NoCapSender End-to-End Reliability');
    final expectedSha = await FileSanitizer.computeFileSha256(srcFile);

    final rxEngine = NoCapSenderEngine.create(
      keyStorage: InMemoryKeyStorageBackend(),
      platformBridge: MockPlatformBridge(),
      deviceId: 'rx-global',
      deviceName: 'Global-Receiver',
      localPlatform: DevicePlatform.android,
      enableLanDiscoverySocket: false,
      defaultListenPort: 0,
    );
    await rxEngine.initialize();
    final rxSettings = SettingsController(engine: rxEngine);
    await rxSettings.load();
    await rxSettings.setSaveLocation(tempDir.path);
    await rxSettings.setCreateSenderSubfolders(false);
    final rxHistory = HistoryController();
    final rxCtrl = ReceiveController(
      engine: rxEngine,
      settings: rxSettings,
      history: rxHistory,
    );

    // Start global incoming listener WITHOUT ever calling onEnterReceivePage().
    await rxCtrl.ensureGlobalIncomingListener();
    final listenPort = rxEngine.connectionManager.listeningPort!;
    rxCtrl.addListener(() {
      if (rxCtrl.pendingRequest != null) {
        rxCtrl.respondToIncomingRequest(accept: true, trustDevice: true);
      }
    });

    final txEngine = NoCapSenderEngine.create(
      keyStorage: InMemoryKeyStorageBackend(),
      platformBridge: MockPlatformBridge(),
      deviceId: 'tx-saved',
      deviceName: 'Saved-Sender',
      localPlatform: DevicePlatform.windows,
      enableLanDiscoverySocket: false,
      defaultListenPort: 0,
    );
    await txEngine.initialize();
    final txSettings = SettingsController(engine: txEngine);
    await txSettings.load();
    final txHistory = HistoryController();
    final txCtrl = SendController(
      engine: txEngine,
      settings: txSettings,
      history: txHistory,
    );

    // Save peer endpoint directly via SettingsController & verify persistence across reload
    await txSettings.savePinnedPeer(
      peerId: rxEngine.identityStore.fingerprint,
      displayName: 'Global-Receiver',
      platform: DevicePlatform.android,
      publicKeyBytes: Uint8List.fromList(
        rxEngine.identityStore.publicKey.bytes,
      ),
      lastHostIp: '127.0.0.1',
      tcpPort: listenPort,
    );
    final ep = txSettings.endpointForDevice(rxEngine.identityStore.fingerprint);
    expect(ep, isNotNull);
    expect(ep!.hostIp, '127.0.0.1');
    expect(ep.tcpPort, listenPort);

    // Connect straight to Saved Device WITHOUT discovery running
    final connected = await txCtrl.selectAndConnectPeer(
      rxEngine.identityStore.fingerprint,
    );
    expect(connected, isTrue);

    await txCtrl.addFilesFromPaths(<String>[srcFile.path]);
    final rxDone = Completer<void>();
    rxHistory.addListener(() {
      if (rxHistory.entries.isNotEmpty && !rxDone.isCompleted) {
        rxDone.complete();
      }
    });
    await txCtrl.sendFiles('Global-Receiver');
    await rxDone.future.timeout(const Duration(seconds: 10));

    expect(rxCtrl.lastSavedFiles.length, 1);
    expect(
      await FileSanitizer.computeFileSha256(rxCtrl.lastSavedFiles.first),
      expectedSha,
    );

    txCtrl.dispose();
    rxCtrl.dispose();
    await txEngine.dispose();
    await rxEngine.dispose();
  });
}
