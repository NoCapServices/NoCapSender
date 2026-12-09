import 'package:material_ui/material_ui.dart';
import 'package:nocapsender/ui/theme/app_theme.dart';

/// Splits content into 2 balanced columns when width >= 760dp, or 1 vertical stack below 760dp.
class ResponsiveTwoColumn extends StatelessWidget {
  const ResponsiveTwoColumn({
    super.key,
    required this.left,
    required this.right,
    this.spacing = 20,
  });

  final List<Widget> left;
  final List<Widget> right;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= AppTheme.responsiveBreakpoint) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _withVerticalSpacing(left, spacing),
                ),
              ),
              SizedBox(width: spacing),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _withVerticalSpacing(right, spacing),
                ),
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _withVerticalSpacing(<Widget>[...left, ...right], spacing),
        );
      },
    );
  }

  List<Widget> _withVerticalSpacing(List<Widget> items, double gap) {
    if (items.isEmpty) return const <Widget>[];
    final result = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) result.add(SizedBox(height: gap));
      result.add(items[i]);
    }
    return result;
  }
}
