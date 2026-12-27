// Debug connect screen: address parsing.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/dev/dev_connect.dart';

void main() {
  test('ws URL with token, host:port + token, paired key, bad input', () {
    final a = parseDevTarget('ws://10.0.2.2:7423/ws?token=abc', '')!;
    expect((a.host, a.port, a.token, a.paired), ('10.0.2.2', 7423, 'abc', false));
    final b = parseDevTarget('192.168.1.5:9000', ' tok ')!;
    expect((b.host, b.port, b.token, b.paired), ('192.168.1.5', 9000, 'tok', false));
    final c = parseDevTarget('ws://h:1/ws?dt=key', '')!;
    expect((c.token, c.paired), ('key', true));
    expect(parseDevTarget('ws://h:1/ws', ''), isNull);
    expect(parseDevTarget('h:1', ''), isNull);
    expect(parseDevTarget('', 'x'), isNull);
  });
}
