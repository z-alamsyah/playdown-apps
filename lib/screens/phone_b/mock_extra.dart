// Extra mock content for the phone_b screens (P4…P5b) that the mockup does
// not show: confirm dialogs, menu actions and what the + tiles insert.
// Every string that IS in the mockup comes from Mock (lib/data/mock).
//
// Owner: W2-C (session screen).

import '../../data/models.dart';

abstract final class PhoneBMock {
  // P4c: "Bypass permissions" asks to confirm first (mockup P4c note 1).
  static const bypassTitle = 'Turn on Bypass permissions?';
  static const bypassMessage =
      'Claude will run every command, even dangerous ones, without asking. '
      'The composer gets a red line while it is on.';
  static const bypassCancel = 'Cancel';
  static const bypassConfirm = 'Turn on';

  // P4d: "Earlier versions" folds older models.
  static const earlierModels = [
    ModelOption('Opus 5', 'Previous Opus'),
    ModelOption('Sonnet 5', 'Previous Sonnet'),
  ];

  // P4b tiles: what each one adds (real pickers come with the data layer).
  static const photoAttachment = 'IMG_2041.jpg';
  static const cameraAttachment = 'Photo 14:03.jpg';
  static const fileAttachment = 'notes.pdf';
  static const fileMention = '@src/chats/list.ts ';

  // P5 menu texts that the mockup does not show (rename, close, unmute) are
  // in lib/features/session/ui/session_texts.dart (Tauri texts, D-3).

  /// Time stamp for messages sent from the mock composer.
  static const sentTime = '14:03';
}
