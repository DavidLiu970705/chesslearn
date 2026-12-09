import 'package:material_ui/material_ui.dart';

/// Board on the left and a fixed-width panel on the right on wide screens;
/// stacked on phones.
Widget splitLayout({
  required Widget board,
  required Widget side,
  double panelWidth = 400,
}) => _SplitLayout(board: board, side: side, panelWidth: panelWidth);

class _SplitLayout extends StatelessWidget {
  const _SplitLayout({
    required this.board,
    required this.side,
    required this.panelWidth,
  });
  final Widget board;
  final Widget side;
  final double panelWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth > 820) {
          final size = (c.maxHeight - 32).clamp(
            200.0,
            c.maxWidth - panelWidth - 48,
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(width: size, height: size, child: board),
              ),
              Expanded(child: side),
            ],
          );
        }
        final size = c.maxWidth.clamp(0.0, c.maxHeight * 0.58);
        return Column(
          children: [
            SizedBox(width: size, height: size, child: board),
            Expanded(child: side),
          ],
        );
      },
    );
  }
}
