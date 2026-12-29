// More fidelity checks (see replica_test.dart): P0, P2, P5, P7b, P9 chrome
// rebuilt from chrome components; compare with tool/compare.py.
//
// Owner: chrome components agent.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../support/golden.dart';

Widget _screen(BuildContext context, List<Widget> column, {List<Widget> overlay = const []}) {
  final pad = MediaQuery.paddingOf(context);
  return ColoredBox(
    color: PdColors.bg,
    child: Stack(children: [
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: pad.top),
        ...column,
      ]),
      ...overlay,
    ]),
  );
}

class _P0 extends StatelessWidget {
  const _P0();
  @override
  Widget build(BuildContext context) => _screen(context, const [], overlay: [
        const PdScrim(),
        Positioned(
          left: 24,
          right: 24,
          top: 210,
          child: PdSystemDialog(
            icon: PdIcons.bell,
            title: const [
              TextSpan(text: 'Allow '),
              TextSpan(text: 'Playdown', style: TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: ' to send you notifications?'),
            ],
            buttons: const [
              PdSystemDialogButton(Mock.notifAllow, primary: true),
              PdSystemDialogButton(Mock.notifDeny),
            ],
          ),
        ),
      ]);
}

class _P2 extends StatelessWidget {
  const _P2();
  @override
  Widget build(BuildContext context) => _screen(context, const [PdAppBar(title: 'Sessions')], overlay: [
        const PdScrim(),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: PdSheet(title: 'Filter', action: 'Reset', children: [
            const PdSheetLabel('Status'),
            const PdChipRow(wrap: true, padding: EdgeInsets.fromLTRB(24, 0, 24, 2), children: [
              PdChip('Needs you', selected: true),
              PdChip('Working', selected: true),
              PdChip('Idle'),
            ]),
            const PdSheetLabel('Computers and folders'),
            const PdCheckRow(checked: true, title: 'MacBook Kerja', computer: true, dot: Dot.ok, expand: PdExpand.expanded),
            const PdCheckRow(checked: true, title: 'web-app', subtitle: '~/work/web-app', count: 4, indent: true),
            const PdCheckRow(checked: false, title: 'playdown', subtitle: '~/oss/playdown', count: 1, indent: true),
            const PdCheckRow(checked: false, title: 'api-gateway', subtitle: '~/work/api-gateway', count: 0, indent: true),
            const PdCheckRow(
                checked: false,
                title: 'Mac mini',
                computer: true,
                dot: Dot.ok,
                expand: PdExpand.collapsed,
                padding: EdgeInsets.fromLTRB(24, 6, 24, 4)),
            const PdCheckRow(
                checked: false,
                title: 'Linux box',
                computer: true,
                note: 'offline',
                dot: Dot.off,
                expand: PdExpand.collapsed,
                dimmed: true),
            PdFullButtons.primary('Show 3 sessions'),
          ]),
        ),
      ]);
}

class _P5 extends StatelessWidget {
  const _P5();
  @override
  Widget build(BuildContext context) => _screen(context, const [
        PdAppBar(
          onBack: _noop,
          title: 'Wave 2 build',
          badge: 'UI',
          chevron: PdTitleChevron.closed,
          subtitle: [PdIcons.pc, 'MacBook Kerja · web-app'],
          actions: [PdIconButton(PdIcons.folder), PdIconButton(PdIcons.more, on: true)],
        ),
      ], overlay: [
        Positioned(
          right: 10,
          top: 76,
          child: PdMenu(entries: [
            for (final e in Mock.sessionMenu)
              if (e == null)
                const PdMenuEntry.divider()
              else
                PdMenuEntry.item(icon: PdIcons.byId[e.$2], label: e.$1, danger: e.$3),
          ]),
        ),
      ]);
}

void _noop() {}

class _P7b extends StatelessWidget {
  const _P7b();
  @override
  Widget build(BuildContext context) => _screen(context, [
        const PdAppBar(
          onBack: _noop,
          title: 'MacBook Kerja',
          subtitle: [Dot.ok, 'Connected · Tailscale · Full access'],
          actions: [PdIconButton(PdIcons.more)],
        ),
        const PdPageTabs(labels: ['Projects', 'Meters', 'Sessions'], selected: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PdMeterCard(children: [
              const PdRings(children: [
                PdRingGauge(percent: 23, label: 'CPU', caption: '10 cores', captionSub: 'Normal'),
                PdRingGauge(percent: 78, label: 'RAM', caption: '25.0 / 32 GiB', captionSub: 'Busy'),
              ]),
              PdMeterLegend(items: [
                (PdColors.ok, Mock.meterLegend[0]),
                (PdColors.warn, Mock.meterLegend[1]),
                (PdColors.danger, Mock.meterLegend[2]),
              ]),
            ]),
            const PdMeterCard(title: 'Claude limits', children: [
              PdMeterLine(label: '5-hour', value: '72% · resets in 2h 10m', small: true),
              PdMeterBar(72),
              SizedBox(height: 8),
              PdMeterLine(label: 'Weekly', value: '41%', small: true),
              PdMeterBar(41),
            ]),
          ]),
        ),
      ]);
}

class _P9 extends StatelessWidget {
  const _P9();
  @override
  Widget build(BuildContext context) => _screen(context, [
        const PdAppBar(onBack: _noop, title: 'Settings'),
        const PdSettingsHeader('Notifications'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(Mock.notificationsHelp, style: PdText.small.copyWith(height: 1.4)),
        ),
        const PdOffCard(
          icon: PdIcons.bell,
          title: Mock.notificationsOffTitle,
          body: Mock.notificationsOffBody,
          action: PdButton.fill(Mock.turnOn, size: PdButtonSize.small),
        ),
        for (final r in Mock.notificationRows)
          PdSettingsRow(
            title: r.$1,
            subtitle: r.$2,
            icon: PdIcons.byId[r.$3],
            dimmed: r.$5,
            trailing: r.$6 ? const PdChevron() : PdSwitch(value: r.$4),
          ),
        const PdSettingsHeader('Staying connected'),
        const PdSettingsRow(
          title: Mock.keepConnectedTitle,
          subtitle: Mock.keepConnectedSub,
          icon: PdIcons.link,
          trailing: PdSwitch(value: true),
        ),
        const PdNoteCard(spans: [
          TextSpan(text: Mock.batteryNote),
          TextSpan(text: Mock.batteryLink, style: TextStyle(color: PdColors.primary)),
        ]),
      ]);
}

void main() {
  for (final (id, w) in [
    ('P0', const _P0()),
    ('P2', const _P2()),
    ('P5', const _P5()),
    ('P7b', const _P7b()),
    ('P9', const _P9()),
  ]) {
    testWidgets('chrome replica $id', (t) => goldenScreen(t, 'chrome_replica_$id', ClipRect(child: w),
        tablet: false, time: {'P0': '14:00', 'P2': '14:02', 'P5': '14:03', 'P7b': '14:04', 'P9': '14:06'}[id],
        statusScrim: (id == 'P0' || id == 'P2') ? .55 : 0));
  }
}
