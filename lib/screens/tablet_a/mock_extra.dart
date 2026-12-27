// Extra mock content for the tablet_a screens: things the mockup implies but
// does not draw (the second idle session behind T1 "Idle 2 · Show", the
// detail of the other computers in T5, the other settings sections). Shown
// only after a tap, never in the reference states.
// Owner: tablet_a screen builder.

import '../../data/models.dart';

abstract final class TabletAMock {
  /// T1 says "Idle 2"; the shared fixtures have one idle session (api tests).
  static const extraIdleSessions = [
    Session(
      id: 'dotfiles-shell',
      title: 'zsh',
      kind: SessionKind.terminal,
      status: SessionStatus.idle,
      computerId: 'macmini',
      folderId: 'dotfiles',
    ),
  ];

  static const hide = 'Hide';

  /// T5 detail subtitle for computers other than MacBook Kerja.
  static const detailLines = {
    'macmini': 'Connected through Wi-Fi · Full access · Companion 0.7.0',
    'linux': 'Offline since 13:10 · View only',
  };

  static const noProjects = 'No open folders';
  static const offlineDetail = 'This computer is offline. You can see its folders, but not open them.';
  static const metersOffline = 'Meters show when the computer is online.';
  static const noSessions = 'No sessions';
  static const cpu = 'CPU';
  static const ram = 'RAM';
  static const forgetTitle = 'Forget this computer?';
  static const forgetBody = 'You will need to pair it again to see its sessions.';
  static const keep = 'Keep';
  static const startTerminal = 'Start terminal';

  /// T6 "Muted projects 2": (folder, computer).
  static const mutedProjects = [('api-gateway', 'MacBook Kerja'), ('dotfiles', 'Mac mini')];

  // T0 legend panel. These are the mockup's own annotations (Bahasa), shown
  // verbatim because T0 reproduces the design legend; they are not app UI
  // strings. Body texts: '✕' / '●' are drawn as glyph widgets.
  static const t0Legend = [
    (
      'Sesi agent',
      'Ikon chat di kotak biru. Titik di pojok ikon = status: biru jalan, kuning menunggu kamu, abu diam.',
    ),
    ('Sesi terminal', 'Ikon terminal di kotak abu, dengan titik status yang sama.'),
    ('File', 'Label jenis file berwarna (TS, MD, JSON…) dan nama dalam huruf kode. Tidak ada titik status.'),
    ('File belum disimpan', "✕ diganti ●. Ketuk ● = pilih Save / Don't save / Cancel."),
  ];
  static const t0Pick = 'DIPAKAI';
  static const t0ChosenTitle = 'Folder = B (blok abu), isi folder = A (garis bawah)';
  static const t0ChosenNote = 'sesi dan file di satu daftar, setiap tab punya ✕';
}
