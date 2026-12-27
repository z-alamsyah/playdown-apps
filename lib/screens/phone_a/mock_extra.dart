// Extra mock content for the phone_a screens: strings and data that the
// mockup does not show but the interactive flows need (other folders' resume
// lists, the Terminal start label). Everything visible in the mockup comes
// from lib/data/mock/fixtures.dart.
//
// Owner: phone_a screen builder.

import '../../data/mock/fixtures.dart';
import '../../data/models.dart';

abstract final class PhoneAMock {
  /// P1 "Needs you" card buttons.
  static const allow = 'Allow';
  static const deny = 'Deny';

  /// P1 Idle section toggle once expanded (collapsed: Mock.show).
  static const hide = 'Hide';

  /// P1b second banner, hidden behind "+1 more · Release notes finished".
  static const releaseNotesFinished = InAppNotification(
    title: 'Release notes finished',
    where: 'Mac mini · playdown',
    status: SessionStatus.finished,
    kind: SessionKind.agent,
    timerProgress: 1,
  );

  /// P3 button when "Terminal" is selected (the mockup only shows the Agent
  /// state, "Start agent").
  static const startTerminal = 'Start terminal';

  /// P3 "Resume in `folder`" label.
  static String resumeIn(String folderName) => 'Resume in $folderName';

  /// P3b "Open on `computer`" label.
  static String openOn(String computerName) => 'Open on $computerName';

  /// P3b "Use `folder`" button.
  static String useFolder(String folderName) => 'Use $folderName';

  /// P3b trailing session count.
  static String sessionCount(int n) => n == 1 ? '1 session' : '$n sessions';

  /// P2 apply button.
  static String showSessions(int n) => n == 1 ? 'Show 1 session' : 'Show $n sessions';

  /// P3 resume lists per folder id. web-app is the mockup list; the others
  /// are short made-up lists so switching folder visibly changes the list.
  static const resumeByFolder = <String, List<ResumeEntry>>{
    'web-app': Mock.resumeRecent,
    'playdown': [
      ResumeEntry(title: 'Release notes', subtitle: 'Today 13:20 · 24 messages'),
      ResumeEntry(title: 'Store listing copy', subtitle: 'Tue · 17 messages'),
    ],
    'playdown-mb': [ResumeEntry(title: 'Sync settings screen', subtitle: 'Dec 20 · 31 messages')],
    'playdown-remote': [
      ResumeEntry(title: 'Pairing over Tailscale', subtitle: 'Mon · 52 messages'),
    ],
    'dotfiles': <ResumeEntry>[],
    'api-gateway': <ResumeEntry>[],
  };

  /// Session opened by a P3 / P3c resume row (by title), falling back to the
  /// session that has a transcript in the mock.
  static String sessionIdForTitle(String title) {
    for (final s in Mock.sessions) {
      if (s.title == title) return s.id;
    }
    return Mock.wave2Build.id;
  }
}
