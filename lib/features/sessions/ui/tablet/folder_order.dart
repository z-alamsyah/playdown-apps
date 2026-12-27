// The order of the tablet's folder bar: computers, and the folders of each,
// as the person dragged them. What was never moved keeps its natural place
// after the rest. Kept on this device only.

import '../../../prefs/prefs_store.dart';
import '../../data/models.dart';

/// `{computers: [id…], folders: {id: [root…]}}`.
final folderOrderPref = PrefKeys.json('tablet.folderOrder');

List<String> _texts(Object? v) => v is List ? v.whereType<String>().toList() : const [];

List<String> _rootsOf(Map<String, Object?> order, String computer) {
  final f = order['folders'];
  return f is Map ? _texts(f[computer]) : const [];
}

/// [folders] with every computer's together, in the kept [order].
List<LiveFolder> arrangeFolders(List<LiveFolder> folders, Map<String, Object?> order) {
  final ids = <String>[];
  for (final id in [..._texts(order['computers']), for (final f in folders) f.computer]) {
    if (!ids.contains(id)) ids.add(id);
  }
  return [
    for (final id in ids) ...() {
      final mine = [for (final f in folders) if (f.computer == id) f];
      final roots = _rootsOf(order, id);
      return [
        for (final r in roots) ...mine.where((f) => f.root == r),
        ...mine.where((f) => !roots.contains(f.root)),
      ];
    }(),
  ];
}

/// [shown] in its new order, then the kept ones not on the bar now.
List<String> _merged(List<String> shown, List<String> kept) => [...shown, ...kept.where((k) => !shown.contains(k))];

List<T> _moved<T>(List<T> l, int from, int to) {
  final out = [...l];
  out.insert(to, out.removeAt(from));
  return out;
}

/// [order] after the computer at [from] on the bar went to [to].
Map<String, Object?> moveComputer(Map<String, Object?> order, List<LiveFolder> bar, int from, int to) {
  final ids = {for (final f in bar) f.computer}.toList();
  return {...order, 'computers': _merged(_moved(ids, from, to), _texts(order['computers']))};
}

/// [order] after [computer]'s folder at [from] (among its own) went to [to].
Map<String, Object?> moveFolder(Map<String, Object?> order, List<LiveFolder> bar, String computer, int from, int to) {
  final roots = [for (final f in bar) if (f.computer == computer) f.root];
  final folders = order['folders'];
  return {
    ...order,
    'folders': {
      if (folders is Map) ...folders,
      computer: _merged(_moved(roots, from, to), _rootsOf(order, computer)),
    },
  };
}
