# library_nitc

A Flutter app for the NITC library.

## Getting Started

**To run the app, see [documentation/setup.md](documentation/setup.md).** It
covers the build-time `--dart-define` configuration and the steps for web, the
Android emulator, and a physical phone — including Google sign-in setup.

```bash
flutter pub get

# web
flutter run -d chrome --web-hostname=localhost --web-port=5000 \
  --dart-define=BACKEND_URL=http://localhost:8000 \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<web-client-id>.apps.googleusercontent.com

# Android emulator
flutter run -d emulator-5554 \
  --dart-define=BACKEND_URL=http://10.0.2.2:8000 \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<web-client-id>.apps.googleusercontent.com
```

Other resources:

- [Flutter: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter cookbook](https://docs.flutter.dev/cookbook)
- [Flutter online documentation](https://docs.flutter.dev/)
