// Terminal feature (wave 3, W3-C): TERM-1 renderer + phone screen + tablet
// pane, TERM-2 prefs (runtime).
//
// Owner: W3-C (terminal).

export 'links.dart' show LinkRow, findLinks, findLinksIn, hostOf, linkRows, urlAt;
export 'pd_terminal.dart' show PdTerminal, TermModifier, applyModifiers, keySequence;
export 'term_link.dart' show TermAttachments, TermLink, termLinkOf, terminalLinkProvider;
export 'terminal_prefs.dart';
export 'ui/key_row.dart' show TerminalKeyButton, TerminalKeyRow, TerminalRowAction;
export 'ui/live_terminal.dart' show LiveTerminal, LiveTerminalState, pdTerminalTheme, terminalVibrateProvider;
export 'ui/phone_terminal.dart' show PhoneTerminalView;
export 'ui/tablet_terminal.dart' show TabletTerminalPane;
export 'ui/terminal_sheets.dart' show terminalUrlOpenerProvider;
export 'ui/terminal_texts.dart' show TerminalTexts;
