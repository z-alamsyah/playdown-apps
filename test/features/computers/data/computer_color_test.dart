import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/computers/data/computer_color.dart';
import 'package:playdown_mobile/features/computers/data/store.dart';
import 'package:playdown_mobile/features/settings/theme/palettes.dart';
import 'package:playdown_mobile/features/settings/theme/themed_color.dart';

SavedComputer _c(String id, {ComputerColor? color}) => SavedComputer(
  id: id,
  name: 'PC $id',
  color: color,
  addrs: [SavedAddr(addr: '10.0.0.1:$id', kind: 'lan')],
  access: 'full',
  added: DateTime(2026),
);

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
}

void main() {
  test('names in a colour read well on its own tint, in every theme', () {
    final low = <String>[];
    for (final p in [PdPalettes.dark, PdPalettes.dimmed, PdPalettes.light]) {
      for (final c in ComputerColor.values) {
        final fg = p.isDark ? c.dark : c.light;
        final r = _contrast(fg, computerTint(fg, .10, p[PdTone.low]));
        if (r < 4.5) low.add('${p.name.name} ${c.name} ${r.toStringAsFixed(2)}');
      }
    }
    expect(low, isEmpty);
  });

  test('a new computer gets the first free colour; an edited one keeps its own through a re-pair', () async {
    final s = JsonComputerStore.memory();
    await s.add(_c('1'), 't');
    await s.add(_c('2'), 't');
    expect([for (final c in s.all) c.color], [ComputerColor.iris, ComputerColor.teal]);
    await s.update('1', color: ComputerColor.rose);
    await s.add(_c('3'), 't');
    expect(s.all.last.color, ComputerColor.iris);
    // The same computer, paired again under a new id.
    final again = SavedComputer(
      id: '9', name: 'PC 1', addrs: s.all.first.addrs, access: 'full', added: DateTime(2026), //
    );
    await s.add(again, 't');
    expect((s.all.first.id, s.all.first.color), ('9', ComputerColor.rose));
  });

  test('computers saved before colours get one each, and it stays', () async {
    final dir = await Directory.systemTemp.createTemp('pd-color');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/computers.json';
    await File(path).writeAsString(jsonEncode([for (final id in ['1', '2']) {..._c(id).toJson(), 'token': 't'}]));
    final s = await JsonComputerStore.open(path: path);
    expect([for (final c in s.all) c.color], [ComputerColor.iris, ComputerColor.teal]);
    await s.forget('1');
    final again = await JsonComputerStore.open(path: path);
    expect(again.all.single.color, ComputerColor.teal);
  });
}
