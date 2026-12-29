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
g.write_text(s)
