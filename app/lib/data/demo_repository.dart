import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/services.dart';

import '../features/tests/test_engine.dart';
import 'models.dart';
import 'repository.dart';

/// In-memory backend for the shareable preview (GitHub Pages).
/// Same content as the Firebase seed; nothing is saved between visits.
class DemoRepository extends K53Repository {
  DemoRepository() {
    _ready = _load();
  }

  late final Future<void> _ready;
  final _changes = StreamController<void>.broadcast();
  void _changed() => _changes.add(null);

  Stream<T> _watch<T>(T Function() read) async* {
    await _ready;
    yield read();
    await for (final _ in _changes.stream) {
      yield read();
    }
  }

  static const _demoVideo =
      'https://flutter.github.io/assets-for-api-docs/assets/videos/butterfly.mp4';

  String? _uid;
  AppUser? _user;
  final _modules = <Module>[];
  final _lessons = <Lesson>[];
  final _signs = <RoadSign>[];
  final _questions = <String, Question>{};
  final _progress = <String, ModuleProgress>{};
  final _attempts = <({String kind, DateTime at, TestResult result})>[];
  final _schools = <School>[];
  final _bookings = <Booking>[];
  final _classes = <ClassSession>[];
  final _messages = <String, List<ChatMessage>>{};
  int _ids = 0;
  String _id(String p) => '$p-${++_ids}';

  Future<void> _load() async {
    final data = jsonDecode(await rootBundle.loadString('assets/demo/data.json')) as Map<String, dynamic>;
    for (final m in data['modules'] as List) {
      _modules.add(Module(
        id: m['id'],
        order: m['order'],
        title: m['title'],
        subtitle: m['subtitle'],
        track: Track.values.byName(m['track']),
        section: m['section'] == null ? null : TestSection.values.byName(m['section']),
      ));
    }
    for (final q in data['questions'] as List) {
      _questions[q['id']] = Question(
        id: q['id'],
        section: TestSection.values.byName(q['section']),
        moduleId: q['module'],
        codes: (q['codes'] as List?)?.cast<String>() ?? const ['1', '2', '3'],
        text: q['text'],
        options: (q['options'] as List).cast<String>(),
        answerIndex: q['answer'],
        explanation: q['why'] ?? '',
      );
    }
    for (final s in data['signs'] as List) {
      _signs.add(RoadSign(id: s['id'], category: s['category'], name: s['name'], meaning: s['meaning']));
    }
    _signs.sort((a, b) => a.name.compareTo(b.name));

    // Sample lessons: an intro (free) and a deep dive for each module, plus quick clips.
    for (final m in _modules) {
      _lessons
        ..add(Lesson(
          id: '${m.id}-intro',
          moduleId: m.id,
          title: '${m.title}: the basics',
          durationSec: 300 + m.order * 17,
          videoPath: _demoVideo,
          free: true,
          order: 1,
          notes: '${m.subtitle}.\n\nWatch this first, then take the module quiz. '
              'Sample lesson: the real videos are recorded by the K53 Guru.',
        ))
        ..add(Lesson(
          id: '${m.id}-deep',
          moduleId: m.id,
          title: '${m.title}: step by step',
          durationSec: 540 + m.order * 23,
          videoPath: _demoVideo,
          order: 2,
          notes: 'Full walk-through with examples from real DLTC test questions.',
        ));
    }
    const clips = [
      'Four-way stops: who goes?',
      'The 2-second rule',
      'Yield vs stop',
      'Parallel parking in 60 seconds',
      'The K53 observation routine',
    ];
    for (var i = 0; i < clips.length; i++) {
      _lessons.add(Lesson(
        id: 'clip-$i',
        moduleId: i < 3 ? 'm08-rules' : 'm12-yard',
        title: clips[i],
        durationSec: 45 + i * 10,
        videoPath: _demoVideo,
        free: i < 2,
        kind: LessonKind.clip,
        order: 10 + i,
      ));
    }

    // Sample driving schools (fictional, for the preview only).
    final now = DateTime.now();
    _schools.addAll([
      School(id: 's1', name: 'Sample Driving School', area: 'Soweto', province: 'Gauteng', status: SchoolStatus.approved,
          lat: -26.2485, lng: 27.8540, codes: const ['B', 'C1'], priceFrom: 250, phone: '0000000000',
          about: 'Example listing to show how vetted schools appear.', vettedAt: now, ownerUid: 'school-owner'),
      School(id: 's2', name: 'Example Driving Academy', area: 'Midrand', province: 'Gauteng', status: SchoolStatus.approved,
          lat: -25.9992, lng: 28.1263, codes: const ['A', 'B'], priceFrom: 300,
          about: 'Example listing. Motorbike and car lessons.', vettedAt: now),
      School(id: 's3', name: 'Demo K53 School', area: 'Umlazi', province: 'KwaZulu-Natal', status: SchoolStatus.approved,
          lat: -29.9700, lng: 30.8800, codes: const ['B', 'EB', 'C'], priceFrom: 220,
          about: 'Example listing.', vettedAt: now),
      School(id: 's4', name: 'Pending Example School', area: 'Mthatha', province: 'Eastern Cape', status: SchoolStatus.pending,
          codes: const ['B'], phone: '0000000000', about: 'Waiting for vetting (shows in Creator Studio).'),
    ]);

    // Sample live classes: one live now, upcoming ones, and a past one with a recording.
    DateTime at(int days, int hour) => DateTime(now.year, now.month, now.day + days, hour);
    _classes.addAll([
      ClassSession(id: 'c-live', title: 'Road signs Q&A', description: 'Bring your questions on regulatory and warning signs. We go through the ones people get wrong most.',
          moduleId: 'm02-regulatory', startAt: now.subtract(const Duration(minutes: 12)), durationMin: 60, status: ClassStatus.live, attendees: 37),
      ClassSession(id: 'c-1', title: 'Four-way stops and traffic circles', description: 'Who goes first, and how the test asks about it.',
          moduleId: 'm08-rules', startAt: at(1, 18), durationMin: 60, status: ClassStatus.scheduled),
      ClassSession(id: 'c-2', title: 'Full mock test walkthrough', description: 'We do a 64-question mock together and explain every answer.',
          startAt: at(3, 19), durationMin: 90, status: ClassStatus.scheduled, premiumOnly: true),
      ClassSession(id: 'c-3', title: "Yard test: alley docking and parallel parking", description: "Step-by-step for the driver's test yard.",
          moduleId: 'm12-yard', startAt: at(6, 10), durationMin: 60, status: ClassStatus.scheduled),
      ClassSession(id: 'c-past', title: 'Rules of the road crash course', moduleId: 'm08-rules',
          startAt: at(-2, 18), durationMin: 60, status: ClassStatus.ended, recordingLessonId: 'm08-rules-deep', attendees: 52),
    ]);
    final t = now.subtract(const Duration(minutes: 10));
    _messages['c-live'] = [
      ChatMessage(id: 'm1', uid: 'host', name: 'The K53 Guru', text: 'Sawubona everyone! We start in 2 minutes.', sentAt: t, isHost: true),
      ChatMessage(id: 'm2', uid: 'l1', name: 'Thabo', text: 'Hi Guru, from Soweto!', sentAt: t.add(const Duration(minutes: 1))),
      ChatMessage(id: 'm3', uid: 'l2', name: 'Naledi', text: 'Is a yield sign the same as a stop sign if there are cars?', sentAt: t.add(const Duration(minutes: 3)), isQuestion: true),
      ChatMessage(id: 'm4', uid: 'host', name: 'The K53 Guru', text: 'Great question Naledi, answering it now on video.', sentAt: t.add(const Duration(minutes: 4)), isHost: true),
    ];
  }

  // ---------- Auth ----------

  final _auth = StreamController<String?>.broadcast();

  @override
  Stream<String?> authChanges() async* {
    yield _uid;
    yield* _auth.stream;
  }

  void _signInAs(String name, String? phone) {
    _uid = 'demo-user';
    _user = AppUser(
      uid: _uid!,
      name: name,
      phone: phone,
      role: UserRole.admin, // so the client can also see Creator Studio
    );
    _auth.add(_uid);
    _changed();
  }

  @override
  Future<void> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
    String licenceCode = '2',
  }) async =>
      _signInAs(name, phone);

  @override
  Future<void> signIn(String email, String password) async => _signInAs('Demo learner', null);

  @override
  Future<void> resetPassword(String email) async {}

  @override
  Future<void> signOut() async {
    _uid = null;
    _user = null;
    _auth.add(null);
    _changed();
  }

  // ---------- User ----------

  @override
  Stream<AppUser?> watchUser(String uid) => _watch(() => _user);

  @override
  Future<void> updateUser(String uid, Json fields) async {
    final u = _user;
    if (u == null) return;
    DateTime? date(Object? v) => v is DateTime ? v : (v == null ? null : (v as dynamic).toDate() as DateTime);
    _user = AppUser(
      uid: u.uid,
      name: fields['name'] as String? ?? u.name,
      phone: fields.containsKey('phone') ? fields['phone'] as String? : u.phone,
      licenceCode: fields['licenceCode'] as String? ?? u.licenceCode,
      goalDate: fields.containsKey('goalDate') ? date(fields['goalDate']) : u.goalDate,
      role: u.role,
      premiumUntil: fields.containsKey('premiumUntil') ? date(fields['premiumUntil']) : u.premiumUntil,
      language: fields['language'] as String? ?? u.language,
      schoolId: u.schoolId,
    );
    _changed();
  }

  // ---------- Content ----------

  @override
  Stream<List<Module>> watchModules() => _watch(() => List.of(_modules));

  @override
  Stream<List<Lesson>> watchLessons({String? moduleId}) => _watch(() => _lessons
      .where((l) => l.published && (moduleId == null || l.moduleId == moduleId))
      .toList()
    ..sort((a, b) => a.order.compareTo(b.order)));

  @override
  Stream<List<RoadSign>> watchSigns() => _watch(() => List.of(_signs));

  @override
  Future<List<Question>> loadQuestionPool() async {
    await _ready;
    return _questions.values.toList();
  }

  @override
  Future<TestFormat> loadTestFormat() async => TestFormat.standard;

  @override
  Future<String> videoUrl(String path) async => path;

  // ---------- Progress ----------

  @override
  Stream<Map<String, ModuleProgress>> watchProgress(String uid) => _watch(() => Map.of(_progress));

  @override
  Future<void> markLessonDone(String uid, Lesson lesson) async {
    final p = _progress[lesson.moduleId];
    _progress[lesson.moduleId] = ModuleProgress(
      moduleId: lesson.moduleId,
      lessonsDone: {...?p?.lessonsDone, lesson.id},
      bestQuiz: p?.bestQuiz,
    );
    _changed();
  }

  @override
  Future<void> saveAttempt(String uid, TestResult result, {required String kind, String? moduleId}) async {
    _attempts.add((kind: kind, at: DateTime.now(), result: result));
    if (moduleId != null) {
      final p = _progress[moduleId];
      if (result.ratio > (p?.bestQuiz ?? 0)) {
        _progress[moduleId] =
            ModuleProgress(moduleId: moduleId, lessonsDone: p?.lessonsDone ?? const {}, bestQuiz: result.ratio);
      }
    }
    _changed();
  }

  @override
  Stream<Map<TestSection, double>> watchSectionBest(String uid) => _watch(() {
        final best = <TestSection, double>{};
        for (final a in _attempts) {
          a.result.sections.forEach((s, v) {
            if (v.ratio > (best[s] ?? 0)) best[s] = v.ratio;
          });
        }
        return best;
      });

  @override
  Future<int> mockTestsThisMonth(String uid) async {
    final now = DateTime.now();
    return _attempts.where((a) => a.kind == 'mock' && a.at.year == now.year && a.at.month == now.month).length;
  }

  // ---------- Schools & bookings ----------

  @override
  Stream<List<School>> watchApprovedSchools() =>
      _watch(() => _schools.where((s) => s.status == SchoolStatus.approved).toList());

  @override
  Stream<School?> watchSchool(String id) => _watch(() => _schools.where((s) => s.id == id).firstOrNull);

  @override
  Future<void> requestBooking({
    required School school,
    required AppUser learner,
    required String code,
    DateTime? preferredDate,
    String note = '',
  }) async {
    _bookings.insert(
      0,
      Booking(
        id: _id('b'),
        schoolId: school.id,
        schoolName: school.name,
        learnerUid: learner.uid,
        learnerName: learner.name,
        learnerPhone: learner.phone,
        code: code,
        status: BookingStatus.requested,
        preferredDate: preferredDate,
        note: note,
        createdAt: DateTime.now(),
      ),
    );
    _changed();
  }

  @override
  Stream<List<Booking>> watchMyBookings(String uid) =>
      _watch(() => _bookings.where((b) => b.learnerUid == uid).toList());

  @override
  Stream<List<Booking>> watchSchoolBookings(String ownerUid) {
    final ids = _schools.where((s) => s.ownerUid == ownerUid).map((s) => s.id).toSet();
    return _watch(() => _bookings.where((b) => ids.contains(b.schoolId)).toList());
  }

  @override
  Future<void> setBookingStatus(String bookingId, BookingStatus status) async {
    final i = _bookings.indexWhere((b) => b.id == bookingId);
    if (i < 0) return;
    final b = _bookings[i];
    _bookings[i] = Booking(
      id: b.id,
      schoolId: b.schoolId,
      schoolName: b.schoolName,
      learnerUid: b.learnerUid,
      learnerName: b.learnerName,
      learnerPhone: b.learnerPhone,
      code: b.code,
      status: status,
      preferredDate: b.preferredDate,
      note: b.note,
      createdAt: b.createdAt,
    );
    _changed();
  }

  @override
  Future<void> applySchool({
    required String ownerUid,
    required String name,
    required String area,
    required String province,
    required String phone,
    required List<String> codes,
    int? priceFrom,
    String about = '',
  }) async {
    _schools.add(School(
      id: _id('s'),
      name: name,
      area: area,
      province: province,
      status: SchoolStatus.pending,
      codes: codes,
      priceFrom: priceFrom,
      phone: phone,
      about: about,
      ownerUid: ownerUid,
    ));
    _changed();
  }

  @override
  Stream<School?> watchOwnedSchool(String uid) =>
      _watch(() => _schools.where((s) => s.ownerUid == uid).firstOrNull);

  // ---------- Admin ----------

  @override
  Stream<List<School>> watchSchoolsByStatus(SchoolStatus status) =>
      _watch(() => _schools.where((s) => s.status == status).toList());

  @override
  Future<void> vetSchool(String schoolId, {required bool approve, String reason = ''}) async {
    final i = _schools.indexWhere((s) => s.id == schoolId);
    if (i < 0) return;
    final s = _schools[i];
    _schools[i] = School(
      id: s.id,
      name: s.name,
      area: s.area,
      province: s.province,
      status: approve ? SchoolStatus.approved : SchoolStatus.rejected,
      lat: s.lat,
      lng: s.lng,
      codes: s.codes,
      priceFrom: s.priceFrom,
      phone: s.phone,
      about: s.about,
      vettedAt: DateTime.now(),
      ownerUid: s.ownerUid,
    );
    _changed();
  }

  @override
  Future<Map<String, int>> adminStats() async {
    await _ready;
    final now = DateTime.now();
    return {
      'learners': _user == null ? 0 : 1,
      'subscribers': (_user?.isPremium ?? false) ? 1 : 0,
      'pendingSchools': _schools.where((s) => s.status == SchoolStatus.pending).length,
      'bookingsThisMonth':
          _bookings.where((b) => b.createdAt != null && b.createdAt!.month == now.month).length,
    };
  }

  @override
  UploadTask uploadVideo(File file, String lessonId) =>
      throw UnsupportedError('Uploading is switched off in the preview.');

  @override
  String newLessonId() => _id('lesson');

  @override
  Future<void> saveLesson(String id, Lesson lesson) async {
    _lessons
      ..removeWhere((l) => l.id == id)
      ..add(lesson);
    _changed();
  }

  @override
  Future<void> saveQuestion(Question q, {String? id}) async {
    final key = id ?? _id('q');
    _questions[key] = Question(
      id: key,
      section: q.section,
      moduleId: q.moduleId,
      codes: q.codes,
      text: q.text,
      options: q.options,
      answerIndex: q.answerIndex,
      explanation: q.explanation,
      imageUrl: q.imageUrl,
    );
    _changed();
  }

  @override
  Future<void> deactivateQuestion(String id) async {
    _questions.remove(id);
    _changed();
  }

  // ---------- Live classes ----------

  @override
  Stream<List<ClassSession>> watchClasses() =>
      _watch(() => List.of(_classes)..sort((a, b) => a.startAt.compareTo(b.startAt)));

  @override
  Stream<ClassSession?> watchClass(String id) => _watch(() => _classes.where((c) => c.id == id).firstOrNull);

  @override
  Stream<List<ChatMessage>> watchMessages(String classId) => _watch(() => List.of(_messages[classId] ?? const []));

  @override
  Future<void> sendMessage(String classId, AppUser user, String text, {bool isQuestion = false}) async {
    (_messages[classId] ??= []).add(ChatMessage(
      id: _id('msg'),
      uid: user.uid,
      name: user.name,
      text: text,
      sentAt: DateTime.now(),
      isHost: user.isAdmin,
      isQuestion: isQuestion,
    ));
    _changed();
  }

  @override
  Future<LiveRoomAccess> joinClass(String classId) async {
    final i = _classes.indexWhere((c) => c.id == classId);
    if (i >= 0) _classes[i] = _classes[i].copyWith(attendees: _classes[i].attendees + 1);
    _changed();
    return LiveRoomAccess(url: 'demo', token: 'demo', isHost: _user?.isAdmin ?? false);
  }

  @override
  Future<void> scheduleClass({
    required String title,
    required DateTime startAt,
    required int durationMin,
    String description = '',
    String? moduleId,
    bool premiumOnly = false,
    String hostName = 'The K53 Guru',
  }) async {
    _classes.add(ClassSession(
      id: _id('c'),
      title: title,
      description: description,
      moduleId: moduleId,
      hostName: hostName,
      startAt: startAt,
      durationMin: durationMin,
      status: ClassStatus.scheduled,
      premiumOnly: premiumOnly,
    ));
    _changed();
  }

  @override
  Future<void> setClassStatus(String classId, ClassStatus status) async {
    final i = _classes.indexWhere((c) => c.id == classId);
    if (i >= 0) _classes[i] = _classes[i].copyWith(status: status);
    _changed();
  }

  @override
  Future<void> attachRecording(String classId, String lessonId) async {
    final i = _classes.indexWhere((c) => c.id == classId);
    if (i >= 0) _classes[i] = _classes[i].copyWith(recordingLessonId: lessonId);
    _changed();
  }
}
