// Icon map: every <symbol id="i-..."> in design/mockup.html's SVG sprite,
// mapped to the closest glyph in the Material Icons font that ships with
// Flutter (no extra icon package). Names match the sprite ids without "i-".
//
// Sizes are not part of the icon: use the size the mockup CSS gives for each
// place (see PdSize, e.g. .ib svg 22, .chip svg 16, .where svg 13).
//
// Notes column = how the mockup glyph differs, so a builder knows when a
// transform helps (e.g. split/link are rotated in the sprite).

import 'package:material_ui/material_ui.dart';

abstract final class PdIcons {
  /// i-chat: filled speech bubble, tail bottom-left, two text lines.
  /// Material `chat` is the same bubble with three lines.
  static const IconData chat = Icons.chat;

  /// i-term: outlined rectangle with ">" prompt and "_" cursor.
  static const IconData term = Icons.terminal;

  /// i-pc: outlined screen + full-width base line (a laptop).
  static const IconData pc = Icons.laptop_outlined;

  /// i-folder: filled folder.
  static const IconData folder = Icons.folder;
  static const IconData desk = Icons.dashboard_outlined;
  static const IconData pin = Icons.push_pin_outlined;
  static const IconData pinned = Icons.push_pin;

  /// i-file: outlined page with folded top-right corner, no text lines.
  static const IconData file = Icons.insert_drive_file_outlined;

  /// i-search: magnifier.
  static const IconData search = Icons.search;

  /// i-filter: three centred lines getting shorter (funnel lines).
  static const IconData filter = Icons.filter_list;

  /// i-plus: plus sign.
  static const IconData plus = Icons.add;

  /// i-gear: filled gear with a hole.
  static const IconData gear = Icons.settings;

  /// i-back: arrow pointing left.
  static const IconData back = Icons.arrow_back;

  /// i-down: chevron down (the ⌄ after a session title; rotate 180° when open).
  static const IconData down = Icons.expand_more;

  /// i-right: chevron right.
  static const IconData right = Icons.chevron_right;

  /// i-more: three vertical dots.
  static const IconData more = Icons.more_vert;

  /// i-mic: filled microphone on a stand.
  static const IconData mic = Icons.mic;

  /// i-up: arrow pointing up (send button).
  static const IconData up = Icons.arrow_upward;

  /// i-speed: gauge arc with a needle (Meters).
  static const IconData speed = Icons.speed;
  static const IconData storage = Icons.storage;

  /// A project kept on this device; the second one: all of it is here.
  static const IconData offlineCopy = Icons.download_for_offline_outlined;
  static const IconData offlineDone = Icons.offline_pin_outlined;

  /// i-list: bullet list (outline symbols, Plan mode, rail "Outline").
  static const IconData list = Icons.format_list_bulleted;

  /// i-home: outlined house.
  static const IconData home = Icons.home_outlined;

  /// i-split: rectangle split by a vertical line (left | right).
  /// Material `splitscreen` splits top/bottom: wrap in RotatedBox(quarterTurns: 1)
  /// to get the left/right split of the mockup.
  static const IconData split = Icons.splitscreen_outlined;

  /// i-history: clock with a counter-clockwise arrow.
  static const IconData history = Icons.history;

  /// i-bell: outlined bell.
  static const IconData bell = Icons.notifications_outlined;

  /// i-palette: outlined palette with three dots.
  static const IconData palette = Icons.palette_outlined;

  /// i-link: two chain links. The sprite draws them diagonally (45°);
  /// Material `link` is horizontal. Rotate by -45° if the angle matters.
  static const IconData link = Icons.link;
  static const IconData copy = Icons.content_copy;
  static const IconData globe = Icons.language;
  static const IconData lock = Icons.lock_outline;
  static const IconData reload = Icons.refresh;
  static const IconData apps = Icons.apps;
  static const IconData forward = Icons.arrow_forward;

  /// i-kbd: outlined keyboard.
  static const IconData kbd = Icons.keyboard_outlined;

  /// i-info: outlined circle with "i".
  static const IconData info = Icons.info_outline;

  /// i-mute: outlined bell with a diagonal strike.
  static const IconData mute = Icons.notifications_off_outlined;

  /// i-stop: filled rounded square.
  static const IconData stop = Icons.stop_rounded;

  /// i-edit: outlined pencil.
  static const IconData edit = Icons.edit_outlined;

  /// i-close: ✕.
  static const IconData close = Icons.close;

  /// i-qr: QR code (three finder squares + dots).
  static const IconData qr = Icons.qr_code;

  /// i-branch: git branch (two stacked circles + a side circle joined by a curve).
  /// Material Icons has no git-branch glyph; `call_split` is the closest fork.
  static const IconData branch = Icons.call_split;

  /// i-newfile: outlined page with folded corner and a plus.
  static const IconData newfile = Icons.note_add_outlined;

  /// i-newfolder: outlined folder with a plus.
  static const IconData newfolder = Icons.create_new_folder_outlined;

  /// i-max: four corners pointing out.
  static const IconData max = Icons.fullscreen;

  /// i-min: four corners pointing in.
  static const IconData min = Icons.fullscreen_exit;

  /// i-shield: outlined shield (Manual / Bypass modes).
  static const IconData shield = Icons.shield_outlined;

  /// i-photo: outlined picture frame with mountains and a sun.
  static const IconData photo = Icons.image_outlined;

  /// i-camera: outlined camera.
  static const IconData camera = Icons.photo_camera_outlined;

  /// i-at: "@" (not used on any screen; kept for completeness).
  static const IconData at = Icons.alternate_email;

  /// i-slash: a single "/" stroke (not used on any screen). Material Icons has
  /// no plain slash glyph; if ever needed, render the text "/" instead.
  static const IconData slash = Icons.code;

  /// i-check: check mark.
  static const IconData check = Icons.check;

  /// i-upload: arrow up out of a tray.
  static const IconData upload = Icons.upload;
  static const IconData download = Icons.download;

  /// i-spark: one filled four-point sparkle (Auto mode).
  /// Material `auto_awesome` is a cluster of sparkles (closest available).
  static const IconData spark = Icons.auto_awesome;

  /// i-chevup: chevron up.
  static const IconData chevup = Icons.expand_less;

  /// i-comment: outlined bubble with two lines (Annotate).
  static const IconData comment = Icons.comment_outlined;

  /// i-hash: "#" (Go to line).
  static const IconData hash = Icons.tag;

  /// i-diff: plus over minus with a down arrow (Changes / git diff).
  static const IconData diff = Icons.difference_outlined;

  /// i-sidebar: rectangle with a left column (not used on any screen).
  /// Material `view_sidebar` puts the column on the right; mirror with
  /// Transform.flip(flipX: true) if needed.
  static const IconData sidebar = Icons.view_sidebar_outlined;

  /// i-topbar: rectangle with a top band and an up chevron (Hide bar / Show bar).
  static const IconData topbar = Icons.web_asset_outlined;

  /// All sprite ids → icon, for galleries and checks.
  static const Map<String, IconData> byId = {
    'chat': chat, 'term': term, 'pc': pc, 'folder': folder, 'file': file,
    'search': search, 'filter': filter, 'plus': plus, 'gear': gear,
    'back': back, 'down': down, 'right': right, 'more': more, 'mic': mic,
    'up': up, 'speed': speed, 'list': list, 'home': home, 'split': split,
    'history': history, 'bell': bell, 'palette': palette, 'link': link,
    'kbd': kbd, 'info': info, 'mute': mute, 'stop': stop, 'edit': edit,
    'close': close, 'qr': qr, 'branch': branch, 'newfile': newfile,
    'newfolder': newfolder, 'max': max, 'min': min, 'shield': shield,
    'photo': photo, 'camera': camera, 'at': at, 'slash': slash,
    'check': check, 'upload': upload, 'spark': spark, 'chevup': chevup,
    'comment': comment, 'hash': hash, 'diff': diff, 'sidebar': sidebar,
    'topbar': topbar,
  };

  // ---- added by the chrome components agent ----

  /// Find bar "↓" (next match); pairs with [up] for "↑".
  static const IconData arrowDown = Icons.arrow_downward;
}
