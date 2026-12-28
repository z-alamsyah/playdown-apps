// The cubits of the files data. Screens (W4-B browser, W4-C editor,
// W4-D search) read these; nothing else.
//
// Live or fixture: [MockFiles] is empty in the app (live data from
// the computers' links). Goldens and the gallery put in the
// design's data (mock.dart), and every state cubit below then returns the
// fixture instead of calling a computer:
//
//   put(MockFiles(FilesFixture.design())),
//
// Tests of live paths override the link instead:
//
//   put(FilesLinkOf((computer) => fakeLink)),
//
// Owner: W4-A (files data).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../app/di/di.dart';
import '../../../data/link/link.dart';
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
class MockFiles extends Held<FilesFixture?> {
  const MockFiles(super.it);
}

/// "Now" for the P7c times (fixed under a fixture, so goldens do not move).
class FilesNow extends Held<DateTime Function()> {
  const FilesNow(super.it);
}

/// One computer's link as the files data uses it.
class FilesLinkOf extends Held<FilesLink Function(String computer)> {
  const FilesLinkOf(super.it);
}

// ------------------------------------------------------------------ folders

/// A live folder: entries, marks, branch; refreshed on `fs_change` while
/// watched. [refresh] after an
/// action.
class FolderViewCubit extends AppCubit<FolderView> {
  FolderViewCubit(Deps deps, FolderQuery query)
    : this._(deps.read<MockFiles>().it, query, () => FolderController(deps.read<FilesRepo>(query.computer), query));

  FolderViewCubit._(FilesFixture? fixture, FolderQuery query, FolderController Function() make)
    : this._of(query, fixture?.folder(query), fixture == null ? make() : null);

  FolderViewCubit._of(this.query, FolderView? fixed, this._controller) : super(fixed ?? _controller!.view) {
    final c = _controller;
    if (c == null) return;
    follow(c.views, emit);
    onClose(c.dispose);
  }

  final FolderQuery query;
  final FolderController? _controller;

  /// Lists again now (after a create / rename / move / delete / upload).
  Future<void> refresh() => _controller?.refresh() ?? Future.value();
}

/// A whole project folder (quick open, T3 tree). Re-read with
/// [reload].
class FileTreeCubit extends LoadCubit<FileTree> {
  FileTreeCubit(Deps deps, FolderQuery q)
    : super(deps, (deps) async {
        final fixture = deps.read<MockFiles>().it;
        if (fixture != null) return fixture.tree(q.root);
        return deps.read<FilesRepo>(q.computer).tree(q.root);
      }, again: true);
}

/// Marks and branch of a project (`git_status`, S-D6); null without it.
class GitStatusCubit extends LoadCubit<GitStatus?> {
  GitStatusCubit(Deps deps, FolderQuery q)
    : super(deps, (deps) async {
        final fixture = deps.read<MockFiles>().it;
        if (fixture != null) return fixture.folder(q).git;
        return deps.read<FilesRepo>(q.computer).gitStatus(q.root);
      }, again: true);
}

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
/// `context.read<DocStore>(computer)` (edit, save, reload, close).
class DocCubit extends AppCubit<Doc?> {
  DocCubit(Deps deps, this.doc) : super(deps.read<MockFiles>().it?.doc(doc.path)) {
    if (deps.read<MockFiles>().it != null) return;
    final store = deps.read<DocStore>(doc.computer);
    final p = trimSep(doc.path);
    follow(store.changes.where((c) => c == p), (_) => emit(store.doc(p)));
    final have = store.doc(p);
    if (have == null || !have.loaded) unawaited(store.open(p).then<void>((_) {}, onError: (_) {}));
    emit(store.doc(p));
  }

  final DocRef doc;
}

/// Whether any open file of [computer] has unsaved edits.
class AnyDirtyCubit extends AppCubit<bool> {
  AnyDirtyCubit(Deps deps, this.computer) : super(false) {
    final fixture = deps.read<MockFiles>().it;
    if (fixture != null) {
      emit(fixture.docs.values.any((d) => d.dirty));
      return;
    }
    final store = deps.read<DocStore>(computer);
    follow(store.changes, (_) => emit(store.anyDirty));
    emit(store.anyDirty);
  }

  final String computer;
}

// ------------------------------------------------------------------ notes

/// The notes of one computer.
class NotesCubit extends AppCubit<NotesSnapshot> {
  NotesCubit(Deps deps, this.computer)
    : super(deps.read<MockFiles>().it?.notes ?? deps.read<NotesStore>(computer).snapshot) {
    if (deps.read<MockFiles>().it == null) follow(deps.read<NotesStore>(computer).changes, emit);
  }

  final String computer;
}

void registerFilesData(Deps deps) {
  deps.lazy<MockFiles>((deps) => MockFiles(null));
  deps.lazy<FilesNow>((deps) {
    final f = deps.read<MockFiles>().it;
    return FilesNow(f == null ? DateTime.now : () => f.now);
  });
  deps.lazy<FilesLinkOf>((deps) {
    final hub = deps.read<LinkHub>();
    return FilesLinkOf((c) => PdFilesLink(hub.link(c)));
  });
  // The files of one computer (kept for the app's life; follows the
  // computer's link when it is replaced).
  deps.keyed<FilesRepo, String>((deps, computer) {
    final linkOf = deps.read<FilesLinkOf>().it;
    final repo = FilesRepo(linkOf: () => linkOf(computer), computer: computer);
    deps.onClose(repo.dispose);
    return repo;
  });
  // The open files of one computer.
  deps.keyed<DocStore, String>((deps, computer) {
    final store = DocStore(deps.read<FilesRepo>(computer));
    deps.onClose(store.dispose);
    return store;
  });
  // The notes of one computer (saved in the app's preferences).
  deps.keyed<NotesStore, String>((deps, computer) {
    final store = NotesStore(deps.read<PrefsStore>(), computer);
    deps.onClose(store.dispose);
    return store;
  });
  deps.keyed<FolderViewCubit, FolderQuery>(FolderViewCubit.new, temporary: true);
  deps.keyed<FileTreeCubit, FolderQuery>(FileTreeCubit.new, temporary: true);
  deps.keyed<GitStatusCubit, FolderQuery>(GitStatusCubit.new, temporary: true);
  deps.keyed<DocCubit, DocRef>(DocCubit.new, temporary: true);
  deps.keyed<AnyDirtyCubit, String>(AnyDirtyCubit.new, temporary: true);
  deps.keyed<NotesCubit, String>(NotesCubit.new, temporary: true);
}
