// The look of the composer's Mode (P4c) and Model (P4d) sheets, shared by the
// mock screens (lib/screens/phone_b/composer_sheets.dart, goldens) and the
// live sheets (mode_sheet.dart, model_sheet.dart). Data in, taps out.
//
// Owner: W3-B (composer).

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../ui/chrome/chrome.dart';
import 'live_meta.dart';

/// Wraps sheet rows in a scroll view when they may not fit (live lists).
List<Widget> _maybeScroll(List<Widget> rows, bool scrollable) => scrollable
    ? [
        Flexible(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
          ),
        ),
      ]
    : rows;

/// P4c: "Mode", "For this session. Claude asks less as you go down.", one
/// row per mode (icon, label, hint); the danger mode is red.
class ModeSheetView extends StatelessWidget {
  const ModeSheetView({
    super.key,
    required this.title,
    required this.subtitle,
    required this.modes,
    required this.selected,
    this.onPick,
    this.scrollable = false,
  });

  final String title;
  final String subtitle;
  final List<ModeChoice> modes;
  final String? selected;

  /// Null: the rows do nothing (a device that may only look).
  final ValueChanged<ModeChoice>? onPick;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    return PdSheet(
      title: title,
      subtitle: subtitle,
      children: _maybeScroll([
        for (final m in modes)
          PdRow(
            key: ValueKey('mode-${m.id}'),
            title: m.label,
            subtitles: [if (m.hint.isNotEmpty) m.hint],
            icon: m.icon ?? modeIcon(m.id),
            selected: m.id == selected,
            danger: m.danger,
            wrapSubtitle: true,
            subtitleColor: m.danger ? PdColors.dangerSub : null,
            trailing: m.id == selected ? const PdRowCheckMark() : null,
            onTap: onPick == null ? null : () => onPick!(m),
          ),
      ], scrollable),
    );
  }
}

/// P4d: the models (older ones folded under "Earlier versions"), then
/// "EFFORT · HIGH" with "Auto" on the right and the five-stop slider, then
/// anything in [extra] (the live sheet's Ultracode row).
class ModelSheetView extends StatefulWidget {
  const ModelSheetView({
    super.key,
    required this.title,
    required this.models,
    required this.isSelected,
    this.onPick,
    this.earlierLabel = 'Earlier versions',
    this.alwaysShowEarlier = false,
    this.effortTitle,
    this.effortLabels = const [],
    this.effort = -1,
    this.autoLabel = 'Auto',
    this.onEffort,
    this.onAuto,
    this.effortEnabled = true,
    this.extra = const [],
    this.scrollable = false,
  });

  final String title;

  /// Current and earlier models (earlier ones go under the fold).
  final List<ModelChoice> models;
  final bool Function(ModelChoice m) isSelected;
  final ValueChanged<ModelChoice>? onPick;
  final String earlierLabel;

  /// Show the "Earlier versions" row even with no earlier model (mock P4d).
  final bool alwaysShowEarlier;

  /// "Effort · High"; null hides the effort part.
  final String? effortTitle;
  final List<String> effortLabels;

  /// Selected stop, -1 = none (Auto).
  final int effort;
  final String autoLabel;
  final ValueChanged<int>? onEffort;
  final VoidCallback? onAuto;

  /// false: the slider and Auto are dimmed and do nothing (Claude is working).
  final bool effortEnabled;
  final List<Widget> extra;
  final bool scrollable;

  @override
  State<ModelSheetView> createState() => _ModelSheetViewState();
}

class _ModelSheetViewState extends State<ModelSheetView> {
  bool _earlier = false;

  Widget _modelRow(ModelChoice m) {
    final sel = widget.isSelected(m);
    return PdRow(
      key: ValueKey('model-${m.title}'),
      title: m.title,
      subtitles: [if (m.sub.isNotEmpty) m.sub],
      selected: sel,
      trailing: sel ? const PdRowCheckMark() : null,
      onTap: widget.onPick == null ? null : () => widget.onPick!(m),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final current = [for (final m in w.models) if (!m.earlier) m];
    final older = [for (final m in w.models) if (m.earlier) m];
    final rows = <Widget>[
      for (final m in current) _modelRow(m),
      if (older.isNotEmpty || w.alwaysShowEarlier)
        PdRow(
          key: const ValueKey('model-earlier'),
          title: w.earlierLabel,
          titleColor: PdColors.muted,
          trailing: RotatedBox(
            quarterTurns: _earlier ? 2 : 0,
            child: const Icon(PdIcons.down, size: 20, color: PdColors.muted),
          ),
          onTap: () => setState(() => _earlier = !_earlier),
        ),
      if (_earlier)
        for (final m in older) _modelRow(m),
      if (w.effortTitle != null && w.effortLabels.isNotEmpty) ...[
        // .lbl with display:flex; "Auto" keeps its case, in --primary, on a
        // pill while it is the choice.
        Padding(
          padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s4, PdSpace.s12, 0),
          child: Row(
            children: [
              Expanded(child: Text(w.effortTitle!.toUpperCase(), style: PdText.label)),
              Opacity(
                opacity: w.effortEnabled ? 1 : .45,
                child: GestureDetector(
                  key: const ValueKey('effort-auto'),
                  behavior: HitTestBehavior.opaque,
                  onTap: w.effortEnabled ? w.onAuto : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: PdSpace.s2),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12, vertical: PdSpace.s6),
                      decoration: w.effort < 0
                          ? BoxDecoration(color: PdColors.sc, borderRadius: BorderRadius.circular(PdRadius.r14))
                          : null,
                      child: Text(w.autoLabel, style: PdText.label.copyWith(color: PdColors.primary)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Opacity(
          key: const ValueKey('effort-slider'),
          opacity: w.effortEnabled ? 1 : .45,
          child: PdStepSlider(
            labels: w.effortLabels,
            selected: w.effort,
            onChanged: w.effortEnabled ? w.onEffort : null,
          ),
        ),
      ],
      ...w.extra,
    ];
    return PdSheet(title: w.title, children: _maybeScroll(rows, w.scrollable));
  }
}
