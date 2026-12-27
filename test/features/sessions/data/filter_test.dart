import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/features/sessions/data/filter.dart';
import 'package:playdown_mobile/features/sessions/data/mock.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';

void main() {
  final snap = mockSessionsSnapshot();
  const webApp = FolderKey('macbook', '~/work/web-app');

  List<String> ids(SessionFilter f) => [for (final s in f.apply(snap.sessions)) s.id];

  test('no filter: every session; sections as T1 draws them', () {
    const f = SessionFilter.none;
    expect(f.isDefault, isTrue);
    expect(ids(f).length, Mock.sessions.length);
    final sec = SessionSections.of(f.apply(snap.sessions));
    expect([for (final s in sec.needsYou) s.id], [for (final s in Mock.t1NeedsYou) s.id]);
    expect([for (final s in sec.working) s.id], [for (final s in Mock.t1Working) s.id]);
    // Mock.t1IdleCount says 2 (the mockup's T1 label), the fixtures hold one idle session.
    expect([for (final s in sec.idle) s.id], ['api-tests']);
  });

  test('the design state: MacBook Kerja narrowed to web-app = 2 chips, P1 rows', () {
    final f = SessionFilter.none.toggleComputer('macbook').toggleFolder(webApp);
    expect(f.count, 2);
    expect(f.computerCheck('macbook'), FilterCheck.on);
    expect(f.folderChecked(webApp), isTrue);
    expect([for (final c in f.chips(snap)) c.label], Mock.p1Filters);
    final sec = SessionSections.of(f.apply(snap.sessions));
    expect([for (final s in sec.needsYou) s.id], [for (final s in Mock.p1NeedsYou) s.id]);
    expect([for (final s in sec.working) s.id], [for (final s in Mock.p1Working) s.id]);
    // P2 with Idle off: "Show 3 sessions".
    expect(f.toggleStatus(SessionStatus.idle).apply(snap.sessions).length, 3);
    expect(mockSessionsSnapshot().computers.length, 3);
  });

  test('checking a folder checks its computer; a whole computer shows all of it', () {
    final f = SessionFilter.none.toggleFolder(webApp);
    expect(f.computers, {'macbook'});
    final whole = SessionFilter.none.toggleComputer('macmini');
    expect(ids(whole), ['release-notes', 'claude-mini']);
    // Last folder unchecked: back to the whole computer.
    expect(f.toggleFolder(webApp).folders, isEmpty);
    expect(ids(f.toggleFolder(webApp)).length, 4);
    // Unchecking the computer clears its folders.
    expect(f.toggleComputer('macbook').placeActive, isFalse);
    // Two computers: one whole, one narrowed.
    final mixed = f.toggleComputer('macmini');
    expect(ids(mixed), ['project-module-revamp', 'wave-2-build', 'pnpm-dev', 'release-notes', 'claude-mini']);
  });

  test('chips remove what they show', () {
    final f = SessionFilter.none.toggleComputer('macbook').toggleFolder(webApp);
    final chips = f.chips(snap);
    expect(chips[1].isFolder, isTrue);
    expect(f.removeChip(chips[1]).folders, isEmpty);
    expect(f.removeChip(chips[1]).computers, {'macbook'});
    expect(f.removeChip(chips[0]).placeActive, isFalse);
  });

  test('search over name, folder and computer', () {
    expect(ids(const SessionFilter(query: 'build')), ['wave-2-build']);
    expect(ids(const SessionFilter(query: 'MAC MINI')), ['release-notes', 'claude-mini']);
    expect(ids(const SessionFilter(query: 'api-gate')), ['api-tests']);
    expect(ids(const SessionFilter(query: '  ')).length, 6);
  });

  test('status chips; Finished counts as Idle', () {
    final f = SessionFilter.none.toggleStatus(SessionStatus.idle);
    expect(f.statusActive, isTrue);
    expect(f.statusOn(SessionStatus.finished), isFalse);
    expect(ids(f).contains('api-tests'), isFalse);
    expect(f.reset().statusActive, isFalse);
  });

  test('persisted without the search text; unknown computers dropped by retain', () {
    final f = SessionFilter.none.toggleComputer('macbook').toggleFolder(webApp).toggleStatus(SessionStatus.idle).copyWith(query: 'x');
    final back = SessionFilter.fromJson(f.toJson());
    expect(back, f.copyWith(query: ''));
    expect(SessionFilter.fromJson(const {}), SessionFilter.none);
    expect(f.retain({'macmini'}).placeActive, isFalse);
  });
}
