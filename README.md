# Playdown mobile (Flutter)

One Flutter app for Android and iOS, phone and tablet. Replaces the Tauri mobile app.
Plan: `PLAN.md`. Approved design: `design/mockup.html` + `design/reference/*.png`.
Current state: `docs/STATUS.md`. File ownership and the golden workflow: `docs/OWNERSHIP.md`.

- Android `com.zico.playdown.mobile` (debug: `com.zico.playdown.mobile.dev`, label
  "Playdown dev", installs next to the Tauri app), iOS `com.zico.playdown.mobile`,
  version 2.0.0 (2000001).
- Dependencies: go_router, flutter_riverpod, markdown (parser only). Platform fonts only.

## Run

```sh
flutter pub get
flutter run                                    # attached device or emulator
flutter build apk --debug                      # build/app/outputs/flutter-apk/app-debug.apk
adb shell am start -n com.zico.playdown.mobile.dev/com.zico.playdown.mobile.MainActivity \
  --es route /settings                         # open any route; debug builds also have
                                               # /gallery and /gallery/<id> (e.g. T3b)
flutter build ios --simulator --debug
```

## Test and compare with the design

```sh
flutter analyze
flutter test                                   # unit, interaction and golden tests
flutter test --update-goldens test/screens/<group>/   # refresh goldens you changed on purpose
tool/compare_all.sh                            # goldens vs design/reference, table of scores
python3 tool/compare.py test/goldens/P1.png design/reference/01-P1.png
                                               # one screen; side-by-side in build/compare/
```

Goldens are rendered on macOS (Roboto from `test/fonts`, Apple Color Emoji from the system).

Layout: `lib/app/` (theme tokens, icons, router, shells), `lib/data/` (models + mock
fixtures), `lib/ui/chat`, `lib/ui/chrome` (shared components), `lib/screens/<group>/`
(one file per mockup screen), `test/support/` (golden harness), `tool/` (compare scripts).
