# Installing and releasing the app

## Why the APK needs its own signing key

Android only installs an update over an existing app when both are signed
with the same key. A build signed with a throwaway debug key (each CI run
makes a new one) cannot update the previous install: Android asks you to
uninstall first, and uninstalling deletes the app's saved vehicles and scans.

So the app is signed with one key of its own, kept for good. Making the key
is free (it is not a paid certificate). Google Play is not involved.

**Keep a backup of the key file and its passwords.** If the key is lost,
installs signed with it can never be updated again; you would have to
uninstall (losing saved data) and start again with a new key.

## Making the key (once)

You need Java's `keytool` (part of any JDK, for example the free Temurin
JDK 17). In a terminal:

```
keytool -genkeypair -v -keystore rogue-obd2-release.jks -alias rogue-obd2 \
  -keyalg RSA -keysize 4096 -validity 36500 \
  -dname "CN=Rogue OBD2 Diagnostic Tool"
```

It asks for a password. Use a long one and store it with the key file.

## Letting GitHub sign the builds

In the repository on GitHub: **Settings → Secrets and variables → Actions →
New repository secret**. Add four secrets:

| Secret | Value |
| --- | --- |
| `ROGUE_KEYSTORE_BASE64` | The key file as base64: `base64 -w0 rogue-obd2-release.jks` (macOS: `base64 -i rogue-obd2-release.jks`; Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("rogue-obd2-release.jks"))`) |
| `ROGUE_KEYSTORE_PASSWORD` | The keystore password |
| `ROGUE_KEY_ALIAS` | `rogue-obd2` |
| `ROGUE_KEY_PASSWORD` | The key password (the same as the keystore password unless you chose another) |

From then on every CI build is signed with the key. The build summary shows
which key signed the APK and its SHA-256 fingerprint. Without the secrets,
CI still builds, but names the files `...-debug-signed.apk`.

## Signing a local build

Create `app/android/key.properties` (it is ignored by git, never commit it):

```
storeFile=/full/path/to/rogue-obd2-release.jks
storePassword=...
keyAlias=rogue-obd2
keyPassword=...
```

Then `flutter build apk --release` in `app/`.

## Making a release

1. Raise `version:` in `app/pubspec.yaml` (for example `0.7.0+7` to
   `0.8.0+8`) and `appVersion`/`appBuildNumber` in `app/lib/version.dart`.
   The number after `+` must go up with every release, or Android refuses
   the update.
2. Push a tag: `git tag v0.8.0 && git push origin v0.8.0`.
3. The Release workflow builds the signed APK and the Windows zip and
   attaches them to a GitHub release.

## Installing on Android

1. On the phone, open the release page on GitHub and download the `.apk`.
2. Open the downloaded file. Android asks to allow installs from your
   browser or file manager the first time: allow it for that app only.
3. Play Protect may warn that the app is from an unknown developer. This is
   expected for an app that is not on Google Play. Choose to install anyway.
4. Later versions install over the top and keep your data, as long as they
   are signed with the same key.

The app needs Android 7.0 or later. Bluetooth permissions are asked for the first time you search
for an adapter.

## Installing on Windows

Unzip the Windows download and run `RogueOBD2DiagnosticTool.exe`. The build is
not code-signed (a code-signing certificate costs money), so Windows
SmartScreen shows "Windows protected your PC" the first time: choose **More
info → Run anyway**.
