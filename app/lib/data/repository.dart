import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../features/tests/test_engine.dart';
import 'models.dart';

/// All Firebase access goes through this class so screens stay simple
/// and the backend can be swapped for emulators in development.
class K53Repository {
  K53Repository({
    FirebaseAuth? auth,
    FirebaseFirestore? db,
    FirebaseStorage? storage,
    FirebaseFunctions? functions,
  })  : _auth = auth,
        _db = db,
        _storage = storage,
        _functions = functions;

  // Resolved lazily so DemoRepository never touches Firebase.
  final FirebaseAuth? _auth;
  final FirebaseFirestore? _db;
  final FirebaseStorage? _storage;
  final FirebaseFunctions? _functions;
  FirebaseAuth get auth => _auth ?? FirebaseAuth.instance;
  FirebaseFirestore get db => _db ?? FirebaseFirestore.instance;
  FirebaseStorage get storage => _storage ?? FirebaseStorage.instance;
  FirebaseFunctions get functions => _functions ?? FirebaseFunctions.instanceFor(region: 'africa-south1');

  CollectionReference<Json> get _users => db.collection('users');
  DocumentReference<Json> _user(String uid) => _users.doc(uid);

  // ---------- Auth ----------

  /// Emits the signed-in user's uid, or null.
  Stream<String?> authChanges() => auth.authStateChanges().map((u) => u?.uid);

  Future<void> signUp({
    required String name,
    required String email,
    required String password,
    String? phone,
    String licenceCode = '2',
  }) async {
    final cred = await auth.createUserWithEmailAndPassword(email: email, password: password);
    await cred.user!.updateDisplayName(name);
    await _user(cred.user!.uid).set({
      'name': name,
      'phone': phone,
      'licenceCode': licenceCode,
      'language': 'en',
      'role': 'learner',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> signIn(String email, String password) =>
      auth.signInWithEmailAndPassword(email: email, password: password);

  /// OAuth web client id of the k53-guru project (public; required by Google sign-in on Android).
  static const googleServerClientId = '701085921112-qve12dc362ecv3464i3frp19kbcqee82.apps.googleusercontent.com';
  static bool _googleReady = false;

  /// Signs in with Google. Returns true for a brand-new account, null if the user cancelled.
  Future<bool?> signInWithGoogle() async {
    final g = GoogleSignIn.instance;
    if (!_googleReady) {
      await g.initialize(serverClientId: googleServerClientId);
      _googleReady = true;
    }
    final GoogleSignInAccount account;
    try {
      account = await g.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
    final cred = await auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: account.authentication.idToken),
    );
    return _ensureProfile(cred);
  }

  /// Sign in with Apple (iPhone). Returns true for a brand-new account, null if cancelled.
  Future<bool?> signInWithApple() async {
    try {
      final cred = await auth.signInWithProvider(AppleAuthProvider()..addScope('email')..addScope('name'));
      return await _ensureProfile(cred);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'canceled' || e.code == 'web-context-canceled') return null;
      rethrow;
    }
  }

  /// Creates the learner profile the first time someone signs in with Google or Apple.
  Future<bool> _ensureProfile(UserCredential cred) async {
    final u = cred.user!;
    final doc = await _user(u.uid).get();
    if (doc.exists) return false;
    await _user(u.uid).set({
      'name': u.displayName ?? (u.email?.split('@').first ?? 'Learner'),
      'phone': u.phoneNumber,
      'licenceCode': '2',
      'language': 'en',
      'role': 'learner',
      'createdAt': FieldValue.serverTimestamp(),
    });
    return true;
  }

  Future<void> resetPassword(String email) => auth.sendPasswordResetEmail(email: email);

  Future<void> signOut() async {
    if (_googleReady) await GoogleSignIn.instance.signOut();
    await auth.signOut();
  }

  // ---------- User ----------

  Stream<AppUser?> watchUser(String uid) =>
      _user(uid).snapshots().map((d) => d.exists ? AppUser.fromDoc(d) : null);

  Future<void> updateUser(String uid, Json fields) => _user(uid).update(fields);

  // ---------- Content ----------

  Stream<List<Module>> watchModules() => db
      .collection('modules')
      .orderBy('order')
      .snapshots()
      .map((s) => s.docs.map(Module.fromDoc).toList());

  Stream<List<Lesson>> watchLessons({String? moduleId}) {
    Query<Json> q = db.collection('lessons').where('published', isEqualTo: true);
    if (moduleId != null) q = q.where('moduleId', isEqualTo: moduleId);
    return q.orderBy('order').snapshots().map((s) => s.docs.map(Lesson.fromDoc).toList());
  }

  Stream<List<RoadSign>> watchSigns() => db
      .collection('signs')
      .orderBy('name')
      .snapshots()
      .map((s) => s.docs.map(RoadSign.fromDoc).toList());

  Future<List<Question>> loadQuestionPool() async {
    final s = await db.collection('questions').where('active', isEqualTo: true).get();
    return s.docs.map(Question.fromDoc).toList();
  }

  Future<TestFormat> loadTestFormat() async {
    final d = await db.collection('config').doc('testFormat').get();
    return TestFormat.fromMap(d.data());
  }

  /// Storage rules only allow premium users (or free lessons) to read videos.
  Future<String> videoUrl(String path) => storage.ref(path).getDownloadURL();

  // ---------- Progress ----------

  Stream<Map<String, ModuleProgress>> watchProgress(String uid) => _user(uid)
      .collection('progress')
      .snapshots()
      .map((s) => {for (final d in s.docs) d.id: ModuleProgress.fromDoc(d)});

  Future<void> markLessonDone(String uid, Lesson lesson) =>
      _user(uid).collection('progress').doc(lesson.moduleId).set({
        'lessonsDone': FieldValue.arrayUnion([lesson.id]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  Future<void> saveAttempt(
    String uid,
    TestResult result, {
    required String kind,
    String? moduleId,
  }) async {
    await _user(uid).collection('attempts').add({
      'kind': kind,
      'moduleId': moduleId,
      'passed': result.passed,
      'correct': result.correct,
      'total': result.total,
      'sections': {
        for (final e in result.sections.entries)
          e.key.name: {'correct': e.value.correct, 'total': e.value.total},
      },
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (moduleId != null) {
      final ref = _user(uid).collection('progress').doc(moduleId);
      await db.runTransaction((tx) async {
        final snap = await tx.get(ref);
        final best = (snap.data()?['bestQuiz'] as num?)?.toDouble() ?? 0;
        if (result.ratio > best) {
          tx.set(ref, {'bestQuiz': result.ratio}, SetOptions(merge: true));
        }
      });
    }
  }

  /// Best ratio per learner's section, from mock tests and topic quizzes.
  Stream<Map<TestSection, double>> watchSectionBest(String uid) => _user(uid)
          .collection('attempts')
          .orderBy('createdAt', descending: true)
          .limit(50)
          .snapshots()
          .map((s) {
        final best = <TestSection, double>{};
        for (final d in s.docs) {
          final sections = d.data()['sections'] as Map<String, dynamic>? ?? {};
          sections.forEach((k, v) {
            final sec = TestSection.values.asNameMap()[k];
            final t = (v['total'] as num).toInt();
            if (sec == null || t == 0) return;
            final r = (v['correct'] as num) / t;
            if (r > (best[sec] ?? 0)) best[sec] = r.toDouble();
          });
        }
        return best;
      });

  /// Free users get a limited number of mock tests per month.
  Future<int> mockTestsThisMonth(String uid) async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month);
    final s = await _user(uid)
        .collection('attempts')
        .where('kind', isEqualTo: 'mock')
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .count()
        .get();
    return s.count ?? 0;
  }

  // ---------- Schools & bookings ----------

  Stream<List<School>> watchApprovedSchools() => db
      .collection('schools')
      .where('status', isEqualTo: 'approved')
      .snapshots()
      .map((s) => s.docs.map(School.fromDoc).toList());

  Stream<School?> watchSchool(String id) => db
      .collection('schools')
      .doc(id)
      .snapshots()
      .map((d) => d.exists ? School.fromDoc(d) : null);

  Future<void> requestBooking({
    required School school,
    required AppUser learner,
    required String code,
    DateTime? preferredDate,
    String note = '',
  }) =>
      db.collection('bookings').add({
        'schoolId': school.id,
        'schoolName': school.name,
        'schoolOwnerUid': school.ownerUid,
        'learnerUid': learner.uid,
        'learnerName': learner.name,
        'learnerPhone': learner.phone,
        'code': code,
        'preferredDate': preferredDate == null ? null : Timestamp.fromDate(preferredDate),
        'note': note,
        'status': 'requested',
        'createdAt': FieldValue.serverTimestamp(),
      });

  Stream<List<Booking>> watchMyBookings(String uid) => db
      .collection('bookings')
      .where('learnerUid', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(Booking.fromDoc).toList());

  /// Filtered by owner uid so Firestore rules can authorise the query.
  Stream<List<Booking>> watchSchoolBookings(String ownerUid) => db
      .collection('bookings')
      .where('schoolOwnerUid', isEqualTo: ownerUid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(Booking.fromDoc).toList());

  Future<void> setBookingStatus(String bookingId, BookingStatus status) =>
      db.collection('bookings').doc(bookingId).update({
        'status': status.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// A driving school applies to be listed. Admin vets it before it shows.
  /// Returns the new school's id so documents can be uploaded for it.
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
    final ref = await db.collection('schools').add({
      'ownerUid': ownerUid,
      'name': name,
      'area': area,
      'province': province,
      'phone': phone,
      'codes': codes,
      'priceFrom': priceFrom,
      'about': about,
      'address': address,
      'lat': lat,
      'lng': lng,
      'docs': <String, String>{},
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> setSchoolDoc(String schoolId, String kind, String url) =>
      db.collection('schools').doc(schoolId).update({'docs.$kind': url});

  Stream<School?> watchOwnedSchool(String uid) => db
      .collection('schools')
      .where('ownerUid', isEqualTo: uid)
      .limit(1)
      .snapshots()
      .map((s) => s.docs.isEmpty ? null : School.fromDoc(s.docs.first));

  // ---------- Admin (Creator Studio) ----------

  Stream<List<School>> watchSchoolsByStatus(SchoolStatus status) => db
      .collection('schools')
      .where('status', isEqualTo: status.name)
      .snapshots()
      .map((s) => s.docs.map(School.fromDoc).toList());

  /// Vetting goes through a Cloud Function so it is logged and the owner's role is set.
  Future<void> vetSchool(String schoolId, {required bool approve, String reason = ''}) =>
      functions.httpsCallable('vetSchool').call({
        'schoolId': schoolId,
        'approve': approve,
        'reason': reason,
      });

  Future<Map<String, int>> adminStats() async {
    final now = Timestamp.now();
    final monthStart = Timestamp.fromDate(DateTime(DateTime.now().year, DateTime.now().month));
    final results = await Future.wait([
      _users.count().get(),
      _users.where('premiumUntil', isGreaterThan: now).count().get(),
      db.collection('schools').where('status', isEqualTo: 'pending').count().get(),
      db.collection('bookings').where('createdAt', isGreaterThanOrEqualTo: monthStart).count().get(),
    ]);
    return {
      'learners': results[0].count ?? 0,
      'subscribers': results[1].count ?? 0,
      'pendingSchools': results[2].count ?? 0,
      'bookingsThisMonth': results[3].count ?? 0,
    };
  }

  /// Uploads a lesson video to Storage, then creates the lesson document.
  /// Listen to the returned task for progress.
  UploadTask uploadVideo(File file, String lessonId) => storage
      .ref('videos/$lessonId.mp4')
      .putFile(file, SettableMetadata(contentType: 'video/mp4'));

  String newLessonId() => db.collection('lessons').doc().id;

  Future<void> saveLesson(String id, Lesson lesson) => db.collection('lessons').doc(id).set({
        ...lesson.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> saveQuestion(Question q, {String? id}) {
    final ref = id == null ? db.collection('questions').doc() : db.collection('questions').doc(id);
    return ref.set(q.toMap());
  }

  Future<void> deactivateQuestion(String id) =>
      db.collection('questions').doc(id).update({'active': false});

  // ---------- Live classes ----------

  Stream<List<ClassSession>> watchClasses() => db
      .collection('classes')
      .orderBy('startAt')
      .snapshots()
      .map((s) => s.docs.map(ClassSession.fromDoc).toList());

  Stream<ClassSession?> watchClass(String id) => db
      .collection('classes')
      .doc(id)
      .snapshots()
      .map((d) => d.exists ? ClassSession.fromDoc(d) : null);

  Stream<List<ChatMessage>> watchMessages(String classId) => db
      .collection('classes')
      .doc(classId)
      .collection('messages')
      .orderBy('sentAt')
      .limitToLast(300)
      .snapshots()
      .map((s) => s.docs.map(ChatMessage.fromDoc).toList());

  Future<void> sendMessage(String classId, AppUser user, String text, {bool isQuestion = false}) =>
      db.collection('classes').doc(classId).collection('messages').add({
        'uid': user.uid,
        'name': user.name,
        'text': text,
        'isHost': user.isAdmin,
        'isQuestion': isQuestion,
        'sentAt': FieldValue.serverTimestamp(),
      });

  /// Records attendance and returns a short-lived token for the video room.
  /// The Cloud Function checks the learner may join (premium classes).
  /// LiveKit Cloud development token server, used by phone test builds until the
  /// liveClassToken function is deployed (it needs the Blaze plan). Not for production.
  static const _devTokenServer = String.fromEnvironment('LIVEKIT_DEV_TOKEN_SERVER');

  /// [room] is the main room (class-<id>) unless joining a breakout room (class-<id>-b<n>).
  Future<LiveRoomAccess> joinClass(String classId, {String? room}) async {
    if (_devTokenServer.isNotEmpty) return _joinWithDevTokenServer(classId, room: room);
    final r = await functions.httpsCallable('liveClassToken').call({'classId': classId, if (room != null) 'room': room});
    final m = Map<String, dynamic>.from(r.data as Map);
    return LiveRoomAccess(url: m['url'] as String, token: m['token'] as String, isHost: m['isHost'] as bool? ?? false);
  }

  /// Same rules as the liveClassToken function, checked in the app for test builds.
  Future<LiveRoomAccess> _joinWithDevTokenServer(String classId, {String? room}) async {
    final me = auth.currentUser;
    if (me == null) throw const ClassJoinException('Please log in again to join the class.');
    final isHost = (await me.getIdTokenResult()).claims?['admin'] == true;
    final cls = await db.collection('classes').doc(classId).get();
    if (!cls.exists) throw const ClassJoinException('This class no longer exists.');
    final user = (await _user(me.uid).get()).data() ?? const {};
    if (!isHost) {
      final status = cls.data()?['status'];
      final startAt = (cls.data()?['startAt'] as Timestamp?)?.toDate() ?? DateTime.now();
      if (status == 'ended') throw const ClassJoinException('This class has ended.');
      if (status != 'live' && DateTime.now().isBefore(startAt.subtract(const Duration(minutes: 10)))) {
        throw const ClassJoinException('The class opens 10 minutes before it starts.');
      }
      final until = (user['premiumUntil'] as Timestamp?)?.toDate();
      final premium = until != null && until.isAfter(DateTime.now());
      if (cls.data()?['premiumOnly'] == true && !premium) {
        throw const ClassJoinException('This class is for premium subscribers.');
      }
    }
    final name = (user['name'] as String?)?.trim().isNotEmpty == true ? user['name'] as String : (me.displayName ?? 'Learner');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(Uri.parse('https://cloud-api.livekit.io/api/v2/sandbox/connection-details'));
      final roomName = room ?? 'class-$classId';
      // Content-Type must be exactly "application/json": with "; charset=utf-8" the token
      // server ignores the body and puts every phone in its own random room.
      final bytes = utf8.encode(jsonEncode({
        'room_name': roomName,
        'participant_name': isHost ? '$name (host)' : name,
        'participant_identity': '${isHost ? 'host' : 'learner'}:${me.uid}:${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}',
      }));
      req.headers
        ..set('X-Sandbox-ID', _devTokenServer)
        ..set(HttpHeaders.contentTypeHeader, 'application/json');
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw ClassJoinException('The class server said no (${res.statusCode}). Try again.');
      final m = jsonDecode(body) as Map<String, dynamic>;
      final token = m['participant_token'] as String;
      if (_tokenRoom(token) != roomName) {
        throw const ClassJoinException('Could not get into the class room. Please try again.');
      }
      return LiveRoomAccess(url: m['server_url'] as String, token: token, isHost: isHost);
    } finally {
      client.close();
    }
  }

  /// The room a LiveKit access token is for (read from its payload).
  static String? _tokenRoom(String jwt) {
    try {
      final part = jwt.split('.')[1];
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(part)))) as Map<String, dynamic>;
      return (payload['video'] as Map?)?['room'] as String?;
    } catch (_) {
      return null;
    }
  }

  Future<void> scheduleClass({
    required String title,
    required DateTime startAt,
    required int durationMin,
    String description = '',
    String? moduleId,
    bool premiumOnly = false,
    String hostName = 'The K53 Guru',
  }) =>
      db.collection('classes').add({
        'title': title,
        'description': description,
        'moduleId': moduleId,
        'hostName': hostName,
        'startAt': Timestamp.fromDate(startAt),
        'durationMin': durationMin,
        'premiumOnly': premiumOnly,
        'status': 'scheduled',
        'attendees': 0,
        'createdAt': FieldValue.serverTimestamp(),
      });

  Future<void> setClassStatus(String classId, ClassStatus status) =>
      db.collection('classes').doc(classId).update({'status': status.name});

  Future<void> attachRecording(String classId, String lessonId) =>
      db.collection('classes').doc(classId).update({'recordingLessonId': lessonId});

  // ---------- Uploads & bulk import ----------

  /// Uploads a picture (question image, sign, school document) and returns its URL.
  Future<String> uploadBytes(String path, Uint8List bytes, String contentType) async {
    final ref = storage.ref(path);
    await ref.putData(bytes, SettableMetadata(contentType: contentType));
    return ref.getDownloadURL();
  }

  /// Saves many questions at once (Firestore batches of up to 500 writes).
  Future<int> importQuestions(List<Question> questions) async {
    for (var i = 0; i < questions.length; i += 450) {
      final batch = db.batch();
      for (final q in questions.skip(i).take(450)) {
        batch.set(db.collection('questions').doc(), q.toMap());
      }
      await batch.commit();
    }
    return questions.length;
  }

  // ---------- Lay-buy (PayFast) ----------

  /// Creates the plan and returns the PayFast checkout page to open.
  Future<String> createLaybyPlan({required School school, required LessonPackage package, required int months}) async {
    final r = await functions.httpsCallable('createLaybyPlan').call({
      'schoolId': school.id,
      'packageId': package.id,
      'months': months,
    });
    return (r.data as Map)['checkoutUrl'] as String;
  }

  Stream<List<LaybyPlan>> watchMyPlans(String uid) => db
      .collection('laybyPlans')
      .where('learnerUid', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(LaybyPlan.fromDoc).toList());

  Stream<List<LaybyPlan>> watchSchoolPlans(String ownerUid) => db
      .collection('laybyPlans')
      .where('schoolOwnerUid', isEqualTo: ownerUid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map(LaybyPlan.fromDoc).toList());

  // ---------- Payouts & announcements (admin) ----------

  Stream<List<Commission>> watchCommissions() => db
      .collection('commissions')
      .orderBy('createdAt', descending: true)
      .limit(500)
      .snapshots()
      .map((q) => q.docs.map(Commission.fromDoc).toList());

  /// Records that the school has been paid its share for these packages.
  Future<void> markPaidOut(List<String> commissionIds) async {
    final batch = db.batch();
    for (final id in commissionIds) {
      batch.update(db.collection('commissions').doc(id), {'status': 'paidOut', 'paidOutAt': FieldValue.serverTimestamp()});
    }
    await batch.commit();
  }

  /// Queues a push notification; the onAnnouncement function sends it to the topic.
  Future<void> sendAnnouncement({required String title, required String body, required String topic, String? route}) =>
      db.collection('announcements').add({
        'title': title,
        'body': body,
        'topic': topic,
        'route': route,
        'createdBy': auth.currentUser?.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });

  // ---------- Classroom (lobby, Q&A, attendance, settings) ----------

  CollectionReference<Json> _cls(String classId, String sub) => db.collection('classes').doc(classId).collection(sub);

  /// Teacher-side class settings: lobby, locked, cohosts, removed, breakouts, slides, spotlight.
  Future<void> updateClass(String classId, Json fields) => db.collection('classes').doc(classId).update(fields);

  Future<void> addToClassList(String classId, String field, String value) =>
      db.collection('classes').doc(classId).update({field: FieldValue.arrayUnion([value])});

  Future<void> removeFromClassList(String classId, String field, String value) =>
      db.collection('classes').doc(classId).update({field: FieldValue.arrayRemove([value])});

  Future<void> knock(String classId, String uid, String name) =>
      _cls(classId, 'lobby').doc(uid).set({'name': name, 'status': 'waiting', 'at': FieldValue.serverTimestamp()});

  Stream<String?> watchMyLobbyStatus(String classId, String uid) =>
      _cls(classId, 'lobby').doc(uid).snapshots().map((d) => d.data()?['status'] as String?);

  Stream<List<LobbyEntry>> watchLobby(String classId) =>
      _cls(classId, 'lobby').snapshots().map((q) => q.docs.map(LobbyEntry.fromDoc).toList());

  Future<void> setLobbyStatus(String classId, String uid, String status) =>
      _cls(classId, 'lobby').doc(uid).update({'status': status});

  Stream<List<ClassQuestion>> watchQuestions(String classId) =>
      _cls(classId, 'questions').snapshots().map((q) => q.docs.map(ClassQuestion.fromDoc).toList());

  Future<void> askQuestion(String classId, String text) {
    final u = auth.currentUser!;
    return _user(u.uid).get().then((d) => _cls(classId, 'questions').add({
          'text': text,
          'by': u.uid,
          'name': (d.data()?['name'] as String?) ?? u.displayName ?? 'Learner',
          'votes': <String>[],
          'answered': false,
          'at': FieldValue.serverTimestamp(),
        }));
  }

  Future<void> voteQuestion(String classId, String questionId, bool up) {
    final uid = auth.currentUser!.uid;
    return _cls(classId, 'questions').doc(questionId).update({
      'votes': up ? FieldValue.arrayUnion([uid]) : FieldValue.arrayRemove([uid]),
    });
  }

  Future<void> markQuestionAnswered(String classId, String questionId, bool answered) =>
      _cls(classId, 'questions').doc(questionId).update({'answered': answered});

  /// Attendance: called when someone joins and when they leave (adds the time spent).
  Future<void> recordAttendance(String classId, String name, {required bool joined, int seconds = 0}) async {
    final uid = auth.currentUser?.uid;
    if (uid == null) return;
    await _cls(classId, 'attendance').doc(uid).set({
      'name': name,
      if (joined) 'joinedAt': FieldValue.serverTimestamp(),
      if (!joined) 'leftAt': FieldValue.serverTimestamp(),
      if (seconds > 0) 'seconds': FieldValue.increment(seconds),
    }, SetOptions(merge: true));
  }

  Stream<List<AttendanceRow>> watchAttendance(String classId) =>
      _cls(classId, 'attendance').snapshots().map((q) => q.docs.map(AttendanceRow.fromDoc).toList());

  /// Uploads a slide picture for a class and adds it to the class's slide deck.
  Future<void> uploadSlide(String classId, Uint8List bytes, String contentType) async {
    final url = await uploadBytes('slides/$classId/${DateTime.now().millisecondsSinceEpoch}', bytes, contentType);
    await addToClassList(classId, 'slides', url);
  }
}
