// Texts of the alerts. Banner titles follow the mockup (P1b, T3e:
// "<name> needs you", "<name> finished"); the system notification follows
// TR/monitor.rs `compose` (D-3: no mockup draws it).
//
// Owner: W6-A (alerts + banners).

abstract final class AlertTexts {
  /// "Needs you — api · Home Mac".
  static String postNeedsYouTitle(String place) => 'Needs you — $place';

  /// "Finished — api · Home Mac".
  static String postFinishedTitle(String place) => 'Finished — $place';

  /// The lock screen while the details are private.
  static const publicTitle = 'Playdown';
  static const publicNeedsYou = 'A session needs you';
  static const publicFinished = 'A session finished';

  /// The phone "+1 more" pill: "+1 more · Release notes finished".
  static String more(int n, String nextTitle) => '+$n more · $nextTitle';
}
