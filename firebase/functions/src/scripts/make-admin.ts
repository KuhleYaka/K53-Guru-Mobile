/**
 * Gives an existing account the admin role (Creator Studio).
 * Usage:  GOOGLE_APPLICATION_CREDENTIALS=key.json npm run make-admin -- owner@example.com
 * Against emulators: FIREBASE_AUTH_EMULATOR_HOST=localhost:9099 FIRESTORE_EMULATOR_HOST=localhost:8080 npm run make-admin -- you@x.com
 */
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

async function main() {
  const email = process.argv[2];
  if (!email) throw new Error('Pass the email: npm run make-admin -- someone@example.com');
  initializeApp({ projectId: process.env.GCLOUD_PROJECT ?? process.env.FIREBASE_PROJECT_ID });
  const user = await getAuth().getUserByEmail(email);
  await getAuth().setCustomUserClaims(user.uid, { ...(user.customClaims ?? {}), admin: true });
  await getFirestore().collection('users').doc(user.uid).set({ role: 'admin' }, { merge: true });
  process.stdout.write(`${email} is now an admin. They must log out and in again.\n`);
}

main().catch((e) => {
  process.stderr.write(`${e}\n`);
  process.exit(1);
});
