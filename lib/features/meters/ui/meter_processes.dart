// "Top processes" of a computer, on every meters screen: closed until it is
// tapped (and only then read, so it costs nothing while closed), a switch that
// says and picks what they are sorted by (CPU / RAM), and ✕ at the far right
// that stops a process at once (full access only, never Playdown itself).
// One that did not quit when asked is force quit by the next ✕, which is red
// then.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/meter_actions.dart';
import '../data/meter_cubits.dart';
import '../data/meter_engine.dart' show MeterError;
import '../data/meter_format.dart' show meterNa;
import '../meter_texts.dart';
import 'meter_widgets.dart' show MeterFlashState, MeterNote;

/// Whether "Top processes" is open: closed at first, then as it was left, on
/// every meters screen of this run.
class ProcessesOpenCubit extends AppCubit<bool> {
  ProcessesOpenCubit(Deps deps) : super(false);

  void toggle() => emit(!state);
}

class MeterProcessesCard extends StatefulWidget {
  const MeterProcessesCard({
    super.key,
    required this.computerId,
    required this.computerName,
    required this.canStop,
    this.bars = true,
  });

  final String computerId;
  final String computerName;

  /// Connected, live, and this device may do more than look.
  final bool canStop;

  /// Small bars beside the numbers (a narrow panel has no room).
  final bool bars;

  @override
  State<MeterProcessesCard> createState() => _MeterProcessesCardState();
}

class _MeterProcessesCardState extends State<MeterProcessesCard> with MeterFlashState {
  /// Asked to stop just now: no second tap on the same ✕ by accident.
  final Set<String> _busy = {};

  /// How long a process gets to quit before "tap again" is said.
  static const _grace = Duration(seconds: 3);
  Timer? _look;

  @override
  void didUpdateWidget(MeterProcessesCard old) {
    super.didUpdateWidget(old);
    if (old.computerId != widget.computerId) {
      _busy.clear();
      _look?.cancel();
      flashText = null;
    }
  }

  @override
  void dispose() {
    _look?.cancel();
    super.dispose();
  }

  Future<void> _stop(ProcView p) async {
    final row = p.row;
    if (row == null || _busy.contains(p.key)) return;
    final id = widget.computerId;
    final actions = context.read<MeterActions>();
    final force = actions.forceable(id, row);
    setState(() => _busy.add(p.key));
    try {
      await actions.stop(id, row, force: force);
      flash(force ? MeterTexts.forcedQuit(row.name) : MeterTexts.askedToQuit(row.name));
      if (force) return;
      _look?.cancel();
      _look = Timer(_grace, () {
        if (!mounted || widget.computerId != id) return;
        final still = context.read<ComputerProcessesCubit>(id).state.rows.any((r) => r.key == p.key);
        if (still) flash(MeterTexts.stillRunning(row.name));
      });
    } on MeterError catch (e) {
      final t = e.text;
      flash(t.isEmpty ? t : '${t[0].toUpperCase()}${t.substring(1)}${t.endsWith('.') ? '' : '.'}');
    } finally {
      if (mounted) setState(() => _busy.remove(p.key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final open = context.watch<ProcessesOpenCubit>().state;
    return PdMeterCard(
      children: [
        Semantics(
          button: true,
          expanded: open,
          label: Mock.topProcesses,
          excludeSemantics: true,
          child: GestureDetector(
            key: const ValueKey('processes-toggle'),
            behavior: HitTestBehavior.opaque,
            onTap: () => context.read<ProcessesOpenCubit>().toggle(),
            child: SizedBox(
              height: 28,
              child: Row(
                children: [
                  Expanded(child: Text(Mock.topProcesses, style: PdText.meterTitle)),
                  AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: PdMeterMotion.duration,
                    child: const Icon(PdIcons.down, size: 20, color: PdColors.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: PdMeterMotion.duration,
          alignment: Alignment.topCenter,
          child: open ? _list() : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _list() {
    final id = widget.computerId;
    final live = context.read<MetersLive>().it;
    final procs = context.watch<ComputerProcessesCubit>(id).state;
    final rowHeight = MediaQuery.textScalerOf(context).scale(15) + 25;
    final actions = context.read<MeterActions>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdSegmented(
          key: const ValueKey('processes-by'),
          small: true,
          margin: const EdgeInsets.only(top: PdSpace.s6, bottom: PdSpace.s4),
          segments: const [PdSegment(MeterTexts.byCpu), PdSegment(MeterTexts.byRam)],
          selected: procs.by == 'mem' ? 1 : 0,
          onChanged: live ? (i) => unawaited(actions.setProcsBy(id, i == 1 ? 'mem' : 'cpu')) : null,
        ),
        if (procs.playdownClosed)
          MeterNote(MeterTexts.playdownClosed(widget.computerName))
        else if (!procs.supported)
          const MeterNote(MeterTexts.macOsOnly)
        else if (procs.loading)
          const MeterNote(MeterTexts.reading)
        else if (procs.rows.isEmpty)
          const MeterNote(MeterTexts.noProcesses),
        // Rows slide to their new place instead of jumping.
        AnimatedContainer(
          duration: PdMeterMotion.duration,
          height: rowHeight * procs.rows.length,
          child: Stack(
            children: [
              for (final (i, p) in procs.rows.indexed)
                AnimatedPositioned(
                  key: ValueKey(p.key),
                  duration: PdMeterMotion.duration,
                  top: i * rowHeight,
                  left: 0,
                  right: 0,
                  height: rowHeight,
                  child: _ProcessRow(
                    view: p,
                    first: i == 0,
                    bar: widget.bars,
                    busy: _busy.contains(p.key),
                    force: p.row != null && actions.forceable(id, p.row!),
                    gap: widget.canStop ? _ProcessRow.x : 0,
                    onStop: widget.canStop && p.stoppable ? () => unawaited(_stop(p)) : null,
                  ),
                ),
            ],
          ),
        ),
        if (flashText != null) MeterNote(flashText!),
      ],
    );
  }
}

/// `.proc`: mono name, coloured minibar, value in --muted, ✕.
class _ProcessRow extends StatelessWidget {
  const _ProcessRow({
    required this.view,
    required this.first,
    required this.bar,
    required this.busy,
    required this.force,
    required this.onStop,
    required this.gap,
  });

  final ProcView view;
  final bool first;
  final bool bar;
  final bool busy;
  final bool force;
  final VoidCallback? onStop;

  /// Room at the right without a ✕.
  final double gap;

  static const x = 40.0;

  @override
  Widget build(BuildContext context) {
    final p = view.percent;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: first ? null : const Border(top: BorderSide(color: PdColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              view.name,
              style: PdText.processName.copyWith(height: 15 / 12.5),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
            ),
          ),
          const SizedBox(width: PdSpace.s8),
          if (bar) ...[PdMiniBar(p ?? 0), const SizedBox(width: PdSpace.s8)],
          SizedBox(
            width: PdSize.processValueWidth,
            child: Text(
              p == null ? meterNa : '$p%',
              textAlign: TextAlign.right,
              style: PdText.where.copyWith(color: PdColors.muted),
              maxLines: 1,
            ),
          ),
          if (onStop == null)
            // The room of ✕ stays, so the numbers line up.
            SizedBox(width: gap)
          else
            Semantics(
              button: true,
              label: force ? MeterTexts.forceTitle(view.row!.name) : MeterTexts.stopTitle(view.row!.name),
              excludeSemantics: true,
              child: GestureDetector(
                key: ValueKey('stop-${view.key}'),
                behavior: HitTestBehavior.opaque,
                onTap: busy ? null : onStop,
                child: SizedBox(
                  width: x,
                  height: double.infinity,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: busy
                        ? const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 1.5, color: PdColors.muted),
                          )
                        : Icon(PdIcons.close, size: 18, color: force ? PdColors.danger : PdColors.muted),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

void registerMetersMeterProcesses(Deps deps) {
  deps.lazy<ProcessesOpenCubit>(ProcessesOpenCubit.new);
}
