# SafeLens Mobile (Flutter)
Field app for inspectors and supervisors (Android first).

## First setup (once, on your PC)
The `lib/`, `test/` and `pubspec.yaml` are already here. Generate the Android folder:
```bash
flutter create --org tn.etap --project-name safelens_mobile --platforms android .
flutter pub get
```
`flutter create .` keeps the existing files and only adds the missing ones.

Then allow HTTP to your local API (dev only): in `android/app/src/main/AndroidManifest.xml`, add to `<application ...>`:
```xml
android:usesCleartextTraffic="true"
```
Commit the new `android/` folder to `dev`.

## Run
```bash
flutter run                                              # emulator → API at http://10.0.2.2:3000
                                                         # real phone → choose the server on the sign-in screen
flutter test
```
Demo login: `inspecteur@safelens.tn` / `Demo@2026` (after `npm run seed` in the backend, or with `npm run start:mem`).

## Structure
```
lib/
  main.dart                     app + auth gate (splash / login / home)
  core/api_client.dart          Dio client, JWT header, error messages
  core/token_storage.dart       encrypted token storage
  core/theme.dart               SafeLens colors
  features/auth/                user model, AuthController, login screen
  features/home/                home screen
  features/incidents/           capture, voice, report (Sprints 3-4)
```

## iPhone
No Mac and no paid Apple account needed: see [docs/IPHONE.md](docs/IPHONE.md).
