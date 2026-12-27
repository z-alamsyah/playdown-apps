// What the composer reads from `meta` (desktop simpleMeta).

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/features/composer/live_meta.dart';
import 'package:playdown_mobile/ui/chat/composer.dart';

// As the desktop sends it (remote.ts simpleMeta, tools.ts EFFORT_LEVELS,
// protocol.ts MODE_INFO).
final _meta = <String, dynamic>{
  'busy': false,
  'mode': 'default',
  'model': 'opus',
  'modelName': 'Opus 5.5',
  'effort': null,
  'ultra': false,
  'ultraOk': true,
  'models': [
    {'v': 'default', 't': 'Default', 's': 'recommended'},
    {'v': 'opus', 't': 'Opus 5.5', 's': 'Most capable, for hard work'},
    {'v': 'claude-opus-4-8', 't': 'Opus 4.8', 's': 'Opus 4.8 · Earlier version', 'e': true},
    'junk',
  ],
  'levels': [
    ['low', 'Low'],
    ['medium', 'Medium'],
    ['high', 'High'],
    ['xhigh', 'Extra high'],
    ['max', 'Max'],
  ],
  'modes': [
    ['default', 'Manual', 'Asks before edits and most commands', false],
    ['acceptEdits', 'Accept edits', 'Edits and deletes project files without asking', false],
    ['plan', 'Plan', 'Explores and presents a plan before editing', false],
    ['auto', 'Auto', 'Runs what it judges lower-risk, blocks the rest, rarely asks', false],
    ['bypassPermissions', 'Bypass permissions', 'Runs even dangerous commands without asking', true],
  ],
};

void main() {
  test('modes, the current one, the pill and the red line', () {
    final modes = modeChoices(_meta);
    expect(modes.map((m) => m.label), ['Manual', 'Accept edits', 'Plan', 'Auto', 'Bypass permissions']);
    expect(modes.last.danger, isTrue);
    expect(modePillLabel(_meta), 'Manual');
    expect(bypassOn(_meta), isFalse);
    expect(bypassOn({..._meta, 'mode': 'bypassPermissions'}), isTrue);
    expect(modePillLabel({'mode': 'odd'}), 'odd');
    expect(modePillLabel(null), 'Mode');
    expect(modeIcon('acceptEdits'), PdIcons.edit);
    expect(modeIcon('plan'), PdIcons.list);
    expect(modeIcon('auto'), PdIcons.spark);
    expect(modeIcon('default'), PdIcons.shield);
  });

  test('models: current and earlier, which one is in use', () {
    final models = modelChoices(_meta);
    expect(models.map((m) => m.title), ['Default', 'Opus 5.5', 'Opus 4.8']);
    expect(models.last.earlier, isTrue);
    expect(isCurrentModel(_meta, 'opus'), isTrue);
    expect(isCurrentModel(_meta, 'default'), isFalse);
    expect(isCurrentModel({..._meta, 'model': ''}, 'default'), isTrue);
  });

  test('effort levels, labels and the model pill', () {
    expect(effortLevels(_meta).map((l) => l.id), ['low', 'medium', 'high', 'xhigh', 'max']);
    expect(effortOf(_meta), isNull);
    expect(modelPillLabel(_meta), 'Opus 5.5');
    expect(modelPillLabel({..._meta, 'effort': 'high'}), 'Opus 5.5 · High');
    expect(modelPillLabel({..._meta, 'effort': 'xhigh'}), 'Opus 5.5 · Extra high');
    expect(modelPillLabel({..._meta, 'effort': 'high', 'ultra': true}), 'Opus 5.5 · Ultracode');
    // After a switch `modelName` is still the model of the last answer.
    expect(modelPillLabel({..._meta, 'model': 'claude-opus-4-8'}), 'Opus 4.8');
    expect(modelPillLabel({..._meta, 'model': 'claude-haiku-5-5-20260101'}), 'Haiku 5.5');
    expect(modelPillLabel({..._meta, 'model': ''}), 'Opus 5.5');
    expect(modelPillLabel(null), 'Model');
    expect(modelPillLabel({'model': 'sonnet'}), 'sonnet');
    expect(ultraOffered(_meta), isTrue);
    expect(effortLevels({'levels': null}), isEmpty);
  });

  test('send button: send, stop while working with nothing to send', () {
    expect(sendModeOf(_meta, viewOnly: false, hasContent: true), ComposerSendMode.send);
    expect(sendModeOf(_meta, viewOnly: true, hasContent: true), ComposerSendMode.disabled);
    final busy = {..._meta, 'busy': true};
    expect(sendModeOf(busy, viewOnly: false, hasContent: false), ComposerSendMode.stop);
    expect(sendModeOf(busy, viewOnly: false, hasContent: true), ComposerSendMode.send, reason: 'it waits on the phone');
    expect(sendModeOf({..._meta, 'starting': true}, viewOnly: false, hasContent: true), ComposerSendMode.send);
    expect(sendModeOf(null, viewOnly: false, hasContent: false), ComposerSendMode.send);
  });
}
