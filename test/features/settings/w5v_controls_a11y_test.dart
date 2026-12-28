// W5V-3 / W5V-4 (wave 5 live verification): accessibility state of the
// chrome controls and the phone Terminal & editor slider staying out of the
// right edge-gesture strip.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/features/settings/settings.dart';
import 'package:playdown_mobile/features/terminal/terminal_prefs.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import 'settings_live_test.dart' show Harness, big;

Widget _host(Widget child, {MediaQueryData mq = const MediaQueryData(size: Size(360, 640))}) => MaterialApp(
  home: MediaQuery(
    data: mq,
    child: Scaffold(body: Center(child: child)),
  ),
);

/// The phone Terminal & editor page with [insets] as system gesture insets.
Widget _phonePage(Harness h, {EdgeInsets insets = EdgeInsets.zero}) => ProviderScope(
  overrides: h.overrides,
  child: MaterialApp(
    theme: buildPdTheme(),
    home: const PhoneTerminalEditorPage(),
    builder: (context, child) => MediaQuery(
      data: MediaQueryData(size: const Size(360, 1400), systemGestureInsets: insets),
      child: child!,
    ),
  ),
);

void main() {
  group('W5V-4 accessibility state', () {
    testWidgets('PdSwitch reads as a toggle with its state', (tester) async {
      final sem = tester.ensureSemantics();
      await tester.pumpWidget(_host(PdSwitch(value: true, onChanged: (_) {})));
      expect(
        tester.getSemantics(find.byType(PdSwitch)),
        containsSemantics(hasToggledState: true, isToggled: true, hasEnabledState: true, isEnabled: true, hasTapAction: true),
      );
      await tester.pumpWidget(_host(const PdSwitch(value: false)));
      expect(
        tester.getSemantics(find.byType(PdSwitch)),
        containsSemantics(hasToggledState: true, isToggled: false, hasEnabledState: true, isEnabled: false),
      );
      sem.dispose();
    });

    testWidgets('PdSegmented segments report selected in an exclusive group', (tester) async {
      final sem = tester.ensureSemantics();
      await tester.pumpWidget(
        _host(
          PdSegmented(
            small: true,
            width: 200,
            selected: 1,
            onChanged: (_) {},
            segments: const [PdSegment('Block'), PdSegment('Bar'), PdSegment('Line')],
          ),
        ),
      );
      expect(
        tester.getSemantics(find.text('Bar')),
        containsSemantics(label: 'Bar', isSelected: true, isInMutuallyExclusiveGroup: true, isButton: true, hasTapAction: true, hasSelectedState: true, hasEnabledState: true, isEnabled: true),
      );
      expect(
        tester.getSemantics(find.text('Block')),
        containsSemantics(label: 'Block', isSelected: false, isInMutuallyExclusiveGroup: true, isButton: true, hasTapAction: true, hasSelectedState: true, hasEnabledState: true, isEnabled: true),
      );
      sem.dispose();
    });

    testWidgets('theme tiles report selected in an exclusive group', (tester) async {
      final sem = tester.ensureSemantics();
      const pv = PdThemePreview(background: Colors.black, accent: Colors.blue, line: Colors.grey);
      await tester.pumpWidget(
        _host(
          PdThemePicker(
            tiles: [
              PdThemeTile(label: 'Auto', preview: pv, onTap: () {}),
              PdThemeTile(label: 'Dark', preview: pv, selected: true, onTap: () {}),
            ],
          ),
        ),
      );
      expect(
        tester.getSemantics(find.text('Dark')),
        containsSemantics(label: 'Dark', isSelected: true, hasSelectedState: true, isInMutuallyExclusiveGroup: true, isButton: true, hasTapAction: true, hasEnabledState: true, isEnabled: true),
      );
      expect(tester.getSemantics(find.text('Auto')), containsSemantics(isSelected: false, isInMutuallyExclusiveGroup: true));
      sem.dispose();
    });

    testWidgets('PdValueSlider is an adjustable value (default: percent, 10% steps)', (tester) async {
      final sem = tester.ensureSemantics();
      double? got;
      await tester.pumpWidget(_host(PdValueSlider(value: .3, onChanged: (v) => got = v)));
      expect(tester.getSemantics(find.byType(PdValueSlider)), containsSemantics(isSlider: true, value: '30%', increasedValue: '40%', decreasedValue: '20%', hasIncreaseAction: true, hasDecreaseAction: true));
      tester.semantics.increase(find.semantics.byValue('30%'));
      expect(got, closeTo(.4, 1e-9));
      sem.dispose();
    });

    testWidgets('muted projects rows read as toggles with their state', (tester) async {
      await big(tester);
      final sem = tester.ensureSemantics();
      final h = Harness();
      await MutedProjects(h.prefs).setMuted('a', '/Users/me/oss/playdown', true);
      await tester.pumpWidget(h.app(const MutedProjectsPage()));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('playdown')), containsSemantics(hasToggledState: true, isToggled: true));
      expect(tester.getSemantics(find.text('web-app')), containsSemantics(hasToggledState: true, isToggled: false, hasTapAction: true));
      await tester.tap(find.text('web-app'));
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.text('web-app')), containsSemantics(hasToggledState: true, isToggled: true));
      sem.dispose();
    });

    testWidgets('phone Terminal & editor: text size sliders speak px and step one px', (tester) async {
      await big(tester);
      final sem = tester.ensureSemantics();
      final h = Harness();
      await tester.pumpWidget(_phonePage(h));
      await tester.pumpAndSettle();
      final terminal = find.byType(PdValueSlider).first;
      expect(
        tester.getSemantics(terminal),
        containsSemantics(isSlider: true, label: 'Text size', value: '13 px', increasedValue: '14 px', decreasedValue: '12 px', hasIncreaseAction: true, hasDecreaseAction: true),
      );
      tester.semantics.increase(find.semantics.byValue('13 px').first);
      await tester.pumpAndSettle();
      expect(h.prefs.get(TerminalPrefs.textSize), 14);
      expect(tester.getSemantics(terminal), containsSemantics(value: '14 px'));
      sem.dispose();
    });
  });

  group('W5V-3 slider knob stays clear of the edge-gesture strip', () {
    testWidgets('at the max the knob is drawn inside the slider box', (tester) async {
      await tester.pumpWidget(_host(PdValueSlider(value: 1, onChanged: (_) {})));
      final box = tester.getRect(find.byType(PdValueSlider));
      final knob = tester.getRect(find.byKey(PdValueSlider.knobKey));
      expect(knob.right, lessThanOrEqualTo(box.right));
      await tester.pumpWidget(_host(PdValueSlider(value: 0, onChanged: (_) {})));
      expect(tester.getRect(find.byKey(PdValueSlider.knobKey)).left, greaterThanOrEqualTo(tester.getRect(find.byType(PdValueSlider)).left));
    });

    testWidgets('phone page: at 20 px the knob is outside the right gesture strip; dragging it down lowers the size', (tester) async {
      await big(tester);
      final h = Harness();
      await h.prefs.set(TerminalPrefs.textSize, 20);
      const strip = 24.0;
      await tester.pumpWidget(_phonePage(h, insets: const EdgeInsets.only(left: strip, right: strip)));
      await tester.pumpAndSettle();
      final knob = find.byKey(PdValueSlider.knobKey).first;
      final r = tester.getRect(knob);
      expect(r.right, lessThanOrEqualTo(360 - strip));
      // The whole knob sits inside the row padding, like the switches.
      final sw = tester.getRect(find.byType(PdSwitch).first);
      expect(r.right, lessThanOrEqualTo(sw.right));
      // Drag from the knob centre to the left: the size goes down.
      await tester.dragFrom(r.center, const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(h.prefs.get(TerminalPrefs.textSize), lessThan(20));
    });
  });
}
