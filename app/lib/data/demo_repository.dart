import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
  final _plans = <LaybyPlan>[];
  final _commissions = <Commission>[];
  final _lobby = <String, Map<String, LobbyEntry>>{};
  final _qa = <String, List<ClassQuestion>>{};
  final _attendance = <String, Map<String, AttendanceRow>>{};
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
        imageUrl: q['image'] as String?,
      );
    }
    for (final s in data['signs'] as List) {
      _signs.add(RoadSign(
          id: s['id'], category: s['category'], name: s['name'], meaning: s['meaning'], imageUrl: 'asset:signs/${s['id']}.svg'));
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
          about: 'Example listing to show how vetted schools appear.', vettedAt: now, ownerUid: 'school-owner',
          address: 'Vilakazi St, Orlando West', packages: const [
            LessonPackage(id: 'p5', name: '5 lessons', lessons: 5, priceZar: 1250),
            LessonPackage(id: 'p10', name: '10 lessons + test-day car', lessons: 10, priceZar: 2900),
            LessonPackage(id: 'p20', name: 'Full course: 20 lessons + test-day car', lessons: 20, priceZar: 5200),
          ]),
      School(id: 's2', name: 'Example Driving Academy', area: 'Midrand', province: 'Gauteng', status: SchoolStatus.approved,
          lat: -25.9992, lng: 28.1263, codes: const ['A', 'B'], priceFrom: 300,
          about: 'Example listing. Motorbike and car lessons.', vettedAt: now, packages: const [
            LessonPackage(id: 'p5', name: '5 lessons', lessons: 5, priceZar: 1250),
            LessonPackage(id: 'p10', name: '10 lessons + test-day car', lessons: 10, priceZar: 2900),
            LessonPackage(id: 'p20', name: 'Full course: 20 lessons + test-day car', lessons: 20, priceZar: 5200),
          ]),
      School(id: 's3', name: 'Demo K53 School', area: 'Umlazi', province: 'KwaZulu-Natal', status: SchoolStatus.approved,
          lat: -29.9700, lng: 30.8800, codes: const ['B', 'EB', 'C'], priceFrom: 220,
          about: 'Example listing.', vettedAt: now, packages: const [
            LessonPackage(id: 'p5', name: '5 lessons', lessons: 5, priceZar: 1250),
            LessonPackage(id: 'p10', name: '10 lessons + test-day car', lessons: 10, priceZar: 2900),
            LessonPackage(id: 'p20', name: 'Full course: 20 lessons + test-day car', lessons: 20, priceZar: 5200),
          ]),
      School(id: 's4', name: 'Pending Example School', area: 'Mthatha', province: 'Eastern Cape', status: SchoolStatus.pending,
          codes: const ['B'], phone: '0000000000', about: 'Waiting for vetting (shows in Creator Studio).',
          lat: -31.5889, lng: 28.7844, docs: const {'registration': 'demo', 'instructors': 'demo', 'vehicles': 'demo'}),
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

  /// Sign up = a new learner (sees the R50 unlock); log in = the Guru's admin account.
  void _signInAs(String name, String? phone, {bool admin = false}) {
    _uid = admin ? 'demo-guru' : 'demo-user';
    _user = AppUser(
      uid: _uid!,
      name: name,
      phone: phone,
      role: admin ? UserRole.admin : UserRole.learner,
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
  Future<void> signIn(String email, String password) async => _signInAs('The K53 Guru', null, admin: true);

  @override
  Future<bool?> signInWithGoogle() async {
    _signInAs('Google Learner', null);
    return true;
  }

  @override
  Future<bool?> signInWithApple() async {
    _signInAs('Apple Learner', null);
    return true;
  }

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
      fullAccess: fields['fullAccess'] as bool? ?? u.fullAccess,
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
  Future<String> applySchool({
    required String ownerUid,
    required String name,
    required String area,
    required String province,
    required String phone,
    required List<String> codes,
    int? priceFrom,
    String about = '',
    String address = '',
    double? lat,
    double? lng,
  }) async {
    final id = _id('s');
    _schools.add(School(
      id: id,
      name: name,
      area: area,
      province: province,
      status: SchoolStatus.pending,
      codes: codes,
      priceFrom: priceFrom,
      phone: phone,
      about: about,
      ownerUid: ownerUid,
      address: address,
      lat: lat,
      lng: lng,
    ));
    _changed();
    return id;
  }

  @override
  Future<void> setSchoolDoc(String schoolId, String kind, String url) async {
    final i = _schools.indexWhere((s) => s.id == schoolId);
    if (i < 0) return;
    _schools[i] = _copySchool(_schools[i], docs: {..._schools[i].docs, kind: url});
    _changed();
  }

  School _copySchool(School s, {SchoolStatus? status, DateTime? vettedAt, Map<String, String>? docs}) => School(
        id: s.id,
        name: s.name,
        area: s.area,
        province: s.province,
        status: status ?? s.status,
        lat: s.lat,
        lng: s.lng,
        codes: s.codes,
        priceFrom: s.priceFrom,
        phone: s.phone,
        about: s.about,
        vettedAt: vettedAt ?? s.vettedAt,
        ownerUid: s.ownerUid,
        address: s.address,
        packages: s.packages,
        docs: docs ?? s.docs,
      );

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
    _schools[i] = _copySchool(_schools[i],
        status: approve ? SchoolStatus.approved : SchoolStatus.rejected, vettedAt: DateTime.now());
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
  Future<LiveRoomAccess> joinClass(String classId, {String? room}) async {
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

  @override
  Future<String> uploadBytes(String path, Uint8List bytes, String contentType) async =>
      'data:$contentType;base64,${base64Encode(bytes)}';

  @override
  Future<int> importQuestions(List<Question> questions) async {
    for (final q in questions) {
      await saveQuestion(q);
    }
    return questions.length;
  }

  // ---------- Lay-buy (simulated: the first instalment is "paid" at once) ----------

  @override
  Future<String> createLaybyPlan({required School school, required LessonPackage package, required int months}) async {
    final plan = LaybyPlan(
      id: _id('plan'),
      learnerUid: _uid ?? '',
      learnerName: _user?.name ?? '',
      schoolId: school.id,
      schoolName: school.name,
      packageName: package.name,
      totalZar: package.priceZar,
      months: months,
      paidZar: 0,
      status: PlanStatus.active,
      createdAt: DateTime.now(),
    );
    final first = plan.instalmentZar.clamp(0, plan.totalZar);
    _plans.insert(0, plan.copyWith(paidZar: first, status: first >= plan.totalZar ? PlanStatus.paid : PlanStatus.active));
    _changed();
    return 'demo:${plan.id}';
  }

  @override
  Stream<List<LaybyPlan>> watchMyPlans(String uid) => _watch(() => _plans.where((p) => p.learnerUid == uid).toList());

  @override
  Stream<List<LaybyPlan>> watchSchoolPlans(String ownerUid) {
    final ids = _schools.where((s) => s.ownerUid == ownerUid).map((s) => s.id).toSet();
    return _watch(() => _plans.where((p) => ids.contains(p.schoolId)).toList());
  }

  void _seedCommissions() {
    if (_commissions.isNotEmpty) return;
    final now = DateTime.now();
    final rows = [
      ('s1', 'Sample Driving School', 2900, 3, false),
      ('s1', 'Sample Driving School', 1250, 9, false),
      ('s2', 'Example Driving Academy', 5200, 12, false),
      ('s3', 'Demo K53 School', 1250, 40, true),
    ];
    for (final (i, r) in rows.indexed) {
      _commissions.add(Commission(
        id: 'com-$i',
        schoolId: r.$1,
        schoolName: r.$2,
        totalZar: r.$3,
        rate: 0.1,
        amountZar: (r.$3 * 0.1).round(),
        paidOut: r.$5,
        createdAt: now.subtract(Duration(days: r.$4)),
        paidOutAt: r.$5 ? now.subtract(const Duration(days: 30)) : null,
      ));
    }
  }

  @override
  Stream<List<Commission>> watchCommissions() {
    _seedCommissions();
    return _watch(() => List.of(_commissions));
  }

  @override
  Future<void> markPaidOut(List<String> commissionIds) async {
    for (var i = 0; i < _commissions.length; i++) {
      final c = _commissions[i];
      if (commissionIds.contains(c.id)) {
        _commissions[i] = Commission(
          id: c.id, schoolId: c.schoolId, schoolName: c.schoolName, totalZar: c.totalZar, rate: c.rate,
          amountZar: c.amountZar, paidOut: true, createdAt: c.createdAt, paidOutAt: DateTime.now());
      }
    }
    _changed();
  }

  @override
  Future<void> sendAnnouncement({required String title, required String body, required String topic, String? route}) async {}

  // ---------- Classroom (preview) ----------

  void _updateClassLocal(String classId, Json f) {
    final i = _classes.indexWhere((c) => c.id == classId);
    if (i >= 0) _classes[i] = _classes[i].merge(f);
    _changed();
  }

  @override
  Future<void> updateClass(String classId, Json fields) async => _updateClassLocal(classId, fields);

  @override
  Future<void> addToClassList(String classId, String field, String value) async {
    final c = _classes.firstWhere((c) => c.id == classId);
    final list = switch (field) { 'cohosts' => c.cohosts, 'removed' => c.removed, _ => c.slides };
    _updateClassLocal(classId, {field: {...list, value}.toList()});
  }

  @override
  Future<void> removeFromClassList(String classId, String field, String value) async {
    final c = _classes.firstWhere((c) => c.id == classId);
    final list = switch (field) { 'cohosts' => c.cohosts, 'removed' => c.removed, _ => c.slides };
    _updateClassLocal(classId, {field: list.where((v) => v != value).toList()});
  }

  @override
  Future<void> knock(String classId, String uid, String name) async {
    (_lobby[classId] ??= {})[uid] = LobbyEntry(uid: uid, name: name, status: 'admitted', at: DateTime.now());
    _changed();
  }

  @override
  Stream<String?> watchMyLobbyStatus(String classId, String uid) => _watch(() => _lobby[classId]?[uid]?.status);

  @override
  Stream<List<LobbyEntry>> watchLobby(String classId) {
    final l = _lobby[classId] ??= {
      'demo-zodwa': LobbyEntry(uid: 'demo-zodwa', name: 'Zodwa', status: 'waiting', at: DateTime.now()),
      'demo-kagiso': LobbyEntry(uid: 'demo-kagiso', name: 'Kagiso', status: 'waiting', at: DateTime.now()),
    };
    return _watch(() => l.values.toList());
  }

  @override
  Future<void> setLobbyStatus(String classId, String uid, String status) async {
    final e = _lobby[classId]?[uid];
    if (e != null) _lobby[classId]![uid] = LobbyEntry(uid: uid, name: e.name, status: status, at: e.at);
    _changed();
  }

  @override
  Stream<List<ClassQuestion>> watchQuestions(String classId) {
    final l = _qa[classId] ??= [
      ClassQuestion(id: 'q1', text: 'Do I stop at a yield sign if the road is clear?', byUid: 'demo-naledi', byName: 'Naledi',
          votes: const ['a', 'b', 'c'], answered: false, at: DateTime.now()),
      ClassQuestion(id: 'q2', text: 'How far before turning must I signal?', byUid: 'demo-thabo', byName: 'Thabo',
          votes: const ['a'], answered: false, at: DateTime.now()),
    ];
    return _watch(() => List.of(l));
  }

  @override
  Future<void> askQuestion(String classId, String text) async {
    (_qa[classId] ??= []).add(ClassQuestion(
        id: _id('q'), text: text, byUid: _uid ?? 'me', byName: _user?.name ?? 'Me', votes: const [], answered: false, at: DateTime.now()));
    _changed();
  }

  @override
  Future<void> voteQuestion(String classId, String questionId, bool up) async {
    final l = _qa[classId] ?? [];
    final i = l.indexWhere((q) => q.id == questionId);
    if (i < 0) return;
    final q = l[i];
    final me = _uid ?? 'me';
    final votes = up ? {...q.votes, me}.toList() : q.votes.where((v) => v != me).toList();
    l[i] = ClassQuestion(id: q.id, text: q.text, byUid: q.byUid, byName: q.byName, votes: votes, answered: q.answered, at: q.at);
    _changed();
  }

  @override
  Future<void> markQuestionAnswered(String classId, String questionId, bool answered) async {
    final l = _qa[classId] ?? [];
    final i = l.indexWhere((q) => q.id == questionId);
    if (i < 0) return;
    final q = l[i];
    l[i] = ClassQuestion(id: q.id, text: q.text, byUid: q.byUid, byName: q.byName, votes: q.votes, answered: answered, at: q.at);
    _changed();
  }

  @override
  Future<void> recordAttendance(String classId, String name, {required bool joined, int seconds = 0}) async {
    final m = _attendance[classId] ??= {};
    final me = _uid ?? 'me';
    final old = m[me];
    m[me] = AttendanceRow(
      uid: me,
      name: name,
      joinedAt: joined ? DateTime.now() : old?.joinedAt,
      leftAt: joined ? old?.leftAt : DateTime.now(),
      seconds: (old?.seconds ?? 0) + seconds,
    );
    _changed();
  }

  @override
  Stream<List<AttendanceRow>> watchAttendance(String classId) {
    final m = _attendance[classId] ??= {};
    if (m.length < 3) {
      final now = DateTime.now();
      m['demo-thabo'] = AttendanceRow(uid: 'demo-thabo', name: 'Thabo', joinedAt: now.subtract(const Duration(minutes: 52)), leftAt: now, seconds: 3100);
      m['demo-naledi'] = AttendanceRow(uid: 'demo-naledi', name: 'Naledi', joinedAt: now.subtract(const Duration(minutes: 40)), leftAt: now, seconds: 2400);
    }
    return _watch(() => m.values.toList());
  }

  @override
  Future<void> uploadSlide(String classId, Uint8List bytes, String contentType) async {
    await addToClassList(classId, 'slides', 'data:$contentType;base64,${base64Encode(bytes)}');
  }
}
