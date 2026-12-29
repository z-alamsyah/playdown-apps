import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';

SavedComputer mac({String id = 'a', String? lastAddr}) => SavedComputer(
  id: id,
  name: 'Mac',
  addrs: const [
    SavedAddr(addr: '100.88.14.7:7423', kind: 'tailscale'),
    SavedAddr(addr: '192.168.1.20:7423', kind: 'lan'),
    SavedAddr(addr: '192.168.1.21:7423', kind: 'lan'),
  ],
  access: 'full',
  added: DateTime.fromMillisecondsSinceEpoch(1766671200000),
  lastAddr: lastAddr,
);

final _mac = mac;

void main() {
  group('SavedComputer', () {
    test('JSON round trip keeps every field (times in Unix seconds)', () {
      final c = mac().copyWith(
        alias: 'Studio',
        keepConnected: false,
        wifiToo: true,
        lastOnline: DateTime.fromMillisecondsSinceEpoch(1766674800000),
        lastAddr: '192.168.1.20:7423',
        version: '0.7.0',
        proto: 3,
        access: 'view',
      );
      final j = jsonDecode(jsonEncode(c.toJson())) as Map<String, Object?>;
      expect(j['added'], 1766671200);
      expect(j['lastOnline'], 1766674800);
      expect(j.containsKey('token'), isFalse, reason: 'metadata never carries the token');
      expect(SavedComputer.fromJson(j), c);
    });

    test('reads a Tauri computers.json entry (no phone fields)', () {
      final tauri = jsonDecode(
        '{"id":"d1","name":"Mac","addrs":[{"addr":"10.0.0.2:7423","kind":"lan"}],'
        '"token":"sealed:AAAA","access":"view","added":1766671200}',
      );
      final c = SavedComputer.fromJson(tauri)!;
      expect(c.id, 'd1');
      expect(c.access, 'view');
      expect(c.keepConnected, isTrue);
      expect(c.alias, isNull);
      expect(c.lastOnline, isNull);
      expect(c.added, DateTime.fromMillisecondsSinceEpoch(1766671200000));
    });

    test('rejects entries with no id or no address', () {
      expect(SavedComputer.fromJson({'name': 'Mac', 'addrs': []}), isNull);
      expect(SavedComputer.fromJson({'id': 'a', 'name': 'Mac', 'addrs': []}), isNull);
      expect(SavedComputer.fromJson({'id': 'a', 'name': 'Mac', 'addrs': [{'kind': 'lan'}]}), isNull);
      expect(SavedComputer.fromJson('nope'), isNull);
    });

    test('unknown access reads as full; missing kind reads as lan', () {
      final c = SavedComputer.fromJson({
        'id': 'a',
        'name': 'Mac',
        'addrs': [{'addr': '10.0.0.2:7423'}],
        'access': 'weird',
      })!;
      expect(c.access, 'full');
      expect(c.addrs.single.kind, 'lan');
    });

    test('displayName is the alias when set', () {
      expect(mac().displayName, 'Mac');
      expect(mac().copyWith(alias: '  Work  ').displayName, 'Work');
      expect(mac().copyWith(alias: '   ').displayName, 'Mac');
      expect(mac().copyWith(alias: 'Work').copyWith(clearAlias: true).alias, isNull);
    });

    test('dialOrder puts the last good address first, then the stored order', () {
      SavedComputer mac({String? lastAddr}) => _mac(lastAddr: lastAddr).copyWith(wifiToo: true);
      expect(mac().dialOrder.map((a) => a.addr), ['100.88.14.7:7423', '192.168.1.20:7423', '192.168.1.21:7423']);
      expect(
        mac(lastAddr: '192.168.1.21:7423').dialOrder.map((a) => a.addr),
        ['192.168.1.21:7423', '100.88.14.7:7423', '192.168.1.20:7423'],
      );
      expect(mac(lastAddr: '1.2.3.4:1').dialOrder, mac().addrs, reason: 'unknown last address');
      expect(mac(lastAddr: '192.168.1.21:7423').lastKind, 'lan');
      expect(mac().lastKind, isNull);
    });

    test('dialOrder leaves Wi-Fi out beside an encrypted address, unless wifiToo', () {
      List<String> order(List<SavedAddr> addrs, {String? last, bool wifiToo = false}) => [
        for (final a in mac(lastAddr: last).copyWith(addrs: addrs, wifiToo: wifiToo).dialOrder) a.addr,
      ];
      const ts = SavedAddr(addr: '100.88.14.7:7423', kind: 'tailscale');
      const tls = SavedAddr(addr: 'mac.tail1.ts.net:443', kind: 'https');
      const lan = SavedAddr(addr: '192.168.1.20:7423', kind: 'lan');
      // Called https, but its own scheme says plain.
      const plain = SavedAddr(addr: 'http://192.168.1.9:7423', kind: 'https');
      expect(order([lan, ts, tls], last: lan.addr), [ts.addr, tls.addr]);
      expect(order([lan, tls], last: lan.addr), [tls.addr]);
      expect(order([plain, ts], last: plain.addr), [ts.addr]);
      expect(order([lan, ts], last: lan.addr, wifiToo: true), [lan.addr, ts.addr]);
      expect(order([lan]), [lan.addr]);
      expect(mac().wifiIsChoice, isTrue);
      expect(mac().copyWith(addrs: [lan]).wifiIsChoice, isFalse);
      expect(mac().copyWith(addrs: [ts, tls]).wifiIsChoice, isFalse);
    });

    test('saved before the switch existed: off', () {
      expect(SavedComputer.fromJson(mac().toJson())!.wifiToo, isFalse);
      expect(mac().toJson().containsKey('wifiToo'), isFalse);
    });

    test('value equality', () {
      expect(mac(), mac());
      expect(mac().hashCode, mac().hashCode);
      expect(mac() == mac(id: 'b'), isFalse);
      expect(const SavedAddr(addr: 'x:1', kind: 'lan') == const SavedAddr(addr: 'x:1', kind: 'tailscale'), isFalse);
    });
  });

  test('accessFromHello follows view_only; an older companion says nothing', () {
    expect(accessFromHello({'ev': 'hello', 'view_only': true}), 'view');
    expect(accessFromHello({'ev': 'hello', 'view_only': false}), 'full');
    expect(accessFromHello({'ev': 'hello'}), isNull);
    expect(accessFromHello({'view_only': 'yes'}), isNull);
  });
}
