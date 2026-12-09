import 'dart:async';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/controllers/navigation_controller.dart';
import 'package:nocapsender/controllers/receive_controller.dart';
import 'package:nocapsender/controllers/send_controller.dart';
import 'package:nocapsender/domain/models/app_route.dart';
import 'package:nocapsender/engine/pairing/qr_pairing_service.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';
import 'package:nocapsender/ui/widgets/status_pill.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Modal 3: Tabbed QR Show / Scan Modal wired directly to [QrPairingService].
class QrPairingModal extends StatefulWidget {
  const QrPairingModal({super.key, this.initialTab = 0});

  final int initialTab;

  static Future<bool?> show(BuildContext context, {int initialTab = 0}) {
    return showDialog<bool>(
      context: context,
      builder: (_) => QrPairingModal(initialTab: initialTab),
    );
  }

  @override
  State<QrPairingModal> createState() => _QrPairingModalState();
}

class _QrPairingModalState extends State<QrPairingModal>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _qrInputController = TextEditingController();
  Timer? _countdownTimer;

  QrPairingPayload? _activePayload;
  int _secondsRemaining = 120;
  bool _loadingQr = true;
  bool _connecting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    );
    unawaited(_generateQrSession());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _tabController.dispose();
    _qrInputController.dispose();
    super.dispose();
  }

  Future<void> _generateQrSession() async {
    _countdownTimer?.cancel();
    setState(() {
      _loadingQr = true;
      _errorMessage = null;
    });
    try {
      final nav = context.read<NavigationController>();
      final payload = nav.currentPage == AppPage.receive
          ? await context.read<ReceiveController>().createShowQrSession()
          : await context.read<SendController>().createShowQrSession();
      if (!mounted) return;
      setState(() {
        _activePayload = payload;
        _secondsRemaining = 120;
        _loadingQr = false;
      });
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_secondsRemaining <= 1) {
          unawaited(_generateQrSession());
        } else {
          setState(() => _secondsRemaining--);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingQr = false;
        _errorMessage = e.toString();
      });
    }
  }

  String get _formattedCountdown {
    final m = (_secondsRemaining ~/ 60).toString().padLeft(2, '0');
    final s = (_secondsRemaining % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _connectWithQrPayload(String rawQr) async {
    if (rawQr.trim().isEmpty) return;
    setState(() {
      _connecting = true;
      _errorMessage = null;
    });

    final nav = context.read<NavigationController>();
    final ok = nav.currentPage == AppPage.receive
        ? await context.read<ReceiveController>().connectViaQrString(rawQr)
        : await context.read<SendController>().connectViaQrString(rawQr);

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _connecting = false;
        _errorMessage = 'QR pairing failed or code expired.';
      });
    }
  }

  Future<void> _pasteQrFromClipboard() async {
    final clipText = await Pasteboard.text;
    if (clipText != null && clipText.trim().startsWith('nocapsender://')) {
      _qrInputController.text = clipText.trim();
      await _connectWithQrPayload(clipText.trim());
      return;
    }
    setState(() {
      _errorMessage = 'No valid NoCapSender QR payload found in clipboard.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isWindows = context.watch<NavigationController>().isWindows;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('QR Pairing', style: textTheme.titleLarge),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(LucideIcons.x, size: 20),
                    tooltip: 'Close',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.canvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: TabBar(
                  controller: _tabController,
                  indicatorSize: TabBarIndicatorSize.tab,
                  dividerColor: Colors.transparent,
                  indicator: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: colors.border),
                  ),
                  labelColor: colors.primaryText,
                  unselectedLabelColor: colors.secondaryText,
                  labelStyle: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                  tabs: const [
                    Tab(text: 'Show QR'),
                    Tab(text: 'Scan QR'),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 350,
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    SingleChildScrollView(
                      child: _ShowQrTab(
                        payload: _activePayload,
                        isLoading: _loadingQr,
                        countdown: _formattedCountdown,
                        onRegenerate: _generateQrSession,
                      ),
                    ),
                    SingleChildScrollView(
                      child: _ScanQrTab(
                        isWindows: isWindows,
                        connecting: _connecting,
                        errorMessage: _errorMessage,
                        controller: _qrInputController,
                        onConnect: () =>
                            _connectWithQrPayload(_qrInputController.text),
                        onPasteQrImage: _pasteQrFromClipboard,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShowQrTab extends StatelessWidget {
  const _ShowQrTab({
    required this.payload,
    required this.isLoading,
    required this.countdown,
    required this.onRegenerate,
  });

  final QrPairingPayload? payload;
  final bool isLoading;
  final String countdown;
  final VoidCallback onRegenerate;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    if (isLoading || payload == null) {
      return const SizedBox(
        height: 280,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: QrImageView(
            data: payload!.toQrString(),
            version: QrVersions.auto,
            size: 164,
            backgroundColor: Colors.white,
            eyeStyle: const QrEyeStyle(
              eyeShape: QrEyeShape.square,
              color: Color(0xFF111111),
            ),
            dataModuleStyle: const QrDataModuleStyle(
              dataModuleShape: QrDataModuleShape.square,
              color: Color(0xFF111111),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            StatusPill(
              label: payload!.band,
              tone: StatusPillTone.positive,
              leadingIcon: LucideIcons.wifi,
            ),
            StatusPill(
              label: 'Expires in $countdown',
              tone: StatusPillTone.neutral,
              leadingIcon: LucideIcons.clock,
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: onRegenerate,
          icon: const Icon(LucideIcons.refreshCw, size: 15),
          label: const Text('Refresh QR code'),
        ),
        Text(
          'SSID: ${payload!.ssid} \u2022 Single-use Ed25519 verified token',
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium,
        ),
      ],
    );
  }
}

class _ScanQrTab extends StatelessWidget {
  const _ScanQrTab({
    required this.isWindows,
    required this.connecting,
    required this.errorMessage,
    required this.controller,
    required this.onConnect,
    required this.onPasteQrImage,
  });

  final bool isWindows;
  final bool connecting;
  final String? errorMessage;
  final TextEditingController controller;
  final VoidCallback onConnect;
  final VoidCallback onPasteQrImage;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 140,
          decoration: BoxDecoration(
            color: colors.canvas,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.border),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isWindows ? LucideIcons.webcam : LucideIcons.camera,
                    size: 30,
                    color: colors.secondaryText,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isWindows
                        ? 'Webcam / Clipboard QR scanner'
                        : 'Camera QR scanner ready',
                    style: textTheme.titleMedium,
                  ),
                ],
              ),
              Positioned(
                top: 10,
                right: 10,
                child: StatusPill(
                  label: isWindows ? 'Desktop Cam' : 'Rear Camera',
                  tone: StatusPillTone.neutral,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'Paste nocapsender://pair?d=... payload',
            isDense: true,
          ),
        ),
        if (errorMessage != null) ...[
          const SizedBox(height: 8),
          StatusPill(label: errorMessage!, tone: StatusPillTone.error),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            if (isWindows) ...[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: connecting ? null : onPasteQrImage,
                  icon: const Icon(LucideIcons.clipboardPaste, size: 16),
                  label: const Text('Paste QR Image'),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: FilledButton.icon(
                onPressed: connecting ? null : onConnect,
                icon: const Icon(LucideIcons.scanLine, size: 16),
                label: Text(connecting ? 'Connecting...' : 'Pair & Connect'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
