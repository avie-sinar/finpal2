# Release checklist (Android)

Do these once, then repeat the "every release" part.

## One time

1. **Application id and name.** Set a final `applicationId` in
   `android/app/build.gradle(.kts)` and the app label in `AndroidManifest.xml`.
   The Google OAuth client must use the same package name.
2. **Backups by Android.** In `AndroidManifest.xml` set
   `android:allowBackup="false"` on `<application>` so the OS does not copy the
   financial database to cloud backups.
3. **Permissions.** Keep only what is used: camera (scanning), notifications and
   `RECEIVE_BOOT_COMPLETED` (reminders; see `docs/android-notifications.md`),
   internet (Drive). Remove anything a plugin added that you do not use.
4. **Signing.** Create an upload keystore, reference it from
   `android/key.properties` (never commit it or the passwords) and from the
   release signing config.
5. **Google sign-in for release.** Add the SHA-1 of the *release* signing key
   (and of Play App Signing, if used) to the Android OAuth client; publish the
   consent screen or keep your testers listed. See `docs/google-drive-setup.md`.
6. **Minimum versions.** `minSdkVersion` 21 or higher, a recent
   `compileSdkVersion`, Java 17 and core library desugaring.

## Every release

1. Raise `version:` in `pubspec.yaml` (for example `0.1.1+2`).
2. `flutter analyze` and `flutter test` are clean.
3. Build: `flutter build appbundle --release --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>`
   (or `flutter build apk --release` for a direct install).
4. Install the release build on a real phone and check:
   * start, add a transaction, scan a receipt;
   * a reminder arrives and opens the app;
   * sign in with Google, close and reopen the app (still signed in);
   * back up to Drive, change something, restore it, then use "Go back";
   * local backup and restore from a file;
   * dark mode and the largest text size.
5. Update `docs/release-notes.md`.

## Privacy review before publishing

* Settings > About & privacy still matches what the app does.
* No analytics or crash-reporting package was added since the last release.
* `test/hygiene` passes (no printing of data, no unfinished markers).
