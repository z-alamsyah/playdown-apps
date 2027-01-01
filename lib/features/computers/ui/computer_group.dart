// The list of computers with the ones of a group inside the card of their
// Master (P6, T5).

import 'package:flutter/widgets.dart';

import '../../../app/theme/tokens.dart';
import 'computer_view.dart';

/// Every computer of [computers] as [card] draws it. [inGroup]: inside a
/// shared card, so without one of its own.
List<Widget> groupedComputers(
  List<ComputerView> computers,
  Widget Function(ComputerView c, {required bool inGroup}) card,
) => [
  for (final c in computers)
    if (c.via == null)
      if ([for (final m in computers) if (m.via == c.id) m] case final members when members.isNotEmpty)
        ComputerGroup(
          key: ValueKey('group-${c.id}'),
          master: card(c, inGroup: true),
          members: [for (final m in members) card(m, inGroup: true)],
        )
      else
        card(c, inGroup: false),
];

/// One card: the Master, and its Members on a branch below it.
class ComputerGroup extends StatelessWidget {
  const ComputerGroup({super.key, required this.master, required this.members});

  final Widget master;
  final List<Widget> members;

  /// The branch starts below the middle of the Master's icon.
  static const _indent = 33.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: PdSpace.s8),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(PdRadius.r16),
      child: ColoredBox(
        color: PdColors.elev,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            master,
            for (final (i, m) in members.indexed)
              Padding(
                padding: const EdgeInsets.only(left: _indent),
                child: CustomPaint(
                  foregroundPainter: _Branch(last: i == members.length - 1),
                  child: Padding(padding: const EdgeInsets.only(left: PdSpace.s6), child: m),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Branch extends CustomPainter {
  const _Branch({required this.last});

  final bool last;

  /// The middle of the icon.
  static const _at = 34.0;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = PdColors.border
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(0, .5), Offset(size.width, .5), line);
    line.strokeWidth = 2;
    canvas
      ..drawLine(const Offset(1, 0), Offset(1, last ? _at + 1 : size.height), line)
      ..drawLine(const Offset(1, _at), const Offset(13, _at), line);
  }

  @override
  bool shouldRepaint(_Branch old) => old.last != last;
}
