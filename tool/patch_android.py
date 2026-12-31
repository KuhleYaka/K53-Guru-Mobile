"""Adds permissions, the AdMob app id and the app name to the generated Android project."""
import re, sys, pathlib

m = pathlib.Path('android/app/src/main/AndroidManifest.xml')
xml = m.read_text()
perms = ['INTERNET', 'ACCESS_NETWORK_STATE', 'ACCESS_COARSE_LOCATION', 'ACCESS_FINE_LOCATION', 'CAMERA',
         'RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS', 'BLUETOOTH_CONNECT', 'WAKE_LOCK',
         'FOREGROUND_SERVICE', 'FOREGROUND_SERVICE_MEDIA_PROJECTION', 'POST_NOTIFICATIONS']
block = ''.join(f'    <uses-permission android:name="android.permission.{p}"/>\n' for p in perms
                if f'android.permission.{p}"' not in xml)
xml = xml.replace('<application', block + '    <application', 1)
xml = re.sub(r'android:label="[^"]*"', 'android:label="K53 Guru"', xml, count=1)
if 'com.google.android.gms.ads.APPLICATION_ID' not in xml:
    xml = xml.replace('</application>',
        '        <meta-data android:name="com.google.android.gms.ads.APPLICATION_ID"\n'
        '            android:value="ca-app-pub-3940256099942544~3347511713"/>\n    </application>', 1)
if 'android:scheme="k53guru"' not in xml:
    # Class invite links (k53guru://open/class/<id>) open the app at that screen.
    xml = xml.replace('</activity>',
        '    <intent-filter>\n'
        '                <action android:name="android.intent.action.VIEW"/>\n'
        '                <category android:name="android.intent.category.DEFAULT"/>\n'
        '                <category android:name="android.intent.category.BROWSABLE"/>\n'
        '                <data android:scheme="k53guru" android:host="open"/>\n'
        '            </intent-filter>\n'
        '            <meta-data android:name="flutter_deeplinking_enabled" android:value="true"/>\n        </activity>', 1)
if 'android.speech.RecognitionService' not in xml:
    # Live captions use the phone's speech recogniser.
    xml = xml.replace('<application', '    <queries>\n        <intent>\n'
        '            <action android:name="android.speech.RecognitionService"/>\n'
        '        </intent>\n    </queries>\n    <application', 1)
if 'IsolateHolderService' not in xml:
    # Foreground service that lets the Guru share his screen in live classes.
    xml = xml.replace('</application>',
        '        <service android:name="de.julianassmann.flutter_background.IsolateHolderService"\n'
        '            android:enabled="true" android:exported="false"\n'
        '            android:foregroundServiceType="mediaProjection"/>\n    </application>', 1)
m.write_text(xml)

for need in ['android:scheme="k53guru"', 'com.google.android.gms.ads.APPLICATION_ID', 'IsolateHolderService', 'FOREGROUND_SERVICE_MEDIA_PROJECTION', 'android.permission.INTERNET', 'K53 Guru']:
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
# Sign with the fixed test key in the repo so updates install over older builds
# and Google sign-in (registered SHA-1) works. Store releases use a private key.
keystore = pathlib.Path('branding/android/test-signing.jks')
if not keystore.exists():
    print('No signing key secret: using the debug key (Google sign-in will not work).')
elif 'k53test' not in s:
    if g.suffix == '.kts':
        s = s.replace('buildTypes {', 'signingConfigs {\n        create("k53test") {\n'
            '            storeFile = file("../../branding/android/test-signing.jks")\n'
            '            storePassword = "android"\n            keyAlias = "k53test"\n            keyPassword = "android"\n'
            '        }\n    }\n    buildTypes {', 1)
        s = re.sub(r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)', 'signingConfig = signingConfigs.getByName("k53test")', s)
    else:
        s = s.replace('buildTypes {', "signingConfigs {\n        k53test {\n"
            "            storeFile file('../../branding/android/test-signing.jks')\n"
            "            storePassword 'android'\n            keyAlias 'k53test'\n            keyPassword 'android'\n"
            "        }\n    }\n    buildTypes {", 1)
        s = s.replace('signingConfig signingConfigs.debug', 'signingConfig signingConfigs.k53test')
if keystore.exists() and 'getByName("k53test")' not in s and 'signingConfigs.k53test' not in s:
    sys.exit('gradle patch failed: signing config not applied')
g.write_text(s)
pathlib.Path('android/app/proguard-rules.pro').write_text(
    '-keep class androidx.work.** { *; }\n'
    '-keep class * extends androidx.room.RoomDatabase { <init>(); }\n'
    '-keep class io.flutter.plugins.** { *; }\n'
    '-keep class com.google.android.gms.** { *; }\n'
    '-dontwarn **\n')
print(s)

# ---------------------------------------------------------------------------
# Background blur (native): our MainActivity + BackgroundBlur processor,
# ML Kit selfie segmentation, and compile access to the WebRTC classes that
# flutter_webrtc uses (same version as the plugin).
import json, shutil
main = next(pathlib.Path('android/app/src/main').rglob('MainActivity.kt'))
for f in ['MainActivity.kt', 'BackgroundBlur.kt']:
    shutil.copy(pathlib.Path('native/android') / f, main.parent / f)

webrtc = None
cfg = json.loads(pathlib.Path('.dart_tool/package_config.json').read_text())
for pkg in cfg['packages']:
    if pkg['name'] == 'flutter_webrtc':
        root = pkg['rootUri'].replace('file://', '')
        if not root.startswith('/'):
            root = str((pathlib.Path('.dart_tool') / root).resolve())
        for gf in pathlib.Path(root, 'android').glob('build.gradle*'):
            m = re.search(r"io\.github\.webrtc-sdk:android:([0-9.]+)", gf.read_text())
            if m:
                webrtc = m.group(1)
if not webrtc:
    sys.exit('could not find the webrtc-sdk version used by flutter_webrtc')
print('webrtc-sdk', webrtc)

g = next(pathlib.Path('android/app').glob('build.gradle*'))
s = g.read_text()
if 'segmentation-selfie' not in s:
    if g.suffix == '.kts':
        s += f'''
dependencies {{
    implementation("com.google.mlkit:segmentation-selfie:16.0.0-beta6")
    compileOnly("io.github.webrtc-sdk:android:{webrtc}")
}}
'''
    else:
        s += f'''
dependencies {{
    implementation 'com.google.mlkit:segmentation-selfie:16.0.0-beta6'
    compileOnly 'io.github.webrtc-sdk:android:{webrtc}'
}}
'''
    g.write_text(s)
