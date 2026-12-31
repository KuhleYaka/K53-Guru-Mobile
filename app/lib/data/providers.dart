import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/tests/test_engine.dart';
import '../services/downloads.dart';
import 'models.dart';
import 'demo_repository.dart';
import 'repository.dart';

/// Build with --dart-define=DEMO_MODE=true for a self-contained preview
/// (no Firebase needed), e.g. the GitHub Pages link shared with the client.
const demoMode = bool.fromEnvironment('DEMO_MODE');

final repoProvider = Provider<K53Repository>((_) => demoMode ? DemoRepository() : K53Repository());

/// Signed-in user id, or null.
final authProvider = StreamProvider<String?>((ref) => ref.watch(repoProvider).authChanges());

final currentUserProvider = StreamProvider<AppUser?>((ref) {
  final uid = ref.watch(authProvider).valueOrNull;
  if (uid == null) return Stream.value(null);
  return ref.watch(repoProvider).watchUser(uid);
});

final isPremiumProvider = Provider<bool>(
  (ref) => ref.watch(currentUserProvider).valueOrNull?.isPremium ?? false,
);

final modulesProvider = StreamProvider<List<Module>>((ref) => ref.watch(repoProvider).watchModules());

final moduleProvider = Provider.family<Module?, String>((ref, id) {
  final list = ref.watch(modulesProvider).valueOrNull ?? const [];
  for (final m in list) {
    if (m.id == id) return m;
  }
  return null;
});

final lessonsProvider = StreamProvider.family<List<Lesson>, String?>(
  (ref, moduleId) => ref.watch(repoProvider).watchLessons(moduleId: moduleId),
);

final signsProvider = StreamProvider<List<RoadSign>>((ref) => ref.watch(repoProvider).watchSigns());

/// The whole question bank, loaded once per session and kept in memory.
final questionPoolProvider = FutureProvider<List<Question>>((ref) {
  ref.keepAlive();
  return ref.watch(repoProvider).loadQuestionPool();
});

final testFormatProvider = FutureProvider<TestFormat>((ref) {
  ref.keepAlive();
  return ref.watch(repoProvider).loadTestFormat();
});

final progressProvider = StreamProvider<Map<String, ModuleProgress>>((ref) {
  final uid = ref.watch(authProvider).valueOrNull;
  if (uid == null) return Stream.value(const {});
  return ref.watch(repoProvider).watchProgress(uid);
});

final sectionBestProvider = StreamProvider<Map<TestSection, double>>((ref) {
  final uid = ref.watch(authProvider).valueOrNull;
  if (uid == null) return Stream.value(const {});
  return ref.watch(repoProvider).watchSectionBest(uid);
});

final schoolsProvider =
    StreamProvider<List<School>>((ref) => ref.watch(repoProvider).watchApprovedSchools());

final schoolProvider = StreamProvider.family<School?, String>(
  (ref, id) => ref.watch(repoProvider).watchSchool(id),
);

final myBookingsProvider = StreamProvider<List<Booking>>((ref) {
  final uid = ref.watch(authProvider).valueOrNull;
  if (uid == null) return Stream.value(const []);
  return ref.watch(repoProvider).watchMyBookings(uid);
});

/// Free plan limit, from the business plan. Subscribers are unlimited.
const freeMockTestsPerMonth = 3;

final classesProvider = StreamProvider<List<ClassSession>>((ref) => ref.watch(repoProvider).watchClasses());

final classProvider = StreamProvider.family<ClassSession?, String>(
  (ref, id) => ref.watch(repoProvider).watchClass(id),
);

final messagesProvider = StreamProvider.family<List<ChatMessage>, String>(
  (ref, id) => ref.watch(repoProvider).watchMessages(id),
);

final myPlansProvider = StreamProvider<List<LaybyPlan>>((ref) {
  final uid = ref.watch(authProvider).valueOrNull;
  if (uid == null) return Stream.value(const []);
  return ref.watch(repoProvider).watchMyPlans(uid);
});

/// Lessons saved on this phone for offline watching.
final downloadsProvider = FutureProvider<List<DownloadedLesson>>((ref) => Downloads.list());
