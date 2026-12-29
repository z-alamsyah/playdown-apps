// The colour that marks a computer: its group on the tablet's folder bar and
// its icon in the lists. Ten muted colours, each with a value for the dark
// themes and one for Light (readable as small text on their own tint; see
// test/features/computers/data/computer_color_test.dart).

import 'package:material_ui/material_ui.dart';

enum ComputerColor {
  iris('Iris', Color(0xFFAEA5E0), Color(0xFF6558A6)),
  teal('Teal', Color(0xFF6CBBB3), Color(0xFF1F756E)),
  clay('Clay', Color(0xFFD69D80), Color(0xFF9A5638)),
  steel('Steel', Color(0xFF9AAEC4), Color(0xFF4D6480)),
  mauve('Mauve', Color(0xFFD09FC6), Color(0xFF8B4D7E)),
  sage('Sage', Color(0xFF9AB589), Color(0xFF51703F)),
  sand('Sand', Color(0xFFBFAB7A), Color(0xFF7A6428)),
  petrol('Petrol', Color(0xFF74B0CB), Color(0xFF1C6A8C)),
  rose('Rose', Color(0xFFDD979F), Color(0xFFA04754)),
  stone('Stone', Color(0xFFAAA49B), Color(0xFF68625A));

  const ComputerColor(this.label, this.dark, this.light);

  final String label;
  final Color dark;
  final Color light;

  Color of(BuildContext context) => Theme.of(context).brightness == Brightness.light ? light : dark;

  /// The stored name; null when it is not one of these.
  static ComputerColor? byName(Object? name) {
    for (final c in values) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// What a new computer gets: the first colour no other one has.
  static ComputerColor next(Iterable<ComputerColor?> used) {
    final taken = used.nonNulls.toList();
    for (final c in values) {
      if (!taken.contains(c)) return c;
    }
    return values[taken.length % values.length];
  }
}

/// The ground under [color]: a group of the folder bar, an icon's circle.
Color computerTint(Color color, double amount, Color ground) =>
    Color.alphaBlend(color.withValues(alpha: amount), ground);
