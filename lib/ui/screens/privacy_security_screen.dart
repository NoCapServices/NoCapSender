import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/elevated_surface_card.dart';
import 'package:nocapsender/ui/widgets/page_header_banner.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';

/// Settings -> MORE -> Privacy Policy, Honest Permissions & Security screen.
class PrivacySecurityScreen extends StatelessWidget {
  const PrivacySecurityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PrivacySecurityContent();
  }
}

/// Modal wrapper used from the Startup Wireless Approval Popup so users can review
/// exact permission usage and zero-trust guarantees before granting OS permissions.
class PrivacySecurityModal extends StatelessWidget {
  const PrivacySecurityModal({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const PrivacySecurityModal(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 620),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Privacy, Permissions & Security',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(LucideIcons.x, size: 20),
                    tooltip: 'Close',
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: context.colors.border),
            const Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(20),
                child: PrivacySecurityContent(compactHeader: true),
              ),
            ),
            Divider(height: 1, color: context.colors.border),
            Padding(
              padding: const EdgeInsets.all(14),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Got it'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared structured content for Zero Data Collection, Honest Permissions, and Zero-Trust Security.
class PrivacySecurityContent extends StatelessWidget {
  const PrivacySecurityContent({super.key, this.compactHeader = false});

  final bool compactHeader;

  static const List<
    ({IconData icon, String title, String badge, String detail})
  >
  _permissions = [
    (
      icon: LucideIcons.wifi,
      title: 'Nearby Wi-Fi Devices',
      badge: 'neverForLocation',
      detail: 'Android 13+ permission used exclusively for local Wi-Fi Direct and LocalOnlyHotspot negotiation without requesting GPS location.',
    ),
    (
      icon: LucideIcons.bluetooth,
      title: 'Bluetooth Scan / Connect / Advertise',
      badge: 'neverForLocation',
      detail: 'Broadcasts and scans compact BLE discovery beacons only while Send, Receive, or Text is open. Stops immediately on exit or link verification.',
    ),
    (
      icon: LucideIcons.mapPinOff,
      title: 'Legacy Android Location',
      badge: 'maxSdkVersion="32"',
      detail: 'Required by Android 12 and earlier OS versions to discover local Wi-Fi/BLE peers. GPS coordinates are never read, stored, or transmitted.',
    ),
    (
      icon: LucideIcons.camera,
      title: 'Camera',
      badge: 'QR Scan Only',
      detail: 'Used strictly when you open the Scan QR tab to pair with another device. Never accessed in the background.',
    ),
    (
      icon: LucideIcons.folderLock,
      title: 'Media & Storage',
      badge: 'Sandboxed Paths',
      detail: 'Reads only the files you explicitly select to send and saves incoming files strictly inside your configured Save location (path-traversal stripped).',
    ),
    (
      icon: LucideIcons.laptop,
      title: 'Windows SendInput & Private Firewall',
      badge: 'Windows Host',
      detail: 'Win32 SendInput injects Android-relayed keystrokes into your active window, and local firewall access allows direct LAN TCP/UDP (ports 48290/48291) on Private networks.',
    ),
  ];

  static const List<({String title, String detail})> _securitySpecs = [
    (
      title: 'Ed25519 Hardware-Backed Identity Pinning',
      detail: 'Long-term 256-bit Ed25519 keys stored in Android Keystore and Windows DPAPI / Credential Locker with Trust-On-First-Use (TOFU) fingerprint pinning.',
    ),
    (
      title: 'Ephemeral X25519 + HKDF-SHA256 Forward Secrecy',
      detail: 'Fresh single-use X25519 keypairs generated in RAM for every session, authenticated by Ed25519 signatures and bound to the full handshake transcript hash.',
    ),
    (
      title: 'ChaCha20-Poly1305 AEAD & Replay Protection',
      detail: 'Every binary control, file chunk, and keystroke frame is encrypted and authenticated with strictly incrementing 64-bit counter nonces (0, 1, 2...).',
    ),
    (
      title: 'SHA-256 Integrity, 120s QR Tokens & 6-Digit SAS',
      detail: 'Full-file SHA-256 verification before marking transfers Completed, single-use 120-second expiring QR tokens, and 6-digit SAS verification for unknown peers.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compactHeader) ...[
          const PageHeaderBanner(
            title: 'Privacy & Security',
            subtitle: 'Transparent, zero-trust architecture built for 100% offline local transfers.',
          ),
          const SizedBox(height: 22),
        ],
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SquircleIconBox.primary(icon: LucideIcons.shieldCheck),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Zero Data Collection',
                      style: textTheme.titleLarge,
                    ),
                  ),
                  const StatusPill(
                    label: '100% Air-Gapped',
                    tone: StatusPillTone.positive,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'NoCapSender operates 100% offline over your local Wi-Fi or direct ephemeral hotspot. There is zero telemetry, zero analytics, zero crash reporting to external servers, and zero cloud relays.',
                style: textTheme.bodyLarge,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text('HONEST PERMISSION BREAKDOWN', style: textTheme.labelMedium),
        const SizedBox(height: 10),
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _permissions.length; i++) ...[
                if (i > 0) ...[
                  const SizedBox(height: 12),
                  Divider(height: 1, color: context.colors.border),
                  const SizedBox(height: 12),
                ],
                _PermissionDetailRow(
                  icon: _permissions[i].icon,
                  title: _permissions[i].title,
                  badge: _permissions[i].badge,
                  detail: _permissions[i].detail,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text('ZERO-TRUST CRYPTOGRAPHIC SUMMARY', style: textTheme.labelMedium),
        const SizedBox(height: 10),
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _securitySpecs.length; i++) ...[
                if (i > 0) ...[
                  const SizedBox(height: 12),
                  Divider(height: 1, color: context.colors.border),
                  const SizedBox(height: 12),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SquircleIconBox.secondary(
                      icon: LucideIcons.lock,
                      size: 36,
                      iconSize: 17,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _securitySpecs[i].title,
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _securitySpecs[i].detail,
                            style: textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PermissionDetailRow extends StatelessWidget {
  const _PermissionDetailRow({
    required this.icon,
    required this.title,
    required this.badge,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String badge;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SquircleIconBox.secondary(icon: icon, size: 36, iconSize: 18),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(title, style: textTheme.titleMedium),
                  StatusPill(label: badge, tone: StatusPillTone.neutral),
                ],
              ),
              const SizedBox(height: 4),
              Text(detail, style: textTheme.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}
