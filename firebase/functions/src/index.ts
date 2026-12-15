import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { setGlobalOptions } from 'firebase-functions/v2';
import { onDocumentUpdated } from 'firebase-functions/v2/firestore';
import { HttpsError, onCall, onRequest } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import * as logger from 'firebase-functions/logger';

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
