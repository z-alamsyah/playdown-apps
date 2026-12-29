// The picture beside the status text moves only while it can be seen.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/ui/chat/live_format.dart' show ChatStatusKind;
import 'package:playdown_mobile/ui/chat/status_mark.dart';

void main() {
  Widget host(ChatStatusKind kind, {bool still = false, bool shown = true}) => MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: TickerMode(
      enabled: shown,
      child: Directionality(textDirection: TextDirection.ltr, child: Center(child: ChatStatusMark(kind))),
    ),
  );

  for (final kind in [ChatStatusKind.working, ChatStatusKind.starting, ChatStatusKind.asking]) {
    testWidgets('$kind moves, about 8 times a second', (t) async {
      await t.pumpWidget(host(kind));
      expect(await _ticks(t), inInclusiveRange(7, 9));
    });
  }

  testWidgets('idle, a hidden tab and "Remove animations" stay still', (t) async {
    await t.pumpWidget(host(ChatStatusKind.idle));
    expect(await _ticks(t), 0);
    await t.pumpWidget(host(ChatStatusKind.working, shown: false));
    expect(await _ticks(t), 0);
    await t.pumpWidget(host(ChatStatusKind.working));
    expect(await _ticks(t), greaterThan(0));
    await t.pumpWidget(host(ChatStatusKind.working, still: true));
    expect(await _ticks(t), 0);
  });

  testWidgets('off screen it stops, and goes on when the app is back', (t) async {
    await t.pumpWidget(host(ChatStatusKind.working));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    expect(await _ticks(t), 0);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    expect(await _ticks(t), greaterThan(0));
  });
}

/// Pictures drawn in one second.
Future<int> _ticks(WidgetTester t) async {
  final paint = find.descendant(of: find.byType(ChatStatusMark), matching: find.byType(CustomPaint));
  if (paint.evaluate().isEmpty) {
    await t.pump(const Duration(seconds: 1));
    return 0;
  }
  var n = 0;
  void count() => n++;
  // The painter repaints with each picture.
  final p = t.widget<CustomPaint>(paint).painter!..addListener(count);
  await t.pump(const Duration(seconds: 1));
  p.removeListener(count);
  return n;
}
