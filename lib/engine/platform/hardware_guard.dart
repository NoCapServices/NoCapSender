import 'package:nocapsender/engine/platform/platform_bridge.dart';

/// Checks OS wireless radio states (Wi-Fi, Bluetooth, 5 GHz capability) and runtime permissions.
class HardwareGuard {
  const HardwareGuard(this._bridge);

  final PlatformBridge _bridge;

  /// Queries current Wi-Fi, Bluetooth, 5 GHz capability, and permission status without opening prompts.
  Future<RadioStatus> checkRadiosAndPermissions() => _bridge.getRadioStatus();

  /// Requests missing OS permissions and launches native wireless activation panels when approved.
  Future<bool> requestEnableRadiosAndPermissions({
    bool openSystemPanels = true,
  }) => _bridge.requestPermissionsAndRadios(openSystemPanels: openSystemPanels);
}
