# DerrickSafe Mobile (Flutter)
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
# real phone: same command, then choose the server on the sign-in screen
flutter test
```
Demo login: `inspecteur@safelens.tn` / `Demo@2026` (after `npm run seed` in the backend, or with `npm run start:mem`).

## Structure
```
lib/
  main.dart                     app + auth gate (splash / login / home)
  core/api_client.dart          Dio client, JWT header, error messages
  core/token_storage.dart       encrypted token storage
  core/theme.dart               DerrickSafe colors
  features/auth/                user model, AuthController, login screen
  features/home/                home screen
  features/incidents/           capture, voice, report (Sprints 3-4)
```

## Emergency
`lib/features/emergency/`: the SOS button (hold 2 s) on the home screen, the roll call, and evacuation or drills for managers.
- The alert goes out without GPS (name and site only) and shows as **not sent** until the server has it; it is retried every 5 seconds, and answers too.
- National numbers (198, 190, 193) and the site's own number are always one tap away.
- With DerrickSafe closed, a phone only rings if its owner turned on Profile → Alerts on the phone (ntfy).
- Evacuation or drill: every phone of the site that has the app open shows a full-screen alert within about 5 seconds, with the exits on the site plan, an alarm and a spoken message (`assets/sounds/`, credits inside). It uses the alarm volume on Android and ignores the silent switch on iPhone. It rings until the person answers or mutes it; it rings again if the exits change. The person who launched it is not alerted. A closed app stays silent.
- It adds to the site's alarm, radio and emergency plan. It does not replace them.

## Site weather
`lib/features/weather/`: heat, wind and sand for the next 5 days, per site, with what the team must do.
- The home screen shows the most exposed of your sites. Without a recent forecast (12 h), it shows nothing rather than an old one.
- A permit in dangerous weather is flagged, and the app offers a safer time. The server decides who may change the hours.
- The limits and their sources are in the backend README. It is a forecast: the site manager decides.

## iPhone
No Mac and no paid Apple account needed: see [docs/IPHONE.md](docs/IPHONE.md).
