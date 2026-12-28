// Texts of the terminal views. The design draws only the T4 key row; the
// rest is ported from the Tauri phone terminal (`PhoneTerminal.svelte`,
// D-3).
//
// Owner: W3-C (terminal).

abstract final class TerminalTexts {
  // key row extras (phone)
  static const paste = 'paste';
  static const smaller = 'A−';
  static const larger = 'A+';
  static const links = 'Links';

  // selection bar
  static const copy = 'Copy';
  static const pasteAction = 'Paste';
  static const copied = 'Copied';

  // nothing on the screen yet
  static const starting = 'Starting the terminal…';
  static const silent = 'Nothing from this terminal yet. If it stays empty, open the Playdown window on the computer.';

  // sheets
  static const done = 'Done';
  static const pasteTitle = 'Paste';
  static const pasteHint = 'Hold here, then tap Paste';
  static const pasteNote = 'Pasted text goes straight to the terminal, without Enter.';
  static const insert = 'Insert';
  static const send = 'Send';
  static const linksTitle = 'Links';
  static const linkTitle = 'Open link';
  static const noLinks = 'No links in the recent output.';
  static const showText = 'Show output as text';
  static const textTitle = 'Output as text';
  static const textNote = 'Press and hold to select and copy.';
}
