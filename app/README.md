# DeviceMesh app

The Flutter app (Android and iOS) for DeviceMesh. Overview, architecture, security model and results are in the
[repository README](../README.md); the mesh engine it uses is [`packages/mesh_core`](../packages/mesh_core).

```
flutter pub get
flutter run                     # debug on a connected phone
flutter build apk --release     # release APK
flutter test                    # widget, golden and controller tests
```

Layout: `lib/screens/` (UI), `lib/services/` (Riverpod controllers: coordinator, worker, live streams, bench,
Sentry), `lib/ml/` (TFLite detection and sound), `lib/sensors/` (camera and microphone), `lib/theme/` and
`lib/ui/` (design system, see [`docs/design.md`](../docs/design.md)). The Android foreground service is in
`android/app/src/main/kotlin/`.
