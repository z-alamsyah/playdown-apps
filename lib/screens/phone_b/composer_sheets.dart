// The three composer sheets of the phone session screen:
//   P4b  + → "Add to message" (Photos / Camera / File)
//   P4c  Mode (five modes; Bypass permissions asks to confirm)
//   P4d  Model (models, Earlier versions, Effort slider + Auto)
//
// Each is the sheet body only; SessionView opens them with showPdSheet so
// the scrim + sheet picture matches the mockup. These read the mock data (the
// goldens); the live composer (features/composer/live_composer.dart) opens
// the same AddSheet and the live Mode / Model sheets, which share the look
// (features/composer/sheets.dart).
//
// Owner: W3-B (composer).

import 'package:material_ui/material_ui.dart';

import '../../app/di/di.dart';
import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/cubits.dart';
import '../../data/mock/fixtures.dart';
import '../../features/composer/live_meta.dart';
import '../../features/composer/sheets.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';

IconData? _icon(String id) => PdIcons.byId[id];

/// What a tile of the + sheet picked. [projectFile] is on the computer (its
/// path goes into the text); [deviceFile] is uploaded with the message.
enum AddChoice { photos, camera, projectFile, deviceFile }

/// P4b `.sheet` "Add to message": four `.tile`s, `margin: 14px 0 6px`.
class AddSheet extends StatelessWidget {
  const AddSheet({super.key, this.onPick});

  final ValueChanged<AddChoice>? onPick;

  @override
  Widget build(BuildContext context) {
    const choices = AddChoice.values;
    return PdSheet(
      title: Mock.addTitle,
      children: [
        PdTiles(
          columns: 4,
          // .tiles padding 4 20 6 + inline margin 14 0 6.
          padding: const EdgeInsets.fromLTRB(PdSpace.s20, 18, PdSpace.s20, 12),
          items: [
            for (var i = 0; i < Mock.addTiles.length; i++)
              PdTileItem(
                icon: _icon(Mock.addTiles[i].$2)!,
                label: Mock.addTiles[i].$1,
                onTap: () {
                  Navigator.of(context).pop();
                  onPick?.call(choices[i]);
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// P4c Mode sheet (mock data). Tap = active at once, sheet closes. The red
/// "Bypass permissions" row asks to confirm first. The live sheet is
/// features/composer/mode_sheet.dart; both draw [ModeSheetView].
class ModeSheet extends StatelessWidget {
  const ModeSheet({super.key});

  Future<void> _pick(BuildContext context, ModeChoice m) async {
    final composer = context.read<ComposerCubit>();
    if (m.danger) {
      final ok = await showPdConfirm<bool>(
        context,
        title: PhoneBMock.bypassTitle,
        message: PhoneBMock.bypassMessage,
        actions: const [
          PdDialogAction(PhoneBMock.bypassCancel, false),
          PdDialogAction(PhoneBMock.bypassConfirm, true, style: PdButtonStyle.fill, danger: false),
        ],
      );
      if (ok != true) return;
    }
    composer.setMode(m.id);
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final selected = context.select((ComposerCubit c) => c.state.modeId);
    return ModeSheetView(
      title: Mock.modeTitle,
      subtitle: Mock.modeSub,
      selected: selected,
      modes: [
        for (final m in Mock.modes)
          ModeChoice(m.id, m.label, m.description, danger: m.danger, icon: _icon(m.iconId)),
      ],
      onPick: (m) => _pick(context, m),
    );
  }
}

/// P4d Model sheet (mock data): the models from Claude on that computer, older
/// ones folded under "Earlier versions", then the Effort slider with "Auto".
/// The live sheet is features/composer/model_sheet.dart; both draw
/// [ModelSheetView].
class ModelSheet extends StatelessWidget {
  const ModelSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ComposerCubit>().state;
    final levels = Mock.effortLevels;
    final effort = state.effort.clamp(0, levels.length - 1);
    return ModelSheetView(
      title: Mock.modelTitle,
      models: [
        for (final m in Mock.models) ModelChoice(m.label, m.label, sub: m.description),
        for (final m in PhoneBMock.earlierModels) ModelChoice(m.label, m.label, sub: m.description, earlier: true),
      ],
      isSelected: (m) => m.value == state.model,
      onPick: (m) {
        context.read<ComposerCubit>().setModel(m.value);
        Navigator.of(context).pop();
      },
      earlierLabel: Mock.earlierVersions,
      alwaysShowEarlier: true,
      effortTitle: 'Effort · ${levels[effort]}',
      effortLabels: levels,
      effort: effort,
      autoLabel: Mock.effortAuto,
      onEffort: (i) => context.read<ComposerCubit>().setEffort(i),
      onAuto: () => context.read<ComposerCubit>().setEffort(Mock.effortSelected),
    );
  }
}
