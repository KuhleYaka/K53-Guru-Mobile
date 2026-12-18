/**
 * Lay-buy and once-off payments for driving-school lesson packages, via PayFast.
 *
 * Flow: app calls createLaybyPlan -> gets a checkout URL (payfastCheckout) ->
 * learner pays on PayFast -> PayFast calls payfastItn for every payment
 * (first one and each monthly instalment) -> plan.paidZar goes up -> when paid
 * off, plan.status = 'paid' and a commission row is written.
 *
 * Config (functions/.env): PAYFAST_SANDBOX=true|false, PUBLIC_FUNCTIONS_URL
 * Secrets: PAYFAST_MERCHANT_ID, PAYFAST_MERCHANT_KEY, PAYFAST_PASSPHRASE
 */
import { createHash } from 'node:crypto';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall, onRequest } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import * as logger from 'firebase-functions/logger';

const MERCHANT_ID = defineSecret('PAYFAST_MERCHANT_ID');
const MERCHANT_KEY = defineSecret('PAYFAST_MERCHANT_KEY');
const PASSPHRASE = defineSecret('PAYFAST_PASSPHRASE');

// Set here as well: this module loads before index.ts sets the global options.
const REGION = 'africa-south1';

const sandbox = () => process.env.PAYFAST_SANDBOX !== 'false';
const host = () => (sandbox() ? 'https://sandbox.payfast.co.za' : 'https://www.payfast.co.za');
const functionsUrl = () => process.env.PUBLIC_FUNCTIONS_URL ?? '';

/** PayFast's encoding: like PHP urlencode (spaces as +, uppercase hex). */
function pfEncode(v: string): string {
  return encodeURIComponent(v.trim())
    .replace(/%20/g, '+')
    .replace(/[!'()*~]/g, (c) => '%' + c.charCodeAt(0).toString(16).toUpperCase());
}

/** MD5 signature over the fields in the given order, skipping empty ones. */
export function pfSignature(fields: [string, string][], passphrase: string): string {
  const parts = fields.filter(([, v]) => v !== '').map(([k, v]) => `${k}=${pfEncode(v)}`);
  if (passphrase) parts.push(`passphrase=${pfEncode(passphrase)}`);
  return createHash('md5').update(parts.join('&')).digest('hex');
}

export const createLaybyPlan = onCall<{ schoolId: string; packageId: string; months: number }>({ region: REGION }, async (req) => {
  if (!req.auth) throw new HttpsError('unauthenticated', 'Sign in first.');
  const db = getFirestore();
  const { schoolId, packageId } = req.data;
  const months = Math.round(Number(req.data.months));
  if (![1, 2, 3, 6].includes(months)) throw new HttpsError('invalid-argument', 'Choose 1, 2, 3 or 6 months.');

  const school = await db.collection('schools').doc(schoolId).get();
  if (!school.exists || school.get('status') !== 'approved') throw new HttpsError('not-found', 'School not found');
  const pkg = ((school.get('packages') as any[]) ?? []).find((p) => p.id === packageId);
  if (!pkg) throw new HttpsError('not-found', 'Package not found');

  const user = (await db.collection('users').doc(req.auth.uid).get()).data() ?? {};
  const total = Number(pkg.priceZar);
  const plan = await db.collection('laybyPlans').add({
    learnerUid: req.auth.uid,
    learnerName: user.name ?? '',
    learnerEmail: req.auth.token.email ?? '',
    schoolId,
    schoolName: school.get('name'),
    schoolOwnerUid: school.get('ownerUid') ?? null,
    packageId,
    packageName: pkg.name,
    totalZar: total,
    months,
    paidZar: 0,
    status: 'pending',
    createdAt: FieldValue.serverTimestamp(),
  });
  return { planId: plan.id, checkoutUrl: `${functionsUrl()}/payfastCheckout?plan=${plan.id}` };
});

/** Renders a page that posts the signed PayFast form straight away. */
export const payfastCheckout = onRequest({ region: REGION, secrets: [MERCHANT_ID, MERCHANT_KEY, PASSPHRASE] }, async (req, res) => {
  const db = getFirestore();
  const id = String(req.query.plan ?? '');
  const snap = id ? await db.collection('laybyPlans').doc(id).get() : null;
  if (!snap?.exists || snap.get('status') !== 'pending') {
    res.status(404).send('This payment link has expired.');
    return;
  }
  const p = snap.data()!;
  const instalment = (Math.ceil((p.totalZar / p.months) * 100) / 100).toFixed(2);
  const today = new Date().toISOString().slice(0, 10);
  const fields: [string, string][] = [
    ['merchant_id', MERCHANT_ID.value()],
    ['merchant_key', MERCHANT_KEY.value()],
    ['return_url', `${functionsUrl()}/payfastDone?ok=1`],
    ['cancel_url', `${functionsUrl()}/payfastDone?ok=0`],
    ['notify_url', `${functionsUrl()}/payfastItn`],
    ['name_first', String(p.learnerName ?? '').slice(0, 100)],
    ['email_address', String(p.learnerEmail ?? '')],
    ['m_payment_id', id],
    ['amount', p.months === 1 ? Number(p.totalZar).toFixed(2) : instalment],
    ['item_name', `${p.packageName} - ${p.schoolName}`.slice(0, 100)],
  ];
  if (p.months > 1) {
    fields.push(
      ['subscription_type', '1'],
      ['billing_date', today],
      ['recurring_amount', instalment],
      ['frequency', '3'], // monthly
      ['cycles', String(p.months)],
    );
  }
  const signature = pfSignature(fields, PASSPHRASE.value());
  const inputs = [...fields, ['signature', signature]]
    .filter(([, v]) => v !== '')
    .map(([k, v]) => `<input type="hidden" name="${k}" value="${String(v).replace(/"/g, '&quot;')}">`)
    .join('');
  res.set('Content-Type', 'text/html').send(
    `<!doctype html><meta name="viewport" content="width=device-width"><body style="font-family:sans-serif;text-align:center;padding:40px">
     <p>Taking you to PayFast…</p><form id="f" method="post" action="${host()}/eng/process">${inputs}
     <button type="submit">Continue</button></form><script>document.getElementById('f').submit()</script></body>`,
  );
});

export const payfastDone = onRequest({ region: REGION }, async (req, res) => {
  const ok = req.query.ok === '1';
  res.set('Content-Type', 'text/html').send(
    `<!doctype html><meta name="viewport" content="width=device-width"><body style="font-family:sans-serif;text-align:center;padding:40px">
     <h2>${ok ? 'Payment received' : 'Payment cancelled'}</h2><p>You can close this page and go back to the K53 Guru app.</p></body>`,
  );
});

/** PayFast Instant Transaction Notification: called for every successful payment. */
export const payfastItn = onRequest({ region: REGION, secrets: [PASSPHRASE] }, async (req, res) => {
  res.status(200).send('OK'); // PayFast needs a quick 200; we verify below.
  const db = getFirestore();
  const body = req.rawBody?.toString('utf8') ?? '';
  const pairs: [string, string][] = body
    .split('&')
    .filter(Boolean)
    .map((kv) => {
      const [k, v = ''] = kv.split('=');
      return [decodeURIComponent(k), decodeURIComponent(v.replace(/\+/g, ' '))];
    });
  const data = Object.fromEntries(pairs);

  // 1. Signature over the fields as received (without 'signature').
  const expected = pfSignature(pairs.filter(([k]) => k !== 'signature'), PASSPHRASE.value());
  if (expected !== data.signature) {
    logger.warn('PayFast ITN bad signature', { m_payment_id: data.m_payment_id });
    return;
  }
  // 2. Ask PayFast to confirm the notification is genuine.
  const check = await fetch(`${host()}/eng/query/validate`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: pairs.filter(([k]) => k !== 'signature').map(([k, v]) => `${k}=${pfEncode(v)}`).join('&'),
  }).then((r) => r.text());
  if (check.trim() !== 'VALID') {
    logger.warn('PayFast ITN not valid', { m_payment_id: data.m_payment_id, check });
    return;
  }
  if (data.payment_status !== 'COMPLETE') return;

  const planRef = db.collection('laybyPlans').doc(String(data.m_payment_id));
  await db.runTransaction(async (tx) => {
    const plan = await tx.get(planRef);
    if (!plan.exists) return;
    const paymentRef = planRef.collection('payments').doc(String(data.pf_payment_id));
    if ((await tx.get(paymentRef)).exists) return; // already counted
    const amount = Math.round(Number(data.amount_gross));
    const paid = Math.min(Number(plan.get('paidZar') ?? 0) + amount, Number(plan.get('totalZar')));
    const done = paid >= Number(plan.get('totalZar'));
    tx.set(paymentRef, { amountZar: amount, fee: Number(data.amount_fee ?? 0), at: FieldValue.serverTimestamp() });
    tx.update(planRef, {
      paidZar: paid,
      status: done ? 'paid' : 'active',
      payfastToken: data.token ?? FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (done) {
      const business = (await tx.get(db.collection('config').doc('business'))).data() ?? {};
      const rate = typeof business.commissionRate === 'number' ? business.commissionRate : 0;
      tx.set(db.collection('commissions').doc(`plan-${planRef.id}`), {
        planId: planRef.id,
        schoolId: plan.get('schoolId'),
        schoolName: plan.get('schoolName'),
        totalZar: plan.get('totalZar'),
        rate,
        amountZar: Math.round(Number(plan.get('totalZar')) * rate),
        status: 'due',
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  });
});
