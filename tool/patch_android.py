"""Adds permissions, the AdMob app id and the app name to the generated Android project."""
import re, sys, pathlib

m = pathlib.Path('android/app/src/main/AndroidManifest.xml')
xml = m.read_text()
perms = ['INTERNET', 'ACCESS_NETWORK_STATE', 'ACCESS_COARSE_LOCATION', 'ACCESS_FINE_LOCATION', 'CAMERA',
         'RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS', 'BLUETOOTH_CONNECT', 'WAKE_LOCK']
block = ''.join(f'    <uses-permission android:name="android.permission.{p}"/>\n' for p in perms
                if f'android.permission.{p}"' not in xml)
xml = xml.replace('<application', block + '    <application', 1)
xml = re.sub(r'android:label="[^"]*"', 'android:label="K53 Guru"', xml, count=1)
if 'com.google.android.gms.ads.APPLICATION_ID' not in xml:
    xml = xml.replace('</application>',
        '        <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID"\n'
        '            android:value="ca-app-pub-3940256099942544~3347511713"/>\n    </application>', 1)
m.write_text(xml)

for need in ['com.google.android.gms.ads.APPLICATION_ID', 'android.permission.INTERNET', 'K53 Guru']:
    if need not in xml:
        sys.exit(f'manifest patch failed: {need} missing')
print(xml)

g = next(pathlib.Path('android/app').glob('build.gradle*'))
s = g.read_text()
s = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24', s)
s = re.sub(r'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24', s)
# Code shrinking (R8) removed classes that plugins load by name, which crashed the
# app on launch. Keep it off, and keep those classes in case shrinking is turned on.
if 'isMinifyEnabled' not in s and 'minifyEnabled' not in s:
    if g.suffix == '.kts':
        s = re.sub(r'(release\s*\{)', r'\1\n            isMinifyEnabled = false\n            isShrinkResources = false\n            proguardFiles("proguard-rules.pro")', s, count=1)
    else:
        s = re.sub(r'(release\s*\{)', r'\1\n            minifyEnabled false\n            shrinkResources false\n            proguardFiles "proguard-rules.pro"', s, count=1)
if 'isMinifyEnabled = false' not in s and 'minifyEnabled false' not in s:
    sys.exit('gradle patch failed: release block not found')
g.write_text(s)
pathlib.Path('android/app/proguard-rules.pro').write_text(
    '-keep class androidx.work.** { *; }\n'
    '-keep class * extends androidx.room.RoomDatabase { <init>(); }\n'
    '-keep class io.flutter.plugins.** { *; }\n'
    '-keep class com.google.android.gms.** { *; }\n'
    '-dontwarn **\n')
print(s)
