/// Platform type of a local or remote NoCapSender peer.
enum DevicePlatform {
  windows('Windows PC'),
  android('Android Phone');

  const DevicePlatform(this.label);
  final String label;
}

/// Availability state shown on discovery & paired device cards.
enum DeviceAvailability {
  ready('Ready'),
  connected('Connected'),
  sameNetwork('Same Wi-Fi'),
  busy('Busy');

  const DeviceAvailability(this.label);
  final String label;
}

/// Immutable representation of a paired or discovered peer device.
class PeerDevice {
  const PeerDevice({
    required this.id,
    required this.name,
    required this.platform,
    this.isTrusted = false,
    this.availability = DeviceAvailability.ready,
    this.statusSubtitle = 'Ready to connect',
    this.lastSeenLabel = 'Just now',
  });

  final String id;
  final String name;
  final DevicePlatform platform;
  final bool isTrusted;
  final DeviceAvailability availability;
  final String statusSubtitle;
  final String lastSeenLabel;

  PeerDevice copyWith({
    String? id,
    String? name,
    DevicePlatform? platform,
    bool? isTrusted,
    DeviceAvailability? availability,
    String? statusSubtitle,
    String? lastSeenLabel,
  }) {
    return PeerDevice(
      id: id ?? this.id,
      name: name ?? this.name,
      platform: platform ?? this.platform,
      isTrusted: isTrusted ?? this.isTrusted,
      availability: availability ?? this.availability,
      statusSubtitle: statusSubtitle ?? this.statusSubtitle,
      lastSeenLabel: lastSeenLabel ?? this.lastSeenLabel,
    );
  }
}
