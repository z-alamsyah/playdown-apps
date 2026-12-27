// Extra mock content for the phone_c screens that the mockup does not draw
// (menus and tabs that are only described in the captions). Everything that
// IS drawn in the mockup comes from lib/data/mock/fixtures.dart.
//
// Owner: phone_c screen builder.

import '../../data/models.dart';

abstract final class PcMock {
  /// P7 ⋮ menu (caption: "Rename, Access (view only / full), Keep connected
  /// (per computer), Companion version, Forget"). (label, sprite id, danger);
  /// null = divider. Labels for Access / Keep connected / Companion are
  /// built from the Computer in the screen.
  static const computerMenuRename = ('Rename', 'edit');
  static const computerMenuAccess = 'Access';
  static const computerMenuKeepConnected = 'Keep connected';
  static const computerMenuCompanion = 'Companion';
  static const computerMenuForget = ('Forget', 'close');

  /// P7 "Sessions" tab: header when a computer has no sessions.
  static const noSessions = 'No sessions on this computer.';

  /// P7c: a folder that is not in the mockup opens empty.
  static const emptyFolder = 'This folder is empty.';

  /// P8: the other two editor tabs (README.md, api.ts) so tab switching
  /// shows something. list.ts uses Mock.codeListTs.
  static const codeReadme = [
    CodeLine(1, [CodeToken('# chats', CodeTokenKind.keyword)]),
    CodeLine(2, []),
    CodeLine(3, [CodeToken('List, export and search chats.')]),
  ];
  static const codeApi = [
    CodeLine(1, [
      CodeToken('import', CodeTokenKind.keyword),
      CodeToken(' { listChats } '),
      CodeToken('from', CodeTokenKind.keyword),
      CodeToken(' '),
      CodeToken('"./list"', CodeTokenKind.string),
      CodeToken(';'),
    ]),
    CodeLine(2, []),
    CodeLine(3, [
      CodeToken('export', CodeTokenKind.keyword),
      CodeToken(' '),
      CodeToken('const', CodeTokenKind.keyword),
      CodeToken(' routes = [listChats];'),
    ]),
  ];

  /// P8 edit mode: the ✎ button turns into this label.
  static const save = 'Save';
}
