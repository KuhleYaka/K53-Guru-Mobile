import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/models.dart';
import '../data/providers.dart';
import '../features/admin/admin_screens.dart';
import '../features/admin/payouts_screens.dart';
import '../features/classes/class_panels.dart' show AttendanceScreen;
import '../features/classes/classes_screens.dart';
import '../features/classes/live_room_screen.dart';
import '../features/home/home_screen.dart';
import '../features/learn/learn_screens.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/onboarding/onboarding_screens.dart';
import '../features/profile/profile_screens.dart';
import '../features/school_mode/school_mode_screen.dart';
import '../features/schools/schools_screens.dart';
import '../features/signs/signs_screen.dart';
import '../features/subscribe/subscribe_screen.dart';
import '../features/tests/drivers_test_screen.dart';
import '../features/tests/test_screens.dart';
import 'theme.dart';

/// Phone test builds (--dart-define=TEST_BUILD=true) skip the R50 unlock so
/// testers can use everything before payments are live.
const _testBuild = bool.fromEnvironment('TEST_BUILD');

/// Deep link (e.g. a class invite) waiting for the user to sign in.
String? _pendingPath;

const _publicPaths = {'/splash', '/welcome', '/auth'};
const _openWithoutUnlock = {'/unlock', '/goal', '/access', '/school-mode'};

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<AsyncValue<String?>>(const AsyncLoading());
  ref.listen(authProvider, (_, next) => auth.value = next, fireImmediately: true);
  ref.onDispose(auth.dispose);
  // Re-check the R50 unlock gate whenever the user's record changes.
  final user = ValueNotifier<AppUser?>(null);
  ref.listen(currentUserProvider, (_, next) => user.value = next.valueOrNull, fireImmediately: true);
  ref.onDispose(user.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: Listenable.merge([auth, user, splashDone]),
    redirect: (context, state) {
      final path = state.matchedLocation;
      final a = auth.value;
      if (a.isLoading) return path == '/splash' ? null : '/splash';
      // Keep the splash up for a few seconds when the app opens (or until "Let's go").
      if (path == '/splash' && !splashDone.value) return null;
      final signedIn = a.valueOrNull != null;
      if (!signedIn) {
        // Opened a class link while logged out: go there after signing in.
        if (!_publicPaths.contains(path)) _pendingPath = state.uri.toString();
        return _publicPaths.contains(path) && path != '/splash' ? null : '/welcome';
      }
      if (_publicPaths.contains(path)) {
        final next = _pendingPath;
        _pendingPath = null;
        return next ?? '/home';
      }
      // R50 once-off unlock: until paid, only the unlock and settings screens are open.
      final u = user.value;
      if (_testBuild) return path == '/unlock' ? '/home' : null;
      if (u != null && !u.hasAccess && !_openWithoutUnlock.contains(path)) return '/unlock';
      if (u != null && u.hasAccess && path == '/unlock') return '/home';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/welcome', builder: (_, __) => const WelcomeScreen()),
      GoRoute(
        path: '/auth',
        builder: (_, s) => AuthScreen(signUp: s.uri.queryParameters['mode'] != 'login'),
      ),
      GoRoute(path: '/goal', builder: (_, __) => const GoalScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => MainShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/home', builder: (_, __) => const HomeScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/videos', builder: (_, __) => const LibraryScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/tests', builder: (_, __) => const TestHubScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/schools', builder: (_, __) => const SchoolsScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/me', builder: (_, __) => const ProfileScreen()),
          ]),
        ],
      ),
      GoRoute(path: '/classes/new', builder: (_, __) => const ScheduleClassScreen()),
      GoRoute(path: '/class/:id', builder: (_, s) => ClassDetailScreen(classId: s.pathParameters['id']!)),
      GoRoute(path: '/class/:id/live', builder: (_, s) => LiveRoomScreen(classId: s.pathParameters['id']!)),
      GoRoute(path: '/class/:id/attendance', builder: (_, s) => AttendanceScreen(classId: s.pathParameters['id']!)),
      GoRoute(path: '/syllabus', builder: (_, __) => const SyllabusScreen()),
      GoRoute(path: '/module/:id', builder: (_, s) => ModuleScreen(moduleId: s.pathParameters['id']!)),
      GoRoute(path: '/lesson/:id', builder: (_, s) => LessonScreen(lessonId: s.pathParameters['id']!)),
      GoRoute(path: '/signs', builder: (_, s) => SignsScreen(category: s.uri.queryParameters['category'])),
      GoRoute(
        path: '/quiz',
        builder: (_, s) => QuizScreen(
          mock: s.uri.queryParameters['mode'] == 'mock',
          moduleId: s.uri.queryParameters['module'],
          section: TestSection.values.asNameMap()[s.uri.queryParameters['section']],
        ),
      ),
      GoRoute(
        path: '/results',
        builder: (_, s) => ResultsScreen(args: s.extra as ResultsArgs),
      ),
      GoRoute(path: '/drivers', builder: (_, __) => const DriversTestScreen()),
      GoRoute(path: '/drivers/checklist/:id', builder: (_, s) => ChecklistScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/unlock', builder: (_, __) => const UnlockScreen()),
      GoRoute(path: '/subscribe', builder: (_, __) => const SubscribeScreen()),
      GoRoute(path: '/school/:id', builder: (_, s) => SchoolProfileScreen(schoolId: s.pathParameters['id']!)),
      GoRoute(
        path: '/school/:id/book',
        builder: (_, s) => BookingScreen(schoolId: s.pathParameters['id']!, packageId: s.uri.queryParameters['package']),
      ),
      GoRoute(path: '/access', builder: (_, __) => const AccessScreen()),
      GoRoute(path: '/downloads', builder: (_, __) => const DownloadsScreen()),
      GoRoute(path: '/notifications', builder: (_, __) => const NotificationsScreen()),
      GoRoute(path: '/admin/announce', builder: (_, __) => const AnnounceScreen()),
      GoRoute(path: '/admin/payouts', builder: (_, __) => const PayoutsScreen()),
      GoRoute(path: '/admin', builder: (_, __) => const AdminHomeScreen()),
      GoRoute(path: '/admin/upload', builder: (_, __) => const AdminUploadScreen()),
      GoRoute(path: '/admin/questions', builder: (_, __) => const AdminQuestionsScreen()),
      GoRoute(path: '/admin/vetting', builder: (_, __) => const AdminVettingScreen()),
      GoRoute(path: '/school-mode', builder: (_, __) => const SchoolModeScreen()),
    ],
  );
});

/// Five tabs in a floating black bar with a yellow active pill.
class MainShell extends StatelessWidget {
  const MainShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  static const _tabs = [
    (Icons.home_outlined, 'Home'),
    (Icons.school_outlined, 'Learn'),
    (Icons.warning_amber_rounded, 'Tests'),
    (Icons.place_outlined, 'Schools'),
    (Icons.person_outline, 'Me'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: shell,
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        child: Container(
          height: 68,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: K53Colors.ink,
            borderRadius: BorderRadius.circular(22),
            boxShadow: const [BoxShadow(color: K53Colors.yellow, offset: Offset(0, 6))],
          ),
          child: Row(
            children: [
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: Semantics(
                    selected: shell.currentIndex == i,
                    button: true,
                    label: '${_tabs[i].$2} tab',
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
                      child: Container(
                        height: 52,
                        decoration: BoxDecoration(
                          color: shell.currentIndex == i ? K53Colors.yellow : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(_tabs[i].$1,
                                color: shell.currentIndex == i ? K53Colors.ink : K53Colors.white),
                            Text(
                              _tabs[i].$2,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight:
                                    shell.currentIndex == i ? FontWeight.w800 : FontWeight.w600,
                                color: shell.currentIndex == i ? K53Colors.ink : K53Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
