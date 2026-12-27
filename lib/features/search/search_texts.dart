// Texts of quick open and search in files (FILE-4). The design draws no
// search screen, so per D-3 these are the Tauri app's texts
// (`QuickOpen.svelte`, `GlobalSearch.svelte`, `Sidebar.svelte`) and the
// labels the app already uses (`Mock.searchAction` "Search",
// `WsMock.searchHeader` "SEARCH", `WsMock.searchPlaceholder`,
// `WsMock.addMenuOpenFile`).
//
// Owner: W4-D (search).

abstract final class SearchTexts {
  /// P7 / P7c search page title (`Mock.searchAction`).
  static const title = 'Search';

  /// Tablet rail panel header (`WsMock.searchHeader`).
  static const panelHeader = 'SEARCH';

  /// Tablet "+" → Open file dialog title (`WsMock.addMenuOpenFile`).
  static const openFile = 'Open file';

  /// Field placeholders. Contents: `WsMock.searchPlaceholder`; names:
  /// Tauri QuickOpen; both (P7c 🔍): names and contents.
  static const searchInFiles = 'Search in files';
  static const searchByName = 'Search files by name…';
  static const searchNamesAndContents = 'Search file names and contents';

  /// Panel modes (Tauri tooltips "Find file", "Search in files").
  static const findFile = 'Find file';
  static const modeInFiles = 'Search in files';

  /// Section headers of the P7c 🔍 page (names + contents).
  static const sectionFiles = 'Files';
  static const sectionInFiles = 'In files';
  static const showAll = 'Show all';
  static const showLess = 'Show less';

  /// Status lines (Tauri).
  static const searching = 'Searching…';
  static String searchingFolders(int done, int of) => 'Searching… $done of $of folders';
  static const noResults = 'No results';
  static const noFilesMatch = 'No files match';
  static const loadingFiles = 'Loading files…';
  static const capped = 'Showing first 500 matches — refine the query.';
  static const truncated = 'This folder is very large: only part of it is shown.';
  static const tryAgain = 'Try again';
  static const clear = 'Clear';

  /// Errors (Tauri "Can't show this folder: …", "Search failed: …").
  static String cantShowFolder(String why) => "Can't show this folder: $why";
  static String searchFailed(String why) => 'Search failed: $why';
  static const noAnswer = 'the computer did not answer';

  /// "12 in list.ts" style count on a file group (just the number).
  static String count(int n) => '$n';
}
