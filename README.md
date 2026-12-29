# playdown-apps

Install page for the Playdown apps: https://z-alamsyah.github.io/playdown-apps/

- iPad and iPhone: installed from that page, registered devices only.
- Android: the APK is under [Releases](https://github.com/z-alamsyah/playdown-apps/releases).

The source code of the desktop app is in [playdown](https://github.com/z-alamsyah/playdown);
the phone and tablet app is here, in two branches:

- `main`: iOS 15 and up, Android 7.0 and up. Flutter 3.50.4, through `tool/flutter.sh`.
- `ios12`: iOS 12 and up. Flutter 3.32.8, through `tool/flutter12.sh`.

`index.html`, `manifest.plist`, `.nojekyll` and the `.ipa` in the root of `main` are the
install page: GitHub Pages serves them from here.

## Playdown mobile (Flutter)

One Flutter app for Android and iOS, phone and tablet. Replaces the Tauri mobile app.
Plan: `PLAN.md`. Approved design: `design/mockup.html` + `design/reference/*.png`.
Current state: `docs/STATUS.md`. File ownership and the golden workflow: `docs/OWNERSHIP.md`.

- Android `com.zico.playdown.mobile` (debug: `com.zico.playdown.mobile.dev`, label
  "Playdown dev", installs next to the Tauri app), iOS `com.zico.playdown.mobile`,
  version in `pubspec.yaml`.
- Dependencies: go_router, flutter_bloc, markdown (parser only). Platform fonts only.

### Run

```sh
tool/flutter.sh pub get
tool/flutter.sh run                                    # attached device or emulator
tool/flutter.sh build apk --debug                      # build/app/outputs/flutter-apk/app-debug.apk
adb shell am start -n com.zico.playdown.mobile.dev/com.zico.playdown.mobile.MainActivity \
  --es route /settings                         # open any route; debug builds also have
                                               # /gallery and /gallery/<id> (e.g. T3b)
tool/flutter.sh build ios --simulator --debug
```

### Test and compare with the design

```sh
tool/flutter.sh analyze
tool/flutter.sh test                                   # unit, interaction and golden tests
tool/flutter.sh test --update-goldens test/screens/<group>/   # refresh goldens you changed on purpose
tool/compare_all.sh                            # goldens vs design/reference, table of scores
python3 tool/compare.py test/goldens/P1.png design/reference/01-P1.png
                                               # one screen; side-by-side in build/compare/
```

Goldens are rendered on macOS (Roboto from `test/fonts`, Apple Color Emoji from the system).

Layout: `lib/app/` (theme tokens, icons, router, shells), `lib/data/` (models + mock
fixtures), `lib/ui/chat`, `lib/ui/chrome` (shared components), `lib/screens/<group>/`
(one file per mockup screen), `test/support/` (golden harness), `tool/` (compare scripts).
