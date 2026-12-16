# Local development

Run the Flutter web app and local Firebase services together:

```bash
bash dev-local.sh
```

Then open:

- App: http://localhost:5000
- Firebase Emulator UI: http://localhost:4000

The script starts only the local Authentication, Firestore, and Storage emulators.
It does not deploy anything and does not connect the app to production Firebase.
Local test data is saved under `.firebase/emulator-data/` when the script exits,
then restored the next time it starts.

To stop, press `q` in the terminal running Flutter.

## Device notes

- Web and Linux desktop use localhost automatically.
- The standard Android emulator uses 10.0.2.2 automatically.
- A physical phone must use the laptop's LAN IP. Start Flutter with
  `--dart-define=FIREBASE_EMULATOR_HOST=YOUR_LAPTOP_LAN_IP`.
- An iOS Simulator uses localhost. A physical iPhone must use the Mac's LAN IP.
- Building/running the iOS app and using the iOS Simulator requires macOS and Xcode.

Google sign-in and real password-reset email delivery are not provided by the
local Authentication emulator in the same way as production. Use email/password
test accounts for local flow testing; password-reset action links can be viewed
in the Emulator UI.
