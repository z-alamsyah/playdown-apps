// Pairing progress (PAIR-2, D-3): Connecting → Approve (digits + security
// chip) → Done (its name and colour here) / Couldn't pair. Back during pairing cancels. Ported from the
// Tauri "pair" screen (PD/src/tablet/TabletApp.svelte:547-577).
//
// Owner: W1-D (pairing + computers UI).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../computers/data/computer_color.dart';
import '../../computers/ui/dialogs.dart' show goComputers, saveComputerIdentity;
import '../../computers/ui/identity_fields.dart';
import '../../computers/ui/providers.dart' show computerViewProvider;
import 'pair_flow.dart';
import 'pair_routes.dart';
import 'pair_widgets.dart';

class PairProgressScreen extends ConsumerStatefulWidget {
  const PairProgressScreen({super.key});

  @override
  ConsumerState<PairProgressScreen> createState() => _PairProgressScreenState();
}

class _PairProgressScreenState extends ConsumerState<PairProgressScreen> {
  /// The new computer's name and colour, once it is paired.
  TextEditingController? _name;
  ComputerColor? _color;

  @override
  void dispose() {
    _name?.dispose();
    super.dispose();
  }

  /// Keeps what the fields say, however the last step is left.
  void _saveIdentity(PairDone s) {
    final name = _name;
    if (name == null) return;
    unawaited(
      saveComputerIdentity(
        ref,
        s.computerId,
        computerName: s.computerName,
        name: name.text,
        color: _colorOf(s),
      ),
    );
  }

  ComputerColor _colorOf(PairDone s) =>
      _color ?? ref.read(computerViewProvider(s.computerId))?.color ?? ComputerColor.iris;

  @override
  void initState() {
    super.initState();
    // Opened with nothing running (a stale route): back to Add.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(pairFlowProvider) is PairIdle) pairBack(context, fallback: PairRoutes.add);
    });
  }

  bool _running(PairStage s) => s is PairConnecting || s is PairApprove;

  void _cancel() {
    ref.read(pairFlowProvider.notifier).cancel();
    pairBack(context, fallback: PairRoutes.add);
  }

  void _done() {
    final s = ref.read(pairFlowProvider);
    if (s is PairDone) _saveIdentity(s);
    ref.read(pairFlowProvider.notifier).reset();
    goComputers(context);
  }

  void _backToAdd() {
    ref.read(pairFlowProvider.notifier).reset();
    pairBack(context, fallback: PairRoutes.add);
  }

  @override
  Widget build(BuildContext context) {
    final stage = ref.watch(pairFlowProvider);
    final flow = ref.read(pairFlowProvider.notifier);
    final headline = PdText.sheetTitle;
    final body = PdText.body.copyWith(color: PdColors.muted, height: PdLineHeight.preview);
    final children = switch (stage) {
      PairConnecting(:final addrs) => [
        const PairStageIcon(PdIcons.pc),
        const SizedBox(height: PdSpace.s16),
        Text(PairTexts.connecting, style: headline, textAlign: TextAlign.center),
        const SizedBox(height: PdSpace.s8),
        Text(PairTexts.reaching(addrs), style: body, textAlign: TextAlign.center),
        const SizedBox(height: PdSpace.s18),
        PdButton.text(PairTexts.cancel, onPressed: _cancel),
      ],
      PairApprove s => [
        Text(PairTexts.approveOn(s.computerName), style: headline, textAlign: TextAlign.center),
        const SizedBox(height: PdSpace.s18),
        Semantics(
          label: PairTexts.confirmLabel,
          child: Text(
            spacedDigits(s.confirm),
            style: PdText.body.copyWith(
              fontFamily: PdFonts.mono,
              fontFamilyFallback: PdFonts.monoFallback,
              fontSize: 40,
              fontWeight: FontWeight.w500,
              letterSpacing: 4,
              color: PdColors.text,
            ),
          ),
        ),
        const SizedBox(height: PdSpace.s18),
        richRuns(PairTexts.pressApprove, body, align: TextAlign.center),
        const SizedBox(height: PdSpace.s14),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: PdSpace.s8,
          runSpacing: PdSpace.s6,
          children: [
            PairSecurityChip(s.kind),
            Text(
              s.addr,
              style: PdText.where.copyWith(fontFamily: PdFonts.mono, fontFamilyFallback: PdFonts.monoFallback),
            ),
          ],
        ),
        const SizedBox(height: PdSpace.s18),
        PdButton.text(PairTexts.cancel, onPressed: _cancel),
      ],
      PairPreparing s => [
        const PairStageIcon(PdIcons.pc),
        const SizedBox(height: PdSpace.s16),
        Text(PairTexts.preparing(s.load), style: headline, textAlign: TextAlign.center),
        const SizedBox(height: PdSpace.s8),
        Text(PairTexts.preparingWhy(s.computerName), style: body, textAlign: TextAlign.center),
        const SizedBox(height: PdSpace.s18),
        PairLoadList(s.load),
        const SizedBox(height: PdSpace.s18),
        PdButton.text(PairTexts.skip, onPressed: flow.skipPreparing),
      ],
      PairDone s => [
        const PairStageIcon(PdIcons.check, background: Color(0x263FB950), foreground: PdColors.ok),
        const SizedBox(height: PdSpace.s16),
        Text(PairTexts.pairedWith(s.computerName), style: headline, textAlign: TextAlign.center),
        const SizedBox(height: PdSpace.s8),
        Text(PairTexts.accessDone(s.access), style: body, textAlign: TextAlign.center),
        if (s.missing > 0) ...[
          const SizedBox(height: PdSpace.s8),
          Text(PairTexts.missing(s.missing), style: body, textAlign: TextAlign.center),
        ],
        const SizedBox(height: PdSpace.s18),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: ComputerIdentityFields(
            name: _name ??= TextEditingController(
              text: ref.read(computerViewProvider(s.computerId))?.name ?? s.computerName,
            ),
            computerName: s.computerName,
            color: _colorOf(s),
            onColor: (c) => setState(() => _color = c),
          ),
        ),
        const SizedBox(height: PdSpace.s18),
        PdButton.fill(PairTexts.done, onPressed: _done),
      ],
      PairFailed s => [
        const PairStageIcon(Icons.error_outline, background: PdColors.dangerC, foreground: PdColors.danger),
        const SizedBox(height: PdSpace.s16),
        Text(PairTexts.failed, style: headline, textAlign: TextAlign.center),
        const SizedBox(height: PdSpace.s8),
        Text(
          s.text,
          style: body.copyWith(color: PdColors.danger),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: PdSpace.s18),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PdButton.text(PairTexts.back, onPressed: _backToAdd),
            if (flow.canRetry) ...[
              const SizedBox(width: PdSpace.s8),
              PdButton.fill(PairTexts.tryAgain, onPressed: flow.retry),
            ],
          ],
        ),
      ],
      PairIdle() => const <Widget>[],
    };
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        final s = ref.read(pairFlowProvider);
        if (_running(s) || s is PairPreparing) ref.read(pairFlowProvider.notifier).cancel();
        if (s is PairDone) _saveIdentity(s);
      },
      child: PairPage(
        onBack: () {
          if (_running(stage)) return _cancel();
          // It is paired already: the rest loads by itself.
          if (stage is PairPreparing) return flow.skipPreparing();
          if (stage is PairDone) return _done();
          _backToAdd();
        },
        center: true,
        children: children,
      ),
    );
  }
}
