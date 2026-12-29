// Shared pieces of the pairing screens (D-3: Tauri stages in v5 components):
// the page scaffold, texts, the security chip and the QR camera seam.
//
// Owner: W1-D (pairing + computers UI).

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/first_load.dart' show FirstLoadState;

/// Texts of the pairing screens, from the Tauri app (TabletApp.svelte).
abstract final class PairTexts {
  static const addTitle = 'Add a computer';
  static const howTo = [
    ('On the computer: Playdown ▸ Settings ▸ Devices ▸ ', false),
    ('Pair a device…', true),
    (' ▸ ', false),
    ('In the Playdown app', true),
  ];
  static const scan = 'Scan QR code';
  static const manual = 'Enter code manually';
  static const address = 'Address';
  static const addressHint = '100.88.14.7:7423';
  static const code = 'Code';
  static const codeHint = 'K7Q2-9XMF';
  static const deviceName = "This device's name";
  static const connect = 'Connect';

  static const scanTitle = 'Scan the QR code';
  static const closeScanner = 'Close the scanner';
  static const notPairingQr =
      "That QR code isn't a Playdown pairing code. On the computer: Settings ▸ Devices ▸ Pair a device.";
  static const noCamera = 'Camera permission was not given. You can enter the code manually instead.';
  static String cameraFailed(String why) => "Couldn't open the camera ($why). You can enter the code manually instead.";

  static const connecting = 'Connecting…';
  static String reaching(List<String> addrs) => 'Reaching ${addrs.join(' or ')}';
  static const cancel = 'Cancel';
  static String approveOn(String name) => 'Approve on “$name”';
  static const confirmLabel = 'Confirmation code';
  static const pressApprove = [
    ('Press ', false),
    ('Approve', true),
    (' on the computer only if it shows this same number.', false),
  ];
  static String preparing(FirstLoadState s) => !s.known
      ? 'Analyzing…'
      : s.foldersDone < s.folders
      ? 'Preparing folders…'
      : 'Syncing sessions…';
  static String preparingWhy(String name) =>
      'Bringing what is open on $name to this device, so everything opens at once.';
  static const folders = 'Folders and files';
  static const sessions = 'Sessions';
  static const meters = 'Meters';
  static String of(int done, int all) => '$done of $all';
  static const skip = "Don't wait";
  static String missing(int n) =>
      n == 1 ? "One part couldn't be loaded yet. It loads when you open it." : "$n parts couldn't be loaded yet. They load when you open them.";
  static String pairedWith(String name) => 'Paired with $name';
  static String accessDone(String access) => access == 'view' ? 'View only.' : 'Full access.';
  static const done = 'Done';
  static const failed = "Couldn't pair";
  static const back = 'Back';
  static const tryAgain = 'Try again';

  /// The chip on the Waiting screen.
  static String security(String kind) => switch (kind) {
    'tailscale' => 'Tailscale — encrypted',
    'https' => 'HTTPS — encrypted',
    _ => 'Wi-Fi — not encrypted',
  };
}

/// Bold / plain runs as one text.
Text richRuns(List<(String, bool)> runs, TextStyle style, {TextAlign? align}) => Text.rich(
  TextSpan(
    children: [
      for (final (t, b) in runs) TextSpan(text: t, style: b ? const TextStyle(fontWeight: FontWeight.w600) : null),
    ],
  ),
  style: style,
  textAlign: align,
);

/// A pairing page: app bar (optional), then a scrolling column at most 520
/// wide, centred on tablets.
class PairPage extends StatelessWidget {
  const PairPage({super.key, this.title, this.onBack, required this.children, this.center = false});

  final String? title;
  final VoidCallback? onBack;
  final List<Widget> children;

  /// Centre the content vertically (the progress stages).
  final bool center;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    // The keyboard: room to scroll the fields and Connect above it (there is
    // no Scaffold to resize the page).
    final below = math.max(MediaQuery.viewInsetsOf(context).bottom, pad.bottom);
    final body = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
    return Material(
      color: PdColors.bg,
      child: DefaultTextStyle(
        style: PdText.body,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: pad.top),
            if (onBack != null || title != null) PdAppBar(title: title ?? '', onBack: onBack),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) => SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: PdSpace.s24, top: PdSpace.s8),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: center ? (c.maxHeight - PdSpace.s30).clamp(0, double.infinity) : 0,
                    ),
                    child: Align(alignment: center ? Alignment.center : Alignment.topCenter, child: body),
                  ),
                ),
              ),
            ),
            SizedBox(height: below),
          ],
        ),
      ),
    );
  }
}

/// What of the first load is here: a bar, then one line for each kind.
class PairLoadList extends StatelessWidget {
  const PairLoadList(this.load, {super.key});

  final FirstLoadState load;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 360),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(PdRadius.r8),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: load.fraction ?? 0),
            duration: const Duration(milliseconds: 200),
            builder: (_, v, _) => LinearProgressIndicator(
              value: load.known ? v : null,
              minHeight: 6,
              color: PdColors.primary,
              backgroundColor: PdColors.sc,
            ),
          ),
        ),
        const SizedBox(height: PdSpace.s14),
        _line(PairTexts.folders, load.foldersDone, load.folders),
        _line(PairTexts.sessions, load.sessionsDone, load.sessions),
        _line(PairTexts.meters, load.metersDone ? 1 : 0, 1, count: false),
      ],
    ),
  );

  Widget _line(String text, int done, int all, {bool count = true}) {
    final ok = load.known && done >= all;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PdSpace.s6),
      child: Row(
        children: [
          Icon(ok ? Icons.check_circle : Icons.circle_outlined, size: 18, color: ok ? PdColors.ok : PdColors.muted),
          const SizedBox(width: PdSpace.s12),
          Expanded(child: Text(text, style: PdText.body)),
          if (count && load.known) Text(PairTexts.of(done, all), style: PdText.body.copyWith(color: PdColors.muted)),
        ],
      ),
    );
  }
}

/// The big round icon of a stage (`.md-avatar.big`).
class PairStageIcon extends StatelessWidget {
  const PairStageIcon(this.icon, {super.key, this.background = PdColors.pc, this.foreground = PdColors.onPc});

  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => PdAvatar(
    icon: icon,
    size: 64,
    iconSize: 32,
    background: background,
    foreground: foreground,
  );
}

/// "Tailscale — encrypted" (tonal) or "Wi-Fi — not encrypted" (warn style).
class PairSecurityChip extends StatelessWidget {
  const PairSecurityChip(this.kind, {super.key});

  final String kind;

  bool get encrypted => kind == 'tailscale' || kind == 'https';

  @override
  Widget build(BuildContext context) {
    final fg = encrypted ? PdColors.onPc : PdColors.warn;
    return Container(
      height: PdSize.chip,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      decoration: BoxDecoration(
        color: encrypted ? PdColors.sc : PdColors.warnC,
        borderRadius: BorderRadius.circular(PdRadius.r8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(encrypted ? Icons.lock_outline : Icons.wifi, size: PdSize.chipIcon, color: fg),
          const SizedBox(width: PdSpace.s6),
          Text(PairTexts.security(kind), style: PdText.chip.copyWith(color: fg)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- QR camera

/// Why the camera could not scan.
class QrCameraError {
  const QrCameraError({required this.permissionDenied, this.message = ''});

  final bool permissionDenied;
  final String message;
}

/// Builds the live camera view; calls [onCode] with each QR text and
/// [onError] once when the camera cannot run. Tests pass a fake.
typedef QrCameraBuilder =
    Widget Function(
      BuildContext context, {
      required ValueChanged<String> onCode,
      required ValueChanged<QrCameraError> onError,
    });

/// A button that cannot be pressed right now: dimmed like a disabled
/// Material button (.38) and ignoring taps.
Widget dimUnless(bool enabled, Widget button) =>
    enabled ? button : Opacity(opacity: .38, child: IgnorePointer(child: button));
