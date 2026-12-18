# K53 Guru

Learn, practise and pass the K53 learner's and driver's licence. Flutter app (Android + iOS) on Firebase.

```
app/        Flutter app
firebase/   Firestore + Storage rules, indexes, Cloud Functions, seed scripts
```

## What's in it

| Area | Features |
|---|---|
| Learners | Email sign-up, licence code + test date goal, 14-module syllabus, video lessons with captions, sign library + flashcards, topic / section quizzes, timed 64-question mock test (computerised DLTC format, pass every section), results with mistake review, driver's test checklists + mock driving test |
| Accessibility | Text size, read-aloud questions (TTS), captions, high contrast, colour-blind marks, reduce motion, offline Firestore cache, data saver, 6 SA languages |
| Money | R60/month subscription via RevenueCat (Google Play / App Store); AdMob banners + post-test interstitials for free users only; 3 free mock tests a month |
| Schools | Vetted directory sorted by distance, school profile, booking requests, school mode (apply, accept / decline / complete bookings), commission record per completed booking |
| Creator Studio (admin) | Stats, upload lessons to Storage, question bank editor, school vetting |

## Newer features: setup

| Feature | What to set up |
|---|---|
| **Live classes** (Teams-style video, chat, Q&A, raise hand, screen share, attendance) | Create a project on [LiveKit Cloud](https://livekit.io). `firebase functions:secrets:set LIVEKIT_API_KEY` and `LIVEKIT_API_SECRET`; put `LIVEKIT_URL=wss://<project>.livekit.cloud` in `firebase/functions/.env`. Schedule classes in **Learn > Live classes** (Guru account). Recordings: upload the video as a lesson, then **Attach recording** on the class. |
| **Screen sharing on phones** | Works in a browser and on Android/iOS with extra native setup. Android: add the `FOREGROUND_SERVICE_MEDIA_PROJECTION` permission and a media-projection foreground service (see the LiveKit Flutter docs, "Screen sharing"). iOS: add a Broadcast Upload Extension. The Guru can also teach from a laptop browser, where it works with no extra setup. |
| **R50 once-off unlock** | RevenueCat: non-consumable product `k53_full_access` (R50), entitlement `full_access`, offering `unlock` with a lifetime package. The webhook sets `users.fullAccess`. |
| **Lay-buy / pay in full** for lesson packages | PayFast merchant account. Secrets `PAYFAST_MERCHANT_ID`, `PAYFAST_MERCHANT_KEY`, `PAYFAST_PASSPHRASE`; `.env`: `PAYFAST_SANDBOX=false` when live and `PUBLIC_FUNCTIONS_URL=https://africa-south1-<project>.cloudfunctions.net`. Schools need `packages` (id, name, lessons, priceZar) on their record. |
| **Bulk questions** | Creator Studio > Question bank > **Import spreadsheet (CSV)**. Columns: `section,module,codes,question,option_a,option_b,option_c,answer,explanation,image_url`. |
| **Maps** | OpenStreetMap tiles, no key needed. Schools pin their location when applying. |

## Firebase data

```
users/{uid}                 name, phone, licenceCode, goalDate, language, role, premiumUntil*, schoolId*
users/{uid}/progress/{mod}  lessonsDone[], bestQuiz
users/{uid}/attempts/{id}   kind, correct, total, sections{}, passed
modules/{id}                order, title, subtitle, track, section
lessons/{id}                moduleId, title, durationSec, videoPath, free, kind, order, published, notes
signs/{id}                  category, name, meaning, imageUrl
questions/{id}              section, moduleId, codes[], text, options[], answerIndex, explanation, active
schools/{id}                ownerUid, name, area, province, codes[], status, vettedAt
bookings/{id}               schoolId, schoolOwnerUid, learnerUid, status, ...
config/testFormat           section sizes + pass marks (editable without an app update)
config/business             subscriptionZar, listingFeeZar, commissionRate
commissions, subscriptionEvents, audit   server-written only
```
`*` server-written only (Cloud Functions). Rules: `firebase/firestore.rules`, `firebase/storage.rules`.
Premium videos are protected in Storage rules, not only in the app.

## Setup

### 1. Firebase project
1. Create a project in the Firebase console (Blaze plan, needed for Functions).
2. Enable **Authentication > Email/Password**, **Firestore**, **Storage**.
3. Install tools: `npm i -g firebase-tools` and `dart pub global activate flutterfire_cli`.

### 2. Backend
```bash
cd firebase
firebase use --add                       # pick your project
cd functions && npm install && cd ..
firebase functions:secrets:set REVENUECAT_WEBHOOK_AUTH   # any long random string
firebase deploy                          # rules, indexes, storage, functions
# Seed modules, test format, starter questions and signs:
cd functions && GOOGLE_APPLICATION_CREDENTIALS=key.json GCLOUD_PROJECT=<id> npm run seed
# Make the owner an admin (after they sign up in the app):
GOOGLE_APPLICATION_CREDENTIALS=key.json GCLOUD_PROJECT=<id> npm run make-admin -- owner@email.com
```
Functions run in `africa-south1` (Johannesburg). Change `setGlobalOptions` in `functions/src/index.ts`
and the region in `app/lib/data/repository.dart` together if you deploy elsewhere.

### 3. App
```bash
cd app
flutter create . --org za.co.k53guru --platforms android,ios   # generates android/ and ios/
flutterfire configure --project=<id>                           # overwrites lib/firebase_options.dart
flutter pub get
flutter test
```
Native config after `flutter create`:
- **Android** `android/app/build.gradle`: `minSdkVersion 23`. `AndroidManifest.xml`: AdMob app id
  `<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-..."/>`,
  `ACCESS_COARSE_LOCATION` permission.
- **iOS** `Info.plist`: `GADApplicationIdentifier`, `NSLocationWhenInUseUsageDescription`
  ("Find driving schools near you"), deployment target 13+.

Run:
```bash
flutter run \
  --dart-define=RC_ANDROID_KEY=goog_xxx --dart-define=RC_IOS_KEY=appl_xxx \
  --dart-define=ADMOB_BANNER_ANDROID=ca-app-pub-xxx/yyy --dart-define=ADMOB_INTER_ANDROID=ca-app-pub-xxx/zzz
```
Without AdMob ids the app uses Google's test ads. Without RevenueCat keys the paywall says subscriptions aren't set up.

Local development against emulators:
```bash
cd firebase && firebase emulators:start
cd firebase/functions && FIRESTORE_EMULATOR_HOST=localhost:8080 GCLOUD_PROJECT=demo-k53 npm run seed
cd app && flutter run --dart-define=USE_EMULATORS=true   # Android emulator reaches the host at 10.0.2.2
```

### 4. Subscriptions (RevenueCat)
1. Create the R60 monthly product in Google Play Console and App Store Connect.
2. In RevenueCat: add both apps, an entitlement `premium`, a `default` offering with a monthly package.
3. Webhook: `https://africa-south1-<id>.cloudfunctions.net/revenueCatWebhook`, Authorization header = the secret above.

## Content
- The owner uploads lessons in **Creator Studio > Upload a lesson**. Captions: upload WebVTT to
  `captions/<lessonId>_<lang>.vtt` (`en`, `zu`, `xh`, `af`, `st`, `tn`).
- The seed adds a starter question set. Build the full bank in **Creator Studio > Question bank**.
- Sign images: upload to Storage `signs/` and set `imageUrl` on each sign.
- Check test-format numbers in `config/testFormat` against the current DLTC test before launch.
