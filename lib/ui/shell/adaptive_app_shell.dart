import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/navigation_controller.dart';
import 'package:nocapsender/controllers/receive_controller.dart';
import 'package:nocapsender/controllers/send_controller.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/controllers/text_controller.dart';
import 'package:nocapsender/domain/models/app_route.dart';
import 'package:nocapsender/engine/connection/connection_manager.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';
import 'package:nocapsender/engine/platform/platform_bridge.dart';
import 'package:nocapsender/ui/modals/connection_error_dialog.dart';
import 'package:nocapsender/ui/modals/incoming_approval_modal.dart';
import 'package:nocapsender/ui/modals/same_network_discovery_modal.dart';
import 'package:nocapsender/ui/modals/wireless_approval_modal.dart';
import 'package:nocapsender/ui/screens/about_screen.dart';
import 'package:nocapsender/ui/screens/history_screen.dart';
import 'package:nocapsender/ui/screens/home_screen.dart';
import 'package:nocapsender/ui/screens/privacy_security_screen.dart';
import 'package:nocapsender/ui/screens/receive_screen.dart';
import 'package:nocapsender/ui/screens/send_screen.dart';
import 'package:nocapsender/ui/screens/settings_screen.dart';
import 'package:nocapsender/ui/screens/text_screen.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:provider/provider.dart';

/// Shared adaptive application shell implementing Windows browser-style navigation,
/// Android mobile header, on-demand discovery lifecycle, and engine modal listeners.
class AdaptiveAppShell extends StatefulWidget {
  const AdaptiveAppShell({super.key});

  @override
  State<AdaptiveAppShell> createState() => _AdaptiveAppShellState();
}

class _AdaptiveAppShellState extends State<AdaptiveAppShell> {
  AppPage? _lastPage;
  bool _wirelessDialogOpen = false;
  bool _sameNetworkDialogOpen = false;
  bool _incomingDialogOpen = false;
  bool _errorDialogOpen = false;

  NavigationController? _navCtrl;
  SettingsController? _settingsCtrl;
  SendController? _sendCtrl;
  ReceiveController? _receiveCtrl;
  StreamSubscription<ConnectionStatusEvent>? _connSub;
  StreamSubscription<SharedIncomingPayload>? _shareSub;
  bool _checkedInitialShare = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nav = context.read<NavigationController>();
    final settings = context.read<SettingsController>();
    final send = context.read<SendController>();
    final receive = context.read<ReceiveController>();
    final engine = context.read<NoCapSenderEngine>();

    if (_navCtrl != nav) {
      _navCtrl?.removeListener(_onRouteChanged);
      _navCtrl = nav..addListener(_onRouteChanged);
      _lastPage = nav.currentPage;
    }
    if (_settingsCtrl != settings) {
      _settingsCtrl?.removeListener(_onSettingsChanged);
      _settingsCtrl = settings..addListener(_onSettingsChanged);
    }
    if (_sendCtrl != send) {
      _sendCtrl?.removeListener(_onSendChanged);
      _sendCtrl = send..addListener(_onSendChanged);
    }
    if (_receiveCtrl != receive) {
      _receiveCtrl?.removeListener(_onReceiveChanged);
      _receiveCtrl = receive..addListener(_onReceiveChanged);
    }
    _connSub ??= engine.connectionManager.statusStream.listen(
      _onConnectionStatus,
    );
    _shareSub ??= engine.platformBridge.shareIntentEvents.listen(
      (payload) => unawaited(_handleIncomingSharePayload(payload)),
    );
    if (!_checkedInitialShare) {
      _checkedInitialShare = true;
      unawaited(_consumeInitialShare(engine));
    }
  }

  Future<void> _consumeInitialShare(NoCapSenderEngine engine) async {
    try {
      final payload = await engine.platformBridge.getInitialSharedPayload();
      if (payload != null && mounted) {
        await _handleIncomingSharePayload(payload);
      }
    } catch (_) {}
  }

  Future<void> _handleIncomingSharePayload(
    SharedIncomingPayload payload,
  ) async {
    if (!mounted || payload.isEmpty) return;
    final nav = _navCtrl ?? context.read<NavigationController>();
    final send = _sendCtrl ?? context.read<SendController>();
    final textCtrl = context.read<TextController>();

    if (payload.paths.isNotEmpty) {
      await send.addFilesFromPaths(payload.paths);
      if (mounted && nav.currentPage != AppPage.send) {
        nav.navigateTo(AppPage.send);
      }
      return;
    }

    if (payload.text.trim().isNotEmpty) {
      textCtrl.setSharedText(payload.text);
      if (mounted && nav.currentPage != AppPage.text) {
        nav.navigateTo(AppPage.text);
      }
    }
  }

  void _onRouteChanged() {
    final nav = _navCtrl;
    if (nav == null || !mounted) return;
    final next = nav.currentPage;
    final prev = _lastPage;
    if (next == prev) return;
    _lastPage = next;

    final send = context.read<SendController>();
    final receive = context.read<ReceiveController>();
    final text = context.read<TextController>();

    if (prev == AppPage.send) unawaited(send.onLeaveSendPage());
    if (prev == AppPage.receive) unawaited(receive.onLeaveReceivePage());
    if (prev == AppPage.text) unawaited(text.onLeaveTextPage());

    if (next == AppPage.send) unawaited(send.onEnterSendPage());
    if (next == AppPage.receive) unawaited(receive.onEnterReceivePage());
    if (next == AppPage.text) unawaited(text.onEnterTextPage());
  }

  void _onSettingsChanged() {
    final settings = _settingsCtrl;
    if (settings == null || !mounted) return;
    if (settings.needsWirelessApproval && !_wirelessDialogOpen) {
      _wirelessDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await WirelessApprovalModal.show(context);
        _wirelessDialogOpen = false;
      });
    }
  }

  void _onSendChanged() {
    final send = _sendCtrl;
    if (send == null || !mounted) return;
    if (send.pendingSameNetworkPeer != null && !_sameNetworkDialogOpen) {
      _sameNetworkDialogOpen = true;
      send.consumeSameNetworkPopup();
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await SameNetworkDiscoveryModal.show(context);
        _sameNetworkDialogOpen = false;
      });
    }
  }

  void _onReceiveChanged() {
    final receive = _receiveCtrl;
    if (receive == null || !mounted) return;
    final req = receive.pendingRequest;
    if (req != null && !_incomingDialogOpen) {
      _incomingDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await IncomingApprovalModal.show(context, request: req);
        _incomingDialogOpen = false;
      });
    }
  }

  void _onConnectionStatus(ConnectionStatusEvent event) {
    if (!mounted) return;
    if (event.state == ConnectionStateKind.failed &&
        event.failure != null &&
        !_errorDialogOpen) {
      _errorDialogOpen = true;
      final failure = event.failure!;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await ConnectionErrorDialog.show(
          context,
          reason: failure.message,
          canRetry: failure.canRetry,
          canFallbackToQr: failure.canFallbackToQr,
          canFallbackTo24Ghz: failure.canFallbackTo24Ghz,
          requiresLocation: failure.requiresLocation,
        );
        _errorDialogOpen = false;
      });
    }
  }

  @override
  void dispose() {
    _navCtrl?.removeListener(_onRouteChanged);
    _settingsCtrl?.removeListener(_onSettingsChanged);
    _sendCtrl?.removeListener(_onSendChanged);
    _receiveCtrl?.removeListener(_onReceiveChanged);
    unawaited(_connSub?.cancel());
    unawaited(_shareSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nav = context.watch<NavigationController>();
    final colors = context.colors;

    return PopScope(
      canPop: !nav.canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && nav.canGoBack) {
          nav.goBack();
        }
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          if (nav.isWindows)
            const SingleActivator(
              LogicalKeyboardKey.arrowLeft,
              alt: true,
            ): () =>
                nav.goBack(),
          if (nav.isWindows)
            const SingleActivator(
              LogicalKeyboardKey.arrowRight,
              alt: true,
            ): () =>
                nav.goForward(),
        },
        child: Focus(
          autofocus: true,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              if (!nav.isWindows) return;
              if ((event.buttons & kBackMouseButton) != 0) {
                nav.goBack();
              } else if ((event.buttons & kForwardMouseButton) != 0) {
                nav.goForward();
              }
            },
            child: Builder(
              builder: (context) {
                final scaffold = Scaffold(
                  backgroundColor: colors.canvas,
                  appBar: PreferredSize(
                    preferredSize: const Size.fromHeight(60),
                    child: _AdaptiveTopBar(nav: nav),
                  ),
                  body: SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 20,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: AppTheme.maxContentWidth,
                          ),
                          child: _buildCurrentScreen(nav.currentPage),
                        ),
                      ),
                    ),
                  ),
                );
                if (!nav.isWindows) return scaffold;
                return DropTarget(
                  onDragEntered: (_) =>
                      context.read<SendController>().setDropzoneActive(true),
                  onDragExited: (_) =>
                      context.read<SendController>().setDropzoneActive(false),
                  onDragDone: (details) async {
                    final send = context.read<SendController>();
                    send.setDropzoneActive(false);
                    final paths = details.files
                        .map((f) => f.path)
                        .where((p) => p.isNotEmpty)
                        .toList(growable: false);
                    if (paths.isEmpty) return;
                    await send.addFilesFromPaths(paths);
                    if (mounted && nav.currentPage != AppPage.send) {
                      nav.navigateTo(AppPage.send);
                    }
                  },
                  child: scaffold,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentScreen(AppPage page) {
    return switch (page) {
      AppPage.home => const HomeScreen(),
      AppPage.send => const SendScreen(),
      AppPage.receive => const ReceiveScreen(),
      AppPage.text => const TextScreen(),
      AppPage.settings => const SettingsScreen(),
      AppPage.history => const HistoryScreen(),
      AppPage.about => const AboutScreen(),
      AppPage.privacy => const PrivacySecurityScreen(),
    };
  }
}

class _AdaptiveTopBar extends StatelessWidget {
  const _AdaptiveTopBar({required this.nav});

  final NavigationController nav;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isHome = nav.currentPage == AppPage.home;

    return Container(
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(bottom: BorderSide(color: colors.border, width: 1)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: nav.isWindows
                ? _buildWindowsBar(context, isHome)
                : _buildAndroidBar(context, isHome),
          ),
        ),
      ),
    );
  }

  Widget _buildWindowsBar(BuildContext context, bool isHome) {
    final compact = MediaQuery.sizeOf(context).width < 500;
    final gap = compact ? 6.0 : 8.0;

    return Row(
      children: [
        _HeaderSquareButton(
          icon: LucideIcons.arrowLeft,
          tooltip: 'Back (Alt+Left)',
          onPressed: nav.canGoBack ? nav.goBack : null,
        ),
        SizedBox(width: gap),
        _HeaderSquareButton(
          icon: LucideIcons.arrowRight,
          tooltip: 'Forward (Alt+Right)',
          onPressed: nav.canGoForward ? nav.goForward : null,
        ),
        SizedBox(width: gap),
        Expanded(
          child: Center(
            child: isHome
                ? _AppBrandTitle(compact: compact)
                : Text(
                    nav.currentPage.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
          ),
        ),
        SizedBox(width: gap),
        _HeaderSquareButton(
          icon: LucideIcons.clock,
          tooltip: 'Transfer history',
          isActive: nav.currentPage == AppPage.history,
          onPressed: () => nav.navigateTo(AppPage.history),
        ),
        SizedBox(width: gap),
        _HeaderSquareButton(
          icon: LucideIcons.settings,
          tooltip: 'Settings',
          isActive: nav.currentPage == AppPage.settings,
          onPressed: () => nav.navigateTo(AppPage.settings),
        ),
      ],
    );
  }

  Widget _buildAndroidBar(BuildContext context, bool isHome) {
    if (isHome) {
      return Row(
        children: [
          const _AppBrandTitle(),
          const Spacer(),
          _HeaderSquareButton(
            icon: LucideIcons.settings,
            tooltip: 'Settings',
            onPressed: () => nav.navigateTo(AppPage.settings),
          ),
        ],
      );
    }

    return Row(
      children: [
        _HeaderSquareButton(
          icon: LucideIcons.arrowLeft,
          tooltip: 'Back',
          onPressed: nav.canGoBack ? nav.goBack : nav.goHome,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            nav.currentPage.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        const SizedBox(width: 8),
        _HeaderSquareButton(
          icon: LucideIcons.clock,
          tooltip: 'Transfer history',
          isActive: nav.currentPage == AppPage.history,
          onPressed: () => nav.navigateTo(AppPage.history),
        ),
      ],
    );
  }
}

class _AppBrandTitle extends StatelessWidget {
  const _AppBrandTitle({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final logoSize = compact ? 24.0 : 28.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: Image.asset(
            'assets/images/app_logo.png',
            width: logoSize,
            height: logoSize,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
          ),
        ),
        SizedBox(width: compact ? 6 : 10),
        Flexible(
          child: Text(
            'NoCapSender',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontSize: compact ? 16 : 18),
          ),
        ),
      ],
    );
  }
}

class _HeaderSquareButton extends StatelessWidget {
  const _HeaderSquareButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.isActive = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onPressed != null;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: isActive
            ? colors.primaryContainer
            : enabled
            ? colors.surface
            : colors.canvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: BorderSide(
            color: isActive
                ? colors.primaryContainer
                : enabled
                ? colors.border
                : colors.border.withValues(alpha: 0.45),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              icon,
              size: 18,
              color: isActive
                  ? colors.onPrimaryContainer
                  : enabled
                  ? colors.primaryText
                  : colors.secondaryText.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }
}
