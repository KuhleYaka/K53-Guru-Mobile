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
import 'classes_screens.dart';
import 'invite.dart';
import 'teaching_tools.dart';

/// Teams-style live class.
///
/// The Guru can show himself (camera), share his screen (with his camera in a
/// corner, like Teams), draw on a whiteboard, push a live quiz question, mute
/// everyone and lower hands. Learners see the stage, raise hands, react, chat,
/// answer quizzes and can unmute to ask a question.
///
/// Video runs on LiveKit; classroom actions travel as small data messages in
/// the same room; chat is stored in Firestore.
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

  String _display(Participant p) {
    final n = p.name.isEmpty ? 'Someone' : p.name;
    return n;
  }

  void _notice(String text) {
    if (!mounted) return;
    setState(() => _notices.add((text: text, at: DateTime.now())));
  }

  bool get _demo => demoMode || _access?.url == 'demo';
  bool get _isHost => _access?.isHost ?? false;
  String get _myName => ref.read(currentUserProvider).valueOrNull?.name ?? 'Me';

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      _reactions.removeWhere((r) => DateTime.now().difference(r.at).inMilliseconds > 2500);
      _notices.removeWhere((n) => DateTime.now().difference(n.at).inSeconds > 4);
      setState(() {});
    });
    _join();
  }

  Future<void> _join() async {
    try {
      final access = await ref.read(repoProvider).joinClass(widget.classId);
      _access = access;
      if (_demo) {
        setState(() => _connecting = false);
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
        ..on<DataReceivedEvent>((e) => _onData(e.data, e.participant?.name ?? 'Someone'))
        ..on<ParticipantConnectedEvent>((e) {
          _notice('${_display(e.participant)} joined');
          // Bring late joiners up to date with the board and the open quiz.
          if (_isHost) {
            if (_board) _send({'t': 'board', 'on': true, 'strokes': _strokes.map((s) => s.toJson()).toList()});
            if (_poll != null) _send({'t': 'poll', 'q': _poll!.question.id});
          }
        })
        ..on<ParticipantDisconnectedEvent>((e) => _notice('${_display(e.participant)} left'))
        ..on<RoomReconnectingEvent>((_) => setState(() => _reconnecting = true))
        ..on<RoomReconnectedEvent>((_) => setState(() => _reconnecting = false))
        ..on<RoomDisconnectedEvent>((e) {
          if (!mounted || _leaving) return;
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
      if (access.isHost) {
        await room.localParticipant?.setMicrophoneEnabled(true);
        await room.localParticipant?.setCameraEnabled(true);
        _mic = true;
        _cam = true;
      }
      setState(() {
        _room = room;
        _events = events;
        _connecting = false;
      });
    } on ClassJoinException catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = e.message;
        });
      }
    } on FirebaseFunctionsException catch (e) {
      debugPrint('liveClassToken: ${e.code} ${e.message}');
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = switch (e.code) {
            'not-found' || 'unimplemented' || 'internal' || 'unavailable' =>
              'Live classes are not switched on yet. They start working once the live video service is connected.',
            'permission-denied' || 'failed-precondition' => e.message ?? 'You cannot join this class yet.',
            'unauthenticated' => 'Please log in again to join the class.',
            _ => 'Could not join the class (${e.code}). Please try again.',
          };
        });
      }
    } catch (e) {
      debugPrint('Join class: $e');
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = 'Could not connect to the class. Check your internet connection and try again.';
        });
      }
    }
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

  Future<void> _onData(List<int> data, String from) async {
    Map<String, dynamic> m;
    try {
      m = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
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
        if (q != null && mounted) setState(() => _poll = LivePoll(q));
      case 'answer':
        final p = _poll;
        final a = (m['a'] as num?)?.toInt();
        if (p != null && m['q'] == p.question.id && a != null && a < p.votes.length) setState(() => p.votes[a]++);
      case 'reveal':
        setState(() => _poll?.revealed = true);
      case 'closePoll':
        setState(() => _poll = null);
      case 'muteAll':
        if (!_isHost && _mic) await _toggleMic();
        if (mounted) showSnack(context, 'The Guru muted everyone.');
      case 'lowerHands':
        setState(() {
          _hands.clear();
          _hand = false;
        });
    }
  }

  void _addReaction(String e) =>
      setState(() => _reactions.add((emoji: e, x: 0.15 + _rnd.nextDouble() * 0.7, at: DateTime.now())));

  // ---------- My controls ----------

  Future<void> _toggleMic() async {
    _mic = !_mic;
    await _room?.localParticipant?.setMicrophoneEnabled(_mic);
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
    setState(() {});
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
    setState(() => _poll = LivePoll(q));
    await _send({'t': 'poll', 'q': q.id});
    if (_demo) {
      // Preview: pretend the class answers over a few seconds.
      var n = 0;
      _demoTimer?.cancel();
      _demoTimer = Timer.periodic(const Duration(milliseconds: 700), (t) {
        final p = _poll;
        if (p == null || p.question != q || n++ > 24) {
          t.cancel();
          return;
        }
        final right = _rnd.nextDouble() < 0.65;
        final a = right ? q.answerIndex : _rnd.nextInt(q.options.length);
        setState(() => p.votes[a]++);
      });
    }
  }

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

  void _hostTools() => showModalBottomSheet(
        context: context,
        backgroundColor: K53Colors.paper,
        showDragHandle: true,
        builder: (c) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('CLASS CONTROLS', style: K53Style.display(24)),
            ListTile(
              leading: const Icon(Icons.mic_off),
              title: const Text('Mute everyone'),
              onTap: () {
                Navigator.pop(c);
                _send({'t': 'muteAll'});
                showSnack(context, 'Everyone is muted.');
              },
            ),
            ListTile(
              leading: const Icon(Icons.back_hand_outlined),
              title: Text('Lower all hands (${_hands.length})'),
              onTap: () {
                Navigator.pop(c);
                setState(_hands.clear);
                _send({'t': 'lowerHands'});
              },
            ),
            ListTile(
              leading: const Icon(Icons.quiz),
              title: const Text('Ask a quiz question'),
              onTap: () {
                Navigator.pop(c);
                _startQuiz();
              },
            ),
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('Invite people (share class link)'),
              onTap: () {
                Navigator.pop(c);
                final session = ref.read(classProvider(widget.classId)).valueOrNull;
                if (session != null) showClassInvite(context, session);
              },
            ),
            ListTile(
              leading: const Icon(Icons.people),
              title: const Text('Who is in class'),
              onTap: () {
                Navigator.pop(c);
                _openPeople();
              },
            ),
          ]),
        ),
      );

  Future<void> _leave({bool endForAll = false}) async {
    _leaving = true;
    if (endForAll) await ref.read(repoProvider).setClassStatus(widget.classId, ClassStatus.ended);
    if (mounted) context.pop();
  }

  @override
  void dispose() {
    _tick?.cancel();
    _demoTimer?.cancel();
    _demoCam?.stop();
    _demoScreen?.stop();
    _events?.dispose();
    final room = _room;
    if (room != null) {
      room.removeListener(_onChange);
      room.disconnect().then((_) => room.dispose());
    }
    super.dispose();
  }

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

  List<String> get _names {
    if (_demo) {
      return ['The K53 Guru (host)', if (!_isHost) '$_myName (you)', 'Thabo', 'Naledi', 'Sipho', 'Ayanda', 'Lerato'];
    }
    final room = _room;
    final local = room?.localParticipant;
    return [
      if (local != null) '${local.name} (you)',
      for (final p in room?.remoteParticipants.values ?? const <RemoteParticipant>[])
        p.name.isEmpty ? p.identity : p.name,
    ];
  }

  void _openPeople() {
    final names = _names;
    showModalBottomSheet(
      context: context,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      builder: (_) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        children: [
          Text('IN CLASS (${names.length})', style: K53Style.display(24)),
          for (final n in names)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: K53Colors.yellow,
                child: Text(n.isEmpty ? '?' : n[0].toUpperCase(),
                    style: const TextStyle(color: K53Colors.ink, fontWeight: FontWeight.w900)),
              ),
              title: Text(n, style: const TextStyle(fontWeight: FontWeight.w700)),
              trailing: _hands.any((h) => n.startsWith(h)) ? const Text('✋', style: TextStyle(fontSize: 20)) : null,
            ),
        ],
      ),
    );
  }

  // ---------- Stage ----------

  /// What the class looks at: screen share > whiteboard > the Guru's camera.
  /// While sharing or drawing, the Guru's camera sits in the corner (like Teams).
  Widget _stage() {
    VideoTrack? screen;
    VideoTrack? hostCam;
    if (_demo) {
      if (_isHost) {
        screen = _demoScreen;
        hostCam = _demoCam;
      }
    } else {
      final room = _room;
      final remotes = room?.remoteParticipants.values.toList() ?? const <RemoteParticipant>[];
      final host = remotes.where((p) => p.identity.startsWith('host:')).firstOrNull;
      final Participant? owner = _isHost ? room?.localParticipant : host;
      for (final pub in owner?.videoTrackPublications ?? const <TrackPublication>[]) {
        final t = pub.track;
        if (t is! VideoTrack || pub.muted) continue;
        if (pub.source == TrackSource.screenShareVideo) screen = t;
        if (pub.source == TrackSource.camera) hostCam = t;
      }
    }
    final mirror = _isHost ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off;

    final Widget main;
    var showPip = false;
    if (screen != null) {
      main = ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ColoredBox(color: Colors.black, child: VideoTrackRenderer(screen, fit: VideoViewFit.contain)),
      );
      showPip = hostCam != null;
    } else if (_board) {
      main = Whiteboard(
        strokes: _strokes,
        canDraw: _isHost,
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
      main = ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: ColoredBox(
          color: Colors.black,
          child: VideoTrackRenderer(hostCam, fit: VideoViewFit.cover, mirrorMode: mirror),
        ),
      );
    } else {
      main = _GuruPlaceholder(
        speaking: _demo && !_isHost && DateTime.now().difference(_started).inSeconds % 6 < 4,
        waiting: !_demo,
        hint: _isHost ? 'Turn on your camera, share your screen or open the whiteboard' : null,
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
              child: VideoTrackRenderer(hostCam, fit: VideoViewFit.cover, mirrorMode: mirror),
            ),
          ),
        if (_poll != null)
          Positioned(
            left: 10,
            right: 10,
            bottom: 10,
            child: PollCard(
              poll: _poll!,
              isHost: _isHost,
              onAnswer: _answer,
              onReveal: () {
                setState(() => _poll!.revealed = true);
                _send({'t': 'reveal'});
              },
              onClose: _isHost
                  ? () {
                      setState(() => _poll = null);
                      _send({'t': 'closePoll'});
                    }
                  : (_poll!.revealed ? () => setState(() => _poll = null) : null),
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

  List<Widget> _tiles() {
    if (_demo) {
      return [
        if (!_isHost) _Tile(name: _myName, muted: !_mic, highlight: _hand),
        for (final n in const ['Thabo', 'Naledi', 'Sipho', 'Ayanda', 'Lerato'])
          _Tile(name: n, muted: true, highlight: _hands.contains(n)),
      ];
    }
    final room = _room;
    final local = room?.localParticipant;
    final remotes = room?.remoteParticipants.values.toList() ?? const <RemoteParticipant>[];
    return [
      if (local != null && !_isHost) _ParticipantTile(participant: local, highlight: _hand),
      for (final p in remotes)
        if (!p.identity.startsWith('host:')) _ParticipantTile(participant: p, highlight: _hands.contains(p.name)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(classProvider(widget.classId)).valueOrNull;
    final elapsed = DateTime.now().difference(_started);
    final clock =
        '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';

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
                child: Text(session?.title ?? 'Live class',
                    overflow: TextOverflow.ellipsis, style: K53Style.display(22, color: K53Colors.white)),
              ),
              Text(clock, style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w800)),
              TextButton.icon(
                onPressed: _openPeople,
                icon: const Icon(Icons.people, color: K53Colors.yellow),
                label: Text('${_demo ? (session?.attendees ?? _names.length) : _names.length}',
                    style: const TextStyle(color: K53Colors.yellow, fontWeight: FontWeight.w900)),
              ),
            ]),
          ),
          if (_demo)
            const _Banner('Preview: these are sample learners. Real classes run in the K53 Guru phone app.',
                color: K53Colors.yellow),
          if (_reconnecting) const _Banner('Reconnecting… check your internet.', color: K53Colors.red, light: true),
          if (!_demo && _room != null && _room!.remoteParticipants.isEmpty)
            _Banner(_isHost
                ? 'You are live. Learners appear below as they join.'
                : 'Waiting for the K53 Guru to join…'),
          for (final n in _notices.reversed.take(3)) _Banner(n.text, color: K53Colors.white),
          if (_isHost && _hands.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 14),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: K53Colors.yellow, borderRadius: BorderRadius.circular(10)),
              child: Text('✋ ${_hands.join(', ')}', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          if (_isHost && (_screen || _board))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Tag(_screen ? 'YOU ARE SHARING YOUR SCREEN' : 'WHITEBOARD ON',
                  color: K53Colors.yellow, textColor: K53Colors.ink),
            ),
          Expanded(child: Padding(padding: const EdgeInsets.all(12), child: _stage())),
          if (tiles.isNotEmpty)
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
          if (!_isHost)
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
              if (_isHost) ...[
                _Control(
                    icon: Icons.present_to_all, label: _screen ? 'Stop share' : 'Share', on: _screen, onTap: _toggleScreen),
                _Control(emoji: '✏️', label: 'Board', on: _board, onTap: _toggleBoard),
                _Control(icon: Icons.quiz, label: 'Quiz', on: _poll != null, onTap: _startQuiz),
                _Control(emoji: '⚙️', label: 'Controls', on: false, onTap: _hostTools),
              ] else
                _Control(icon: Icons.back_hand, label: 'Hand', on: _hand, onTap: _toggleHand),
              _Control(icon: Icons.chat, label: 'Chat', on: false, onTap: _openChat),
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
  const _Tile({required this.name, required this.muted, this.highlight = false, this.video});
  final String name;
  final bool muted;
  final bool highlight;
  final Widget? video;

  @override
  Widget build(BuildContext context) => Container(
        width: 104,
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
                    radius: 20,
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
  const _ParticipantTile({required this.participant, this.highlight = false});
  final Participant participant;
  final bool highlight;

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
