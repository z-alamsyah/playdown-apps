// Wave 3 integrator post-step: the carried-over fixes.
//
//  - A computer is "offline" (P1 / T1 status line, T5 dimmed buttons) only
//    after a connection attempt failed, not while it is first connecting
//    and not once it was removed.
//  - The T1 filter (P2 model, tablet dialog) keeps the sessions of the
//    picked computers / folders and lists Needs you / Working only while
//    ticked.
//  - T1's offline line reads like P1's.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkState;
import 'package:playdown_mobile/features/sessions/data/models.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_filter.dart';
import 'package:playdown_mobile/features/sessions/ui/phone/home_models.dart' show FolderRef;
import 'package:playdown_mobile/features/sessions/ui/phone/home_texts.dart';
import 'package:playdown_mobile/features/sessions/ui/tablet/tablet_filter.dart';
import 'package:playdown_mobile/features/sessions/ui/tablet/tablet_texts.dart';

LiveSession _s(String computer, String id, {String status = 'idle', String? root}) => LiveSession(
  key: SessionKey(computer, id),
  label: id,
  rawStatus: status,
  chat: true,
  ws: 'w',
  computerName: computer,
  root: root,
);

void main() {
  group('ComputerSessions.offline', () {
    test('only after a failed attempt', () {
      expect(const ComputerSessions(id: 'a', name: 'A', state: LinkState.connecting).offline, isFalse);
      expect(const ComputerSessions(id: 'a', name: 'A', state: LinkState.down, failed: true).offline, isTrue);
      expect(const ComputerSessions(id: 'a', name: 'A', state: LinkState.connecting, failed: true).offline, isTrue);
    });

    test('never when up or removed', () {
      expect(const ComputerSessions(id: 'a', name: 'A', state: LinkState.up, failed: true).offline, isFalse);
      expect(const ComputerSessions(id: 'a', name: 'A', state: LinkState.refused, failed: true).offline, isFalse);
    });
  });

  group('T1 filter', () {
    final office = _s('office', 'c1', status: 'blocked', root: '/p');
    final studio = _s('studio', 'c2', status: 'working', root: '/q');
    final studio2 = _s('studio', 't2', root: '/r');

    test('nothing picked keeps every session', () {
      for (final s in [office, studio, studio2]) {
        expect(tabletFilterMatches(HomeFilter.live, s), isTrue);
      }
    });

    test('a picked computer keeps only its sessions', () {
      final f = HomeFilter.live.toggleComputer('studio');
      expect(tabletFilterMatches(f, office), isFalse);
      expect(tabletFilterMatches(f, studio), isTrue);
      expect(tabletFilterMatches(f, studio2), isTrue);
    });

    test('a picked folder keeps only its sessions', () {
      final f = HomeFilter.live.toggleFolder(const FolderRef('studio', '/r'));
      expect(tabletFilterMatches(f, studio), isFalse);
      expect(tabletFilterMatches(f, studio2), isTrue);
    });

    test('Needs you / Working are listed only while ticked', () {
      expect(tabletSectionShown(HomeFilter.live, SessionStatus.needsYou), isTrue);
      final f = HomeFilter.live.toggleStatus(SessionStatus.working);
      expect(tabletSectionShown(f, SessionStatus.working), isFalse);
      expect(tabletSectionShown(f, SessionStatus.needsYou), isTrue);
    });
  });

  test('T1 offline line reads like P1', () {
    expect(TabletTexts.offlineLine('Studio'), HomeTexts.offline('Studio'));
    expect(TabletTexts.offlineLine('Studio'), 'Studio is offline.');
  });
}
