// About (SET-3): "Playdown <version>" · "Build <n>" from the installed
// package (package_info_plus, D-1), i.e. pubspec `version: x.y.z+n`.
//
// Owner: W5-B (settings + theme).

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../app/di/di.dart';

/// The app's version and build number.
class AppVersion {
  const AppVersion(this.version, this.build);

  /// "1.1.0".
  final String version;

  /// "1000012" ('' when the platform does not say).
  final String build;

  /// About row title: "Playdown 1.1.0".
  String get title => 'Playdown $version';

  /// About row subtitle: "Build 1000012" (null without a build number).
  String? get subtitle => build.isEmpty ? null : 'Build $build';

  @override
  bool operator ==(Object other) => other is AppVersion && other.version == version && other.build == build;

  @override
  int get hashCode => Object.hash(version, build);
}

/// Reads the installed version (tests override [AppVersionReader]).
class AppVersionReader extends Held<Future<AppVersion?> Function()> {
  const AppVersionReader(super.it);
}

Future<AppVersion?> _readPackageInfo() async {
  try {
    final p = await PackageInfo.fromPlatform();
    if (p.version.isEmpty) return null;
    return AppVersion(p.version, p.buildNumber);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// The installed version; null while loading or when the platform has none.
class AppVersionCubit extends LoadCubit<AppVersion?> {
  AppVersionCubit(Deps deps) : super(deps, (deps) => deps.read<AppVersionReader>().it());
}

void registerSettingsDataAppInfo(Deps deps) {
  deps.lazy<AppVersionReader>((deps) => AppVersionReader(_readPackageInfo));
  deps.lazy<AppVersionCubit>(AppVersionCubit.new);
}
