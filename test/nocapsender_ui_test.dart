import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/app.dart';
import 'package:nocapsender/controllers/navigation_controller.dart';
import 'package:nocapsender/domain/models/app_route.dart';
import 'package:nocapsender/engine/crypto/identity_key_store.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';
import 'package:nocapsender/engine/transfer/transfer_engine.dart';
import 'package:nocapsender/ui/modals/connection_error_dialog.dart';
import 'package:nocapsender/ui/modals/file_handling_modal.dart';
import 'package:nocapsender/ui/modals/incoming_approval_modal.dart';
import 'package:nocapsender/ui/modals/qr_pairing_modal.dart';
import 'package:nocapsender/ui/modals/same_network_discovery_modal.dart';
import 'package:nocapsender/ui/modals/wireless_approval_modal.dart';
import 'package:shared_preferences/shared_preferences.dart';

NoCapSenderEngine _createTestEngine(TargetPlatform platform) {
  return NoCapSenderEngine.create(
    keyStorage: InMemoryKeyStorageBackend(),
    platformBridge: MockPlatformBridge(),
    deviceId: 'test-${platform.name}',
    deviceName: platform == TargetPlatform.android ? 'Pixel-Test' : 'PC-Test',
    enableLanDiscoverySocket: false,
    defaultListenPort: 0,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('NavigationController', () {
    test('maintains browser-style backStack and forwardStack', () {
      final nav = NavigationController(testPlatform: TargetPlatform.windows);
      expect(nav.currentPage, AppPage.home);
      expect(nav.canGoBack, isFalse);
      expect(nav.canGoForward, isFalse);

      nav.navigateTo(AppPage.send);
      nav.navigateTo(AppPage.settings);
      expect(nav.canGoBack, isTrue);
      expect(nav.canGoForward, isFalse);

      expect(nav.goBack(), isTrue);
      expect(nav.currentPage, AppPage.send);
      expect(nav.canGoForward, isTrue);

      expect(nav.goForward(), isTrue);
      expect(nav.currentPage, AppPage.settings);
      expect(nav.canGoForward, isFalse);

      nav.goBack();
      nav.navigateTo(AppPage.history);
      expect(nav.canGoForward, isFalse);
    });

    test(
      'allows Text page navigation on all platforms without restriction',
      () {
        for (final platform in <TargetPlatform>[
          TargetPlatform.windows,
          TargetPlatform.android,
        ]) {
          final nav = NavigationController(testPlatform: platform);
          nav.navigateTo(AppPage.text);
          expect(nav.currentPage, AppPage.text);
        }
      },
    );
  });

  group('Adaptive UI & Responsive Viewports', () {
    const viewports = <(String, Size, TargetPlatform, ThemeMode)>[
      (
        'Mobile 390x844 Light',
        Size(390, 844),
        TargetPlatform.android,
        ThemeMode.light,
      ),
      (
        'Desktop 900x680 Light',
        Size(900, 680),
        TargetPlatform.windows,
        ThemeMode.light,
      ),
      (
        'Desktop Min 420x600 Dark',
        Size(420, 600),
        TargetPlatform.windows,
        ThemeMode.dark,
      ),
    ];

    for (final (label, size, platform, themeMode) in viewports) {
      testWidgets('renders all screens with zero overflow on $label', (
        WidgetTester tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final engine = _createTestEngine(platform);
        await tester.pumpWidget(
          NoCapSenderApp(
            engine: engine,
            testPlatform: platform,
            initialThemeMode: themeMode,
            skipStartupHardwareCheck: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Share anything.'), findsOneWidget);
        expect(find.text('Send'), findsOneWidget);
        expect(find.text('Receive'), findsOneWidget);
        expect(find.text('Text'), findsOneWidget);

        await tester.tap(find.text('Send'));
        await tester.pumpAndSettle();
        expect(find.text('What would you like to send?'), findsOneWidget);

        if (platform == TargetPlatform.windows) {
          await tester.tap(find.byTooltip('Back (Alt+Left)'));
        } else {
          await tester.tap(find.byTooltip('Back'));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('Receive'));
        await tester.pumpAndSettle();
        expect(find.text('Ready to receive files?'), findsOneWidget);

        if (platform == TargetPlatform.windows) {
          await tester.tap(find.byTooltip('Back (Alt+Left)'));
        } else {
          await tester.tap(find.byTooltip('Back'));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('Text'));
        await tester.pumpAndSettle();
        expect(find.text('Send & type text'), findsWidgets);
        await tester.enterText(find.byType(TextField), 'Hello PC!');
        await tester.pump();
        expect(find.text('9 characters'), findsOneWidget);

        if (platform == TargetPlatform.windows) {
          await tester.tap(find.byTooltip('Settings'));
        } else {
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Settings'));
        }
        await tester.pumpAndSettle();
        expect(find.text('Make it yours.'), findsOneWidget);

        // About NoCapSender
        await tester.scrollUntilVisible(
          find.text('About NoCapSender'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('About NoCapSender'));
        await tester.pumpAndSettle();
        expect(find.text('NoCapSender \u2014 Version 1.0.0'), findsOneWidget);
        expect(find.text('Built by NoCap Services'), findsOneWidget);
        expect(find.text('The NoCap Services Promise'), findsOneWidget);

        // Back to Settings -> Privacy policy
        if (platform == TargetPlatform.windows) {
          await tester.tap(find.byTooltip('Back (Alt+Left)'));
        } else {
          await tester.tap(find.byTooltip('Back'));
        }
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Privacy policy'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Privacy policy'));
        await tester.pumpAndSettle();
        expect(find.text('Zero Data Collection'), findsOneWidget);
        expect(find.text('HONEST PERMISSION BREAKDOWN'), findsOneWidget);

        await tester.tap(find.byTooltip('Transfer history'));
        await tester.pumpAndSettle();
        expect(find.text('Transfer history'), findsWidgets);

        expect(tester.takeException(), isNull);
        await tester.runAsync(() => engine.dispose());
      });
    }

    testWidgets('supports Windows Alt+Left and Alt+Right shortcuts', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final engine = _createTestEngine(TargetPlatform.windows);
      await tester.pumpWidget(
        NoCapSenderApp(
          engine: engine,
          testPlatform: TargetPlatform.windows,
          skipStartupHardwareCheck: true,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.text('What would you like to send?'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('Share anything.'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(find.text('What would you like to send?'), findsOneWidget);
      await tester.runAsync(() => engine.dispose());
    });

    testWidgets('renders all 5 modals + FileHandlingModal without overflow', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(900, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final engine = _createTestEngine(TargetPlatform.windows);
      await tester.pumpWidget(
        NoCapSenderApp(
          engine: engine,
          testPlatform: TargetPlatform.windows,
          skipStartupHardwareCheck: true,
        ),
      );
      await tester.pumpAndSettle();

      BuildContext ctx = tester.element(find.text('Share anything.'));

      WirelessApprovalModal.show(ctx);
      await tester.pumpAndSettle();
      expect(find.text('Enable wireless features'), findsOneWidget);
      await tester.tap(find.text('Review Privacy & Permissions'));
      await tester.pumpAndSettle();
      expect(find.text('Privacy, Permissions & Security'), findsOneWidget);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not Now'));
      await tester.pumpAndSettle();

      ctx = tester.element(find.text('Share anything.'));
      SameNetworkDiscoveryModal.show(ctx);
      await tester.pumpAndSettle();
      expect(find.text('Nearby devices available'), findsOneWidget);
      await tester.tap(find.text('Continue searching for other devices'));
      await tester.pumpAndSettle();

      ctx = tester.element(find.text('Share anything.'));
      QrPairingModal.show(ctx);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('QR Pairing'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      ctx = tester.element(find.text('Share anything.'));
      final req = IncomingTransferRequest(
        transferId: 'tx-modal-test',
        peerId: 'peer-test',
        peerName: 'Pixel 9 Pro',
        sasCode: '482 910',
        files: const [(name: 'Photo.jpg', sizeBytes: 1024000)],
        totalBytes: 1024000,
        isTrustedPeer: false,
        approvalCompleter: Completer<bool>(),
      );
      IncomingApprovalModal.show(ctx, request: req);
      await tester.pumpAndSettle();
      expect(find.text('Incoming transfer'), findsOneWidget);
      expect(find.text('482 910'), findsOneWidget);
      await tester.tap(find.text('Reject'));
      await tester.pumpAndSettle();

      ctx = tester.element(find.text('Share anything.'));
      ConnectionErrorDialog.show(ctx, reason: 'Sample connection timeout');
      await tester.pumpAndSettle();
      expect(find.text('Connection failed'), findsOneWidget);
      await tester.tap(find.text('Switch to 2.4 GHz'));
      await tester.pumpAndSettle();

      ctx = tester.element(find.text('Share anything.'));
      FileHandlingModal.show(ctx);
      await tester.pumpAndSettle();
      expect(find.text('Manage received files'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await tester.runAsync(() => engine.dispose());
    });

    testWidgets(
      'Windows queues CLI initialSharedPaths and toggles SendTo in Settings',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(900, 680);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('nocap_cli_test_'),
        );
        addTearDown(() => tempDir?.delete(recursive: true));
        final sharedFile = File('${tempDir!.path}/report.pdf');
        await tester.runAsync(
          () => sharedFile.writeAsBytes(List<int>.filled(64, 7)),
        );

        final mockBridge = MockPlatformBridge();
        final engine = NoCapSenderEngine.create(
          keyStorage: InMemoryKeyStorageBackend(),
          platformBridge: mockBridge,
          deviceId: 'test-win-cli',
          deviceName: 'PC-CLI-Test',
          enableLanDiscoverySocket: false,
          defaultListenPort: 0,
        );

        await tester.runAsync(() => engine.initialize());
        await tester.pumpWidget(
          NoCapSenderApp(
            engine: engine,
            testPlatform: TargetPlatform.windows,
            skipStartupHardwareCheck: true,
            initialSharedPaths: <String>[sharedFile.path],
          ),
        );
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.text('What would you like to send?'), findsOneWidget);
        expect(find.text('report.pdf'), findsOneWidget);
        expect(find.text('1 file'), findsOneWidget);

        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        expect(find.text("Add to Windows 'Send to' menu"), findsOneWidget);

        await tester.ensureVisible(find.text("Add to Windows 'Send to' menu"));
        await tester.pumpAndSettle();
        await tester.tap(find.text("Add to Windows 'Send to' menu"));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pumpAndSettle();
        expect(mockBridge.windowsSendToEnabled, isTrue);

        expect(tester.takeException(), isNull);
        await tester.runAsync(() => engine.dispose());
      },
    );

    testWidgets(
      'Android handles cold-start and live Share Sheet files and text',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final tempDir = await tester.runAsync(
          () => Directory.systemTemp.createTemp('nocap_share_test_'),
        );
        addTearDown(() => tempDir?.delete(recursive: true));
        final sharedPhoto = File('${tempDir!.path}/vacation.jpg');
        await tester.runAsync(
          () => sharedPhoto.writeAsBytes(List<int>.filled(128, 3)),
        );

        final mockBridge = MockPlatformBridge()
          ..initialSharedPayload = SharedIncomingPayload(
            paths: <String>[sharedPhoto.path],
          );
        final engine = NoCapSenderEngine.create(
          keyStorage: InMemoryKeyStorageBackend(),
          platformBridge: mockBridge,
          deviceId: 'test-android-share',
          deviceName: 'Pixel-Share-Test',
          enableLanDiscoverySocket: false,
          defaultListenPort: 0,
        );

        await tester.runAsync(() => engine.initialize());
        await tester.pumpWidget(
          NoCapSenderApp(
            engine: engine,
            testPlatform: TargetPlatform.android,
            skipStartupHardwareCheck: true,
          ),
        );
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.text('What would you like to send?'), findsOneWidget);
        expect(find.text('vacation.jpg'), findsOneWidget);

        mockBridge.emitShareIntent(
          const SharedIncomingPayload(text: 'Hello from Share Sheet'),
        );
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(find.text('Send & type text'), findsWidgets);
        expect(find.text('Hello from Share Sheet'), findsOneWidget);

        expect(tester.takeException(), isNull);
        await tester.runAsync(() => engine.dispose());
      },
    );
  });
}
