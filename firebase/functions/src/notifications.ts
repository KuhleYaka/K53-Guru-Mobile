/**
 * Push notifications (Firebase Cloud Messaging).
 *
 * Topics the app subscribes to: classes, news, premium, schools.
 * Personal messages go to every device in users/{uid}/devices.
 */
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { onDocumentCreated, onDocumentUpdated } from 'firebase-functions/v2/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import * as logger from 'firebase-functions/logger';

const REGION = 'africa-south1';
const db = () => getFirestore();

const when = (t?: Timestamp) =>
  t
    ? t.toDate().toLocaleString('en-ZA', {
        weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Johannesburg',
      })
    : '';

export async function toTopic(topic: string, title: string, body: string, route?: string) {
  await getMessaging().send({
    topic,
    notification: { title, body },
    data: route ? { route } : {},
    android: { priority: 'high' },
  });
}

/** Sends to all of one user's phones and drops tokens that no longer work. */
export async function toUser(uid: string, title: string, body: string, route?: string) {
  const devices = await db().collection('users').doc(uid).collection('devices').get();
  const tokens = devices.docs.map((d) => d.get('token') as string).filter(Boolean);
  if (!tokens.length) return;
  const res = await getMessaging().sendEachForMulticast({
    tokens,
    notification: { title, body },
    data: route ? { route } : {},
    android: { priority: 'high' },
  });
  await Promise.all(
    res.responses.map((r, i) =>
      !r.success && /registration-token-not-registered|invalid-argument/.test(r.error?.code ?? '')
        ? devices.docs[i].ref.delete()
        : null,
    ),
  );
}

/** New class scheduled: tell everyone following live classes. */
export const notifyNewClass = onDocumentCreated({ document: 'classes/{id}', region: REGION }, async (event) => {
  const c = event.data?.data();
  if (!c || c.testAccount) return;
  await toTopic(c.premiumOnly ? 'premium' : 'classes', `New live class: ${c.title}`,
    `${when(c.startAt)} with ${c.hostName ?? 'the K53 Guru'}. Tap to see the details.`, `/class/${event.params.id}`);
});

/** Class goes live: "join now". */
export const notifyClassLive = onDocumentUpdated({ document: 'classes/{id}', region: REGION }, async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after || before.status === 'live' || after.status !== 'live') return;
  await toTopic(after.premiumOnly ? 'premium' : 'classes', `Live now: ${after.title}`,
    'The K53 Guru is live. Tap to join the class.', `/class/${event.params.id}`);
});

/** Every 5 minutes: remind learners about classes starting in about 10 minutes. */
export const classReminders = onSchedule({ schedule: 'every 5 minutes', region: REGION, timeZone: 'Africa/Johannesburg' }, async () => {
  const now = Date.now();
  const due = await db().collection('classes')
    .where('status', '==', 'scheduled')
    .where('startAt', '>=', Timestamp.fromMillis(now + 5 * 60 * 1000))
    .where('startAt', '<=', Timestamp.fromMillis(now + 15 * 60 * 1000))
    .get();
  for (const doc of due.docs) {
    if (doc.get('reminded') === true) continue;
    await doc.ref.update({ reminded: true });
    await toTopic(doc.get('premiumOnly') ? 'premium' : 'classes', `Starting soon: ${doc.get('title')}`,
      `Your live class starts at ${when(doc.get('startAt'))}. Tap to get ready.`, `/class/${doc.id}`);
  }
});

/** Creator Studio > Send a notification. */
export const sendAnnouncement = onDocumentCreated({ document: 'announcements/{id}', region: REGION }, async (event) => {
  const a = event.data?.data();
  if (!a) return;
  const topic = ['news', 'classes', 'premium', 'schools'].includes(a.topic) ? a.topic : 'news';
  try {
    await toTopic(topic, String(a.title).slice(0, 80), String(a.body).slice(0, 240), a.route ?? undefined);
    await event.data!.ref.update({ sentAt: FieldValue.serverTimestamp() });
  } catch (e) {
    logger.error('announcement failed', e);
    await event.data!.ref.update({ error: String(e) });
  }
});

/** New booking: tell the school owner. */
export const notifySchoolOfBooking = onDocumentCreated({ document: 'bookings/{id}', region: REGION }, async (event) => {
  const b = event.data?.data();
  if (!b) return;
  const school = await db().collection('schools').doc(b.schoolId).get();
  const owner = school.get('ownerUid');
  if (owner) {
    await toUser(owner, 'New booking request', `${b.learnerName ?? 'A learner'} wants lessons (Code ${b.code ?? ''}).`, '/school-mode');
  }
});

/** Booking status changes: tell the learner. */
export const notifyLearnerOfBooking = onDocumentUpdated({ document: 'bookings/{id}', region: REGION }, async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after || before.status === after.status) return;
  const words: Record<string, string> = {
    accepted: 'accepted your booking. They will contact you to set a time.',
    declined: 'could not take your booking. Try another school.',
    completed: 'marked your lessons as done. Good luck on test day!',
  };
  const text = words[after.status];
  if (text) await toUser(after.learnerUid, 'Booking update', `${after.schoolName ?? 'The school'} ${text}`, '/schools');
});

/** Lay-buy payment received (written by the PayFast ITN). */
export const notifyLaybyPayment = onDocumentCreated({ document: 'laybyPlans/{planId}/payments/{paymentId}', region: REGION }, async (event) => {
  const plan = await db().collection('laybyPlans').doc(event.params.planId).get();
  if (!plan.exists) return;
  const amount = Number(event.data?.get('amountZar') ?? 0);
  const left = Math.max(0, Number(plan.get('totalZar')) - Number(plan.get('paidZar') ?? 0));
  const body = left > 0
    ? `We received R${amount}. R${left} left on your ${plan.get('packageName')} package.`
    : `Paid in full! ${plan.get('schoolName')} will contact you to start your lessons.`;
  await toUser(plan.get('learnerUid'), 'Payment received', body, '/me');
});
