# Android setup for reminders

Run `flutter pub add flutter_local_notifications timezone`, then check the
plugin's README for its current minimum versions (recent releases need a
recent Flutter, Android Gradle Plugin, `compileSdk` and Java 17).

## 1. Core library desugaring

`android/app/build.gradle(.kts)`:

```kotlin
android {
    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
```

## 2. Manifest (`android/app/src/main/AndroidManifest.xml`)

Inside `<manifest>`:

```xml
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
```

Inside `<application>`:

```xml
<receiver android:exported="false"
    android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
<receiver android:exported="false"
    android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
    <intent-filter>
        <action android:name="android.intent.action.BOOT_COMPLETED"/>
        <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
        <action android:name="android.intent.action.QUICKBOOT_POWERON" />
        <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
    </intent-filter>
</receiver>
```

No exact-alarm permission is needed: reminders use inexact alarms.

## 3. Check on a real phone

1. Create a commitment due in 2 days with reminders on; accept the prompt.
2. Settings > Reminders shows "Notifications are allowed".
3. Set the early reminder to a time a few minutes ahead; it arrives with name
   and date, no amount.
4. Tap it: the commitment opens (also from a cold start).
5. Reboot; pay the commitment; confirm the reminder does not fire after paying.
