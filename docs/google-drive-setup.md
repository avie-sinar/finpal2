# Google Drive backup: one-time setup

The app saves backups to a hidden folder in the user's own Google Drive
(`drive.appdata` scope). Only this app can see that folder, and the app can
see no other file in Drive. Backups are locked with the user's password on the
phone before they are uploaded.

Google needs to know the app before it lets anyone sign in. This is done once,
in a Google Cloud project you own. Nothing here is a secret: the IDs below
identify the app, they do not unlock anything.

## 1. Project and API
1. Open https://console.cloud.google.com and create a project (or pick one).
2. APIs & Services > Library > **Google Drive API** > Enable.

## 2. Consent screen
1. APIs & Services > OAuth consent screen (Google Auth platform > Branding).
2. User type **External**. Fill in the app name, support email and developer
   contact.
3. Data access / Scopes: add `.../auth/drive.appdata`.
4. While the app is in **Testing**, add every Google account that will use it
   under **Test users** (up to 100). Test-user sign-ins expire after 7 days;
   publish the app ("In production") to avoid that. `drive.appdata` is not a
   sensitive scope, so publishing does not need Google's security review.

## 3. Two OAuth client IDs (Credentials > Create credentials > OAuth client ID)
1. **Android**
   * Package name: the `applicationId` in `android/app/build.gradle(.kts)`.
   * SHA-1: for the debug build
     `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android`
     (or `cd android && ./gradlew signingReport`). Create one more Android
     client for the **release** keystore's SHA-1 when you build for release;
     if Google Play signs the app, use the SHA-1 from Play Console > App
     integrity.
2. **Web application** (no redirect URIs needed). Its **client ID** is the
   "server client ID" the app passes to Google.

## 4. Build with the web client ID
```
flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>.apps.googleusercontent.com
flutter build apk --dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>.apps.googleusercontent.com
```
Without it, "Connect Google Drive" reports that sign-in did not finish.

## Packages
```
flutter pub add google_sign_in googleapis googleapis_auth extension_google_sign_in_as_googleapis_auth
```

## If sign-in fails
* Check the package name and SHA-1 of the Android client match the build that
  is running (debug and release have different SHA-1s).
* Check the Google account is a Test user while the app is in Testing.
* Wait a few minutes after creating or changing a client ID.
