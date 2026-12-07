# Rogue OBD2 Diagnostic Tool

A professional OBD2/EOBD diagnostic application for **Windows 10/11** and **Android**, built with Flutter on a shared codebase. iOS is out of scope.

The architecture and plan are in the [stack and architecture proposal](https://claude.ai/artifact/51gpXxKBJ2ij9yGYgZz8KK).

## Status: Phases 1 to 6 done, Phase 7 (Android polish and release) in review

| Area | State |
| --- | --- |
| OBD2 decoders: DTCs, Mode 01/02 PIDs, VIN, readiness monitors | Done, tested |
| ELM327/STN response parsing, ISO-TP reassembly, all 9 OBD protocols | Done, tested |
| Communication engine: adapter probing, clone detection, protocol detection, timeouts, reconnection, read-only safety gate | Done, tested |
| Wi-Fi (TCP) transport | Done, tested against the simulator over a real socket |
| Simulator: virtual ELM327/STN adapters (genuine, clones, OBDLink) and vehicles (CAN 11/29-bit, ISO 9141-2) | Done, test use only |
| App: dark workshop UI, 14 sections, phone/tablet/desktop layouts | Done |
| App: connect, vehicle info, quick and full scan, fault codes (with confirmed clear), live data, adapter manager, settings | Working with Wi-Fi adapters and the simulator |
| Bluetooth Classic (Android), Bluetooth LE (Android, Windows), USB serial (Android OTG, Windows COM ports), Bluetooth COM ports on Windows | Built, tested against simulated links. Not yet verified with physical adapters, so no adapter model is claimed as supported |
| Adapter search, automatic BLE channel detection, automatic serial baud rate detection, reconnect to the last adapter on start | Built, tested |
| Fault-code descriptions | Built-in pack of 238 generic codes with causes, symptoms, checks, repairs and severity, written for this project (not copied from SAE or any third-party list). Searchable code library on Fault Codes. Codes outside the pack, including manufacturer-specific ones, are shown as unknown |
| Standard OBD2: Mode 01 sensors (now including torque, odometer, secondary O2 trims, evap pressures), Mode 09 VIN, calibration IDs, CVNs and module names, Mode 03/07/0A codes grouped by module | Done, tested on the simulator. Not yet checked on real vehicles |
| Live data: digital, gauge and graph views, sensor search and grouping | Done |
| Android Wi-Fi adapters: the app binds to the adapter's Wi-Fi network (which has no internet) so Android does not route over mobile data | Built, needs a real phone and adapter to confirm |
| Encrypted local database (SQLite3MultipleCiphers, key in Windows DPAPI / Android Keystore): vehicle profiles, scan history, notes, adapter profiles, DTC definition packs | Done, tested |
| Vehicle History: profiles, saved scans, notes, scan comparison | Done |
| Advanced Diagnostics: freeze frame, Mode 06 on-board test results (pass or fail against the vehicle's own limits), Mode 05 oxygen sensor tests on pre-CAN vehicles | Done, tested on the simulator. Not yet checked on real vehicles |
| Read-only UDS (ISO 14229): module fault codes with status and failure type (service 19), standard identification such as part and software numbers (service 22), for the emissions modules and for a module at a CAN address the user enters | Done, tested on the simulator. Needs a CAN adapter that accepts header changes (ATSH); some clones do not |
| Read-only allowlist: only OBD read services, UDS 19 reporting sub-functions and UDS 22 can be sent; Mode 04/08 need a confirmed permit; every other service is refused before it reaches the adapter | Done, tested |
| Manufacturer profiles (module addresses for ABS, airbag and so on): format and validator, see [docs/manufacturer-profiles.md](docs/manufacturer-profiles.md) | Format done. No profile ships yet, because none has been verified on a real vehicle |
| Vehicle Health: fixed, tested rules for fault codes, misfire (codes plus Mode 06 counts), fuel trims, coolant temperature, charging and battery voltage, readiness and Mode 06 failures. Each finding lists the readings it used; missing data is listed as "not checked", never assumed. Severity (critical to informational), whether to drive to a repair facility, and an overall assessment labelled as a suggestion | Done, tested on the simulator. Thresholds are general rules of thumb, not manufacturer specifications |
| Diagnostic Reports: every saved scan exports as a PDF report (vehicle, health summary and drive advice, fault codes with their description basis, findings with evidence, readiness, freeze frame, sensors), CSV or JSON; print; compare two scans (codes new, gone and still present, findings, changed readings). Simulated scans are marked SIMULATED on every page and in every file. Windows saves through a file dialog, Android through the share sheet | Done, tested with the simulator. Printing and sharing need a real Windows PC or Android phone to confirm |
| Phones: bottom bar for Home, Connect, Scan and Codes with every section under More; Android back goes to the dashboard before leaving the app; every screen checked by a test at 360 dp wide with normal and enlarged system text | Done, tested in widget tests. Needs a real phone to confirm |
| App icon (original gauge design, adaptive on Android 8+), dark launch screen and system bars, About page with version, safety notice, what has been tested, privacy and open-source licences | Done |
| Release builds: APK signed with the app's own key (free, see [docs/android-release.md](docs/android-release.md)), so updates install over the previous version and keep saved data; tagging `v*` publishes the signed APK and the Windows zip as a GitHub release | Built. Needs the signing key added to the repository's secrets |

Sections that are not built yet say so in the app; nothing is shown as working when it is not.

## Repository layout

```
packages/
  obd_decoders    Pure decoders: DTC, PIDs, VIN, readiness, units, Mode 05/06, UDS
  obd_protocols   ELM response parser, ISO-TP, protocol list, request validation
  obd_transport   Transport interface, TCP (Wi-Fi), byte-link adapter, BLE channel
                  selection, USB serial chip list
  obd_health      Rule-based health analysis (pure Dart)
  obd_report      Report model, PDF layout (pdf package), CSV and JSON export, comparison
  obd_engine      ElmLink, adapter probe, ObdSession, SafetyGate, comm log,
                  advanced reads, UDS addressing, manufacturer profiles
  obd_sim         Simulated adapter + vehicles (TEST USE ONLY)
  diag_store      Encrypted database (drift), repository API
app/              Flutter app (Windows + Android)
  lib/transport   Platform links: Bluetooth Classic (Android, Kotlin), BLE
                  (universal_ble), COM ports (serial_port_win32, Win32 API), USB (usb_serial)
docs/screenshots  UI screenshots generated by the widget tests
```

The engine packages are pure Dart and do not depend on Flutter.

## Building

Requires Flutter 3.50.1 (Dart 3.14).

```sh
flutter pub get                      # resolves the whole workspace
cd packages/obd_engine && dart test  # engine tests against the simulator
cd app && flutter test               # app flow tests
cd app && flutter build windows      # on Windows: build/windows/x64/runner/Release/RogueOBD2DiagnosticTool.exe
cd app && flutter build apk          # Android APK
cd app && flutter build appbundle    # Android App Bundle
```

CI builds the Windows release folder and the Android APK/AAB on every pull request and uploads them as artifacts.

## Installing (no app store)

The app is distributed directly, not through Google Play or the Microsoft Store, and nothing in the build costs money. Full steps, including making the signing key, are in [docs/android-release.md](docs/android-release.md).

- **Windows:** download the Windows zip from a GitHub release (or the `rogue-obd2-windows-x64` CI artifact), unzip it and run `RogueOBD2DiagnosticTool.exe`. Keep the whole folder together. The exe is not code-signed, so Windows SmartScreen shows "Windows protected your PC" the first time: choose *More info* then *Run anyway*.
- **Android:** download the `.apk` from a GitHub release on the phone and open it. Allow "Install unknown apps" for your browser or file manager when Android asks. Releases are signed with the app's own key, so a new version installs over the old one and keeps your vehicles and scans. CI builds made without the key are named `-debug-signed`: they install only after the previous version is uninstalled, which deletes its data. The AAB is built but not uploaded anywhere.

## Fault-code descriptions

`app/assets/dtc/rogue_generic.json` is generated by `tool/build_dtc_pack.py` (run `python3 tool/build_dtc_pack.py` after editing). All wording is original. Each entry is marked as a *generic interpretation*; manufacturer-specific packs can be added later as *verified* definitions and take priority for that make. The app installs the pack into the encrypted database on first run and again whenever its version changes.

## Testing

Testing uses free tools only: the unit tests, the widget tests and the built-in simulator. No paid hardware or services are needed.

## Connecting adapters

| Adapter type | Windows | Android |
| --- | --- | --- |
| Wi-Fi | Join the adapter's network, then connect to its IP (usually 192.168.0.10:35000) | Same |
| Bluetooth Classic (most ELM327 clones) | Pair in Windows Settings first, then pick its outgoing COM port under *USB serial* | Pair in Android settings (PIN 1234 or 0000), then *Bluetooth Classic* |
| Bluetooth LE (vLinker, OBDLink CX, Veepeak BLE...) | *Bluetooth LE*, search, connect. Do not pair in system settings | Same |
| USB cable (FTDI, CH340, CP210x, PL2303) | *USB serial*, list ports, connect | USB OTG adapter, *USB serial*, allow the permission prompt |

The serial baud rate is detected automatically (38400, 115200, 9600, 230400, 500000). The app remembers the last adapter that connected and, unless switched off on the Connect page, reconnects to it at start-up.

## Simulator

Developer mode (Settings) adds a simulated adapter on the Connect page. Every screen shows a **SIMULATED DATA** banner while it is in use. To test the real Wi-Fi path, run a simulated Wi-Fi adapter:

```sh
cd packages/obd_sim && dart run bin/obd_sim_server.dart lean_bank1 35000
```

and connect the app to `127.0.0.1:35000`.

## Safety

The app is read-only by default. Clearing codes (Mode 04) and Mode 08 need a single-use permit that the engine only issues after the user explicitly confirms, for that vehicle. ECU programming is not implemented.
