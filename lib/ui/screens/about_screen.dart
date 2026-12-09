import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/ui/widgets/elevated_surface_card.dart';
import 'package:nocapsender/ui/widgets/page_header_banner.dart';
import 'package:nocapsender/ui/widgets/squircle_icon_box.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';

/// Settings -> MORE -> About NoCapSender page.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeaderBanner(
          title: 'NoCapSender \u2014 Version 1.0.0',
          subtitle: 'Built by NoCap Services',
          trailing: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.asset(
              'assets/images/app_logo.png',
              width: 52,
              height: 52,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StatusPill(
              label: '100% Offline',
              tone: StatusPillTone.positive,
              leadingIcon: LucideIcons.wifiOff,
            ),
            StatusPill(
              label: 'Subscription-Free',
              tone: StatusPillTone.positive,
              leadingIcon: LucideIcons.heartHandshake,
            ),
            StatusPill(
              label: 'Zero Cloud',
              tone: StatusPillTone.neutral,
              leadingIcon: LucideIcons.cloudOff,
            ),
            StatusPill(
              label: 'End-to-End Encrypted',
              tone: StatusPillTone.positive,
              leadingIcon: LucideIcons.shieldCheck,
            ),
          ],
        ),
        const SizedBox(height: 22),
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SquircleIconBox.primary(icon: LucideIcons.sparkles),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'The NoCap Services Promise',
                      style: textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'NoCapSender is 100% subscription-free with zero paywalls, zero ads, no accounts or logins, and no artificial file-size or transfer-speed caps. Your local hardware bandwidth is the only limit.',
                style: textTheme.bodyLarge,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ElevatedSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const SquircleIconBox.secondary(icon: LucideIcons.gauge),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Extensively Tested for Real-World Reliability',
                      style: textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const _AboutBulletRow(
                icon: LucideIcons.hardDrive,
                title: 'Multi-Gigabyte Chunked Streaming',
                description: 'Verified 128 KB RandomAccessFile disk streaming keeps memory usage flat across huge batches and validates every byte with full-file SHA-256 checksums.',
              ),
              const SizedBox(height: 12),
              const _AboutBulletRow(
                icon: LucideIcons.wifi,
                title: '5 GHz / 2.4 GHz Dual-Band Hotspot Switching',
                description: 'Automatically negotiates high-throughput 5 GHz peer links when both radios support it, with seamless 2.4 GHz fallback for maximum device compatibility.',
              ),
              const SizedBox(height: 12),
              const _AboutBulletRow(
                icon: LucideIcons.qrCode,
                title: 'Offline Ephemeral QR Pairing',
                description: 'Spins up temporary hotspots with 24-character CSPRNG passphrases and 120-second single-use tokens when local broadcast discovery is blocked.',
              ),
              const SizedBox(height: 12),
              const _AboutBulletRow(
                icon: LucideIcons.keyboard,
                title: 'Low-Latency Android-to-Windows Live Typing',
                description: 'Delivers encrypted keystrokes and text blocks directly to the focused Windows application via native Win32 SendInput Unicode injection.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AboutBulletRow extends StatelessWidget {
  const _AboutBulletRow({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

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
              Text(title, style: textTheme.titleMedium),
              const SizedBox(height: 3),
              Text(description, style: textTheme.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}
