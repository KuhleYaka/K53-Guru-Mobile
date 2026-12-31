/**
 * Automatic class recordings (LiveKit Egress -> Firebase Storage).
 *
 * When a class goes live, a room recording starts and is saved to
 * recordings/class-<id>.mp4 in the project's Storage bucket. When it finishes,
 * LiveKit calls livekitWebhook, which publishes it as a lesson and links it to
 * the class so learners can watch it later (premium-only classes stay premium).
 *
 * Setup: secrets LIVEKIT_API_KEY, LIVEKIT_API_SECRET, RECORDING_GCP_CREDENTIALS
 * (a service-account JSON key with Storage Object Creator on the bucket);
 * env LIVEKIT_URL; LiveKit Cloud > Settings > Webhooks -> livekitWebhook URL.
 */
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { onDocumentUpdated } from 'firebase-functions/v2/firestore';
import { onRequest } from 'firebase-functions/v2/https';
import { defineSecret } from 'firebase-functions/params';
import * as logger from 'firebase-functions/logger';
import { EgressClient, EncodedFileOutput, EncodedFileType, GCPUpload, WebhookReceiver } from 'livekit-server-sdk';

const REGION = 'africa-south1';
const LIVEKIT_API_KEY = defineSecret('LIVEKIT_API_KEY');
const LIVEKIT_API_SECRET = defineSecret('LIVEKIT_API_SECRET');
const RECORDING_GCP_CREDENTIALS = defineSecret('RECORDING_GCP_CREDENTIALS');

const httpUrl = () => (process.env.LIVEKIT_URL ?? '').replace(/^wss:/, 'https:').replace(/^ws:/, 'http:');
const egress = () => new EgressClient(httpUrl(), LIVEKIT_API_KEY.value(), LIVEKIT_API_SECRET.value());

export const recordClass = onDocumentUpdated(
  { document: 'classes/{id}', region: REGION, secrets: [LIVEKIT_API_KEY, LIVEKIT_API_SECRET, RECORDING_GCP_CREDENTIALS] },
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after || before.status === after.status || after.record === false) return;
    const ref = event.data!.after.ref;
    const id = event.params.id;

    if (after.status === 'live' && !after.egressId) {
      const output = new EncodedFileOutput({
        fileType: EncodedFileType.MP4,
        filepath: `recordings/class-${id}.mp4`,
        output: {
          case: 'gcp',
          value: new GCPUpload({ credentials: RECORDING_GCP_CREDENTIALS.value(), bucket: getStorage().bucket().name }),
        },
      });
      try {
        const info = await egress().startRoomCompositeEgress(`class-${id}`, output, { layout: 'speaker' });
        await ref.update({ egressId: info.egressId, recording: 'recording' });
      } catch (e) {
        logger.error('could not start recording', e);
        await ref.update({ recording: 'failed' });
      }
    }
    if (after.status === 'ended' && after.egressId) {
      try {
        await egress().stopEgress(after.egressId);
      } catch (e) {
        logger.warn('stop recording', e);
      }
    }
  },
);

/** LiveKit webhook: when the recording file is ready, publish it as a lesson. */
export const livekitWebhook = onRequest(
  { region: REGION, secrets: [LIVEKIT_API_KEY, LIVEKIT_API_SECRET] },
  async (req, res) => {
    let event;
    try {
      event = await new WebhookReceiver(LIVEKIT_API_KEY.value(), LIVEKIT_API_SECRET.value())
        .receive(req.rawBody.toString('utf8'), req.get('Authorization') ?? '');
    } catch {
      res.status(401).send('bad signature');
      return;
    }
    res.status(200).send('ok');
    if (event.event !== 'egress_ended' || !event.egressInfo) return;
    const room = event.egressInfo.roomName ?? '';
    if (!room.startsWith('class-')) return;
    const classId = room.slice('class-'.length);
    const db = getFirestore();
    const cls = await db.collection('classes').doc(classId).get();
    if (!cls.exists || cls.get('recordingLessonId')) return;
    const file = event.egressInfo.fileResults?.[0];
    if (!file) {
      await cls.ref.update({ recording: 'failed' });
      return;
    }
    const lessonId = `rec-${classId}`;
    await db.collection('lessons').doc(lessonId).set({
      moduleId: cls.get('moduleId') ?? 'm01-getting-started',
      title: `Class recording: ${cls.get('title')}`,
      durationSec: Math.round(Number(file.duration ?? 0) / 1e9),
      videoPath: `recordings/class-${classId}.mp4`,
      free: false,
      kind: 'full',
      order: 900,
      published: true,
      notes: cls.get('description') ?? '',
      recordedClassId: classId,
      createdAt: FieldValue.serverTimestamp(),
    });
    await cls.ref.update({ recordingLessonId: lessonId, recording: 'ready' });
  },
);
