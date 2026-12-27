// Every string of the file browser. Design strings (MK P7c, T3) first; the
// states the design does not draw follow D-3 and use the Tauri texts
// (PD/src/lib/fileActions.ts, workspace.svelte.ts) in the v5 sentence case.
//
// Owner: W4-B (file browser).

abstract final class BrowserTexts {
  // ------------------------------------------------------------ design
  /// P7c FAB menu, top to bottom: (label, sprite id) — same as
  /// `Mock.filesFabMenu` (a test keeps them equal).
  static const fabMenu = [
    ('Upload from phone', 'upload'),
    ('New folder', 'newfolder'),
    ('New file', 'newfile'),
  ];
  static const uploadFromPhone = 'Upload from phone';
  static const newFolder = 'New folder';
  static const newFile = 'New file';

  /// P7c long press (MK caption: Rename, Move, Copy path, Delete).
  static const rename = 'Rename';
  static const move = 'Move';
  static const copyPath = 'Copy path';
  static const delete = 'Delete';

  /// A file the browser shows as a page.
  static const openInBrowser = 'Open in Browser';
  static const search = 'Search';
  static const more = 'More';

  // --------------------------------------------------- D-3: list states
  /// Offline, and never opened here.
  static const notKept = 'This folder is not saved on this device yet. It shows when the computer is online.';
  static const emptyFolder = 'This folder is empty.';
  static const loading = 'Loading…';
  static const tryAgain = 'Try again';
  static const truncated = 'Showing part of this folder.';

  // ------------------------------------------- D-3: menus and selection
  static const select = 'Select';
  static const refresh = 'Refresh';
  static const copyRelativePath = 'Copy relative path';
  static const uploadFromDevice = 'Upload from this device';
  static const copyPaths = 'Copy paths';
  static const cancel = 'Cancel';
  static String selected(int n) => '$n selected';

  // ----------------------------------------------- D-3: dialogs (Tauri)
  static const renameTitle = 'Rename';
  static const newFileTitle = 'New file';
  static const newFolderTitle = 'New folder';
  static const create = 'Create';
  static const newFileHint = 'name.md';
  static const newFolderHint = 'folder-name';
  static const deleteTitle = 'Delete';

  /// `deleteEntries`: 'Move "x" to Trash?' / 'Move 3 items (a, b, c) to Trash?'.
  static String deleteQuestion(List<String> names) {
    if (names.length == 1) return 'Move "${names.first}" to Trash?';
    final shown = names.take(4).join(', ');
    return 'Move ${names.length} items ($shown${names.length > 4 ? ', ...' : ''}) to Trash?';
  }

  /// `promptMove` titles.
  static String moveTitle(List<String> names) =>
      names.length == 1 ? 'Move ${names.first} to folder' : 'Move ${names.length} items to folder';
  static const noFolders = 'No folders here.';
  static const moveInside = 'Use a folder inside the project.';
  static String noSuchFolder(String rel) => 'There is no folder ${rel.isEmpty ? '.' : rel} in this project.';

  // ------------------------------------------------ D-3: flashes (Tauri)
  static const pathCopied = 'Path copied';
  static const relativePathCopied = 'Relative path copied';
  static String pathsCopied(int n) => '$n paths copied';
  static String couldntCreate(String name, Object e) => "Couldn't create $name: $e";
  static String couldntRename(String name, Object e) => "Couldn't rename $name: $e";
  static String couldntMove(List<String> failed) => "Couldn't move ${failed.join('; ')}";
  static String movedMany(int n, String dest) => 'Moved $n items to $dest';
  static String couldntDelete(List<String> failed) => "Couldn't delete ${failed.join('; ')}";
  static String deletedMany(int n) => 'Moved $n items to Trash';
  static String tooBig(String name) => '$name is over 10 MB: not uploaded.';
  static String couldntUpload(String name, Object e) => "Couldn't upload $name: $e";
  static String uploaded(String name) => 'Uploaded $name';
  static String uploadedMany(int n) => 'Uploaded $n files';
}
