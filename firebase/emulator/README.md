# Local test database (Firebase emulators)

Test changes here, never on the live `ssd-farm` data. Everything runs on this
PC: a local Auth + Firestore emulator loaded with `firebase/firestore.rules`,
test logins, and test customers. Nothing is sent to the live project.

## 1. Start the emulators

```
cd firebase
firebase emulators:start --only auth,firestore --project demo-ssd-farm
```

`demo-` project ids can never reach a real project. Data is lost when the
emulators stop.

## 2. Load test data and check the rules

```
python -I firebase/emulator/seed_and_check.py all
```

Creates the test logins below, 5 test customers (one skipping today, one
inactive, one on another driver) and prices, then runs the delivery-boy rule
checks (list own customers, can't overwrite another driver's row, …).

| Login | Mobile | Password |
|---|---|---|
| Admin | 9000000001 | test1234 |
| Delivery boy "Test Driver" | 9000000002 | test1234 |
| Delivery boy "Other Driver" | 9000000003 | test1234 |
| Customer "Test Customer A" | 9000000011 | test1234 |

## 3. Run an app against it

**On the real phone (what works on this PC):** phone and PC on the same
Wi-Fi; use the PC's Wi-Fi address (`ipconfig`, e.g. `192.168.1.4`). The
emulators listen on all addresses (`host: "::"` in firebase.json).
`adb reverse` does NOT work here (the tunnel opens but nothing arrives).

Delivery Boy App: build a separate **"SSD Delivery TEST"** app
(`com.ssdfarm.delivery.test`) that installs next to the real one and never
replaces it:

```
cd "Delivery Boy App"
flutter build apk --debug --dart-define=SSD_EMULATOR_HOST=192.168.1.4 --android-project-arg ssdTest=true
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

MIUI: "Install via USB" must be on in Developer options. Remove it afterwards
with `adb uninstall com.ssdfarm.delivery.test`.

The Customer App (`com.ssdfarm.customer.test`) and Admin App
(`com.ssdfarm.admin.test`) build the same way from their own folders. Each needs
a gitignored `android/app/src/debug/google-services.json` that includes its
`.test` package.

On the Android emulator, `SSD_EMULATOR_HOST=10.0.2.2` (this PC) works too
(the `reelvault_api36` AVD is very slow to boot here).

Debug builds only (they allow the emulator's plain HTTP). Without the
`--dart-define` every build uses the live project as normal.
