/**
 * Creates (or resets) one test login for every role, plus a test driving school
 * and a few live classes, so the whole app can be tested end to end.
 *
 * Passwords are never stored in the repo. Pass them as JSON in TEST_ACCOUNTS:
 *   TEST_ACCOUNTS='{"guru":"...","free":"...",...}' GCLOUD_PROJECT=k53-guru node lib/scripts/test-accounts.js
 * Delete these accounts before launch: node lib/scripts/test-accounts.js --delete
 */
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';

type Role = 'learner' | 'admin' | 'school';
interface TestUser {
  key: string;
  email: string;
  name: string;
  role: Role;
  extra?: Record<string, unknown>;
  admin?: boolean;
}

const year = new Date(Date.now() + 365 * 24 * 3600 * 1000);
const users: TestUser[] = [
  { key: 'guru', email: 'guru.admin@k53guru.test', name: 'The K53 Guru (test)', role: 'admin', admin: true },
  { key: 'free', email: 'learner.free@k53guru.test', name: 'Free Learner (test)', role: 'learner' },
  { key: 'unlocked', email: 'learner.unlocked@k53guru.test', name: 'Unlocked Learner (test)', role: 'learner',
    extra: { fullAccess: true } },
  { key: 'premium', email: 'learner.premium@k53guru.test', name: 'Premium Learner (test)', role: 'learner',
    extra: { fullAccess: true, premiumUntil: Timestamp.fromDate(year) } },
  { key: 'school', email: 'school.owner@k53guru.test', name: 'Approved School Owner (test)', role: 'school',
    extra: { schoolId: 'test-school-approved' } },
  { key: 'pending', email: 'school.pending@k53guru.test', name: 'Pending School Owner (test)', role: 'school',
    extra: { schoolId: 'test-school-pending' } },
];

async function main() {
  initializeApp({ projectId: process.env.GCLOUD_PROJECT ?? 'k53-guru' });
  const auth = getAuth();
  const db = getFirestore();

  if (process.argv.includes('--delete')) {
    for (const u of users) {
      try {
        const r = await auth.getUserByEmail(u.email);
        await auth.deleteUser(r.uid);
        await db.collection('users').doc(r.uid).delete();
      } catch { /* already gone */ }
    }
    for (const id of ['test-school-approved', 'test-school-pending']) await db.collection('schools').doc(id).delete();
    process.stdout.write('Test accounts deleted.\n');
    return;
  }

  const passwords = JSON.parse(process.env.TEST_ACCOUNTS ?? '{}') as Record<string, string>;
  const uids: Record<string, string> = {};
  for (const u of users) {
    const password = passwords[u.key];
    if (!password || password.length < 8) throw new Error(`Missing password for ${u.key}`);
    let uid: string;
    try {
      uid = (await auth.getUserByEmail(u.email)).uid;
      await auth.updateUser(uid, { password, displayName: u.name, emailVerified: true });
    } catch {
      uid = (await auth.createUser({ email: u.email, password, displayName: u.name, emailVerified: true })).uid;
    }
    await auth.setCustomUserClaims(uid, u.admin ? { admin: true } : {});
    await db.collection('users').doc(uid).set({
      name: u.name, licenceCode: '2', language: 'en', role: u.role, testAccount: true,
      createdAt: FieldValue.serverTimestamp(), fullAccess: false, premiumUntil: null, ...u.extra,
    });
    uids[u.key] = uid;
  }

  await db.collection('schools').doc('test-school-approved').set({
    name: 'Guru Test Driving School', area: 'Midrand', province: 'Gauteng', status: 'approved',
    lat: -25.9992, lng: 28.1263, address: '1 Test Road, Midrand, 1685', phone: '010 000 0000',
    about: 'Test school for trying bookings, lay-buy and school mode. Not a real school.',
    codes: ['1', '2', '3'], priceFrom: 1250, ownerUid: uids.school, vettedAt: FieldValue.serverTimestamp(),
    packages: [
      { id: 'p5', name: '5 lessons', lessons: 5, priceZar: 1250 },
      { id: 'p10', name: '10 lessons + test prep', lessons: 10, priceZar: 2900 },
      { id: 'p20', name: '20 lessons + car for test', lessons: 20, priceZar: 5200 },
    ],
    docs: {}, testAccount: true,
  });
  await db.collection('schools').doc('test-school-pending').set({
    name: 'Pending Test School', area: 'Centurion', province: 'Gauteng', status: 'pending',
    lat: -25.8603, lng: 28.1894, address: '2 Test Avenue, Centurion, 0157', phone: '010 000 0001',
    about: 'Waiting for the Guru to vet it in Creator Studio → Vetting.', codes: ['2'], priceFrom: 1500,
    ownerUid: uids.pending, packages: [{ id: 'p5', name: '5 lessons', lessons: 5, priceZar: 1500 }],
    docs: {}, testAccount: true,
  });

  const at = (min: number) => Timestamp.fromDate(new Date(Date.now() + min * 60 * 1000));
  const classes = [
    { id: 'test-class-now', title: 'Test class: road signs Q&A', startAt: at(5), premiumOnly: false,
      description: 'Opens now. Start it as the Guru, join as a learner on a second phone.', moduleId: null },
    { id: 'test-class-premium', title: 'Test class: premium only', startAt: at(60 * 24), premiumOnly: true,
      description: 'Only premium learners can join.', moduleId: null },
  ];
  for (const c of classes) {
    await db.collection('classes').doc(c.id).set({
      ...c, hostName: 'The K53 Guru', durationMin: 60, status: 'scheduled', attendees: 0, testAccount: true,
    });
  }
  process.stdout.write(`Created ${users.length} test accounts, 2 test schools, ${classes.length} test classes.\n`);
}

main().catch((e) => {
  process.stderr.write(`${e}\n`);
  process.exit(1);
});
