import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/browser/data/address.dart';

void main() {
  test('what is typed becomes an address or a search', () {
    const cases = {
      'jira.corp.id': 'https://jira.corp.id',
      ' jira.corp.id/browse/X-1?a=b#c ': 'https://jira.corp.id/browse/X-1?a=b#c',
      'http://jira.corp.id': 'http://jira.corp.id',
      'HTTPS://Example.com/': 'https://example.com/',
      'git.corp:8443/x': 'https://git.corp:8443/x',
      // Seldom a certificate there.
      'localhost': 'http://localhost',
      'localhost:3000/app': 'http://localhost:3000/app',
      '10.1.2.3': 'http://10.1.2.3',
      '10.1.2.3:8080/x': 'http://10.1.2.3:8080/x',
      '[fd00::1]:81': 'http://[fd00::1]:81',
      'jira/': 'http://jira/',
      'nas:5000': 'http://nas:5000',
      'jira': 'https://www.google.com/search?q=jira',
      'what is dns.': 'https://www.google.com/search?q=what+is+dns.',
      'a & b': 'https://www.google.com/search?q=a+%26+b',
      'me@corp.id': 'https://www.google.com/search?q=me%40corp.id',
    };
    cases.forEach((typed, url) => expect(addressOf(typed).toString(), url, reason: typed));
  });

  test('only web pages open', () {
    for (final t in ['', '  ', 'file:///etc/hosts', 'intent://x', 'https://']) {
      expect(addressOf(t), isNull, reason: t);
    }
    // No "//": not an address; never run.
    expect(addressOf('javascript:alert(1)')!.host, 'www.google.com');
  });

  test('the bar shows the host', () {
    expect(hostLabel('https://www.corp.id/x'), 'corp.id');
    expect(hostLabel('http://localhost:3000/'), 'localhost:3000');
    expect(hostLabel('https://a.id:443/'), 'a.id');
    expect(hostLabel(''), '');
  });
}
