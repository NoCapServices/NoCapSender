import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/app.dart';
import 'package:window_manager/window_manager.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final initialSharedPaths = args
      .map((arg) => arg.trim())
      .where((arg) => arg.isNotEmpty)
      .where((arg) {
        try {
          return FileSystemEntity.isFileSync(arg);
        } catch (_) {
          return false;
        }
      })
      .toList(growable: false);

  if (!kIsWeb && Platform.isWindows) {
    await windowManager.ensureInitialized();
    const windowOptions = WindowOptions(
      size: Size(900, 680),
      minimumSize: Size(420, 600),
      center: true,
      title: 'NoCapSender',
      titleBarStyle: TitleBarStyle.normal,
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  }

  runApp(NoCapSenderApp(initialSharedPaths: initialSharedPaths));
}
