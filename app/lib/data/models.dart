import 'package:cloud_firestore/cloud_firestore.dart';

typedef Json = Map<String, dynamic>;

DateTime? _date(Object? v) => v is Timestamp ? v.toDate() : null;
List<String> _strings(Object? v) => (v as List?)?.cast<String>() ?? const [];

enum UserRole { learner, admin, school }

enum Track { learners, drivers }

/// The three sections of the computerised learner's licence test.
enum TestSection { signs, rules, controls }

extension TestSectionLabel on TestSection {
  String get label => switch (this) {
        TestSection.signs => 'Road signs & markings',
        TestSection.rules => 'Rules of the road',
        TestSection.controls => 'Vehicle controls',
      };
}

class AppUser {
  const AppUser({
    required this.uid,
    required this.name,
    this.phone,
    this.licenceCode = '2',
    this.goalDate,
    this.role = UserRole.learner,
    this.premiumUntil,
    this.language = 'en',
    this.schoolId,
    this.fullAccess = false,
  });

  final String uid;
  final String name;
  final String? phone;

  /// Learner's code: '1' motorcycle, '2' light vehicle, '3' heavy vehicle.
  final String licenceCode;
  final DateTime? goalDate;
  final UserRole role;

  /// Set by the RevenueCat webhook (Cloud Function). Clients cannot write it.
  final DateTime? premiumUntil;
  final String language;

  /// For role == school: the school this account manages.
  final String? schoolId;

  /// Paid the R50 once-off unlock (set by the RevenueCat webhook).
  final bool fullAccess;

  /// May use the app beyond the welcome screens.
  bool get hasAccess => fullAccess || isPremium || role != UserRole.learner;

  bool get isPremium => premiumUntil != null && premiumUntil!.isAfter(DateTime.now());
  bool get isAdmin => role == UserRole.admin;

  factory AppUser.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data() ?? const {};
    return AppUser(
      uid: d.id,
      name: m['name'] as String? ?? '',
      phone: m['phone'] as String?,
      licenceCode: m['licenceCode'] as String? ?? '2',
      goalDate: _date(m['goalDate']),
      role: UserRole.values.asNameMap()[m['role']] ?? UserRole.learner,
      premiumUntil: _date(m['premiumUntil']),
      language: m['language'] as String? ?? 'en',
      schoolId: m['schoolId'] as String?,
      fullAccess: m['fullAccess'] as bool? ?? false,
    );
  }

  /// Only the fields a learner may edit (see firestore.rules).
  Json toEditableMap() => {
        'name': name,
        'phone': phone,
        'licenceCode': licenceCode,
        'goalDate': goalDate == null ? null : Timestamp.fromDate(goalDate!),
        'language': language,
      };
}

class Module {
  const Module({
    required this.id,
    required this.order,
    required this.title,
    required this.subtitle,
    required this.track,
    this.section,
  });

  final String id;
  final int order;
  final String title;
  final String subtitle;
  final Track track;

  /// Which learner's test section this module's quiz feeds (null for driver's modules).
  final TestSection? section;

  factory Module.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return Module(
      id: d.id,
      order: (m['order'] as num).toInt(),
      title: m['title'] as String,
      subtitle: m['subtitle'] as String? ?? '',
      track: Track.values.asNameMap()[m['track']] ?? Track.learners,
      section: TestSection.values.asNameMap()[m['section']],
    );
  }
}

enum LessonKind { full, clip }

class Lesson {
  const Lesson({
    required this.id,
    required this.moduleId,
    required this.title,
    required this.durationSec,
    required this.videoPath,
    this.thumbUrl,
    this.free = false,
    this.kind = LessonKind.full,
    this.order = 0,
    this.published = true,
    this.notes = '',
  });

  final String id;
  final String moduleId;
  final String title;
  final int durationSec;

  /// Firebase Storage path, e.g. `videos/{lessonId}.mp4`.
  final String videoPath;
  final String? thumbUrl;
  final bool free;
  final LessonKind kind;
  final int order;
  final bool published;
  final String notes;

  String get duration =>
      '${durationSec ~/ 60}:${(durationSec % 60).toString().padLeft(2, '0')}';

  factory Lesson.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return Lesson(
      id: d.id,
      moduleId: m['moduleId'] as String,
      title: m['title'] as String,
      durationSec: (m['durationSec'] as num?)?.toInt() ?? 0,
      videoPath: m['videoPath'] as String? ?? '',
      thumbUrl: m['thumbUrl'] as String?,
      free: m['free'] as bool? ?? false,
      kind: LessonKind.values.asNameMap()[m['kind']] ?? LessonKind.full,
      order: (m['order'] as num?)?.toInt() ?? 0,
      published: m['published'] as bool? ?? true,
      notes: m['notes'] as String? ?? '',
    );
  }

  Json toMap() => {
        'moduleId': moduleId,
        'title': title,
        'durationSec': durationSec,
        'videoPath': videoPath,
        'thumbUrl': thumbUrl,
        'free': free,
        'kind': kind.name,
        'order': order,
        'published': published,
        'notes': notes,
      };
}

class RoadSign {
  const RoadSign({
    required this.id,
    required this.category,
    required this.name,
    required this.meaning,
    this.imageUrl,
  });

  final String id;

  /// regulatory | warning | guidance | information | temporary | markings | signals
  final String category;
  final String name;
  final String meaning;
  final String? imageUrl;

  factory RoadSign.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return RoadSign(
      id: d.id,
      category: m['category'] as String,
      name: m['name'] as String,
      meaning: m['meaning'] as String? ?? '',
      imageUrl: m['imageUrl'] as String?,
    );
  }
}

class Question {
  const Question({
    required this.id,
    required this.section,
    required this.moduleId,
    required this.codes,
    required this.text,
    required this.options,
    required this.answerIndex,
    this.explanation = '',
    this.imageUrl,
  });

  final String id;
  final TestSection section;
  final String moduleId;

  /// Learner's codes this question applies to ('1', '2', '3').
  final List<String> codes;
  final String text;
  final List<String> options;
  final int answerIndex;
  final String explanation;
  final String? imageUrl;

  factory Question.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return Question(
      id: d.id,
      section: TestSection.values.byName(m['section'] as String),
      moduleId: m['moduleId'] as String,
      codes: _strings(m['codes']),
      text: m['text'] as String,
      options: _strings(m['options']),
      answerIndex: (m['answerIndex'] as num).toInt(),
      explanation: m['explanation'] as String? ?? '',
      imageUrl: m['imageUrl'] as String?,
    );
  }

  Json toMap() => {
        'section': section.name,
        'moduleId': moduleId,
        'codes': codes,
        'text': text,
        'options': options,
        'answerIndex': answerIndex,
        'explanation': explanation,
        'imageUrl': imageUrl,
        'active': true,
      };
}

class ModuleProgress {
  const ModuleProgress({required this.moduleId, this.lessonsDone = const {}, this.bestQuiz});

  final String moduleId;
  final Set<String> lessonsDone;

  /// Best quiz score, 0..1.
  final double? bestQuiz;

  factory ModuleProgress.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data() ?? const {};
    return ModuleProgress(
      moduleId: d.id,
      lessonsDone: _strings(m['lessonsDone']).toSet(),
      bestQuiz: (m['bestQuiz'] as num?)?.toDouble(),
    );
  }
}

enum SchoolStatus { pending, approved, rejected, suspended }

class School {
  const School({
    required this.id,
    required this.name,
    required this.area,
    required this.province,
    required this.status,
    this.lat,
    this.lng,
    this.codes = const [],
    this.priceFrom,
    this.phone,
    this.about = '',
    this.vettedAt,
    this.ownerUid,
    this.address = '',
    this.packages = const [],
    this.docs = const {},
  });

  final String id;
  final String name;
  final String area;
  final String province;
  final SchoolStatus status;
  final double? lat;
  final double? lng;
  final List<String> codes;
  final int? priceFrom;
  final String? phone;
  final String about;
  final DateTime? vettedAt;
  final String? ownerUid;
  final String address;

  /// Lesson packages learners can buy, in full or on lay-buy.
  final List<LessonPackage> packages;

  /// Application documents: kind (registration, instructors, vehicles) -> file URL.
  final Map<String, String> docs;

  factory School.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return School(
      id: d.id,
      name: m['name'] as String,
      area: m['area'] as String? ?? '',
      province: m['province'] as String? ?? '',
      status: SchoolStatus.values.asNameMap()[m['status']] ?? SchoolStatus.pending,
      lat: (m['lat'] as num?)?.toDouble(),
      lng: (m['lng'] as num?)?.toDouble(),
      codes: _strings(m['codes']),
      priceFrom: (m['priceFrom'] as num?)?.toInt(),
      phone: m['phone'] as String?,
      about: m['about'] as String? ?? '',
      vettedAt: _date(m['vettedAt']),
      ownerUid: m['ownerUid'] as String?,
      address: m['address'] as String? ?? '',
      packages: [
        for (final p in (m['packages'] as List? ?? const []))
          LessonPackage.fromMap(Map<String, dynamic>.from(p as Map)),
      ],
      docs: Map<String, String>.from(m['docs'] as Map? ?? const {}),
    );
  }
}

class LessonPackage {
  const LessonPackage({required this.id, required this.name, required this.lessons, required this.priceZar});
  final String id;
  final String name;
  final int lessons;
  final int priceZar;

  factory LessonPackage.fromMap(Map<String, dynamic> m) => LessonPackage(
        id: m['id'] as String,
        name: m['name'] as String,
        lessons: (m['lessons'] as num).toInt(),
        priceZar: (m['priceZar'] as num).toInt(),
      );
}

enum PlanStatus { pending, active, paid, cancelled }

/// Lay-buy: a lesson package paid off in monthly instalments.
class LaybyPlan {
  const LaybyPlan({
    required this.id,
    required this.learnerUid,
    required this.learnerName,
    required this.schoolId,
    required this.schoolName,
    required this.packageName,
    required this.totalZar,
    required this.months,
    required this.paidZar,
    required this.status,
    this.createdAt,
  });

  final String id;
  final String learnerUid;
  final String learnerName;
  final String schoolId;
  final String schoolName;
  final String packageName;
  final int totalZar;
  final int months;
  final int paidZar;
  final PlanStatus status;
  final DateTime? createdAt;

  int get instalmentZar => (totalZar / months).ceil();
  int get remainingZar => (totalZar - paidZar).clamp(0, totalZar);
  double get progress => totalZar == 0 ? 0 : paidZar / totalZar;

  factory LaybyPlan.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return LaybyPlan(
      id: d.id,
      learnerUid: m['learnerUid'] as String,
      learnerName: m['learnerName'] as String? ?? '',
      schoolId: m['schoolId'] as String,
      schoolName: m['schoolName'] as String? ?? '',
      packageName: m['packageName'] as String? ?? '',
      totalZar: (m['totalZar'] as num).toInt(),
      months: (m['months'] as num).toInt(),
      paidZar: (m['paidZar'] as num?)?.toInt() ?? 0,
      status: PlanStatus.values.asNameMap()[m['status']] ?? PlanStatus.pending,
      createdAt: _date(m['createdAt']),
    );
  }

  LaybyPlan copyWith({int? paidZar, PlanStatus? status}) => LaybyPlan(
        id: id,
        learnerUid: learnerUid,
        learnerName: learnerName,
        schoolId: schoolId,
        schoolName: schoolName,
        packageName: packageName,
        totalZar: totalZar,
        months: months,
        paidZar: paidZar ?? this.paidZar,
        status: status ?? this.status,
        createdAt: createdAt,
      );
}

enum BookingStatus { requested, accepted, declined, completed, cancelled }

class Booking {
  const Booking({
    required this.id,
    required this.schoolId,
    required this.schoolName,
    required this.learnerUid,
    required this.learnerName,
    required this.code,
    required this.status,
    this.learnerPhone,
    this.preferredDate,
    this.note = '',
    this.createdAt,
  });

  final String id;
  final String schoolId;
  final String schoolName;
  final String learnerUid;
  final String learnerName;
  final String? learnerPhone;
  final String code;
  final BookingStatus status;
  final DateTime? preferredDate;
  final String note;
  final DateTime? createdAt;

  factory Booking.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return Booking(
      id: d.id,
      schoolId: m['schoolId'] as String,
      schoolName: m['schoolName'] as String? ?? '',
      learnerUid: m['learnerUid'] as String,
      learnerName: m['learnerName'] as String? ?? '',
      learnerPhone: m['learnerPhone'] as String?,
      code: m['code'] as String? ?? '',
      status: BookingStatus.values.asNameMap()[m['status']] ?? BookingStatus.requested,
      preferredDate: _date(m['preferredDate']),
      note: m['note'] as String? ?? '',
      createdAt: _date(m['createdAt']),
    );
  }
}

// ---------- Live classes (Teams-like) ----------

enum ClassStatus { scheduled, live, ended }

class ClassSession {
  const ClassSession({
    required this.id,
    required this.title,
    required this.startAt,
    required this.durationMin,
    required this.status,
    this.description = '',
    this.moduleId,
    this.hostName = 'The K53 Guru',
    this.premiumOnly = false,
    this.recordingLessonId,
    this.attendees = 0,
    this.lobby = false,
    this.locked = false,
    this.cohosts = const [],
    this.removed = const [],
    this.breakoutsOpen = false,
    this.breakoutCount = 0,
    this.breakoutAssign = const {},
    this.slides = const [],
  });

  final String id;
  final String title;
  final String description;
  final String? moduleId;
  final String hostName;

  /// Waiting room: learners wait until the Guru (or a co-host) lets them in.
  final bool lobby;

  /// No new learners can join.
  final bool locked;

  /// Learner uids who help run the class.
  final List<String> cohosts;

  /// Learner uids who were removed and may not rejoin.
  final List<String> removed;

  /// Breakout rooms: when open, learners move to room class-<id>-b<n>.
  final bool breakoutsOpen;
  final int breakoutCount;
  final Map<String, int> breakoutAssign;

  /// Slide images the Guru uploaded for this class.
  final List<String> slides;
  final DateTime startAt;
  final int durationMin;
  final ClassStatus status;
  final bool premiumOnly;

  /// Lesson in the video library that holds this class's recording.
  final String? recordingLessonId;
  final int attendees;

  DateTime get endAt => startAt.add(Duration(minutes: durationMin));
  bool get isLive => status == ClassStatus.live;

  /// Learners may open the room 10 minutes early.
  bool get canJoin => isLive || (status == ClassStatus.scheduled && DateTime.now().isAfter(startAt.subtract(const Duration(minutes: 10))));

  factory ClassSession.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return ClassSession(
      id: d.id,
      title: m['title'] as String,
      description: m['description'] as String? ?? '',
      moduleId: m['moduleId'] as String?,
      hostName: m['hostName'] as String? ?? 'The K53 Guru',
      startAt: _date(m['startAt']) ?? DateTime.now(),
      durationMin: (m['durationMin'] as num?)?.toInt() ?? 60,
      status: ClassStatus.values.asNameMap()[m['status']] ?? ClassStatus.scheduled,
      premiumOnly: m['premiumOnly'] as bool? ?? false,
      recordingLessonId: m['recordingLessonId'] as String?,
      attendees: (m['attendees'] as num?)?.toInt() ?? 0,
      lobby: m['lobby'] as bool? ?? false,
      locked: m['locked'] as bool? ?? false,
      cohosts: _strings(m['cohosts']),
      removed: _strings(m['removed']),
      breakoutsOpen: (m['breakouts'] as Map?)?['open'] == true,
      breakoutCount: ((m['breakouts'] as Map?)?['count'] as num?)?.toInt() ?? 0,
      breakoutAssign: {
        for (final e in (((m['breakouts'] as Map?)?['assign'] as Map?) ?? const {}).entries)
          '${e.key}': (e.value as num).toInt(),
      },
      slides: _strings(m['slides']),
    );
  }

  /// Applies a partial update (as written to Firestore) - used by the preview build.
  ClassSession merge(Json f) => ClassSession(
        id: id,
        title: title,
        description: description,
        moduleId: moduleId,
        hostName: hostName,
        startAt: startAt,
        durationMin: durationMin,
        status: status,
        premiumOnly: premiumOnly,
        recordingLessonId: recordingLessonId,
        attendees: attendees,
        lobby: f['lobby'] as bool? ?? lobby,
        locked: f['locked'] as bool? ?? locked,
        cohosts: f.containsKey('cohosts') ? List<String>.from(f['cohosts'] as List) : cohosts,
        removed: f.containsKey('removed') ? List<String>.from(f['removed'] as List) : removed,
        breakoutsOpen: f.containsKey('breakouts') ? (f['breakouts'] as Map)['open'] == true : breakoutsOpen,
        breakoutCount: f.containsKey('breakouts') ? ((f['breakouts'] as Map)['count'] as num? ?? 0).toInt() : breakoutCount,
        breakoutAssign: f.containsKey('breakouts')
            ? Map<String, int>.from((f['breakouts'] as Map)['assign'] as Map? ?? const {})
            : breakoutAssign,
        slides: f.containsKey('slides') ? List<String>.from(f['slides'] as List) : slides,
      );

  ClassSession copyWith({ClassStatus? status, String? recordingLessonId, int? attendees}) => ClassSession(
        id: id,
        title: title,
        description: description,
        moduleId: moduleId,
        hostName: hostName,
        startAt: startAt,
        durationMin: durationMin,
        status: status ?? this.status,
        premiumOnly: premiumOnly,
        recordingLessonId: recordingLessonId ?? this.recordingLessonId,
        attendees: attendees ?? this.attendees,
        lobby: lobby,
        locked: locked,
        cohosts: cohosts,
        removed: removed,
        breakoutsOpen: breakoutsOpen,
        breakoutCount: breakoutCount,
        breakoutAssign: breakoutAssign,
        slides: slides,
      );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.uid,
    required this.name,
    required this.text,
    required this.sentAt,
    this.isHost = false,
    this.isQuestion = false,
  });

  final String id;
  final String uid;
  final String name;
  final String text;
  final DateTime sentAt;
  final bool isHost;

  /// Marked as a question for the Guru (shown highlighted, like Teams Q&A).
  final bool isQuestion;

  factory ChatMessage.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data()!;
    return ChatMessage(
      id: d.id,
      uid: m['uid'] as String,
      name: m['name'] as String? ?? '',
      text: m['text'] as String? ?? '',
      sentAt: _date(m['sentAt']) ?? DateTime.now(),
      isHost: m['isHost'] as bool? ?? false,
      isQuestion: m['isQuestion'] as bool? ?? false,
    );
  }
}

/// Where and how to connect to a live class room.
/// A reason a learner can't join a class (shown as-is).
class ClassJoinException implements Exception {
  const ClassJoinException(this.message);
  final String message;
  @override
  String toString() => message;
}

class LiveRoomAccess {
  const LiveRoomAccess({required this.url, required this.token, required this.isHost});
  final String url;
  final String token;
  final bool isHost;
}

/// One completed lesson package: what the learner paid, the Guru's commission
/// and what is owed to the school. Written by the PayFast function.
class Commission {
  const Commission({
    required this.id,
    required this.schoolId,
    required this.schoolName,
    required this.totalZar,
    required this.rate,
    required this.amountZar,
    required this.paidOut,
    this.createdAt,
    this.paidOutAt,
  });

  final String id;
  final String schoolId;
  final String schoolName;
  final int totalZar;
  final double rate;
  final int amountZar;
  final bool paidOut;
  final DateTime? createdAt;
  final DateTime? paidOutAt;

  /// What the school still has to receive for this package.
  int get schoolShareZar => totalZar - amountZar;

  factory Commission.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data() ?? const {};
    return Commission(
      id: d.id,
      schoolId: m['schoolId'] as String? ?? '',
      schoolName: m['schoolName'] as String? ?? '',
      totalZar: (m['totalZar'] as num?)?.toInt() ?? 0,
      rate: (m['rate'] as num?)?.toDouble() ?? 0,
      amountZar: (m['amountZar'] as num?)?.toInt() ?? 0,
      paidOut: m['status'] == 'paidOut',
      createdAt: _date(m['createdAt']),
      paidOutAt: _date(m['paidOutAt']),
    );
  }
}

/// Someone in a class's waiting room.
class LobbyEntry {
  const LobbyEntry({required this.uid, required this.name, required this.status, this.at});
  final String uid;
  final String name;
  final String status; // waiting | admitted | denied
  final DateTime? at;

  factory LobbyEntry.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data() ?? const {};
    return LobbyEntry(uid: d.id, name: m['name'] as String? ?? 'Learner', status: m['status'] as String? ?? 'waiting', at: _date(m['at']));
  }
}

/// A question in a class's Q&A panel (learners upvote; the Guru marks it answered).
class ClassQuestion {
  const ClassQuestion({
    required this.id,
    required this.text,
    required this.byUid,
    required this.byName,
    required this.votes,
    required this.answered,
    this.at,
  });
  final String id;
  final String text;
  final String byUid;
  final String byName;
  final List<String> votes;
  final bool answered;
  final DateTime? at;

  factory ClassQuestion.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data() ?? const {};
    return ClassQuestion(
      id: d.id,
      text: m['text'] as String? ?? '',
      byUid: m['by'] as String? ?? '',
      byName: m['name'] as String? ?? 'Learner',
      votes: _strings(m['votes']),
      answered: m['answered'] as bool? ?? false,
      at: _date(m['at']),
    );
  }
}

/// One person's attendance in a class.
class AttendanceRow {
  const AttendanceRow({required this.uid, required this.name, this.joinedAt, this.leftAt, this.seconds = 0});
  final String uid;
  final String name;
  final DateTime? joinedAt;
  final DateTime? leftAt;
  final int seconds;

  factory AttendanceRow.fromDoc(DocumentSnapshot<Json> d) {
    final m = d.data() ?? const {};
    return AttendanceRow(
      uid: d.id,
      name: m['name'] as String? ?? '',
      joinedAt: _date(m['joinedAt']),
      leftAt: _date(m['leftAt']),
      seconds: (m['seconds'] as num?)?.toInt() ?? 0,
    );
  }
}
