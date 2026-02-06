# Phone GPS Flutter App

This is a simple Flutter app that reads device GPS and posts JSON to a REST server.

Features:
- Title: Phone GPS
- User ID: Demo Test
- Active/Standby toggle (default: Standby)
- Shows and allows editing the REST server address
- When Active, reads GPS every configurable seconds (default 5)
- Sends JSON containing userId, token, timestamp, latitude, longitude to `serverAddress/gps`
- Failed sends are saved in a `recovery` folder in app documents; the app will retry them when possible

Setup and run (on a machine with Flutter SDK installed):

1. Open a terminal in this folder:

```bash
cd C:/jwar/code/flutter/phone_gps
```

2. Get dependencies:

```bash
flutter pub get
```

3. Run on a connected Android device or emulator:

```bash
flutter run
```

Notes:
- The app posts to `${serverAddress}/gps`. Ensure your REST endpoint accepts POST JSON at that path.
- Permissions: grant location permission when prompted.
- The `recovery` folder is under the app's documents directory (accessible via Android file tools).

Git:
- You said you'll track changes on GitHub (`github.com/warnickij`); to initialize a repo here:

```bash
git init
git add .
git commit -m "Initial Phone GPS app"
git remote add origin https://github.com/warnickij/phone_gps.git
git push -u origin main
```
