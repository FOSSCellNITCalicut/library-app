# Local Development Setup

How to run the app against a local backend on **web**, **Android emulator**, and a **physical phone**.

---

## Prerequisites

| Tool | Notes |
| :--- | :--- |
| Flutter SDK | With web enabled (`flutter config --enable-web`) |
| JDK 17 or 21 | Required for Android builds. Java 27+ is too new for this AGP/Gradle setup. |
| Android SDK | `sdk.dir` in `android/local.properties` |
| Backend | `library-app-backend` running via `docker compose up -d library-api` |

Point Flutter at your JDK:

```bash
flutter config --jdk-dir=/usr/lib/jvm/java-21-openjdk
```

Every new shell needs `JAVA_HOME` set, or Gradle fails immediately with
`JAVA_HOME is set to an invalid directory`:

```bash
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk
export PATH="$JAVA_HOME/bin:$PATH"
```

---

## Build-time configuration

Both values are **compile-time** `--dart-define`s. They are not read at runtime,
so you must pass them on every `flutter run` / `flutter build`.

| Define | Purpose | Default |
| :--- | :--- | :--- |
| `BACKEND_URL` | Base URL of the API | `http://localhost:8000` |
| `GOOGLE_SERVER_CLIENT_ID` | Google **Web** OAuth client ID. Used as the ID-token audience the backend verifies. | none (Google sign-in disabled) |
| `GOOGLE_IOS_CLIENT_ID` | Google **iOS** OAuth client ID (iOS only) | none |

> `GOOGLE_SERVER_CLIENT_ID` must be the **Web application** client ID from Google
> Cloud, *not* the Android client ID. The Android client is registered in Google
> Cloud by package name + signing SHA-1 and its ID string is never embedded in
> the app, the manifest, or the backend.

The backend must be started with the same Web client ID as
`GOOGLE_OAUTH_CLIENT_ID` or token verification will fail with `401 Invalid Google ID token`.

---

## Web (browser)

The backend allows CORS from `http://localhost:5000` / `http://127.0.0.1:5000`.
In Google Cloud, add these to the Web client's **Authorized JavaScript origins**:

```text
http://localhost:5000
http://127.0.0.1:5000
```

**Authorized redirect URIs** can stay empty — this app uses Google's credential
button, not an OAuth redirect flow.

```bash
flutter run -d chrome \
  --web-hostname=localhost --web-port=5000 \
  --dart-define=BACKEND_URL=http://localhost:8000 \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<web-client-id>.apps.googleusercontent.com
```

---

## Android emulator

### Backend address

The emulator reaches the host machine through the special alias **`10.0.2.2`**.
`localhost` inside the emulator points at the emulator itself, so the default
`http://localhost:8000` will *not* work.

```bash
flutter run -d emulator-5554 \
  --dart-define=BACKEND_URL=http://10.0.2.2:8000 \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<web-client-id>.apps.googleusercontent.com
```

Always pass `-d emulator-5554` (or whatever `flutter devices` reports). Without
it, Flutter may pick the Linux desktop target instead, which fails to build
because of a third-party header warning in `flutter_secure_storage_linux`.

### Cleartext HTTP

Local development uses plain `http://`, which Android blocks by default.
`android/app/src/debug/AndroidManifest.xml` sets `android:usesCleartextTraffic="true"`
so debug builds can reach the local API. This is **debug-only** and does not
affect release builds.

### Google sign-in on Android

Google Cloud must have an **Android** OAuth client configured for:

- Package name: `in.ac.nitc.library_nitc`
- Debug SHA-1: `CF:9C:53:C5:6E:FD:35:A9:81:12:D5:20:E2:E1:DD:9B:51:24:BA:3B`

Print your own SHA-1 with:

```bash
keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey \
  -storepass android -keypass android | grep SHA1
```

The emulator image must include Google Play services (the standard `google_apis`
or `google_apis_playstore` AVDs do).

#### Troubleshooting: "Something went wrong"

Google's own sign-in screen failing with *Something went wrong* is usually a
network problem in the emulator, not an OAuth misconfiguration. A common cause
is a stale HTTP proxy:

```bash
adb shell settings put global http_proxy :0
adb shell settings delete global global_http_proxy_host
adb shell settings delete global global_http_proxy_port
```

Confirm with `adb logcat | grep -i "ERR_PROXY\|MinuteMaid"`. If it reports
`net::ERR_PROXY_CONNECTION_FAILED`, the proxy above is the fix.

---

## Physical Android phone

### Backend address

`10.0.2.2` only works on an emulator. A real device needs your computer's
**LAN IP**, and the phone must be on the same network:

```bash
# find your IP
ip addr show | grep 'inet ' | grep -v 127.0.0.1
```

```bash
flutter run -d <device-id> \
  --dart-define=BACKEND_URL=http://192.168.1.5:8000 \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=<web-client-id>.apps.googleusercontent.com
```

Make sure the backend accepts connections from the LAN. Docker publishes
`${HOST_PORT:-8000}:8000` on `0.0.0.0`, so this normally works, but check your
firewall if the phone cannot connect.

### Cleartext HTTP

The debug manifest only covers debug builds. To test a **release** build over
plain HTTP you would need the same `usesCleartextTraffic` setting in the main
manifest — prefer serving the backend over HTTPS instead.

### Google sign-in on a physical phone

The debug SHA-1 above only matches debug builds. A release build is signed with
your own keystore, so Google Cloud needs a second Android OAuth client with the
**release** SHA-1:

```bash
keytool -list -v -keystore /path/to/release.keystore -alias <alias>
```

Without it, sign-in fails with `DEVELOPER_ERROR` (status code 10).

---

## Common build errors

| Symptom | Cause | Fix |
| :--- | :--- | :--- |
| `JAVA_HOME is set to an invalid directory` | Stale JDK path | `flutter config --jdk-dir=<valid-jdk>` and export `JAVA_HOME` |
| `assembleDebug` dies inside `com.android.tools.r8` | Out of memory during dexing | Close other apps; add `org.gradle.jvmargs=-Xmx4g` to `android/gradle.properties` |
| Build fails in `flutter_secure_storage_linux` `json.hpp` | Flutter picked the Linux target | Pass `-d <android-device-id>` |
| `OPAC is unreachable` | App cannot reach `BACKEND_URL` | Check the define matches your target (emulator → `10.0.2.2`, phone → LAN IP) |
| `401 Invalid Google ID token` | Backend and app use different Web client IDs | Use the same ID in `.env` and `--dart-define` |

---

## Verifying the setup

```bash
# backend healthy?
curl http://localhost:8000/health

# emulator can reach the host?
adb shell "echo -e 'GET /health HTTP/1.0\r\n\r\n' | toybox nc -w 3 10.0.2.2 8000"

# watch login requests while testing
docker compose logs -f library-api
```

A successful Google login logs `POST /api/v1/auth/google/login ... 200 OK`.
