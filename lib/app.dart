import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/history_controller.dart';
import 'package:nocapsender/controllers/navigation_controller.dart';
import 'package:nocapsender/controllers/receive_controller.dart';
import 'package:nocapsender/controllers/send_controller.dart';
import 'package:nocapsender/controllers/settings_controller.dart';
import 'package:nocapsender/controllers/text_controller.dart';
import 'package:nocapsender/controllers/theme_controller.dart';
import 'package:nocapsender/domain/models/app_route.dart';
import 'package:nocapsender/domain/models/device_model.dart';
import 'package:nocapsender/engine/nocapsender_engine.dart';
import 'package:nocapsender/ui/shell/adaptive_app_shell.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Root application widget wiring Adaptive UI directly to [NoCapSenderEngine].
class NoCapSenderApp extends StatefulWidget {
  const NoCapSenderApp({
    super.key,
    this.engine,
    this.prefs,
    this.testPlatform,
    this.initialThemeMode,
    this.skipStartupHardwareCheck = false,
    this.initialSharedPaths = const <String>[],
  });

  final NoCapSenderEngine? engine;
  final SharedPreferences? prefs;
  final TargetPlatform? testPlatform;
  final ThemeMode? initialThemeMode;
  final bool skipStartupHardwareCheck;
  final List<String> initialSharedPaths;

  @override
  State<NoCapSenderApp> createState() => _NoCapSenderAppState();
}

class _NoCapSenderAppState extends State<NoCapSenderApp> {
  late final NoCapSenderEngine _engine;
  late final NavigationController _navigation;
  late final ThemeController _theme;
  late final SettingsController _settings;
  late final HistoryController _history;
  late final SendController _send;
  late final ReceiveController _receive;
  late final TextController _text;
  late final bool _ownsEngine;

  @override
  void initState() {
    super.initState();
    _ownsEngine = widget.engine == null;
    final platform = widget.testPlatform ?? defaultTargetPlatform;
    final deviceName = _resolveLocalDeviceName(platform);

    _engine =
        widget.engine ??
        NoCapSenderEngine.create(
          deviceId: 'nocap-${platform.name}',
          deviceName: deviceName,
          localPlatform: platform == TargetPlatform.android
              ? DevicePlatform.android
              : DevicePlatform.windows,
        );

    _navigation = NavigationController(testPlatform: widget.testPlatform);
    _theme = ThemeController(prefs: widget.prefs);
    _settings = SettingsController(engine: _engine, prefs: widget.prefs);
    _history = HistoryController(prefs: widget.prefs);
    _send = SendController(
      engine: _engine,
      settings: _settings,
      history: _history,
    );
    _receive = ReceiveController(
      engine: _engine,
      settings: _settings,
      history: _history,
    );
    _text = TextController(engine: _engine, settings: _settings);

    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await _engine.initialize();
    await Future.wait(<Future<void>>[
      _theme.load(),
      _settings.load(),
      _history.load(),
    ]);
    try {
      await _receive.ensureGlobalIncomingListener();
    } catch (_) {}
    if (widget.initialSharedPaths.isNotEmpty) {
      await _send.addFilesFromPaths(widget.initialSharedPaths);
      _navigation.navigateTo(AppPage.send);
    }

    if (!widget.skipStartupHardwareCheck) {
      await _settings.checkStartupRadiosAndPermissions();
    }
  }

  static String _resolveLocalDeviceName(TargetPlatform platform) {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty) return host;
    } catch (_) {}
    return platform == TargetPlatform.android ? 'Android Phone' : 'Windows PC';
  }

  @override
  void dispose() {
    _send.dispose();
    _receive.dispose();
    _text.dispose();
    _settings.dispose();
    _history.dispose();
    _theme.dispose();
    _navigation.dispose();
    if (_ownsEngine) {
      unawaited(_engine.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<NoCapSenderEngine>.value(value: _engine),
        ChangeNotifierProvider<NavigationController>.value(value: _navigation),
        ChangeNotifierProvider<ThemeController>.value(value: _theme),
        ChangeNotifierProvider<SettingsController>.value(value: _settings),
        ChangeNotifierProvider<HistoryController>.value(value: _history),
        ChangeNotifierProvider<SendController>.value(value: _send),
        ChangeNotifierProvider<ReceiveController>.value(value: _receive),
        ChangeNotifierProvider<TextController>.value(value: _text),
      ],
      child: Consumer<ThemeController>(
        builder: (context, themeCtrl, _) {
          return MaterialApp(
            title: 'NoCapSender',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: widget.initialThemeMode ?? themeCtrl.themeMode,
            home: const AdaptiveAppShell(),
          );
        },
      ),
    );
  }
}
