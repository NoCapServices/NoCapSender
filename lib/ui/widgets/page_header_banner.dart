import 'package:material_ui/material_ui.dart';

/// Consistent bold title + muted subtitle banner used at the top of each screen.
class PageHeaderBanner extends StatelessWidget {
  const PageHeaderBanner({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.largeTitle = false,
    this.centered = false,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;
  final bool largeTitle;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: centered
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Text(
                title,
                textAlign: centered ? TextAlign.center : TextAlign.start,
                style: largeTitle
                    ? textTheme.headlineLarge
                    : textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: centered ? TextAlign.center : TextAlign.start,
                style: textTheme.bodyMedium,
              ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    );
  }
}
