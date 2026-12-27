// App preferences: a typed key/value store on sqflite (D-1: prefs on the
// existing sqflite, no shared_preferences).
//
//   prefs(k TEXT PRIMARY KEY, v TEXT NOT NULL)   v = JSON of the value
//
// Every value is loaded when the store opens (prefs are small), so reads are
// synchronous and a widget can read a pref in build. Writes update memory at
// once and reach the file in order, one after another.
//
// Keys are declared by the feature that owns them, next to its code:
//
//   final hiddenTabs = PrefKeys.texts('sessions.hiddenTabs');
//   final hidden = ref.watchPref(hiddenTabs);           // [] when unset; rebuilds on change
//   await ref.read(prefsStoreProvider).set(hiddenTabs, [...hidden, key]);
//
// Name keys "<feature>.<name>" (sessions.*, terminal.*, editor.*, settings.*)
// so features never collide. A value that cannot be decoded as its key's type
// reads as the key's fallback.
//
// Owner: integrator (wave 2 pre-step). main.dart overrides prefsStoreProvider
// with the sqflite store; tests and goldens get a fresh in-memory store.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// A typed preference: its name, the value when unset, and how its JSON
/// value is read back.
class PrefKey<T> {
  const PrefKey._(this.name, this.fallback, this._decode);

  /// A custom type: [decode] turns the stored JSON value back into a [T]
  /// (throw or return null when it does not fit → [fallback]). The value set
  /// must be JSON-encodable (or have a `toJson`).
  const PrefKey.custom(String name, T fallback, T? Function(Object? json) decode) : this._(name, fallback, decode);

  final String name;
  final T fallback;
  final T? Function(Object? json) _decode;

  /// Decodes a stored JSON value; [fallback] when it does not fit.
  T decode(Object? json) {
    try {
      return _decode(json) ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  /// Keys are equal by name (one name = one preference).
  @override
  bool operator ==(Object other) => other is PrefKey && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'PrefKey<$T>($name)';
}

/// The built-in key types.
abstract final class PrefKeys {
  static PrefKey<bool> flag(String name, {bool fallback = false}) =>
      PrefKey._(name, fallback, (j) => j is bool ? j : null);

  static PrefKey<int> integer(String name, {int fallback = 0}) =>
      PrefKey._(name, fallback, (j) => j is num ? j.toInt() : null);

  static PrefKey<double> number(String name, {double fallback = 0}) =>
      PrefKey._(name, fallback, (j) => j is num ? j.toDouble() : null);

  static PrefKey<String> text(String name, {String fallback = ''}) =>
      PrefKey._(name, fallback, (j) => j is String ? j : null);

  /// A nullable string (unset = null).
  static PrefKey<String?> optionalText(String name) =>
      PrefKey<String?>._(name, null, (j) => j is String ? j : null);

  static PrefKey<List<String>> texts(String name, {List<String> fallback = const []}) =>
      PrefKey._(name, fallback, (j) => j is List ? List<String>.unmodifiable(j.whereType<String>()) : null);

  /// A JSON object (`Map<String, Object?>`).
  static PrefKey<Map<String, Object?>> json(String name, {Map<String, Object?> fallback = const {}}) =>
      PrefKey._(name, fallback, (j) => j is Map ? Map<String, Object?>.unmodifiable(j.cast<String, Object?>()) : null);
}

/// A change of one preference ([value] is null when it was removed).
class PrefChange {
  const PrefChange(this.name, this.value);

  final String name;

  /// The new JSON value (decoded), null after [PrefsStore.remove].
  final Object? value;
}

/// Typed key/value preferences. Reads are synchronous (everything is in
/// memory); writes are applied to memory at once and persisted in order.
abstract class PrefsStore {
  /// The value of [key], or its fallback when unset or unreadable.
  T get<T>(PrefKey<T> key);

  /// Whether [key] has a stored value.
  bool has(PrefKey<Object?> key);

  /// Sets [key]. Completes when the value is on disk.
  Future<void> set<T>(PrefKey<T> key, T value);

  /// Removes [key] (it reads as its fallback again).
  Future<void> remove(PrefKey<Object?> key);

  /// The names of every stored key.
  Set<String> get names;

  /// Every change, as it is applied in memory.
  Stream<PrefChange> changes();

  /// The value of [key] now and after every change of it.
  Stream<T> watch<T>(PrefKey<T> key);

  /// Waits for every write so far to reach the disk.
  Future<void> flush();

  Future<void> close();
}

/// Shared in-memory logic; [_persist] / [_delete] reach the backing file.
abstract class _MemoryBacked implements PrefsStore {
  _MemoryBacked(Map<String, Object?> values) : _values = values;

  final Map<String, Object?> _values;
  final StreamController<PrefChange> _changes = StreamController<PrefChange>.broadcast(sync: true);
  Future<void> _tail = Future.value();
  bool _closed = false;

  Future<void> _persist(String name, String json);
  Future<void> _delete(String name);
  Future<void> _closeBacking();

  @override
  T get<T>(PrefKey<T> key) => _values.containsKey(key.name) ? key.decode(_values[key.name]) : key.fallback;

  @override
  bool has(PrefKey<Object?> key) => _values.containsKey(key.name);

  @override
  Set<String> get names => Set.unmodifiable(_values.keys);

  @override
  Future<void> set<T>(PrefKey<T> key, T value) {
    _checkOpen();
    final encoded = jsonEncode(value);
    final stored = jsonDecode(encoded); // the same shape a reopened store reads
    _values[key.name] = stored;
    _changes.add(PrefChange(key.name, stored));
    return _enqueue(() => _persist(key.name, encoded));
  }

  @override
  Future<void> remove(PrefKey<Object?> key) {
    _checkOpen();
    _values.remove(key.name);
    _changes.add(PrefChange(key.name, null));
    return _enqueue(() => _delete(key.name));
  }

  @override
  Stream<PrefChange> changes() => _changes.stream;

  @override
  Stream<T> watch<T>(PrefKey<T> key) async* {
    yield get(key);
    yield* _changes.stream.where((c) => c.name == key.name).map((c) => c.value == null ? key.fallback : key.decode(c.value));
  }

  @override
  Future<void> flush() => _tail;

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _tail;
    await _changes.close();
    await _closeBacking();
  }

  Future<void> _enqueue(Future<void> Function() write) {
    final next = _tail.then((_) => write());
    // A failed write must not block the ones after it.
    _tail = next.catchError((Object _) {});
    return next;
  }

  void _checkOpen() {
    if (_closed) throw StateError('PrefsStore is closed');
  }
}

/// Preferences kept only in memory (tests, goldens, and the fallback when the
/// file cannot be opened).
class MemoryPrefsStore extends _MemoryBacked {
  MemoryPrefsStore([Map<String, Object?> initial = const {}]) : super(Map.of(initial));

  @override
  Future<void> _persist(String name, String json) async {}

  @override
  Future<void> _delete(String name) async {}

  @override
  Future<void> _closeBacking() async {}
}

/// Preferences in their own SQLite file in the app's support folder.
class SqflitePrefsStore extends _MemoryBacked {
  SqflitePrefsStore._(this._db, Map<String, Object?> values) : super(values);

  static const fileName = 'playdown_prefs.db';

  final Database _db;

  /// Opens (or creates) the store and loads every value. Without [factory] /
  /// [path]: sqflite in the app's support folder (not backed up, not visible
  /// to the user).
  static Future<SqflitePrefsStore> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final p = path ?? '${(await getApplicationSupportDirectory()).path}/$fileName';
    final db = await f.openDatabase(
      p,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute('CREATE TABLE prefs(k TEXT PRIMARY KEY, v TEXT NOT NULL) WITHOUT ROWID'),
      ),
    );
    final values = <String, Object?>{};
    for (final row in await db.rawQuery('SELECT k, v FROM prefs')) {
      try {
        values[row['k'] as String] = jsonDecode(row['v'] as String);
      } catch (_) {
        // An unreadable row reads as unset (its key's fallback).
      }
    }
    return SqflitePrefsStore._(db, values);
  }

  @override
  Future<void> _persist(String name, String json) =>
      _db.rawInsert('INSERT OR REPLACE INTO prefs(k, v) VALUES(?, ?)', [name, json]);

  @override
  Future<void> _delete(String name) => _db.rawDelete('DELETE FROM prefs WHERE k = ?', [name]);

  @override
  Future<void> _closeBacking() => _db.close();
}

/// The app's preferences. main.dart overrides it with the opened
/// [SqflitePrefsStore]; without an override (tests, goldens) each container
/// gets a fresh [MemoryPrefsStore].
final prefsStoreProvider = Provider<PrefsStore>((ref) {
  final store = MemoryPrefsStore();
  ref.onDispose(store.close);
  return store;
});

/// Bumped every time the preference named by the argument changes. Watch it
/// through [WatchPref.watchPref] / [WatchPrefRef.watchPref] rather than
/// directly.
final prefRevisionProvider = NotifierProvider.autoDispose.family<PrefRevision, int, String>(PrefRevision.new);

class PrefRevision extends Notifier<int> {
  PrefRevision(this.name);

  final String name;

  @override
  int build() {
    final sub = ref.watch(prefsStoreProvider).changes().where((c) => c.name == name).listen((_) => state++);
    ref.onDispose(sub.cancel);
    return 0;
  }
}

/// `ref.watchPref(key)` in a widget: the value now, rebuilt when it changes.
extension WatchPref on WidgetRef {
  T watchPref<T>(PrefKey<T> key) {
    watch(prefRevisionProvider(key.name));
    return watch(prefsStoreProvider).get(key);
  }
}

/// `ref.watchPref(key)` in a provider: the value now, recomputed when it changes.
extension WatchPrefRef on Ref {
  T watchPref<T>(PrefKey<T> key) {
    watch(prefRevisionProvider(key.name));
    return watch(prefsStoreProvider).get(key);
  }
}
