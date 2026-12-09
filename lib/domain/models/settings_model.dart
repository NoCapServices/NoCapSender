import 'package:material_ui/material_ui.dart';

/// Supported theme preferences.
enum AppThemePreference {
  light('Light', ThemeMode.light),
  dark('Dark', ThemeMode.dark),
  system('System', ThemeMode.system);

  const AppThemePreference(this.label, this.themeMode);

  final String label;
  final ThemeMode themeMode;
}

/// Hotspot frequency bands selectable in Settings.
enum HotspotBand {
  ghz24('2.4 GHz'),
  ghz5('5 GHz'),
  auto('Auto');

  const HotspotBand(this.label);
  final String label;
}

/// Sending permission policies.
enum SendPermissionPolicy {
  allowed('Allowed'),
  askEveryTime('Ask every time');

  const SendPermissionPolicy(this.label);
  final String label;
}

/// Receiving permission policies.
enum ReceivePermissionPolicy {
  askEveryTransfer('Ask for every transfer'),
  alwaysAsk('Always ask'),
  trustedDevices('Trusted devices'),
  manualOnly('Manual only');

  const ReceivePermissionPolicy(this.label);
  final String label;
}
