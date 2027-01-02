// Pure helpers of the live chat (CHAT-1/2/3/5): day dividers, the status
// line, the background pill, pending requests, diff lines, pictures.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';

int _ms(DateTime t) => t.millisecondsSinceEpoch;

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

void main() {
  group('dayBreak', () {
    final now = DateTime(2026, 12, 24, 14);

    test('the first turn gets a divider only when it is not today', () {
      expect(dayBreak(null, _ms(DateTime(2026, 12, 24, 9)), now: now), isNull);
      expect(dayBreak(null, _ms(DateTime(2026, 12, 23, 22)), now: now), 'Yesterday');
    });

    test('same day as the turn before: none; a new day: Today / Yesterday / weekday', () {
      final y = _ms(DateTime(2026, 12, 23, 10));
      expect(dayBreak(y, _ms(DateTime(2026, 12, 23, 23, 59)), now: now), isNull);
      expect(dayBreak(y, _ms(DateTime(2026, 12, 24, 0, 1)), now: now), 'Today');
      expect(dayBreak(_ms(DateTime(2026, 12, 20)), y, now: now), 'Yesterday');
      expect(dayBreak(_ms(DateTime(2026, 12, 20)), _ms(DateTime(2026, 12, 22, 8)), now: now), 'Tue, 22 Dec');
    });

    test('another year carries the year; no time no divider', () {
      expect(dayBreak(null, _ms(DateTime(2025, 12, 22, 8)), now: now), 'Mon, 22 Dec 2025');
      expect(dayBreak(1, null, now: now), isNull);
    });

    test('turnTime: when you sent it, else when Claude finished', () {
      expect(turnTime({'ts': 5, 'te': 9}), 5);
      expect(turnTime({'te': 9}), 9);
      expect(turnTime({}), isNull);
    });
  });

  group('status line', () {
    test('starting, working, then folder · tokens · cost', () {
      expect(chatStatus(null), '');
      expect(chatStatus({'starting': true, 'busy': true}), 'Starting Claude…');
      expect(chatStatus({'starting': true}, agent: 'OpenCode'), 'Starting OpenCode…');
      expect(chatStatus({'busy': true, 'cwd': '/x/y'}), 'Working…');
      expect(chatStatus({'cwd': '/Users/me/app', 'tok': 12345, 'cost': 0.4211}), 'app · 12.3k tokens · \$0.42');
      expect(chatStatus({'tok': 950}), '950 tokens');
      expect(chatStatus({'cost': 0}), '');
      expect(chatStatus({'busy': true}, asking: true), 'Waiting for your answer');
      expect(chatStatus({'busy': true, 'cwd': '/x/y'}, asking: true, reachable: false), 'y');
      expect(chatStatusKind({'busy': true}), ChatStatusKind.working);
      expect(chatStatusKind({'busy': true, 'starting': true}), ChatStatusKind.starting);
      expect(chatStatusKind({'busy': true}, reachable: false), ChatStatusKind.idle);
    });

    test('fmtTok and timedText', () {
      expect(fmtTok(950), '950');
      expect(fmtTok(12400), '12k');
      expect(fmtTok(1250000), '1.3M');
      final t0 = DateTime(2026, 12, 24, 14);
      expect(timedText('3 tools', t0, null, t0.add(const Duration(seconds: 28))), '3 tools · 28s');
      expect(timedText('', null, 125000, t0), '2m');
      expect(timedText('done', null, 400, t0), 'done');
    });
  });

  group('background', () {
    test('label counts workflows (with their agents), agents and commands', () {
      final bg = ChatBackground.of({
        'wfs': [
          {
            'id': 'w1',
            'nm': 'review',
            'ag': [
              ['A', 'reading'],
              ['B', ''],
              ['C'],
            ],
          },
        ],
        'bg': [
          {'id': 't1', 'k': 'agent', 'nm': 'Explore repo', 'ty': 'Explore', 'ln': 'reading files', 'el': 4000},
          {'id': 't2', 'k': 'agent', 'nm': 'Fix', 'ty': 'general-purpose'},
          {'id': 't3', 'k': 'cmd', 'nm': 'pnpm dev'},
          {'k': 'cmd'}, // no id: left out
        ],
      });
      expect(bg.total, 4);
      expect(bg.spinning, isTrue);
      expect(bg.label, '1 workflow running (3 agents) · 2 agents running · 1 command');
      expect(bg.agents.first.detail, 'Explore · reading files');
      expect(bg.agents.last.detail, '', reason: 'the default type is not shown');
    });

    test('commands alone say "in background"; nothing is empty', () {
      final bg = ChatBackground.of({
        'bg': [
          {'id': 'a', 'k': 'cmd', 'nm': 'x'},
          {'id': 'b', 'k': 'cmd', 'nm': 'y'},
        ],
      });
      expect(bg.label, '2 commands in background');
      expect(bg.spinning, isFalse);
      expect(ChatBackground.of(null).isEmpty, isTrue);
      expect(ChatBackground.of({'bg': 'x', 'wfs': 3}).isEmpty, isTrue);
    });
  });

  group('pending requests', () {
    test('questions: answers only once each has a pick, joined with ", "', () {
      final p = PendingRequest.of({
        'r': 'q1',
        'q': [
          {
            'q': 'Which db?',
            'h': 'Storage',
            'o': [
              {'l': 'Postgres', 'd': 'relational'},
              {'l': 'Mongo'},
            ],
          },
          {
            'q': 'Which tests?',
            'm': true,
            'o': [
              {'l': 'Unit'},
              {'l': 'E2E'},
            ],
          },
        ],
      })!;
      expect(p.kind, PendingKind.question);
      expect(p.questions.length, 2);
      expect(p.questions[0].options.first, ('Postgres', 'relational'));
      expect(p.questions[1].multi, isTrue);
      final picks = <int, List<String>>{0: ['Mongo']};
      expect(p.answers((q) => picks[q] ?? const []), isNull);
      picks[1] = ['Unit', 'E2E'];
      expect(p.answers((q) => picks[q] ?? const []), {'Which db?': 'Mongo', 'Which tests?': 'Unit, E2E'});
    });

    test('plan and permission; title, always label (cut to 90); no id = none', () {
      expect(PendingRequest.of({'r': 'p', 'plan': '# Plan'})!.kind, PendingKind.plan);
      final perm = PendingRequest.of({
        'r': 'b',
        'n': 'Bash',
        'cmd': 'git push',
        'always': "don't ask again for git commands",
        'diff': [
          ['+', 'a'],
          ['-', 'b'],
          'junk',
        ],
      })!;
      expect(perm.kind, PendingKind.permission);
      expect(perm.title, 'Allow Bash?');
      expect(PendingRequest.of({'r': 'e', 'n': 'Edit', 'v': 'editing app.ts'})!.title, 'Allow editing app.ts?');
      expect(perm.alwaysLabel, "Yes, don't ask again for git commands");
      expect(perm.diff, [('+', 'a'), ('-', 'b')]);
      final long = PendingRequest.of({'r': 'l', 'always': 'x' * 200})!.alwaysLabel!;
      expect(long.length, 90);
      expect(long.endsWith('…'), isTrue);
      expect(PendingRequest.of({'r': 'n', 'always': ''})!.alwaysLabel, isNull);
      expect(PendingRequest.of({'n': 'Bash'}), isNull);
      expect(PendingRequest.of({'r': ''}), isNull);
    });
  });

  group('diff lines and pictures', () {
    test('diffLine kinds and shown text', () {
      expect(diffLine('+', 'new'), ('a', '+ new'));
      expect(diffLine('-', 'old'), ('d', '- old'));
      expect(diffLine('@', '@@ -1 +1 @@'), ('h', '@@ -1 +1 @@'));
      expect(diffLine(' ', 'same'), ('c', '  same'));
    });

    test('safePicBytes takes only image data URLs of the four types', () {
      expect(safePicBytes('data:image/png;base64,$_png'), base64Decode(_png));
      expect(safePicBytes('data:image/webp;base64,$_png'), isNotNull);
      expect(safePicBytes('data:image/svg+xml;base64,$_png'), isNull);
      expect(safePicBytes('https://example.com/a.png'), isNull);
      expect(safePicBytes(''), isNull);
      expect(safePicBytes(42), isNull);
      expect(safePicBytes('data:image/png;base64,%%%'), isNull);
    });

    test('slash commands parse from cmds', () {
      expect(SlashCommand.parse([
        ['/review', 'Review a PR'],
        'compact',
        ['', 'x'],
        5,
      ]), [const SlashCommand('review', 'Review a PR'), const SlashCommand('compact')]);
      expect(SlashCommand.parse(null), isEmpty);
    });
  });
}
