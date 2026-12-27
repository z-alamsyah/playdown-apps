// Pure pairing helpers: link and address parsing, allowed hosts, kinds,
// confirmation digits, error texts. Cases ported from TR/pair.rs tests and
// PD/src/tablet/paircode.ts.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/computers/data/computer.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart';

void main() {
  group('allowedHost', () {
    test('local, private and Tailscale hosts are allowed (TR/pair.rs)', () {
      for (final ok in [
        '127.0.0.1:7423',
        '10.0.2.2:7433',
        '192.168.1.20:7423',
        '172.16.0.5:80',
        '100.88.14.7:7423',
        '100.127.255.1:1',
        'mac.tail1234.ts.net:7423',
        'localhost:7423',
        '169.254.1.1:80',
        '[::1]:7423',
        '[fd00::1]:7423',
      ]) {
        expect(allowedHost(ok), isTrue, reason: ok);
      }
    });

    test('anything else is refused (TR/pair.rs)', () {
      for (final bad in [
        '8.8.8.8:7423',
        '100.128.0.1:7423',
        '172.32.0.1:80',
        'example.com:7423',
        'evil.ts.net.example.com:80',
        '192.168.1.20',
        '192.168.1.20:notaport',
        '',
        ':7423',
        'foo bar.ts.net:80',
        '[2001:db8::1]:80',
      ]) {
        expect(allowedHost(bad), isFalse, reason: bad);
      }
    });

    test('more edge cases', () {
      expect(allowedHost('[fe80::1]:7423'), isTrue); // IPv6 link-local
      expect(allowedHost('10.0.0.1:65535'), isTrue);
      expect(allowedHost('10.0.0.1:65536'), isFalse); // not a u16
      expect(allowedHost('10.0.0.1:123456'), isFalse);
      expect(allowedHost('10.0.0.1:'), isFalse);
      expect(allowedHost('10.0.0.1:-1'), isFalse);
      expect(allowedHost('010.0.0.1:80'), isFalse); // leading zero, like Rust Ipv4Addr
      expect(allowedHost('10.0.0.256:80'), isFalse);
      expect(allowedHost('10.0.0:80'), isFalse);
      expect(allowedHost('0.0.0.0:80'), isFalse);
      expect(allowedHost('172.15.0.1:80'), isFalse);
      expect(allowedHost('172.31.255.255:80'), isTrue);
      expect(allowedHost('100.63.0.1:80'), isFalse);
      expect(allowedHost('100.64.0.1:80'), isTrue);
      expect(allowedHost('[::ffff:192.168.1.1]:80'), isFalse); // v4-mapped is not loopback/ULA
      expect(allowedHost('[fe80::1%en0]:80'), isFalse); // zone ids refused
      expect(allowedHost('http://192.168.1.2:80'), isFalse);
      expect(allowedHost('https://mac.tail1.ts.net'), isFalse);
      expect(allowedHost('192.168.1.2:80/x'), isFalse);
      expect(allowedHost('${'a' * 95}.ts.net:80'), isFalse); // > 100 characters
    });
  });

  group('kindOf', () {
    test('TR/pair.rs cases', () {
      expect(kindOf('100.88.14.7:7423'), 'tailscale');
      expect(kindOf('mac.tail1234.ts.net:7423'), 'tailscale');
      expect(kindOf('192.168.1.20:7423'), 'lan');
      expect(kindOf('10.0.2.2:7433'), 'lan');
    });

    test('other kinds', () {
      expect(kindOf('100.64.0.1:1'), 'tailscale');
      expect(kindOf('100.128.0.1:1'), 'lan');
      expect(kindOf('localhost:7423'), 'lan');
      expect(kindOf('[fd00::1]:7423'), 'lan');
      expect(kindOf('https://mac.tail1234.ts.net'), 'https');
    });
  });

  group('confirmDigits', () {
    test('both vectors shared with playdown-remote', () {
      expect(confirmDigits('K7Q2-9XMF', 'nonce-a'), '129724');
      expect(confirmDigits('K7Q2-9XMF', '0123456789abcdef0123456789abcdef'), '302636');
    });

    test('dash, space and case do not matter; the nonce does', () {
      expect(confirmDigits(' k7q29xmf ', 'nonce-a'), '129724');
      expect(confirmDigits('k7q2 9xmf', 'nonce-a'), '129724');
      expect(confirmDigits('K7Q2-9XMF', 'nonce-b'), isNot('129724'));
    });

    test('always six digits', () {
      for (var i = 0; i < 200; i++) {
        expect(confirmDigits('ABCD-EFGH', 'n$i'), matches(RegExp(r'^\d{6}$')));
      }
    });

    test('formatDigits', () {
      expect(formatDigits('129724'), '129 724');
      expect(formatDigits('007000'), '007 000');
      expect(formatDigits('12345'), '12345');
    });
  });

  group('parsePairLink', () {
    test('the documented link', () {
      final l = parsePairLink(
        'playdown://pair?c=K7Q2-9XMF&a=100.88.14.7%3A7423&a=192.168.1.20%3A7423&n=Aditya%27s%20Mac',
      );
      expect(
        l,
        const PairLink(code: 'K7Q2-9XMF', addrs: ['100.88.14.7:7423', '192.168.1.20:7423'], name: "Aditya's Mac"),
      );
    });

    test('code: trimmed, upper-cased, with or without dash', () {
      expect(parsePairLink('playdown://pair?c=%20k7q29xmf%20&a=10.0.2.2:7499')?.code, 'K7Q29XMF');
      expect(parsePairLink('  playdown://pair?c=k7q2-9xmf&a=10.0.2.2:7499  ')?.code, 'K7Q2-9XMF');
      expect(parsePairLink('PLAYDOWN://PAIR?c=K7Q2-9XMF&a=10.0.2.2:7499'), isNotNull);
    });

    test('unescaped colon and plus in the query', () {
      final l = parsePairLink('playdown://pair?c=K7Q2-9XMF&a=10.0.2.2:7499&n=Mac+mini');
      expect(l?.addrs, ['10.0.2.2:7499']);
      expect(l?.name, 'Mac mini');
    });

    test('at most 6 addresses; blanks dropped and trimmed', () {
      final q = List.generate(8, (i) => 'a=10.0.0.$i:1').join('&');
      expect(parsePairLink('playdown://pair?c=K7Q2-9XMF&$q')?.addrs.length, 6);
      expect(parsePairLink('playdown://pair?c=K7Q2-9XMF&a=&a=%2010.0.0.1:1%20')?.addrs, ['10.0.0.1:1']);
    });

    test('name: absent → null, cut to 48', () {
      expect(parsePairLink('playdown://pair?c=K7Q2-9XMF&a=10.0.0.1:1')?.name, isNull);
      expect(parsePairLink('playdown://pair?c=K7Q2-9XMF&a=10.0.0.1:1&n=${'x' * 60}')?.name, 'x' * 48);
      // Never half a surrogate pair.
      final emoji = '${'x' * 47}\u{1F600}';
      expect(parsePairLink('playdown://pair?c=K7Q2-9XMF&a=10.0.0.1:1&n=${Uri.encodeComponent(emoji)}')?.name, 'x' * 47);
    });

    test('not a pairing link', () {
      for (final bad in [
        '',
        'hello',
        'https://pair?c=K7Q2-9XMF&a=10.0.0.1:1',
        'playdown://open?c=K7Q2-9XMF&a=10.0.0.1:1',
        'playdown://pair?a=10.0.0.1:1',
        'playdown://pair?c=K7Q2-9XM&a=10.0.0.1:1',
        'playdown://pair?c=K7Q2--9XMF&a=10.0.0.1:1',
        'playdown://pair?c=K7Q2_9XMF&a=10.0.0.1:1',
        'playdown://pair?c=K7Q2-9XMF',
        'playdown://pair?c=K7Q2-9XMF&a=',
        'playdown://pair?c=%ZZ&a=1',
      ]) {
        expect(parsePairLink(bad), isNull, reason: bad);
      }
    });

    test('pairLinkFromQuery reads a deep link that reached the router as /?…', () {
      final l = pairLinkFromQuery(Uri.parse('/?c=K7Q2-9XMF&a=10.0.2.2%3A7499&n=Mac'));
      expect(l, const PairLink(code: 'K7Q2-9XMF', addrs: ['10.0.2.2:7499'], name: 'Mac'));
      expect(pairLinkFromQuery(Uri.parse('/')), isNull);
    });
  });

  group('parseAddrs', () {
    test('separators, default port, limit', () {
      expect(parseAddrs('100.88.14.7:7423, 192.168.1.20:7423'), ['100.88.14.7:7423', '192.168.1.20:7423']);
      expect(parseAddrs(' 10.0.2.2 ;10.0.2.3:7499\n10.0.2.4\t'), ['10.0.2.2:7423', '10.0.2.3:7499', '10.0.2.4:7423']);
      expect(parseAddrs('mac.tail1234.ts.net'), ['mac.tail1234.ts.net:7423']);
      expect(parseAddrs('[::1]'), ['[::1]:7423']);
      expect(parseAddrs('a b c d e f g h').length, 6);
      expect(parseAddrs('  ,, ; '), isEmpty);
      expect(parseAddrs(''), isEmpty);
    });
  });

  group('kind chip', () {
    test('labels and encryption', () {
      expect(pairKindChip('tailscale'), 'Tailscale — encrypted');
      expect(pairKindChip('lan'), 'Wi\u2011Fi — not encrypted');
      expect(pairKindChip('https'), 'Tailscale — encrypted');
      expect(pairKindEncrypted('lan'), isFalse);
      expect(pairKindLabel('lan'), 'Wi\u2011Fi');
    });
  });

  group('PairError.text (paircode.ts)', () {
    const texts = {
      'bad_address':
          "That address isn't allowed. Playdown only connects over your own network, Tailscale, or this device.",
      'update_playdown': 'This app is newer than Playdown on the computer. Update Playdown there, then try again.',
      'invalid_or_expired':
          'That code is wrong, or pairing is not open. On the computer open Settings ▸ Devices ▸ Pair a device… and scan again.',
      'busy': 'Another device is being paired right now. Try again in a moment.',
      'full': 'This computer has 12 paired devices already. Remove one in Settings ▸ Devices, then try again.',
      'declined': 'The request was declined on the computer.',
      'timeout': 'Nobody approved it in time. Start again from the computer.',
      'cancelled': 'Pairing was cancelled on the computer.',
      'cancelled_or_lost': 'Lost contact with the computer while waiting for approval.',
      'user_cancelled': 'Cancelled.',
      'bad_request': 'Pairing failed (bad_request).',
      'failed': 'Pairing failed (failed).',
      'something_new': 'Pairing failed (something_new).',
    };

    test('every code maps to its text', () {
      texts.forEach((code, text) => expect(PairError(code).text, text, reason: code));
    });

    test('unreachable lists what was tried', () {
      const tail =
          '. Check that Playdown is running with Remote access on, and that both devices are on the same Wi\u2011Fi or on Tailscale.';
      expect(const PairError('unreachable').text, "Couldn't reach the computer$tail");
      expect(
        const PairError('unreachable', tried: ['10.0.2.2:1', '10.0.2.2:7499']).text,
        "Couldn't reach the computer (tried 10.0.2.2:1, 10.0.2.2:7499)$tail",
      );
    });

    test('constants match the wire codes', () {
      expect(
        [
          PairError.badAddress,
          PairError.unreachable,
          PairError.updatePlaydown,
          PairError.invalidOrExpired,
          PairError.busy,
          PairError.full,
          PairError.declined,
          PairError.timeout,
          PairError.cancelled,
          PairError.cancelledOrLost,
          PairError.badRequest,
          PairError.failed,
          PairError.userCancelled,
        ],
        [
          'bad_address',
          'unreachable',
          'update_playdown',
          'invalid_or_expired',
          'busy',
          'full',
          'declined',
          'timeout',
          'cancelled',
          'cancelled_or_lost',
          'bad_request',
          'failed',
          'user_cancelled',
        ],
      );
    });
  });

  test('PairResult.toSaved keeps everything but the token', () {
    final added = DateTime(2026, 12, 25, 14);
    const r = PairResult(
      token: 'secret',
      access: 'view',
      deviceId: 'd-1',
      computerName: 'Mac mini',
      addr: '10.0.2.2:7499',
      kind: 'lan',
      addrs: [
        SavedAddr(addr: '10.0.2.2:1', kind: 'lan'),
        SavedAddr(addr: '10.0.2.2:7499', kind: 'lan'),
      ],
      version: '0.7.0',
      proto: 3,
    );
    final c = r.toSaved(added: added);
    expect(c.id, 'd-1');
    expect(c.name, 'Mac mini');
    expect(c.alias, isNull);
    expect(c.access, 'view');
    expect(c.added, added);
    expect(c.addrs.map((a) => a.addr), ['10.0.2.2:1', '10.0.2.2:7499']);
    expect(c.lastAddr, '10.0.2.2:7499');
    expect(c.keepConnected, isTrue);
    expect(c.version, '0.7.0');
    expect(c.proto, 3);
    expect(r.toString(), isNot(contains('secret')));
  });
}
