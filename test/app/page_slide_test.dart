// Pages slide in from the right and back, on Android too.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/theme/theme.dart';

void main() {
  testWidgets('a page comes in from the right and leaves to the right', (t) async {
    await t.pumpWidget(MaterialApp(theme: buildPdTheme(), home: const Scaffold(body: Text('first'))));
    final nav = t.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('second')))).ignore();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final coming = t.getTopLeft(find.text('second'));
    expect(coming.dx, greaterThan(0));
    expect(coming.dy, 0);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('second')), Offset.zero);

    nav.pop();
    await t.pump();
    await t.pump(const Duration(milliseconds: 150));
    expect(t.getTopLeft(find.text('second')).dx, greaterThan(0));
    await t.pumpAndSettle();
    expect(find.text('second'), findsNothing);
    expect(t.getTopLeft(find.text('first')), Offset.zero);
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));
}
