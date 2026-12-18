/**
 * Seeds the 14 K53 modules, the test format, business settings, starter
 * questions and starter signs. Safe to re-run (uses fixed ids).
 *
 * Emulators: FIRESTORE_EMULATOR_HOST=localhost:8080 GCLOUD_PROJECT=demo-k53 npm run seed
 * Live:      GOOGLE_APPLICATION_CREDENTIALS=key.json GCLOUD_PROJECT=<project-id> npm run seed
 *
 * The starter questions are a sample. The owner builds the full bank in
 * Creator Studio > Question bank (the real test draws from ~1,200 questions).
 */
import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

initializeApp({ projectId: process.env.GCLOUD_PROJECT ?? process.env.FIREBASE_PROJECT_ID });
const db = getFirestore();

type Section = 'signs' | 'rules' | 'controls';

const modules: Array<{ id: string; title: string; subtitle: string; track: 'learners' | 'drivers'; section?: Section }> = [
  { id: 'm01-getting-started', title: "Getting your learner's", subtitle: 'Codes, ages, documents, booking, test day', track: 'learners', section: 'rules' },
  { id: 'm02-regulatory', title: 'Regulatory signs', subtitle: 'Control, command, prohibition, reservation', track: 'learners', section: 'signs' },
  { id: 'm03-warning', title: 'Warning signs', subtitle: 'Road layout, direction, symbolic, hazard markers', track: 'learners', section: 'signs' },
  { id: 'm04-guidance', title: 'Guidance & information signs', subtitle: 'Direction, location, tourism, freeway', track: 'learners', section: 'signs' },
  { id: 'm05-temporary', title: 'Temporary & roadworks signs', subtitle: 'Yellow signs, detours, flagmen', track: 'learners', section: 'signs' },
  { id: 'm06-markings', title: 'Road markings', subtitle: 'Regulatory, warning and guidance lines', track: 'learners', section: 'signs' },
  { id: 'm07-signals', title: 'Traffic signals', subtitle: 'Lights, pedestrian signals, hand signals', track: 'learners', section: 'signs' },
  { id: 'm08-rules', title: 'Rules of the road', subtitle: 'Speed, following distance, right of way, parking', track: 'learners', section: 'rules' },
  { id: 'm09-controls', title: 'Vehicle controls', subtitle: 'Controls for Code 1, 2 and 3 vehicles', track: 'learners', section: 'controls' },
  { id: 'm10-pretrip', title: 'Pre-trip inspection', subtitle: 'Outside and inside checks, in K53 order', track: 'drivers' },
  { id: 'm11-observation', title: 'Observation & signalling', subtitle: 'Mirrors, blind spots, the K53 routine', track: 'drivers' },
  { id: 'm12-yard', title: 'Yard test', subtitle: 'Alley docking, parallel park, turn in road, incline', track: 'drivers' },
  { id: 'm13-road', title: 'Road test', subtitle: 'Intersections, lane changes, stopping, freeway', track: 'drivers' },
  { id: 'm14-instant-fail', title: 'Instant-fail mistakes', subtitle: 'What ends the test on the spot', track: 'drivers' },
];

type Q = { id: string; module: string; section: Section; codes?: string[]; text: string; options: [string, string, string]; answer: 0 | 1 | 2; why: string; image?: string };

const questions: Q[] = [
  { id: 'q-gs-01', module: 'm01-getting-started', section: 'rules', text: "How long is a learner's licence valid?", options: ['12 months', '24 months', '5 years'], answer: 1, why: "A learner's licence is valid for 24 months and can't be extended. Book your driving test in time." },
  { id: 'q-gs-02', module: 'm01-getting-started', section: 'rules', codes: ['2'], text: "What is the minimum age for a Code 2 learner's licence?", options: ['16', '17', '18'], answer: 1, why: 'You can get a Code 2 (light motor vehicle) learner\'s licence from 17.' },
  { id: 'q-gs-03', module: 'm01-getting-started', section: 'rules', text: "How many questions are in the learner's licence test?", options: ['30', '50', '64'], answer: 2, why: 'The test has 64 questions across signs, rules and vehicle controls.' },

  { id: 'q-reg-01', module: 'm02-regulatory', section: 'signs', text: 'What must you do at a red octagonal STOP sign?', options: ['Slow down and go if clear', 'Stop completely at the line', 'Hoot and proceed'], answer: 1, why: 'Stop completely behind the stop line, even if the road looks clear.', image: 'asset:signs/stop.svg' },
  { id: 'q-reg-02', module: 'm02-regulatory', section: 'signs', text: 'A downward-pointing triangle with a red border means…', options: ['Yield: give way to traffic', 'Warning of a hazard ahead', 'One-way road'], answer: 0, why: 'The yield sign means give way to traffic on the road you are entering. Stop if you must.', image: 'asset:signs/yield.svg' },
  { id: 'q-reg-03', module: 'm02-regulatory', section: 'signs', text: 'A red circle with a white horizontal bar means…', options: ['No parking', 'No entry', 'Road closed for trucks only'], answer: 1, why: 'This is the no-entry sign. You may not drive into that road.', image: 'asset:signs/no-entry.svg' },

  { id: 'q-warn-01', module: 'm03-warning', section: 'signs', text: 'What do triangular signs with a red border do?', options: ['Give orders you must obey', 'Warn you of a hazard ahead', 'Give directions'], answer: 1, why: 'Warning signs are red-bordered triangles. Slow down and be ready.' },
  { id: 'q-warn-02', module: 'm03-warning', section: 'signs', text: 'Black-and-white or red-and-white chevron boards on a bend tell you…', options: ['The road curves sharply', 'A toll plaza is near', 'Parking is allowed'], answer: 0, why: 'Chevron hazard markers show a sharp curve and the direction to steer.', image: 'asset:signs/sharp-curve.svg' },

  { id: 'q-guide-01', module: 'm04-guidance', section: 'signs', text: 'What colour are tourism signs in South Africa?', options: ['Brown', 'Red', 'Yellow'], answer: 0, why: 'Brown signs point to tourist attractions and facilities.', image: 'asset:signs/tourism.svg' },

  { id: 'q-temp-01', module: 'm05-temporary', section: 'signs', text: 'Signs with a yellow background usually mean…', options: ['Temporary conditions such as roadworks', 'Permanent speed limits', 'Private roads'], answer: 0, why: 'Yellow signs show temporary conditions like roadworks and detours.', image: 'asset:signs/roadworks.svg' },

  { id: 'q-mark-01', module: 'm06-markings', section: 'signs', text: 'A solid white line in the middle of the road (no-overtaking line) means…', options: ['You may cross it to overtake when safe', 'You may not cross it', 'It marks a bus lane'], answer: 1, why: 'Do not cross a solid barrier line. Wait until the line is broken.', image: 'asset:signs/barrier-line.svg' },
  { id: 'q-mark-02', module: 'm06-markings', section: 'signs', text: 'A broken white line between lanes means…', options: ['You may change lanes when it is safe', 'You may never change lanes', 'Parking is allowed'], answer: 0, why: 'Broken lane lines can be crossed when it is safe. Use your observation routine.' },

  { id: 'q-sig-01', module: 'm07-signals', section: 'signs', text: 'A traffic light is flashing red. What must you do?', options: ['Treat it as a stop sign', 'Drive through carefully', 'Wait until it turns green'], answer: 0, why: 'A flashing red light means stop completely, then go when it is safe, like a stop sign.', image: 'asset:signs/flashing-red.svg' },
  { id: 'q-sig-02', module: 'm07-signals', section: 'signs', text: 'The traffic lights are out of order. How do you treat the intersection?', options: ['As a four-way stop', 'The main road has right of way', 'Whoever is faster goes first'], answer: 0, why: 'When lights are out, treat the intersection as a four-way stop.' },
  { id: 'q-sig-03', module: 'm07-signals', section: 'signs', text: 'The light turns amber as you approach. You should…', options: ['Speed up to make it', 'Stop, unless it is unsafe to do so', 'Hoot to warn others'], answer: 1, why: 'Amber means stop if you can do so safely.' },

  { id: 'q-rule-01', module: 'm08-rules', section: 'rules', text: 'What is the general speed limit in a built-up (urban) area?', options: ['60 km/h', '80 km/h', '100 km/h'], answer: 0, why: 'Unless a sign says otherwise, it is 60 km/h in urban areas.', image: 'asset:signs/speed-60.svg' },
  { id: 'q-rule-02', module: 'm08-rules', section: 'rules', text: 'What is the general speed limit on a freeway?', options: ['100 km/h', '120 km/h', '140 km/h'], answer: 1, why: 'The general freeway limit is 120 km/h unless signs show otherwise.' },
  { id: 'q-rule-03', module: 'm08-rules', section: 'rules', text: 'At a four-way stop, who goes first?', options: ['The biggest vehicle', 'The vehicle on the right', 'The first vehicle to stop'], answer: 2, why: 'First to stop is first to go.', image: 'asset:signs/four-way-stop.svg' },
  { id: 'q-rule-04', module: 'm08-rules', section: 'rules', text: 'What is the minimum following distance in good conditions?', options: ['1 second', '2 seconds', '5 metres'], answer: 1, why: 'Keep at least a 2-second gap. Increase it in rain, at night or behind trucks.', image: 'asset:diagrams/following-distance.svg' },
  { id: 'q-rule-05', module: 'm08-rules', section: 'rules', text: 'The blood alcohol limit for an ordinary driver is…', options: ['0.05 g per 100 ml', '0.08 g per 100 ml', '0.2 g per 100 ml'], answer: 0, why: 'The limit is 0.05 g per 100 ml of blood (0.02 g for professional drivers). Best: don\'t drink and drive.' },

  { id: 'q-dia-01', module: 'm08-rules', section: 'rules', text: 'Look at the picture. The cars stopped in the order C, then A, then B. Which car may go first?', options: ['Car A', 'Car B', 'Car C'], answer: 2, why: 'At a four-way stop the first vehicle to stop is the first to go: car C.', image: 'asset:diagrams/four-way-stop.svg' },
  { id: 'q-dia-02', module: 'm08-rules', section: 'rules', text: 'Car B wants to enter the traffic circle while car A is already in it. What must car B do?', options: ['Yield to car A', 'Go first because it is on the right', 'Hoot and enter'], answer: 0, why: 'Yield to traffic already in the circle, coming from your right.', image: 'asset:diagrams/traffic-circle.svg' },
  { id: 'q-dia-03', module: 'm08-rules', section: 'rules', text: 'What gap should you keep behind the car in front in good conditions?', options: ['At least 2 seconds', '1 car length', '5 metres'], answer: 0, why: 'Pick a mark the car in front passes and count two seconds before you reach it.', image: 'asset:diagrams/following-distance.svg' },
  { id: 'q-sign-04', module: 'm02-regulatory', section: 'signs', text: 'What does this sign mean?', options: ['No overtaking', 'Two-way traffic ahead', 'Parking for two vehicles'], answer: 0, why: 'You may not overtake while this sign applies.', image: 'asset:signs/no-overtaking.svg' },
  { id: 'q-sign-05', module: 'm03-warning', section: 'signs', text: 'What does this sign warn you about?', options: ['Pedestrians may be crossing ahead', 'A pedestrian-only street', 'A school'], answer: 0, why: 'Slow down and be ready to stop for people crossing.', image: 'asset:signs/pedestrians.svg' },
  { id: 'q-sign-06', module: 'm03-warning', section: 'signs', text: 'What does this sign warn you about?', options: ['A traffic circle ahead', 'A U-turn is allowed', 'Road works'], answer: 0, why: 'Slow down and yield to traffic already in the circle.', image: 'asset:signs/traffic-circle.svg' },
  { id: 'q-ctl-01', module: 'm09-controls', section: 'controls', codes: ['2', '3'], text: 'Which control do you use to change gears smoothly?', options: ['Clutch', 'Handbrake', 'Accelerator'], answer: 0, why: 'Press the clutch to disconnect the engine from the wheels while you change gear.' },
  { id: 'q-ctl-02', module: 'm09-controls', section: 'controls', codes: ['2', '3'], text: 'Which control keeps a parked vehicle from moving?', options: ['Parking brake (handbrake)', 'Clutch', 'Hooter'], answer: 0, why: 'Always apply the parking brake when you stop and park.' },
  { id: 'q-ctl-03', module: 'm09-controls', section: 'controls', codes: ['1'], text: 'On most motorcycles, the front brake is operated by…', options: ['The lever on the right handlebar', 'The left foot pedal', 'The lever on the left handlebar'], answer: 0, why: 'The front brake lever is on the right handlebar; the clutch lever is on the left.' },
];

const signs = [
  { id: 'stop', category: 'regulatory', name: 'Stop', meaning: 'Stop completely behind the line. Go only when it is safe.' },
  { id: 'yield', category: 'regulatory', name: 'Yield', meaning: 'Give way to traffic on the road you are entering. Stop if needed.' },
  { id: 'no-entry', category: 'regulatory', name: 'No entry', meaning: 'You may not drive into this road.' },
  { id: 'four-way-stop', category: 'regulatory', name: 'Four-way stop', meaning: 'All directions stop. First to stop is first to go.' },
  { id: 'no-overtaking', category: 'regulatory', name: 'No overtaking', meaning: 'Do not overtake vehicles for the length of this restriction.' },
  { id: 'speed-60', category: 'regulatory', name: 'Speed limit 60', meaning: 'Do not drive faster than 60 km/h.' },
  { id: 'sharp-curve', category: 'warning', name: 'Sharp curve', meaning: 'The road bends sharply ahead. Slow down before the curve.' },
  { id: 'pedestrians', category: 'warning', name: 'Pedestrians', meaning: 'People may be crossing ahead. Be ready to stop.' },
  { id: 'traffic-circle', category: 'warning', name: 'Traffic circle ahead', meaning: 'Slow down. Yield to traffic already in the circle.' },
  { id: 'tourism', category: 'guidance', name: 'Tourist attraction', meaning: 'Brown signs point to places of interest for tourists.' },
  { id: 'roadworks', category: 'temporary', name: 'Roadworks ahead', meaning: 'Temporary works on the road. Slow down and follow the flagman.' },
  { id: 'barrier-line', category: 'markings', name: 'No-overtaking line', meaning: 'Solid white line. You may not cross it.' },
  { id: 'flashing-red', category: 'signals', name: 'Flashing red light', meaning: 'Treat it as a stop sign: stop, then go when it is safe.' },
];

async function main() {
  const batch = db.batch();
  modules.forEach((m, i) => batch.set(db.collection('modules').doc(m.id), { ...m, order: i + 1 }));
  for (const q of questions) {
    batch.set(db.collection('questions').doc(q.id), {
      moduleId: q.module,
      section: q.section,
      codes: q.codes ?? ['1', '2', '3'],
      text: q.text,
      options: q.options,
      answerIndex: q.answer,
      explanation: q.why,
      imageUrl: q.image ?? null,
      active: true,
    });
  }
  for (const s of signs) {
    batch.set(db.collection('signs').doc(s.id), { ...s, imageUrl: `asset:signs/${s.id}.svg` }, { merge: true });
  }
  batch.set(db.collection('config').doc('testFormat'), {
    minutes: 60,
    signs: { count: 28, passMark: 23 },
    rules: { count: 28, passMark: 22 },
    controls: { count: 8, passMark: 6 },
  });
  // Agree the real numbers with the owner; these are placeholders.
  batch.set(db.collection('config').doc('business'), {
    subscriptionZar: 60,
    listingFeeZar: 0,
    commissionRate: 0.1,
    commissionPerBookingZar: null,
  }, { merge: true });
  await batch.commit();
  process.stdout.write(`Seeded ${modules.length} modules, ${questions.length} questions, ${signs.length} signs.\n`);
}

main().catch((e) => {
  process.stderr.write(`${e}\n`);
  process.exit(1);
});
