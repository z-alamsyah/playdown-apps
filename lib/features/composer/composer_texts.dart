// Texts of the live composer that the mockup does not show (D-3: ported from
// the Tauri phone chat, PD/src/tablet/phone/chat/PhoneChat.svelte, and the
// companion page's "/" list). Strings the mockup does show (P4b tiles, P4c
// Mode, P4d Model / Effort / Auto, P4e "Listening…") come from Mock.
//
// Owner: W3-B (composer).

import 'attachments.dart';

abstract final class ComposerTexts {
  // ---- attachments (PhoneChat.svelte keep / addPlain / readB64) ----
  static String tooMany(int n) => 'At most $n attachments.';
  static const tooMuch = 'Too much to send at once.';
  static String overSize(String name, int max) => '$name is over ${fileSize(max)}.';
  static String empty(String name) => '$name is empty.';
  static String cannotRead(String name) => 'Could not read $name';
  static const cameraDenied = 'Camera access is off: allow it in the phone settings.';
  static const photosDenied = 'Photo access is off: allow it in the phone settings.';

  // ---- dictation (PhoneChat.svelte dictate) ----
  static const useKeyboardMic = 'Use the microphone on your keyboard to dictate.';
  static String voiceStopped(String why) => 'Voice stopped ($why).';

  // ---- "@path" file picker (P4b "Project file": a picker over this project's folder) ----
  static const filesTitle = 'Project file';
  static String filesFrom(String folder) => 'From $folder. Inserts @path into your message.';
  static const filesSearch = 'Search files';
  static const filesLoading = 'Loading…';
  static const filesNone = 'No files match.';
  static const filesEmpty = 'This folder has no files.';
  static const filesNoFolder = 'This session has no project folder.';
  static String filesError(String why) => 'Could not list this folder ($why).';
  static const filesPreparing = 'Getting all file names… You can already open the folders.';
  static const filesHere = 'Only this folder is searched for now.';
  static String filesOld(String why) => 'Could not get new file names ($why).';
  static const filesTruncated = 'Only part of this folder is listed: search to find deeper files.';
  static const filesRetry = 'Try again';

  // ---- model / effort sheet (P4d + PhoneChat.svelte model sheet) ----
  static String effortBusy(String agent) => 'wait until $agent is idle';
  static const ultracodeOn = 'Ultracode on';
  static const ultracodeOff = 'Ultracode off';
  static const ultracodeTurnOff = 'Tap to turn off';
  static const ultracodeTurnOn = 'Tap to turn on';
  static const ultracode = 'Ultracode';

  // ---- mode sheet (P4c note 1: Bypass asks first; same texts as the mock P4c) ----
  static const bypassTitle = 'Turn on Bypass permissions?';
  static String message(String agent) => 'Message $agent…';
  static String bypassMessage(String agent) =>
      '$agent will run every command, even dangerous ones, without asking. '
      'The composer gets a red line while it is on.';
  static const bypassCancel = 'Cancel';
  static const bypassConfirm = 'Turn on';

  // ---- pills before the computer said anything ----
  static const modeFallback = 'Mode';
  static const modelFallback = 'Model';

  // ---- message too long (desktop limit: text ≤ 64 000 characters) ----
  static const tooLong = 'Too much to send at once.';
}
