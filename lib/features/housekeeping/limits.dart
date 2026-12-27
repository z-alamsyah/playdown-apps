// Every number the housekeeping works with (user decisions 2026-12-27).
//
// Disk: 500 MB, or 1 GB once more than [DiskLimits.fewSessions] sessions were
// opened here in the last 7 days. Outside of it: browser data, attachments
// not sent yet, temporary files; and, in the 500 MB case, the text of files
// open in the editor (at most 50 MB).
//
// Memory: a tenth of the device's RAM, at least 250 MB and at most 1 GB. The
// browser is outside of it (user decision 2026-12-27): its pages run in
// Android's own processes, and tabs stay loaded whatever the device has.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const int mb = 1024 * 1024;

@immutable
class DiskLimits {
  const DiskLimits._({
    required this.total,
    required this.chats,
    required this.start,
    required this.urgent,
    required this.countsOpenFiles,
  });

  static const fewSessions = 15;
  static const sessionWindow = Duration(days: 7);

  /// Open files have the same limit either way.
  static const openFiles = 50 * mb;

  /// Folder listings, git marks and meters: with drafts and settings 10 MB.
  static const offline = 8 * mb;

  /// With less than this free on the device, less is kept.
  static const lowSpace = 1024 * mb;
  static const lowSpaceChats = 100 * mb;
  static const lowSpaceOffline = 2 * mb;

  static const few = DiskLimits._(
    total: 500 * mb,
    chats: 440 * mb,
    start: 450 * mb,
    urgent: 480 * mb,
    countsOpenFiles: false,
  );
  static const many = DiskLimits._(
    total: 1000 * mb,
    chats: 840 * mb,
    start: 900 * mb,
    urgent: 960 * mb,
    countsOpenFiles: true,
  );

  static DiskLimits forSessions(int n) => n > fewSessions ? many : few;

  final int total;
  final int chats;

  /// Cleaning starts here, in small steps; from [urgent] on without pauses.
  final int start;
  final int urgent;

  /// The text of open files is part of [total].
  final bool countsOpenFiles;
}

@immutable
class MemoryLimits {
  const MemoryLimits._({
    required this.total,
    required this.images,
    required this.chats,
    required this.terminalLines,
  });

  /// [ram] in bytes as Android counts it, a little under what is on the box;
  /// null = not known, taken as 4 GB.
  factory MemoryLimits.forRam(int? ram) {
    final gb = ram == null || ram <= 0 ? 4 : (ram / (1024 * mb)).ceil();
    final total = (gb * 100).clamp(250, 1000);
    return MemoryLimits._(
      total: total * mb,
      images: (total * 75 ~/ 1000).clamp(20, 75) * mb,
      chats: gb < 4 ? 3 : (gb < 8 ? 10 : 20),
      terminalLines: gb < 4 ? 2000 : 5000,
    );
  }

  final int total;

  /// Decoded pictures kept.
  final int images;

  /// Chats kept ready after their screen closed.
  final int chats;

  final int terminalLines;

  int get start => total * 80 ~/ 100;
  int get urgent => total * 93 ~/ 100;

  /// What the app goes down to in the background.
  static const background = 250 * mb;
}

/// main.dart overrides it with the device's own.
final memoryLimitsProvider = Provider<MemoryLimits>((ref) => MemoryLimits.forRam(null));
