import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { setGlobalOptions } from 'firebase-functions/v2';
import { onDocumentUpdated } from 'firebase-functions/v2/firestore';
import { HttpsError, onCall, onRequest } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import * as logger from 'firebase-functions/logger';
import { AccessToken } from 'livekit-server-sdk';

initializeApp();
const db = getFirestore();

// Johannesburg region keeps latency low for South African users.
setGlobalOptions({ region: 'africa-south1', maxInstances: 10 });

/** Shared secret set in RevenueCat > Integrations > Webhooks > Authorization header. */
const REVENUECAT_WEBHOOK_AUTH = defineSecret('REVENUECAT_WEBHOOK_AUTH');

function requireAdmin(auth: { token: Record<string, unknown> } | undefined) {
  if (!auth || auth.token.admin !== true) {
    throw new HttpsError('permission-denied', 'Admins only.');
  }
}

// ---------------------------------------------------------------------------
// Subscriptions: RevenueCat -> users/{uid}.premiumUntil
// The app calls Purchases.logIn(firebaseUid), so app_user_id is the Firebase uid.
// ---------------------------------------------------------------------------

const ACTIVE_EVENTS = new Set([
  'INITIAL_PURCHASE',
  'RENEWAL',
  'PRODUCT_CHANGE',
  'UNCANCELLATION',
  'NON_RENEWING_PURCHASE',
  'SUBSCRIPTION_EXTENDED',
  'TEMPORARY_ENTITLEMENT_GRANT',
]);

export const revenueCatWebhook = onRequest(
  { secrets: [REVENUECAT_WEBHOOK_AUTH] },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).send('POST only');
      return;
    }
    if (req.get('Authorization') !== REVENUECAT_WEBHOOK_AUTH.value()) {
      res.status(401).send('Unauthorized');
      return;
    }

    const event = req.body?.event;
    if (!event?.type || !event?.app_user_id) {
      res.status(400).send('Bad payload');
      return;
    }

    const uid: string = event.app_user_id;
    const type: string = event.type;
    const expiresMs: number | null = event.expiration_at_ms ?? null;

    // Ignore anonymous RevenueCat ids; only Firebase uids map to users.
    if (uid.startsWith('$RCAnonymousID')) {
      res.status(200).send('ignored');
      return;
    }

    const userRef = db.collection('users').doc(uid);
    await db.collection('subscriptionEvents').add({
      uid,
      type,
      productId: event.product_id ?? null,
      store: event.store ?? null,
      priceZar: event.currency === 'ZAR' ? event.price_in_purchased_currency ?? null : null,
      expiresAt: expiresMs ? Timestamp.fromMillis(expiresMs) : null,
      receivedAt: FieldValue.serverTimestamp(),
      raw: event,
    });

    // R50 once-off unlock (non-consumable): set fullAccess, never expires.
    const unlockProduct = process.env.K53_UNLOCK_PRODUCT ?? 'k53_full_access';
    if (event.product_id === unlockProduct) {
      if (type === 'NON_RENEWING_PURCHASE' || type === 'INITIAL_PURCHASE') {
        await userRef.set({ fullAccess: true }, { merge: true });
      } else if (type === 'CANCELLATION' && event.cancel_reason === 'CUSTOMER_SUPPORT') {
        await userRef.set({ fullAccess: false }, { merge: true }); // refunded
      }
      logger.info('RevenueCat unlock event', { uid, type });
      res.status(200).send('ok');
      return;
    }

    if (ACTIVE_EVENTS.has(type) && expiresMs) {
      await userRef.set({ premiumUntil: Timestamp.fromMillis(expiresMs) }, { merge: true });
    } else if (type === 'EXPIRATION') {
      await userRef.set({ premiumUntil: Timestamp.fromMillis(expiresMs ?? Date.now()) }, { merge: true });
    }
    // CANCELLATION / BILLING_ISSUE: access continues until expiry; EXPIRATION ends it.

    logger.info('RevenueCat event', { uid, type });
    res.status(200).send('ok');
  },
);

// ---------------------------------------------------------------------------
// School vetting (Creator Studio)
// ---------------------------------------------------------------------------

export const vetSchool = onCall<{ schoolId: string; approve: boolean; reason?: string }>(async (req) => {
  requireAdmin(req.auth);
  const { schoolId, approve, reason = '' } = req.data;
  if (!schoolId) throw new HttpsError('invalid-argument', 'schoolId is required');

  const schoolRef = db.collection('schools').doc(schoolId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(schoolRef);
    if (!snap.exists) throw new HttpsError('not-found', 'School not found');
    const ownerUid = snap.get('ownerUid') as string | undefined;

    tx.update(schoolRef, {
      status: approve ? 'approved' : 'rejected',
      vettedAt: FieldValue.serverTimestamp(),
      vettedBy: req.auth!.uid,
      rejectReason: approve ? FieldValue.delete() : reason,
    });
    if (approve && ownerUid) {
      tx.set(db.collection('users').doc(ownerUid), { role: 'school', schoolId }, { merge: true });
    }
    tx.create(db.collection('audit').doc(), {
      action: approve ? 'school.approved' : 'school.rejected',
      schoolId,
      by: req.auth!.uid,
      reason,
      at: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true };
});

// ---------------------------------------------------------------------------
// Commission: when a school marks a booking completed, record what it owes.
// Rate lives in config/business.commissionRate (e.g. 0.1 for 10%).
// ---------------------------------------------------------------------------

export const onBookingCompleted = onDocumentUpdated('bookings/{bookingId}', async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after) return;
  if (before.status === 'completed' || after.status !== 'completed') return;

  const business = (await db.collection('config').doc('business').get()).data() ?? {};
  const rate = typeof business.commissionRate === 'number' ? business.commissionRate : 0;
  const perBookingZar = typeof business.commissionPerBookingZar === 'number' ? business.commissionPerBookingZar : null;

  await db.collection('commissions').doc(event.params.bookingId).set({
    bookingId: event.params.bookingId,
    schoolId: after.schoolId,
    schoolName: after.schoolName ?? '',
    learnerUid: after.learnerUid,
    rate,
    amountZar: perBookingZar,
    status: 'due',
    createdAt: FieldValue.serverTimestamp(),
  });
});

// ---------------------------------------------------------------------------
// Roles
// ---------------------------------------------------------------------------

/** An admin can make another account an admin (e.g. a content editor). */
export const setAdmin = onCall<{ email: string; admin: boolean }>(async (req) => {
  requireAdmin(req.auth);
  const user = await getAuth().getUserByEmail(req.data.email);
  await getAuth().setCustomUserClaims(user.uid, { ...(user.customClaims ?? {}), admin: !!req.data.admin });
  await db.collection('users').doc(user.uid).set({ role: req.data.admin ? 'admin' : 'learner' }, { merge: true });
  await db.collection('audit').add({
    action: req.data.admin ? 'admin.granted' : 'admin.revoked',
    target: user.uid,
    by: req.auth!.uid,
    at: FieldValue.serverTimestamp(),
  });
  return { ok: true };
});

// ---------------------------------------------------------------------------
// Live classes (Teams-like video rooms on LiveKit)
// Set: firebase functions:secrets:set LIVEKIT_API_KEY / LIVEKIT_API_SECRET
//      and LIVEKIT_URL (wss://<project>.livekit.cloud) in functions/.env
// ---------------------------------------------------------------------------

const LIVEKIT_API_KEY = defineSecret('LIVEKIT_API_KEY');
const LIVEKIT_API_SECRET = defineSecret('LIVEKIT_API_SECRET');

export const liveClassToken = onCall<{ classId: string; room?: string }>(
  { secrets: [LIVEKIT_API_KEY, LIVEKIT_API_SECRET] },
  async (req) => {
    if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
    const { classId } = req.data;
    const cls = await db.collection('classes').doc(classId).get();
    if (!cls.exists) throw new HttpsError('not-found', 'Class not found');

    const user = (await db.collection('users').doc(req.auth.uid).get()).data() ?? {};
    const isHost = req.auth.token.admin === true;
    const status = cls.get('status');
    const startAt = (cls.get('startAt') as Timestamp | undefined)?.toMillis() ?? 0;

    const room = req.data.room ?? `class-${classId}`;
    if (room !== `class-${classId}` && !room.startsWith(`class-${classId}-b`)) {
      throw new HttpsError('invalid-argument', 'Unknown room.');
    }
    const cohost = ((cls.get('cohosts') as string[] | undefined) ?? []).includes(req.auth.uid);
    if (!isHost) {
      if (((cls.get('removed') as string[] | undefined) ?? []).includes(req.auth.uid)) {
        throw new HttpsError('permission-denied', 'You were removed from this class.');
      }
      if (cls.get('locked') === true) throw new HttpsError('permission-denied', 'The Guru has locked this class.');
      if (cls.get('lobby') === true && !cohost) {
        const knock = await db.collection('classes').doc(classId).collection('lobby').doc(req.auth.uid).get();
        if (knock.get('status') !== 'admitted') throw new HttpsError('permission-denied', 'Wait for the Guru to let you in.');
      }
      if (room !== `class-${classId}`) {
        const n = (cls.get('breakouts')?.assign ?? {})[req.auth.uid];
        if (room !== `class-${classId}-b${n}`) throw new HttpsError('permission-denied', 'That is not your breakout room.');
      }
      if (status === 'ended') throw new HttpsError('failed-precondition', 'This class has ended.');
      if (status !== 'live' && Date.now() < startAt - 10 * 60 * 1000) {
        throw new HttpsError('failed-precondition', 'The class opens 10 minutes before it starts.');
      }
      const premium = user.premiumUntil instanceof Timestamp && user.premiumUntil.toMillis() > Date.now();
      if (cls.get('premiumOnly') === true && !premium) {
        throw new HttpsError('permission-denied', 'This class is for subscribers.');
      }
    }

    const name = (user.name as string | undefined) || req.auth.token.name || 'Learner';
    const at = new AccessToken(LIVEKIT_API_KEY.value(), LIVEKIT_API_SECRET.value(), {
      // Unique per join, so the same account on two phones doesn't kick the first one out.
      identity: `${isHost ? 'host' : 'learner'}:${req.auth.uid}:${Date.now().toString(36)}`,
      name: isHost ? `${name} (host)` : name,
      ttl: '3h',
    });
    at.addGrant({
      room,
      roomJoin: true,
      canSubscribe: true,
      canPublish: true, // learners can unmute to ask questions; the host can mute them
      canPublishData: true,
      roomAdmin: isHost,
    });

    // Attendance register (one row per learner per class).
    const att = db.collection('classes').doc(classId).collection('attendance').doc(req.auth.uid);
    if (!(await att.get()).exists) {
      await att.set({ name, joinedAt: FieldValue.serverTimestamp() });
      await cls.ref.update({ attendees: FieldValue.increment(1) });
    }

    return { url: process.env.LIVEKIT_URL ?? '', token: await at.toJwt(), isHost };
  },
);
export { createLaybyPlan, payfastCheckout, payfastDone, payfastItn } from './payfast';

export * from './notifications';
export * from './recordings';
