// Riverpod access to the files data. Screens (W4-B browser, W4-C editor,
// W4-D search) read these; nothing else.
//
// Live or fixture: [filesFixtureProvider] is null in the app (live data from
// the computers' links). Goldens and the gallery override it with the
// design's data (mock.dart), and every state provider below then returns the
// fixture instead of calling a computer:
//
//   filesFixtureProvider.overrideWithValue(FilesFixture.design()),
//
// Tests of live paths override the link instead:
//
//   filesLinkOfProvider.overrideWithValue((computer) => fakeLink),
//
// Owner: W4-A (files data).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart' show linkHubProvider;
import '../../prefs/prefs_store.dart';
import 'doc_store.dart';
import 'files_link.dart';
import 'files_repo.dart';
import 'folder_view.dart';
import 'mock.dart';
import 'models.dart';
import 'notes.dart';
import 'paths.dart';

// ------------------------------------------------------------------ plumbing

/// The design's files instead of live data (goldens, gallery); null = live.
final filesFixtureProvider = Provider<FilesFixture?>((ref) => null);

/// "Now" for the P7c times (fixed under a fixture, so goldens do not move).
final filesNowProvider = Provider<DateTime Function()>((ref) {
  final f = ref.watch(filesFixtureProvider);
  return f == null ? DateTime.now : () => f.now;
});

/// One computer's link as the files data uses it.
final filesLinkOfProvider = Provider<FilesLink Function(String computer)>((ref) {
  final hub = ref.watch(linkHubProvider);
  return (c) => PdFilesLink(hub.link(c));
});

/// The files of one computer (kept for the app's life; follows the
/// computer's link when it is replaced).
final filesRepoProvider = Provider.family<FilesRepo, String>((ref, computer) {
  final linkOf = ref.watch(filesLinkOfProvider);
  final repo = FilesRepo(linkOf: () => linkOf(computer), computer: computer);
  ref.onDispose(repo.dispose);
  return repo;
});

/// The open files of one computer.
final docStoreProvider = Provider.family<DocStore, String>((ref, computer) {
  final store = DocStore(ref.watch(filesRepoProvider(computer)));
  ref.onDispose(store.dispose);
  return store;
});

/// The notes of one computer (saved in the app's preferences).
final notesStoreProvider = Provider.family<NotesStore, String>((ref, computer) {
  final store = NotesStore(ref.watch(prefsStoreProvider), computer);
  ref.onDispose(store.dispose);
  return store;
});

// ------------------------------------------------------------------ folders

/// A live folder: entries, marks, branch; refreshed on `fs_change` while
/// watched. `ref.read(folderViewProvider(q).notifier).refresh()` after an
/// action.
final folderViewProvider = NotifierProvider.autoDispose.family<FolderViewNotifier, FolderView, FolderQuery>(
  FolderViewNotifier.new,
);

class FolderViewNotifier extends Notifier<FolderView> {
  FolderViewNotifier(this.query);

  final FolderQuery query;
  FolderController? _controller;

  @override
  FolderView build() {
    final fixture = ref.watch(filesFixtureProvider);
    if (fixture != null) return fixture.folder(query);
    final c = FolderController(ref.watch(filesRepoProvider(query.computer)), query);
    _controller = c;
    final sub = c.views.listen((v) => state = v);
    ref.onDispose(() {
      unawaited(sub.cancel());
      c.dispose();
      if (identical(_controller, c)) _controller = null;
    });
    return c.view;
  }

  /// Lists again now (after a create / rename / move / delete / upload).
  Future<void> refresh() => _controller?.refresh() ?? Future.value();

  @override
  bool updateShouldNotify(FolderView previous, FolderView next) => !identical(previous, next);
}

/// A whole project folder (quick open, T3 tree). Re-read with
/// `ref.invalidate(fileTreeProvider(q))`.
final fileTreeProvider = FutureProvider.autoDispose.family<FileTree, FolderQuery>((ref, q) async {
  final fixture = ref.watch(filesFixtureProvider);
  if (fixture != null) return fixture.tree(q.root);
  return ref.watch(filesRepoProvider(q.computer)).tree(q.root);
});

/// Marks and branch of a project (`git_status`, S-D6); null without it.
final gitStatusProvider = FutureProvider.autoDispose.family<GitStatus?, FolderQuery>((ref, q) async {
  final fixture = ref.watch(filesFixtureProvider);
  if (fixture != null) return fixture.folder(q).git;
  return ref.watch(filesRepoProvider(q.computer)).gitStatus(q.root);
});

/// Every `fs_change` burst of a computer.
final fsChangesProvider = StreamProvider.autoDispose.family<FsChange, String>(
  (ref, computer) => ref.watch(filesRepoProvider(computer)).changes,
);

// ------------------------------------------------------------------ docs

/// A file of a computer.
@immutable
class DocRef {
  const DocRef(this.computer, this.path);

  final String computer;
  final String path;

  @override
  bool operator ==(Object other) => other is DocRef && other.computer == computer && trimSep(other.path) == trimSep(path);

  @override
  int get hashCode => Object.hash(computer, trimSep(path));

  @override
  String toString() => 'DocRef($computer, $path)';
}

/// One open file, opened (read) when first watched. Null until the read
/// starts; [Doc.loaded] false + [Doc.error] when it failed. Actions go to
/// `ref.read(docStoreProvider(computer))` (edit, save, reload, close).
final docProvider = NotifierProvider.autoDispose.family<DocNotifier, Doc?, DocRef>(DocNotifier.new);

class DocNotifier extends Notifier<Doc?> {
  DocNotifier(this.doc);

  final DocRef doc;

  @override
  Doc? build() {
    final fixture = ref.watch(filesFixtureProvider);
    if (fixture != null) return fixture.doc(doc.path);
    final store = ref.watch(docStoreProvider(doc.computer));
    final p = trimSep(doc.path);
    final sub = store.changes.where((c) => c == p).listen((_) => state = store.doc(p));
    ref.onDispose(sub.cancel);
    final have = store.doc(p);
    if (have == null || !have.loaded) unawaited(store.open(p).then<void>((_) {}, onError: (_) {}));
    return store.doc(p);
  }

  @override
  bool updateShouldNotify(Doc? previous, Doc? next) => !identical(previous, next);
}

/// Whether any open file of [computer] has unsaved edits.
final anyDirtyProvider = NotifierProvider.autoDispose.family<AnyDirtyNotifier, bool, String>(AnyDirtyNotifier.new);

class AnyDirtyNotifier extends Notifier<bool> {
  AnyDirtyNotifier(this.computer);

  final String computer;

  @override
  bool build() {
    final fixture = ref.watch(filesFixtureProvider);
    if (fixture != null) return fixture.docs.values.any((d) => d.dirty);
    final store = ref.watch(docStoreProvider(computer));
    final sub = store.changes.listen((_) => state = store.anyDirty);
    ref.onDispose(sub.cancel);
    return store.anyDirty;
  }
}

// ------------------------------------------------------------------ notes

/// The notes of one computer.
final notesProvider = NotifierProvider.autoDispose.family<NotesNotifier, NotesSnapshot, String>(NotesNotifier.new);

class NotesNotifier extends Notifier<NotesSnapshot> {
  NotesNotifier(this.computer);

  final String computer;

  @override
  NotesSnapshot build() {
    final fixture = ref.watch(filesFixtureProvider);
    if (fixture != null) return fixture.notes;
    final store = ref.watch(notesStoreProvider(computer));
    final sub = store.changes.listen((s) => state = s);
    ref.onDispose(sub.cancel);
    return store.snapshot;
  }

  @override
  bool updateShouldNotify(NotesSnapshot previous, NotesSnapshot next) => !identical(previous, next);
}
