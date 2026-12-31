import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_background/flutter_background.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show Helper;
import 'package:livekit_client/livekit_client.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../services/blur.dart';
import '../../services/captions.dart';
import 'class_panels.dart';
import 'classes_screens.dart';
import 'invite.dart';
import 'teaching_tools.dart';

/// Teams-style live class.
///
/// Teachers (the Guru and any co-hosts) can show themselves, share the screen,
/// draw on a whiteboard, show slides, run quizzes with a leaderboard, caption
/// their speech, spotlight a learner, mute or remove people, run a waiting room,
/// lock the class and split learners into breakout rooms. Learners raise hands,
/// react, chat, ask and upvote questions, answer quizzes and can unmute to talk.
///
/// Video runs on LiveKit; classroom actions travel as small data messages in
/// the same room; chat, Q&A, the waiting room and attendance live in Firestore.
class LiveRoomScreen extends ConsumerStatefulWidget {
  const LiveRoomScreen({super.key, required this.classId});
  final String classId;

  @override
  ConsumerState<LiveRoomScreen> createState() => _LiveRoomScreenState();
}

class _LiveRoomScreenState extends ConsumerState<LiveRoomScreen> {
  Room? _room;
  EventsListener<RoomEvent>? _events;
  LiveRoomAccess? _access;
  String? _error;
  bool _connecting = true;
  bool _waiting = false; // in the waiting room
  String? _roomSuffix; // null = main room, 'b2' = breakout room 2
  bool _switching = false;

  // My controls
  bool _mic = false;
  bool _cam = false;
  bool _screen = false;
  bool _hand = false;

  // Preview builds have no video server: the Guru's own camera and screen are
  // still captured locally so the teaching tools can be tried for real.
  LocalVideoTrack? _demoCam;
  LocalVideoTrack? _demoScreen;

  // Classroom state
  bool _board = false;
  final _strokes = <Stroke>[];
  LivePoll? _poll;
  final _hands = <String>{};
  final _reactions = <({String emoji, double x, DateTime at})>[];
  final _rnd = Random();
  final _started = DateTime.now();
  Timer? _tick;
  Timer? _demoTimer;
  bool _reconnecting = false;
  bool _leaving = false;
  final _notices = <({String text, DateTime at})>[];

  // Views
  bool _gallery = false;
  bool _blur = false;
  String? _blurredTrack;
  bool _lowData = false;

  // Stage extras (synced to everyone by teachers)
  String? _spotlight; // uid on stage
  String? _stageQuestion; // Q&A question shown on stage
  String? _deckId;
  int _slide = 0;

  // Captions
  LiveCaptions? _cc;
  String _caption = '';
  DateTime? _captionAt;
  DateTime _captionSent = DateTime.fromMillisecondsSinceEpoch(0);
  bool _showCaptions = true;

  // Quiz leaderboard
  final _scores = <String, int>{};
  final _pollAnswers = <String, int>{};
  List<(String, int)>? _leaders;

  DateTime? _joinedAt;

  bool get _demo => demoMode || _access?.url == 'demo';
  bool get _isHost => _access?.isHost ?? false;
  String get _myName => ref.read(currentUserProvider).valueOrNull?.name ?? 'Me';
  String get _myUid => ref.read(authProvider).valueOrNull ?? 'me';
  ClassSession? get _session => ref.read(classProvider(widget.classId)).valueOrNull;
  bool get _isCohost => _session?.cohosts.contains(_myUid) ?? false;
  bool get _canTeach => _isHost || _isCohost;

  bool _isTeacher(Participant p) =>
      p.identity.startsWith('host:') || (_session?.cohosts.contains(uidOfIdentity(p.identity)) ?? false);

  String _display(Participant p) => p.name.isEmpty ? 'Someone' : p.name;

  void _notice(String text) {
    if (!mounted) return;
    setState(() => _notices.add((text: text, at: DateTime.now())));
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      _reactions.removeWhere((r) => DateTime.now().difference(r.at).inMilliseconds > 2500);
      _notices.removeWhere((n) => DateTime.now().difference(n.at).inSeconds > 4);
      if (_captionAt != null && DateTime.now().difference(_captionAt!).inSeconds > 6) {
        _caption = '';
        _captionAt = null;
      }
      setState(() {});
    });
    _join();
  }

  // ---------- Joining ----------

  Future<void> _join() async {
    try {
      final repo = ref.read(repoProvider);
      final me = await ref.read(currentUserProvider.future);
      final session = await repo.watchClass(widget.classId).first;
      final admin = me?.isAdmin ?? false;
      final uid = me?.uid ?? _myUid;
      if (!admin && session != null) {
        if (session.removed.contains(uid)) throw const ClassJoinException('You were removed from this class.');
        if (session.locked) {
          throw const ClassJoinException('The Guru has locked this class. Ask for a new invite if you need to join.');
        }
        if (session.lobby && !session.cohosts.contains(uid)) {
          final current = await repo.watchMyLobbyStatus(widget.classId, uid).first;
          if (current != 'admitted') {
            if (mounted) {
              setState(() {
                _waiting = true;
                _connecting = false;
              });
            }
            await repo.knock(widget.classId, uid, me?.name ?? 'Learner');
            final status =
                await repo.watchMyLobbyStatus(widget.classId, uid).firstWhere((s) => s == 'admitted' || s == 'denied');
            if (!mounted || _leaving) return;
            if (status == 'denied') throw const ClassJoinException('The Guru did not let you in this time.');
            setState(() {
              _waiting = false;
              _connecting = true;
            });
          }
        }
      }
      await _connect(null);
      if (mounted && !_demo) {
        _joinedAt = DateTime.now();
        unawaited(repo.recordAttendance(widget.classId, me?.name ?? 'Learner', joined: true));
      }
    } on ClassJoinException catch (e) {
      _fail(e.message);
    } on FirebaseFunctionsException catch (e) {
      debugPrint('liveClassToken: ${e.code} ${e.message}');
      _fail(switch (e.code) {
        'not-found' || 'unimplemented' || 'internal' || 'unavailable' =>
          'Live classes are not switched on yet. They start working once the live video service is connected.',
        'permission-denied' || 'failed-precondition' => e.message ?? 'You cannot join this class yet.',
        'unauthenticated' => 'Please log in again to join the class.',
        _ => 'Could not join the class (${e.code}). Please try again.',
      });
    } catch (e) {
      debugPrint('Join class: $e');
      _fail('Could not connect to the class. Check your internet connection and try again.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _connecting = false;
      _waiting = false;
      _error = message;
    });
  }

  /// Connects to the main room ([suffix] null) or a breakout room ('b2').
  Future<void> _connect(String? suffix) async {
    final access = await ref.read(repoProvider).joinClass(
          widget.classId,
          room: suffix == null ? null : 'class-${widget.classId}-$suffix',
        );
    _access = access;
    _roomSuffix = suffix;
    if (_demo) {
      if (mounted) setState(() => _connecting = false);
      if (!access.isHost) {
        // Preview: the "Guru" asks the class a question after a short while.
        _demoTimer = Timer(const Duration(seconds: 12), () async {
          final pool = await ref.read(questionPoolProvider.future);
          if (!mounted || pool.isEmpty || _poll != null) return;
          setState(() => _poll = LivePoll(pool[_rnd.nextInt(pool.length)]));
        });
      }
      return;
    }
    final room = Room(
      roomOptions: const RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        // Phones play class audio through the loudspeaker (headphones still win), like Teams.
        defaultAudioOutputOptions: AudioOutputOptions(speakerOn: true),
      ),
    );
    room.addListener(_onChange);
    final events = room.createListener()
      ..on<DataReceivedEvent>((e) => _onData(e.data, e.participant))
      ..on<ParticipantConnectedEvent>((e) {
        _notice('${_display(e.participant)} joined');
        _syncLateJoiner();
      })
      ..on<ParticipantDisconnectedEvent>((e) => _notice('${_display(e.participant)} left'))
      ..on<TrackPublishedEvent>((e) {
        if (_lowData && e.publication.kind == TrackType.VIDEO) e.publication.disable();
      })
      ..on<RoomReconnectingEvent>((_) => setState(() => _reconnecting = true))
      ..on<RoomReconnectedEvent>((_) => setState(() => _reconnecting = false))
      ..on<RoomDisconnectedEvent>((e) {
        if (!mounted || _leaving || _switching) return;
        setState(() {
          _room = null;
          _error = e.reason == DisconnectReason.duplicateIdentity
              ? 'You joined this class on another phone, so this one was disconnected.'
              : e.reason == DisconnectReason.roomDeleted
                  ? 'The class has ended.'
                  : 'You were disconnected from the class. Check your connection and join again.';
        });
      });
    await room.connect(access.url, access.token);
    try {
      await Hardware.instance.setSpeakerphoneOn(true);
    } catch (_) {}
    if (access.isHost && suffix == null) {
      await room.localParticipant?.setMicrophoneEnabled(true);
      await room.localParticipant?.setCameraEnabled(!_lowData);
      _mic = true;
      _cam = !_lowData;
    } else {
      // Keep my mic/camera state when moving between rooms.
      if (_mic) await room.localParticipant?.setMicrophoneEnabled(true);
      if (_cam) await room.localParticipant?.setCameraEnabled(true);
    }
    _blurredTrack = null;
    if (!mounted) {
      await room.disconnect();
      return;
    }
    setState(() {
      _room = room;
      _events = events;
      _connecting = false;
    });
    if (_blur && _cam) unawaited(_applyBlur());
  }

  /// Moves to a breakout room or back to the main room.
  Future<void> _switchRoom(String? suffix) async {
    if (_switching || suffix == _roomSuffix || _demo) return;
    _switching = true;
    final old = _room;
    final oldEvents = _events;
    setState(() {
      _connecting = true;
      _room = null;
      _board = false;
      _strokes.clear();
      _poll = null;
      _deckId = null;
      _spotlight = null;
    });
    try {
      if (_screen) await _toggleScreen();
      oldEvents?.dispose();
      old?.removeListener(_onChange);
      await old?.disconnect();
      await old?.dispose();
      await _connect(suffix);
      _notice(suffix == null ? 'Back in the main room' : 'You are in breakout room ${suffix.substring(1)}');
    } catch (e) {
      debugPrint('Switch room: $e');
      _fail('Could not move rooms. Leave and join the class again.');
    } finally {
      _switching = false;
    }
  }

  /// Follows class settings changes: breakouts, being removed or made co-host.
  void _onClassChanged(ClassSession? prev, ClassSession? s) {
    if (s == null || _demo || _connecting && _room == null && !_waiting) return;
    if (!_isHost && s.removed.contains(_myUid)) {
      _kicked();
      return;
    }
    if (prev != null && !prev.cohosts.contains(_myUid) && s.cohosts.contains(_myUid)) {
      _notice('You are now a co-host. You can teach and manage the class.');
    }
    if (_isHost) {
      if (!s.breakoutsOpen && _roomSuffix != null) _switchRoom(null);
      return;
    }
    final n = s.breakoutsOpen ? s.breakoutAssign[_myUid] : null;
    final want = n == null ? null : 'b$n';
    if (want != _roomSuffix && _room != null) _switchRoom(want);
  }

  void _kicked() {
    _leaving = true;
    _room?.disconnect();
    _fail('The Guru removed you from this class.');
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  // ---------- Classroom messages ----------

  Future<void> _send(Map<String, dynamic> msg) async {
    final room = _room;
    if (room == null) return;
    await room.localParticipant?.publishData(utf8.encode(jsonEncode(msg)), reliable: true);
  }

  /// Bring late joiners up to date with what teachers are showing.
  void _syncLateJoiner() {
    if (!_canTeach) return;
    if (_board) _send({'t': 'board', 'on': true, 'strokes': _strokes.map((s) => s.toJson()).toList()});
    if (_poll != null) _send({'t': 'poll', 'q': _poll!.question.id});
    if (_deckId != null) _send({'t': 'slide', 'd': _deckId, 'i': _slide});
    if (_spotlight != null) _send({'t': 'spot', 'uid': _spotlight});
    if (_stageQuestion != null) _send({'t': 'stageQ', 'x': _stageQuestion});
  }

  Future<void> _onData(List<int> data, RemoteParticipant? sender) async {
    Map<String, dynamic> m;
    try {
      m = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    final from = sender == null ? 'Someone' : _display(sender);
    final fromTeacher = sender != null && _isTeacher(sender);
    final toMe = m['to'] == _myUid;
    switch (m['t']) {
      case 'hand':
        setState(() => m['up'] == true ? _hands.add(from) : _hands.remove(from));
      case 'react':
        _addReaction(m['e'] as String? ?? '👏');
      case 'board':
        setState(() {
          _board = m['on'] == true;
          if (m['strokes'] is List) {
            _strokes
              ..clear()
              ..addAll((m['strokes'] as List).map((s) => Stroke.fromJson(Map<String, dynamic>.from(s as Map))));
          }
        });
      case 'stroke':
        setState(() => _strokes.add(Stroke.fromJson(Map<String, dynamic>.from(m['s'] as Map))));
      case 'clear':
        setState(_strokes.clear);
      case 'poll':
        final pool = await ref.read(questionPoolProvider.future);
        final q = pool.where((q) => q.id == m['q']).firstOrNull;
        if (q != null && mounted) {
          setState(() {
            _poll = LivePoll(q);
            _pollAnswers.clear();
          });
        }
      case 'answer':
        final p = _poll;
        final a = (m['a'] as num?)?.toInt();
        if (p != null && m['q'] == p.question.id && a != null && a < p.votes.length) {
          setState(() {
            p.votes[a]++;
            _pollAnswers[from] = a;
          });
        }
      case 'reveal':
        setState(() => _poll?.revealed = true);
      case 'closePoll':
        setState(() => _poll = null);
      case 'muteAll':
        if (!_canTeach && _mic) await _toggleMic();
        if (mounted) showSnack(context, 'The Guru muted everyone.');
      case 'lowerHands':
        setState(() {
          _hands.clear();
          _hand = false;
        });
      case 'mute':
        if (toMe && fromTeacher && _mic) {
          await _toggleMic();
          if (mounted) showSnack(context, 'The Guru muted you.');
        }
      case 'speak':
        if (toMe && fromTeacher) _invitedToSpeak();
      case 'remove':
        if (toMe && fromTeacher) _kicked();
      case 'spot':
        if (fromTeacher) setState(() => _spotlight = m['uid'] as String?);
      case 'stageQ':
        if (fromTeacher) setState(() => _stageQuestion = m['x'] as String?);
      case 'slide':
        if (fromTeacher) {
          setState(() {
            _deckId = m['d'] as String?;
            _slide = (m['i'] as num?)?.toInt() ?? 0;
          });
        }
      case 'cap':
        if (fromTeacher) {
          setState(() {
            _caption = m['x'] as String? ?? '';
            _captionAt = DateTime.now();
          });
        }
      case 'leaders':
        if (fromTeacher) {
          setState(() => _leaders = [
                for (final r in (m['l'] as List? ?? const []))
                  ((r as List)[0] as String, ((r[1] as num?) ?? 0).toInt()),
              ]);
        }
    }
  }

  void _addReaction(String e) =>
      setState(() => _reactions.add((emoji: e, x: 0.15 + _rnd.nextDouble() * 0.7, at: DateTime.now())));

  Future<void> _invitedToSpeak() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('The Guru invited you to speak'),
        content: const Text('Turn on your microphone so the class can hear you?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Unmute')),
        ],
      ),
    );
    if (yes == true && !_mic) await _toggleMic();
    if (_hand) await _toggleHand();
  }

  // ---------- My controls ----------

  Future<void> _toggleMic() async {
    _mic = !_mic;
    try {
      await _room?.localParticipant?.setMicrophoneEnabled(_mic);
    } catch (_) {
      _mic = false;
      if (mounted) showSnack(context, 'Could not turn on the microphone. Allow microphone access and try again.');
    }
    setState(() {});
  }

  Future<void> _toggleCam() async {
    _cam = !_cam;
    try {
      if (_demo) {
        if (_cam) {
          _demoCam = await LocalVideoTrack.createCameraTrack();
        } else {
          await _demoCam?.stop();
          _demoCam = null;
        }
      } else {
        await _room?.localParticipant?.setCameraEnabled(_cam);
        if (_cam && _blur) await _applyBlur();
      }
    } catch (_) {
      _cam = false;
      if (mounted) showSnack(context, 'Could not open the camera. Allow camera access and try again.');
    }
    setState(() {});
  }

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Android only lets an app capture the screen while a visible foreground service runs.
  Future<bool> _startAndroidScreenService() async {
    if (!await Helper.requestCapturePermission()) return false;
    const config = FlutterBackgroundAndroidConfig(
      notificationTitle: 'K53 Guru class',
      notificationText: 'You are sharing your screen with the class.',
      notificationImportance: AndroidNotificationImportance.normal,
      notificationIcon: AndroidResource(name: 'ic_launcher', defType: 'mipmap'),
    );
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        if (await FlutterBackground.initialize(androidConfig: config)) {
          if (!FlutterBackground.isBackgroundExecutionEnabled) {
            await FlutterBackground.enableBackgroundExecution();
          }
          return true;
        }
      } catch (e) {
        debugPrint('Screen share service: $e');
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    return false;
  }

  Future<void> _stopAndroidScreenService() async {
    try {
      if (FlutterBackground.isBackgroundExecutionEnabled) await FlutterBackground.disableBackgroundExecution();
    } catch (e) {
      debugPrint('Screen share service stop: $e');
    }
  }

  Future<void> _toggleScreen() async {
    _screen = !_screen;
    try {
      if (_demo) {
        if (_screen) {
          _demoScreen = await LocalVideoTrack.createScreenShareTrack();
        } else {
          await _demoScreen?.stop();
          _demoScreen = null;
        }
      } else {
        if (_screen && _isAndroid && !await _startAndroidScreenService()) {
          throw StateError('screen capture not allowed');
        }
        await _room?.localParticipant?.setScreenShareEnabled(_screen);
        if (!_screen && _isAndroid) await _stopAndroidScreenService();
      }
      if (_screen && _board) await _toggleBoard();
    } catch (_) {
      _screen = false;
      if (mounted) showSnack(context, 'Screen sharing was cancelled or is not allowed on this device.');
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleBoard() async {
    setState(() => _board = !_board);
    await _send({'t': 'board', 'on': _board, if (_board) 'strokes': _strokes.map((s) => s.toJson()).toList()});
  }

  Future<void> _toggleHand() async {
    _hand = !_hand;
    setState(() => _hand ? _hands.add(_myName) : _hands.remove(_myName));
    await _send({'t': 'hand', 'up': _hand});
    if (_hand && mounted) showSnack(context, 'Hand raised. The Guru can see it.');
  }

  Future<void> _react(String e) async {
    _addReaction(e);
    await _send({'t': 'react', 'e': e});
  }

  Future<void> _startQuiz() async {
    final pool = await ref.read(questionPoolProvider.future);
    if (!mounted) return;
    final q = await pickQuizQuestion(context, pool);
    if (q == null) return;
    setState(() {
      _poll = LivePoll(q);
      _pollAnswers.clear();
    });
    await _send({'t': 'poll', 'q': q.id});
    if (_demo) {
      // Preview: pretend the class answers over a few seconds.
      var n = 0;
      const names = ['Thabo', 'Naledi', 'Sipho', 'Ayanda', 'Lerato', 'Zodwa', 'Kagiso'];
      _demoTimer?.cancel();
      _demoTimer = Timer.periodic(const Duration(milliseconds: 700), (t) {
        final p = _poll;
        if (p == null || p.question != q || n++ > 24) {
          t.cancel();
          return;
        }
        final right = _rnd.nextDouble() < 0.65;
        final a = right ? q.answerIndex : _rnd.nextInt(q.options.length);
        setState(() {
          p.votes[a]++;
          _pollAnswers[names[n % names.length]] = a;
        });
      });
    }
  }

  void _reveal() {
    final p = _poll;
    if (p == null) return;
    setState(() {
      p.revealed = true;
      for (final e in _pollAnswers.entries) {
        if (e.value == p.question.answerIndex) _scores[e.key] = (_scores[e.key] ?? 0) + 1;
      }
    });
    _send({'t': 'reveal'});
  }

  List<(String, int)> get _ranked => (_scores.entries.map((e) => (e.key, e.value)).toList()
    ..sort((a, b) => b.$2.compareTo(a.$2)));

  Future<void> _answer(int i) async {
    final p = _poll;
    if (p == null) return;
    setState(() {
      p.myAnswer = i;
      p.votes[i]++;
    });
    await _send({'t': 'answer', 'q': p.question.id, 'a': i});
    if (_demo) {
      // Preview: the "Guru" shows the answer a moment later.
      Timer(const Duration(seconds: 3), () {
        if (mounted && _poll == p) setState(() => p.revealed = true);
      });
    }
  }

  // ---------- Slides, spotlight, captions ----------

  Future<void> _showSlides() async {
    final id = await pickSlideDeck(context, ref, classId: widget.classId, canUpload: _isHost);
    if (id == null) return;
    setState(() {
      _deckId = id;
      _slide = 0;
      if (_board) _board = false;
    });
    await _send({'t': 'slide', 'd': id, 'i': 0});
  }

  void _setSlide(int? i) {
    setState(() {
      if (i == null) {
        _deckId = null;
      } else {
        _slide = i;
      }
    });
    _send({'t': 'slide', 'd': _deckId, 'i': _slide});
  }

  void _setSpotlight(String? uid) {
    setState(() => _spotlight = uid);
    _send({'t': 'spot', 'uid': uid});
  }

  void _setStageQuestion(String? text) {
    setState(() => _stageQuestion = text);
    _send({'t': 'stageQ', 'x': text});
  }

  Future<void> _toggleCaptions() async {
    if (_cc?.isOn ?? false) {
      await _cc!.stop();
      setState(() => _cc = null);
      return;
    }
    final cc = LiveCaptions()
      ..onText = (text, done) {
        if (!mounted) return;
        setState(() {
          _caption = text;
          _captionAt = DateTime.now();
        });
        final now = DateTime.now();
        if (done || now.difference(_captionSent).inMilliseconds > 700) {
          _captionSent = now;
          _send({'t': 'cap', 'x': text.length > 160 ? text.substring(text.length - 160) : text});
        }
      };
    final ok = await cc.start();
    if (!mounted) return;
    if (ok) {
      setState(() => _cc = cc);
      showSnack(context, 'Captions are on. The class sees what you say as text.');
    } else {
      showSnack(context, 'Captions could not start on this phone. Check the microphone permission.');
    }
  }

  // ---------- Background blur ----------

  String? get _cameraTrackId {
    for (final pub in _room?.localParticipant?.videoTrackPublications ?? const <TrackPublication>[]) {
      final t = pub.track;
      if (pub.source == TrackSource.camera && t != null) return t.mediaStreamTrack.id;
    }
    return null;
  }

  Future<bool> _applyBlur() async {
    final id = _cameraTrackId;
    if (id == null) return false;
    if (_blurredTrack == id) return true;
    final ok = await BackgroundBlurService.set(id, true);
    if (ok) _blurredTrack = id;
    return ok;
  }

  Future<void> _toggleBlur() async {
    if (_blur) {
      final id = _blurredTrack;
      if (id != null) await BackgroundBlurService.set(id, false);
      setState(() {
        _blur = false;
        _blurredTrack = null;
      });
      return;
    }
    if (!_cam) await _toggleCam();
    _blur = true;
    final ok = await _applyBlur();
    if (!mounted) return;
    setState(() => _blur = ok);
    showSnack(context, ok ? 'Your background is blurred.' : 'Background blur is not available on this phone.');
  }

  // ---------- Low data ----------

  Future<void> _toggleLowData() async {
    setState(() => _lowData = !_lowData);
    for (final p in _room?.remoteParticipants.values ?? const <RemoteParticipant>[]) {
      for (final pub in p.videoTrackPublications) {
        _lowData ? await pub.disable() : await pub.enable();
      }
    }
    if (_lowData && _cam) await _toggleCam();
    if (mounted) {
      showSnack(context, _lowData ? 'Low-data mode: audio only. Video is paused.' : 'Video is back on.');
    }
  }

  // ---------- People ----------

  List<({String uid, String name})> get _learners {
    final cohosts = _session?.cohosts ?? const <String>[];
    return [
      for (final p in _room?.remoteParticipants.values ?? const <RemoteParticipant>[])
        if (!p.identity.startsWith('host:') && !cohosts.contains(uidOfIdentity(p.identity)))
          (uid: uidOfIdentity(p.identity), name: _display(p)),
    ];
  }

  /// Teacher actions for one person (tap their tile or their name).
  void _personMenu(Participant p) {
    if (!_canTeach || p is LocalParticipant) return;
    final uid = uidOfIdentity(p.identity);
    final cohost = _session?.cohosts.contains(uid) ?? false;
    final isGuru = p.identity.startsWith('host:');
    final repo = ref.read(repoProvider);
    showModalBottomSheet(
      context: context,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      builder: (c) {
        void act(VoidCallback f) {
          Navigator.pop(c);
          f();
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_display(p).toUpperCase(), style: K53Style.display(24)),
            if (!isGuru) ...[
              ListTile(
                leading: const Icon(Icons.record_voice_over),
                title: const Text('Invite to speak'),
                onTap: () => act(() => _send({'t': 'speak', 'to': uid})),
              ),
              ListTile(
                leading: const Icon(Icons.mic_off),
                title: const Text('Mute'),
                onTap: () => act(() => _send({'t': 'mute', 'to': uid})),
              ),
            ],
            ListTile(
              leading: const Icon(Icons.push_pin),
              title: Text(_spotlight == uid ? 'Remove spotlight' : 'Spotlight (everyone sees them big)'),
              onTap: () => act(() => _setSpotlight(_spotlight == uid ? null : uid)),
            ),
            if (_isHost && !isGuru) ...[
              ListTile(
                leading: const Icon(Icons.school),
                title: Text(cohost ? 'Remove as co-host' : 'Make co-host'),
                subtitle: const Text('Co-hosts can share, draw, show slides, run quizzes and let people in'),
                onTap: () => act(() => cohost
                    ? repo.removeFromClassList(widget.classId, 'cohosts', uid)
                    : repo.addToClassList(widget.classId, 'cohosts', uid)),
              ),
              ListTile(
                leading: const Icon(Icons.person_remove, color: K53Colors.red),
                title: const Text('Remove from class', style: TextStyle(color: K53Colors.redDark)),
                onTap: () => act(() async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (d) => AlertDialog(
                      title: Text('Remove ${_display(p)}?'),
                      content: const Text('They leave the class and cannot join again.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Remove')),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await _send({'t': 'remove', 'to': uid});
                  await repo.addToClassList(widget.classId, 'removed', uid);
                }),
              ),
            ],
          ]),
        );
      },
    );
  }

  void _openPeople() {
    showModalBottomSheet(
      context: context,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      builder: (_) {
        if (_demo) {
          final names = ['The K53 Guru (host)', if (!_isHost) '$_myName (you)', 'Thabo', 'Naledi', 'Sipho', 'Ayanda', 'Lerato'];
          return ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
            Text('IN CLASS (${names.length})', style: K53Style.display(24)),
            for (final n in names) _personRow(n, trailing: null),
          ]);
        }
        final room = _room;
        final people = <Participant>[
          if (room?.localParticipant != null) room!.localParticipant!,
          ...?room?.remoteParticipants.values,
        ];
        return ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
          Text('IN CLASS (${people.length})', style: K53Style.display(24)),
          if (_canTeach) const Text('Tap a learner to mute them, invite them to speak, spotlight or remove them.'),
          for (final p in people)
            _personRow(
              '${_display(p)}${p is LocalParticipant ? ' (you)' : ''}${_isTeacher(p) && !p.identity.startsWith('host:') ? ' · co-host' : ''}',
              mic: p.isMicrophoneEnabled(),
              hand: _hands.contains(p.name),
              onTap: _canTeach && p is! LocalParticipant
                  ? () {
                      Navigator.pop(context);
                      _personMenu(p);
                    }
                  : null,
            ),
        ]);
      },
    );
  }

  Widget _personRow(String n, {bool mic = false, bool hand = false, VoidCallback? onTap, Widget? trailing}) => ListTile(
        contentPadding: EdgeInsets.zero,
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: K53Colors.yellow,
          child: Text(n.isEmpty ? '?' : n[0].toUpperCase(), style: const TextStyle(color: K53Colors.ink, fontWeight: FontWeight.w900)),
        ),
        title: Text(n, style: const TextStyle(fontWeight: FontWeight.w700)),
        trailing: trailing ??
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (hand) const Text('✋', style: TextStyle(fontSize: 20)),
              Icon(mic ? Icons.mic : Icons.mic_off, size: 20),
              if (onTap != null) const Icon(Icons.more_vert),
            ]),
      );

  // ---------- Sheets ----------

  void _openChat() => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: K53Colors.paper,
        showDragHandle: true,
        builder: (_) => SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: ClassChat(classId: widget.classId),
        ),
      );

  void _openQa() => showQaPanel(
        context,
        classId: widget.classId,
        canTeach: _canTeach,
        onPutOnStage: _canTeach ? _setStageQuestion : null,
      );

  void _openLobby() {
    final s = _session;
    showLobbyPanel(
      context,
      classId: widget.classId,
      lobbyOn: s?.lobby ?? false,
      onToggle: (v) => ref.read(repoProvider).updateClass(widget.classId, {'lobby': v}),
    );
  }

  void _openBreakouts() {
    final s = _session;
    if (s == null) return;
    showBreakoutPanel(context, ref, session: s, learners: _learners, visiting: _roomSuffix, onVisit: _switchRoom);
  }

  void _openLeaderboard() => showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (c) => Padding(
          padding: const EdgeInsets.all(14),
          child: LeaderboardCard(
            rows: _ranked,
            onClose: () => Navigator.pop(c),
            onShare: () {
              Navigator.pop(c);
              final rows = _ranked.take(5).toList();
              setState(() => _leaders = rows);
              _send({
                't': 'leaders',
                'l': [for (final r in rows) [r.$1, r.$2]],
              });
            },
          ),
        ),
      );

  void _hostTools() {
    final s = _session;
    final waiting = (ref.read(lobbyProvider(widget.classId)).valueOrNull ?? const <LobbyEntry>[])
        .where((e) => e.status == 'waiting')
        .length;
    showModalBottomSheet(
      context: context,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) {
        void act(VoidCallback f) {
          Navigator.pop(c);
          f();
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('CLASS CONTROLS', style: K53Style.display(24)),
              ListTile(
                leading: const Icon(Icons.meeting_room),
                title: Text('Waiting room${waiting > 0 ? ' ($waiting waiting)' : ''}'),
                subtitle: Text((s?.lobby ?? false) ? 'On: you let learners in' : 'Off: learners join straight away'),
                onTap: () => act(_openLobby),
              ),
              ListTile(
                leading: const Icon(Icons.mic_off),
                title: const Text('Mute everyone'),
                onTap: () => act(() {
                  _send({'t': 'muteAll'});
                  showSnack(context, 'Everyone is muted.');
                }),
              ),
              ListTile(
                leading: const Icon(Icons.back_hand_outlined),
                title: Text('Lower all hands (${_hands.length})'),
                onTap: () => act(() {
                  setState(_hands.clear);
                  _send({'t': 'lowerHands'});
                }),
              ),
              ListTile(
                leading: const Icon(Icons.slideshow),
                title: const Text('Show slides'),
                subtitle: const Text('Sign charts, K53 diagrams or your own pictures'),
                onTap: () => act(_showSlides),
              ),
              ListTile(
                leading: const Icon(Icons.closed_caption),
                title: Text((_cc?.isOn ?? false) ? 'Stop live captions' : 'Live captions'),
                subtitle: const Text('What you say appears as text for the class'),
                onTap: () => act(_toggleCaptions),
              ),
              ListTile(
                leading: const Icon(Icons.leaderboard),
                title: const Text('Quiz leaderboard'),
                onTap: () => act(_openLeaderboard),
              ),
              if (_spotlight != null)
                ListTile(
                  leading: const Icon(Icons.push_pin_outlined),
                  title: const Text('Remove spotlight'),
                  onTap: () => act(() => _setSpotlight(null)),
                ),
              if (_stageQuestion != null)
                ListTile(
                  leading: const Icon(Icons.help_outline),
                  title: const Text('Hide the question on stage'),
                  onTap: () => act(() => _setStageQuestion(null)),
                ),
              if (_isHost) ...[
                ListTile(
                  leading: const Icon(Icons.groups_2),
                  title: Text((s?.breakoutsOpen ?? false) ? 'Breakout rooms (open)' : 'Breakout rooms'),
                  onTap: () => act(_openBreakouts),
                ),
                ListTile(
                  leading: Icon((s?.locked ?? false) ? Icons.lock : Icons.lock_open),
                  title: Text((s?.locked ?? false) ? 'Unlock the class' : 'Lock the class'),
                  subtitle: const Text('When locked, nobody new can join'),
                  onTap: () => act(() => ref.read(repoProvider).updateClass(widget.classId, {'locked': !(s?.locked ?? false)})),
                ),
              ],
              ListTile(
                leading: const Icon(Icons.share),
                title: const Text('Invite people (share class link)'),
                onTap: () => act(() {
                  if (s != null) showClassInvite(context, s);
                }),
              ),
              ListTile(
                leading: const Icon(Icons.people),
                title: const Text('Who is in class'),
                onTap: () => act(_openPeople),
              ),
            ]),
          ),
        );
      },
    );
  }

  void _moreTools() => showModalBottomSheet(
        context: context,
        backgroundColor: K53Colors.paper,
        showDragHandle: true,
        builder: (c) {
          void act(VoidCallback f) {
            Navigator.pop(c);
            f();
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('VIEW', style: K53Style.display(24)),
                ListTile(
                  leading: Icon(_gallery ? Icons.person : Icons.grid_view),
                  title: Text(_gallery ? 'Speaker view' : 'Gallery view (see everyone)'),
                  onTap: () => act(() => setState(() => _gallery = !_gallery)),
                ),
                ListTile(
                  leading: const Icon(Icons.closed_caption),
                  title: Text(_showCaptions ? 'Hide captions' : 'Show captions'),
                  onTap: () => act(() => setState(() => _showCaptions = !_showCaptions)),
                ),
                if (BackgroundBlurService.supported && !_demo)
                  ListTile(
                    leading: Icon(_blur ? Icons.blur_off : Icons.blur_on),
                    title: Text(_blur ? 'Stop blurring my background' : 'Blur my background'),
                    onTap: () => act(_toggleBlur),
                  ),
                ListTile(
                  leading: Icon(_lowData ? Icons.videocam : Icons.data_saver_on),
                  title: Text(_lowData ? 'Turn video back on' : 'Low-data mode (audio only)'),
                  onTap: () => act(_toggleLowData),
                ),
                ListTile(
                  leading: const Icon(Icons.people),
                  title: const Text('Who is in class'),
                  onTap: () => act(_openPeople),
                ),
                ListTile(
                  leading: const Icon(Icons.share),
                  title: const Text('Invite a friend'),
                  onTap: () => act(() {
                    final s = _session;
                    if (s != null) showClassInvite(context, s);
                  }),
                ),
              ]),
            ),
          );
        },
      );

  Future<void> _leave({bool endForAll = false}) async {
    _leaving = true;
    if (endForAll) {
      final s = _session;
      if (s != null && s.breakoutsOpen) {
        await ref.read(repoProvider).updateClass(widget.classId, {
          'breakouts': {'open': false, 'count': s.breakoutCount, 'assign': <String, int>{}},
        });
      }
      await ref.read(repoProvider).setClassStatus(widget.classId, ClassStatus.ended);
    }
    if (mounted) context.pop();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _demoTimer?.cancel();
    _demoCam?.stop();
    _demoScreen?.stop();
    _cc?.stop();
    _events?.dispose();
    final joined = _joinedAt;
    if (joined != null) {
      ref.read(repoProvider).recordAttendance(widget.classId, _myName,
          joined: false, seconds: DateTime.now().difference(joined).inSeconds);
    }
    final room = _room;
    if (room != null) {
      room.removeListener(_onChange);
      room.disconnect().then((_) => room.dispose());
    }
    super.dispose();
  }

  // ---------- Stage ----------

  Participant? _participantByUid(String uid) {
    final room = _room;
    if (room == null) return null;
    if (uidOfIdentity(room.localParticipant?.identity ?? '') == uid) return room.localParticipant;
    return room.remoteParticipants.values.where((p) => uidOfIdentity(p.identity) == uid).firstOrNull;
  }

  VideoTrack? _camOf(Participant? p) {
    for (final pub in p?.videoTrackPublications ?? const <TrackPublication>[]) {
      final t = pub.track;
      if (pub.source == TrackSource.camera && t is VideoTrack && !pub.muted) return t;
    }
    return null;
  }

  Widget _video(VideoTrack t, {bool mirror = false, VideoViewFit fit = VideoViewFit.cover}) => ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ColoredBox(
          color: Colors.black,
          child: VideoTrackRenderer(t, fit: fit, mirrorMode: mirror ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off),
        ),
      );

  /// What the class looks at: spotlight > screen share > slides > whiteboard > the Guru's camera.
  /// While sharing, showing slides or drawing, the Guru's camera sits in the corner (like Teams).
  Widget _stage() {
    VideoTrack? screen;
    VideoTrack? hostCam;
    var hostIsMe = _isHost;
    if (_demo) {
      if (_isHost) {
        screen = _demoScreen;
        hostCam = _demoCam;
      }
    } else {
      final room = _room;
      final everyone = <Participant>[
        if (room?.localParticipant != null) room!.localParticipant!,
        ...?room?.remoteParticipants.values,
      ];
      for (final p in everyone) {
        if (!_isTeacher(p) && p is! LocalParticipant) continue;
        if (p is LocalParticipant && !_canTeach) continue;
        for (final pub in p.videoTrackPublications) {
          final t = pub.track;
          if (t is VideoTrack && !pub.muted && pub.source == TrackSource.screenShareVideo) screen ??= t;
        }
      }
      final guru = everyone.where((p) => p.identity.startsWith('host:')).firstOrNull;
      hostIsMe = guru is LocalParticipant;
      hostCam = _camOf(guru);
    }

    final deck = _deckId == null
        ? null
        : buildDecks(ref.watch(signsProvider).valueOrNull ?? const [], ref.watch(classProvider(widget.classId)).valueOrNull)
            .where((d) => d.id == _deckId)
            .firstOrNull;

    Widget main;
    var showPip = false;
    final spot = _spotlight == null ? null : _participantByUid(_spotlight!);
    if (spot != null) {
      final cam = _camOf(spot);
      main = Stack(children: [
        Positioned.fill(
          child: cam != null
              ? _video(cam, mirror: spot is LocalParticipant)
              : _GuruPlaceholder(speaking: spot.isSpeaking, hint: _display(spot)),
        ),
        Positioned(left: 10, top: 10, child: Tag('📌 ${_display(spot).toUpperCase()}')),
      ]);
      showPip = hostCam != null && !spot.identity.startsWith('host:');
    } else if (screen != null) {
      main = _video(screen, fit: VideoViewFit.contain);
      showPip = hostCam != null;
    } else if (deck != null) {
      main = SlideStage(
        deck: deck,
        index: _slide,
        canControl: _canTeach,
        onIndex: _setSlide,
        onClose: () => _setSlide(null),
      );
      showPip = hostCam != null;
    } else if (_board) {
      main = Whiteboard(
        strokes: _strokes,
        canDraw: _canTeach,
        onStroke: (s) {
          setState(() => _strokes.add(s));
          _send({'t': 'stroke', 's': s.toJson()});
        },
        onClear: () {
          setState(_strokes.clear);
          _send({'t': 'clear'});
        },
      );
      showPip = hostCam != null;
    } else if (hostCam != null) {
      main = _video(hostCam, mirror: hostIsMe);
    } else {
      main = _GuruPlaceholder(
        speaking: _demo && !_isHost && DateTime.now().difference(_started).inSeconds % 6 < 4,
        waiting: !_demo,
        hint: _canTeach ? 'Turn on your camera, share your screen, show slides or open the whiteboard' : null,
      );
    }

    return LayoutBuilder(
      builder: (context, box) => Stack(children: [
        Positioned.fill(child: main),
        if (showPip && hostCam != null)
          Positioned(
            right: 10,
            top: 10,
            width: 110,
            height: 146,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: K53Colors.yellow, width: 3),
              ),
              clipBehavior: Clip.antiAlias,
              child: VideoTrackRenderer(hostCam,
                  fit: VideoViewFit.cover, mirrorMode: hostIsMe ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off),
            ),
          ),
        if (_stageQuestion != null)
          Positioned(
            left: 10,
            right: 10,
            top: 10,
            child: K53Card(
              color: K53Colors.yellow,
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                const Text('❓', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                Expanded(child: Text(_stageQuestion!, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
                if (_canTeach)
                  IconButton(tooltip: 'Hide', icon: const Icon(Icons.close), onPressed: () => _setStageQuestion(null)),
              ]),
            ),
          ),
        if (_poll != null)
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: PollCard(
              poll: _poll!,
              isHost: _canTeach,
              onAnswer: _answer,
              onReveal: _reveal,
              onClose: _canTeach
                  ? () {
                      setState(() => _poll = null);
                      _send({'t': 'closePoll'});
                    }
                  : (_poll!.revealed ? () => setState(() => _poll = null) : null),
            ),
          ),
        if (_leaders != null && _poll == null)
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: LeaderboardCard(rows: _leaders!, onClose: () => setState(() => _leaders = null)),
          ),
        if (_showCaptions && _caption.isNotEmpty)
          Positioned(
            left: 10,
            right: 10,
            bottom: _poll != null ? 230 : 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(8)),
              child: Text(_caption,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: K53Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        // Floating reactions
        for (final r in _reactions)
          Positioned(
            left: r.x * (box.maxWidth - 40),
            bottom: 30 + DateTime.now().difference(r.at).inMilliseconds / 10,
            child: IgnorePointer(child: Text(r.emoji, style: const TextStyle(fontSize: 34))),
          ),
      ]),
    );
  }

  /// Gallery: everyone's camera in a grid (like Teams' gallery view).
  Widget _galleryView() {
    if (_demo) {
      const names = ['The K53 Guru', 'Thabo', 'Naledi', 'Sipho', 'Ayanda', 'Lerato'];
      return GridView.count(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.9,
        children: [for (final n in names) _Tile(name: n, muted: n != 'The K53 Guru', big: true)],
      );
    }
    final room = _room;
    final people = <Participant>[
      if (room?.localParticipant != null) room!.localParticipant!,
      ...?room?.remoteParticipants.values,
    ];
    return GridView.count(
      crossAxisCount: people.length <= 4 ? 2 : 3,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 0.9,
      children: [
        for (final p in people)
          GestureDetector(
            onTap: () => _personMenu(p),
            child: _ParticipantTile(participant: p, highlight: _hands.contains(p.name), big: true),
          ),
      ],
    );
  }

  List<Widget> _tiles() {
    if (_demo) {
      final names = [if (!_isHost) '$_myName (you)', 'Thabo', 'Naledi', 'Sipho', 'Ayanda', 'Lerato'];
      return [
        for (final n in names)
          _Tile(name: n, muted: true, highlight: _hands.contains(n)),
      ];
    }
    final room = _room;
    final local = room?.localParticipant;
    final remotes = room?.remoteParticipants.values.toList() ?? const <RemoteParticipant>[];
    return [
      if (local != null && !_isHost) _ParticipantTile(participant: local, highlight: _hand),
      for (final p in remotes)
        if (!p.identity.startsWith('host:'))
          GestureDetector(
            onTap: () => _personMenu(p),
            child: _ParticipantTile(participant: p, highlight: _hands.contains(p.name)),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(classProvider(widget.classId), (prev, next) => _onClassChanged(prev?.valueOrNull, next.valueOrNull));
    final session = ref.watch(classProvider(widget.classId)).valueOrNull;
    final waitingCount = _canTeach
        ? (ref.watch(lobbyProvider(widget.classId)).valueOrNull ?? const <LobbyEntry>[])
            .where((e) => e.status == 'waiting')
            .length
        : 0;
    final elapsed = DateTime.now().difference(_started);
    final clock =
        '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';

    if (_waiting) {
      return Scaffold(
        backgroundColor: K53Colors.asphalt,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const GuruPortrait(size: 130),
              const SizedBox(height: 16),
              Text('WAITING ROOM', style: K53Style.display(34, color: K53Colors.yellow)),
              const SizedBox(height: 6),
              Text('The K53 Guru will let you into "${session?.title ?? 'the class'}" soon.',
                  textAlign: TextAlign.center, style: const TextStyle(color: K53Colors.white, fontSize: 16)),
              const SizedBox(height: 18),
              const CircularProgressIndicator(color: K53Colors.yellow),
              const SizedBox(height: 18),
              K53Button(label: 'Leave', onPressed: () => _leave()),
            ]),
          ),
        ),
      );
    }

    if (_connecting || _error != null) {
      return Scaffold(
        backgroundColor: K53Colors.asphalt,
        body: Center(
          child: _connecting
              ? const CircularProgressIndicator(color: K53Colors.yellow)
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: K53Colors.white)),
                    const SizedBox(height: 16),
                    K53Button(label: 'Back', onPressed: () => context.pop()),
                  ]),
                ),
        ),
      );
    }

    final tiles = _tiles();
    final peopleCount = _demo ? (session?.attendees ?? 7) : 1 + (_room?.remoteParticipants.length ?? 0);
    return Scaffold(
      backgroundColor: K53Colors.asphalt,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(children: [
              const Tag('● LIVE', color: K53Colors.red, textColor: K53Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _roomSuffix == null ? (session?.title ?? 'Live class').toUpperCase() : 'BREAKOUT ROOM ${_roomSuffix!.substring(1)}',
                  overflow: TextOverflow.ellipsis,
                  style: K53Style.display(22, color: K53Colors.white),
                ),
              ),
              if (session?.locked ?? false) const Icon(Icons.lock, color: K53Colors.yellow, size: 18),
              if (_cc?.isOn ?? false) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.closed_caption, color: K53Colors.yellow, size: 20)),
              const SizedBox(width: 6),
              Text(clock, style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w700)),
              TextButton.icon(
                onPressed: _openPeople,
                icon: const Icon(Icons.people, color: K53Colors.yellow),
                label: Text('$peopleCount', style: const TextStyle(color: K53Colors.yellow, fontWeight: FontWeight.w900)),
              ),
            ]),
          ),
          if (_demo)
            const _Banner('Preview: these are sample learners. Real classes run in the K53 Guru phone app.',
                color: K53Colors.yellow),
          if (_reconnecting) const _Banner('Reconnecting… check your internet.', color: K53Colors.red, light: true),
          if (!_demo && _room != null && _room!.remoteParticipants.isEmpty)
            _Banner(_roomSuffix != null
                ? 'You are in your breakout room. Others in your group appear here.'
                : _isHost
                    ? 'You are live. Learners appear below as they join.'
                    : 'Waiting for the K53 Guru to join…'),
          if (_canTeach && waitingCount > 0)
            GestureDetector(
              onTap: _openLobby,
              child: _Banner('🚪 $waitingCount waiting to join. Tap to let them in.', color: K53Colors.yellow),
            ),
          if (_lowData) const _Banner('Low-data mode: audio only'),
          for (final n in _notices.reversed.take(3)) _Banner(n.text, color: K53Colors.white),
          if (_canTeach && _hands.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 0),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: K53Colors.yellow, borderRadius: BorderRadius.circular(10)),
              child: Text('✋ ${_hands.join(', ')}', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          if (_canTeach && (_screen || _board || _deckId != null))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Tag(
                  _screen
                      ? 'YOU ARE SHARING YOUR SCREEN'
                      : _deckId != null
                          ? 'SLIDES ON'
                          : 'WHITEBOARD ON',
                  color: K53Colors.yellow,
                  textColor: K53Colors.ink),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _gallery ? _galleryView() : _stage(),
            ),
          ),
          if (tiles.isNotEmpty && !_gallery)
            SizedBox(
              height: 80,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: tiles.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => tiles[i],
              ),
            ),
          if (!_canTeach)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final e in const ['👏', '👍', '😂', '❓'])
                  IconButton(
                    tooltip: 'React $e',
                    onPressed: () => _react(e),
                    icon: Text(e, style: const TextStyle(fontSize: 24)),
                  ),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
            child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              _Control(icon: _mic ? Icons.mic : Icons.mic_off, label: _mic ? 'Mute' : 'Unmute', on: _mic, onTap: _toggleMic),
              _Control(icon: _cam ? Icons.videocam : Icons.videocam_off, label: 'Camera', on: _cam, onTap: _toggleCam),
              if (_canTeach) ...[
                _Control(
                    icon: Icons.present_to_all, label: _screen ? 'Stop share' : 'Share', on: _screen, onTap: _toggleScreen),
                _Control(emoji: '✏️', label: 'Board', on: _board, onTap: _toggleBoard),
                _Control(icon: Icons.quiz, label: 'Quiz', on: _poll != null, onTap: _startQuiz),
                _Control(emoji: '⚙️', label: waitingCount > 0 ? 'Controls •' : 'Controls', on: waitingCount > 0, onTap: _hostTools),
              ] else
                _Control(icon: Icons.back_hand, label: 'Hand', on: _hand, onTap: _toggleHand),
              _Control(icon: Icons.question_answer, label: 'Q&A', on: false, onTap: _openQa),
              _Control(icon: Icons.chat, label: 'Chat', on: false, onTap: _openChat),
              _Control(icon: Icons.more_horiz, label: 'More', on: _gallery || _lowData, onTap: _moreTools),
              _Control(
                icon: Icons.call_end,
                label: _isHost ? 'End' : 'Leave',
                on: false,
                danger: true,
                onTap: () async {
                  if (!_isHost) return _leave();
                  final end = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('End the class for everyone?'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Just leave')),
                        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('End class')),
                      ],
                    ),
                  );
                  await _leave(endForAll: end == true);
                },
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Control extends StatelessWidget {
  const _Control({this.icon, this.emoji, required this.label, required this.on, required this.onTap, this.danger = false});
  final IconData? icon;
  final String? emoji;
  final String label;
  final bool on;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        toggled: on,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: 62,
            height: 56,
            decoration: BoxDecoration(
              color: danger ? K53Colors.red : (on ? K53Colors.yellow : const Color(0xFF333333)),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: K53Colors.ink, width: 2),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (emoji != null)
                Text(emoji!, style: const TextStyle(fontSize: 19))
              else
                Icon(icon, color: on ? K53Colors.ink : K53Colors.white, size: 22),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: on ? K53Colors.ink : K53Colors.white)),
            ]),
          ),
        ),
      );
}

class _GuruPlaceholder extends StatelessWidget {
  const _GuruPlaceholder({required this.speaking, this.waiting = false, this.hint});
  final bool speaking;
  final bool waiting;
  final String? hint;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: const Color(0xFF262626),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: speaking ? K53Colors.yellow : const Color(0xFF3A3A3A), width: 3),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const GuruPortrait(size: 140),
              const SizedBox(height: 10),
              Text(hint ?? (waiting ? 'Waiting for the Guru to start…' : 'The K53 Guru'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w800)),
              if (speaking)
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text('speaking', style: TextStyle(color: K53Colors.yellow, fontSize: 12)),
                ),
            ]),
          ),
        ),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.name, required this.muted, this.highlight = false, this.video, this.big = false});
  final String name;
  final bool muted;
  final bool highlight;
  final Widget? video;
  final bool big;

  @override
  Widget build(BuildContext context) => Container(
        width: big ? null : 104,
        decoration: BoxDecoration(
          color: const Color(0xFF2E2E2E),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: highlight ? K53Colors.yellow : const Color(0xFF444444), width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned.fill(
            child: video ??
                Center(
                  child: CircleAvatar(
                    radius: big ? 34 : 20,
                    backgroundColor: K53Colors.yellow,
                    child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                        style: const TextStyle(color: K53Colors.ink, fontWeight: FontWeight.w900, fontSize: 17)),
                  ),
                ),
          ),
          Positioned(
            left: 6,
            right: 6,
            bottom: 4,
            child: Row(children: [
              if (muted) const Icon(Icons.mic_off, size: 13, color: K53Colors.white),
              if (highlight) const Text('✋', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 2),
              Expanded(
                child: Text(name,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: K53Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        ]),
      );
}

class _ParticipantTile extends StatelessWidget {
  const _ParticipantTile({required this.participant, this.highlight = false, this.big = false});
  final Participant participant;
  final bool highlight;
  final bool big;

  @override
  Widget build(BuildContext context) {
    VideoTrack? cam;
    for (final p in participant.videoTrackPublications) {
      final t = p.track;
      if (p.source == TrackSource.camera && t is VideoTrack && !p.muted) cam = t;
    }
    return _Tile(
      name: participant.name.isEmpty ? participant.identity : participant.name,
      muted: !participant.isMicrophoneEnabled(),
      highlight: highlight || participant.isSpeaking,
      video: cam == null ? null : VideoTrackRenderer(cam, fit: VideoViewFit.cover),
      big: big,
    );
  }
}

/// One-line status message at the top of the class (joins, leaves, connection).
class _Banner extends StatelessWidget {
  const _Banner(this.text, {this.color = K53Colors.asphalt, this.light = false});
  final String text;
  final Color color;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final dark = color == K53Colors.asphalt;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: dark ? Colors.white10 : color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text,
          style: TextStyle(
              fontWeight: FontWeight.w800,
              color: dark || light ? K53Colors.white : K53Colors.ink)),
    );
  }
}
