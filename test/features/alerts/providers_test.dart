// The live wiring of alertCenterProvider: the saved computers from the
// sessions snapshot, the settings toggles / muted projects / lock-screen
// details (W5-B keys), the per-session mutes (W2-A), the poster override,
// the foreground switch and the Home badge.
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkState;
import 'package:playdown_mobile/features/alerts/alerts.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/sessions/data/local_store.dart';
import 'package:playdown_mobile/features/sessions/data/models.dart';
import 'package:playdown_mobile/features/sessions/data/providers.dart';
import 'package:playdown_mobile/features/settings/data/muted_projects.dart';
import 'package:playdown_mobile/features/settings/data/settings_prefs.dart';

import 'fakes.dart';

class _Live {
  /// [foreground] null = the real lifecycle (AlertForeground / AlertActive).
  _Live({bool? foreground = true}) {
    container = ProviderContainer(
      overrides: [
        prefsStoreProvider.overrideWithValue(prefs),
        sessionsLiveProvider.overrideWithValue(true),
        sessionLinkOfProvider.overrideWithValue((c) => links.putIfAbsent(c, FakeLink.new)),
        sessionsSnapshotProvider.overrideWith(
          () => SessionsSnapshotNotifier(
            const SessionsSnapshot(computers: [ComputerSessions(id: 'c1', name: 'Office Mac', state: LinkState.up)]),
          ),
        ),
        alertPosterProvider.overrideWithValue(poster),
        if (foreground != null) alertForegroundProvider.overrideWith(() => FixedForeground(foreground)),
      ],
    );
    addTearDown(container.dispose);
  }

  final prefs = MemoryPrefsStore();
  final links = <String, FakeLink>{};
  final poster = RecordingPoster();
  late final ProviderContainer container;

  AlertCenter get center => container.read(alertCenterProvider);
  FakeLink get l => links['c1']!;

  Future<void> start(WidgetTester t) async {
    center; // builds and feeds the computers
    l.up();
    l.workspaces([wsRow('win-1', '/Users/me/proj/api')]);
    l.sessions([row('t1', 'working'), row('t2', 'working')]);
    await settle(t);
  }

  Future<void> blockBoth(WidgetTester t) async {
    l.sessions([row('t1', 'blocked'), row('t2', 'blocked')]);
    await settle(t);
  }

  List<String> get titles => [for (final b in container.read(inAppAlertsProvider)) b.title];
}

void main() {
  testWidgets('live: computers come from the snapshot; banners in inAppAlertsProvider', (t) async {
    final r = _Live();
    await r.start(t);
    await r.blockBoth(t);
    expect(r.titles, ['Terminal 2 needs you', 'Terminal 1 needs you']);
    expect(r.container.read(inAppAlertsProvider).first.where, 'Office Mac · api');
  });

  testWidgets('Settings ▸ Needs you off: no alert', (t) async {
    final r = _Live();
    await r.prefs.set(SettingsPrefs.notifyNeedsYou, false);
    await r.start(t);
    await r.blockBoth(t);
    expect(r.titles, isEmpty);
  });

  testWidgets('Settings ▸ Finished off: no finished alert', (t) async {
    final r = _Live();
    await r.prefs.set(SettingsPrefs.notifyFinished, false);
    await r.start(t);
    r.l.sessions([row('t1', 'done'), row('t2', 'working')]);
    await settle(t);
    expect(r.titles, isEmpty);
  });

  testWidgets('muted project (computer + root, trailing slash alike) and muted session (row id)', (t) async {
    final r = _Live();
    await MutedProjects(r.prefs).setMuted('c1', '/Users/me/proj/api/', true);
    await r.start(t);
    await r.blockBoth(t);
    expect(r.titles, isEmpty);
    await MutedProjects(r.prefs).setMuted('c1', '/Users/me/proj/api', false);
    await SessionsLocal(r.prefs).setMuted('c1', muteIdOf('t1'), true);
    r.l.sessions([row('t1', 'working'), row('t2', 'working')]);
    await settle(t);
    await r.blockBoth(t);
    expect(r.titles, ['Terminal 2 needs you'], reason: 'muted ones never alerted, so no cooldown either');
  });

  testWidgets('muted session only: the other one alerts', (t) async {
    final r = _Live();
    await SessionsLocal(r.prefs).setMuted('c1', muteIdOf('t1'), true);
    await r.start(t);
    await r.blockBoth(t);
    expect(r.titles, ['Terminal 2 needs you']);
  });

  testWidgets('background: posted through the overridden poster with the lock-screen setting', (t) async {
    final r = _Live(foreground: false);
    await r.prefs.set(SettingsPrefs.lockScreenDetails, true);
    await r.start(t);
    r.l.sessions([row('t1', 'blocked'), row('t2', 'working')]);
    await settle(t);
    expect(r.titles, isEmpty);
    final p = r.poster.posts.single;
    expect(p.title, 'Needs you — api · Office Mac');
    expect(p.lockVisible, isTrue);
  });

  testWidgets('W6V-2: an alert during inactive (just after Home) is posted once the app is hidden', (t) async {
    final b = t.binding;
    addTearDown(() {
      for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        b.handleAppLifecycleStateChanged(s);
      }
    });
    b.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final r = _Live(foreground: null);
    await r.start(t);
    b.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    r.l.sessions([row('t1', 'blocked'), row('t2', 'working')]);
    await settle(t);
    expect(r.titles, ['Terminal 1 needs you'], reason: 'still on screen: a toast');
    expect(r.poster.posts, isEmpty);
    b.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    b.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await settle(t);
    expect(r.poster.posts.single.key, 'c1/t1');
    expect(r.titles, isEmpty, reason: 'no toast on resume: it is in the shade');
  });

  testWidgets('Home badge: the design number in mock mode, the needs-you count live', (t) async {
    final mock = ProviderContainer();
    addTearDown(mock.dispose);
    expect(mock.read(alertsHomeBadgeProvider), 2);
    expect(mock.read(inAppAlertsProvider), isEmpty);

    final live = ProviderContainer(
      overrides: [
        sessionsLiveProvider.overrideWithValue(true),
        sessionsSnapshotProvider.overrideWith(
          () => SessionsSnapshotNotifier(
            const SessionsSnapshot(
              computers: [
                ComputerSessions(
                  id: 'c1',
                  name: 'A',
                  state: LinkState.up,
                  sessions: [
                    LiveSession(key: SessionKey('c1', 't1'), label: 'T1', rawStatus: 'blocked', chat: false, ws: 'w', computerName: 'A'),
                    LiveSession(key: SessionKey('c1', 't2'), label: 'T2', rawStatus: 'blocked', chat: false, ws: 'w', computerName: 'A'),
                    LiveSession(key: SessionKey('c1', 't3'), label: 'T3', rawStatus: 'blocked', chat: false, ws: 'w', computerName: 'A'),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(live.dispose);
    expect(live.read(alertsHomeBadgeProvider), 3);
  });
}
