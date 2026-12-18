import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:livekit_client/livekit_client.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import 'classes_screens.dart';

/// Teams-style live class: video stage, participants, mic/camera/screen share,
/// raise hand, chat and Q&A. Video runs on LiveKit; chat on Firestore.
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

  bool _mic = false;
  bool _cam = false;
  bool _screen = false;
  bool _hand = false;
  final _hands = <String>{}; // participant names with a raised hand
  final _started = DateTime.now();
  Timer? _tick;

  bool get _demo => demoMode || _access?.url == 'demo';

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _join();
  }

  Future<void> _join() async {
    try {
      final access = await ref.read(repoProvider).joinClass(widget.classId);
      _access = access;
      if (_demo) {
        setState(() => _connecting = false);
        return;
      }
      final room = Room(roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true));
      room.addListener(_onChange);
      final events = room.createListener();
      events.on<DataReceivedEvent>((e) {
        try {
          final m = jsonDecode(utf8.decode(e.data)) as Map<String, dynamic>;
          if (m['type'] == 'hand') {
            final who = e.participant?.name ?? 'Someone';
            setState(() => m['up'] == true ? _hands.add(who) : _hands.remove(who));
          }
        } catch (_) {}
      });
      await room.connect(access.url, access.token);
      // The host starts with camera and mic on; learners join muted, like Teams.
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
    } catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = 'Could not join the class. Check your connection and try again.';
        });
      }
    }
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    _events?.dispose();
    final room = _room;
    if (room != null) {
      room.removeListener(_onChange);
      room.disconnect().then((_) => room.dispose());
    }
    super.dispose();
  }

  Future<void> _toggleMic() async {
    _mic = !_mic;
    await _room?.localParticipant?.setMicrophoneEnabled(_mic);
    setState(() {});
  }

  Future<void> _toggleCam() async {
    _cam = !_cam;
    await _room?.localParticipant?.setCameraEnabled(_cam);
    setState(() {});
  }

  Future<void> _toggleScreen() async {
    _screen = !_screen;
    await _room?.localParticipant?.setScreenShareEnabled(_screen);
    setState(() {});
  }

  Future<void> _toggleHand() async {
    _hand = !_hand;
    final me = ref.read(currentUserProvider).valueOrNull?.name ?? 'Me';
    _hand ? _hands.add(me) : _hands.remove(me);
    await _room?.localParticipant?.publishData(utf8.encode(jsonEncode({'type': 'hand', 'up': _hand})));
    setState(() {});
    if (_hand && mounted) showSnack(context, 'Hand raised. The Guru can see it.');
  }

  Future<void> _leave({bool endForAll = false}) async {
    if (endForAll) await ref.read(repoProvider).setClassStatus(widget.classId, ClassStatus.ended);
    if (mounted) context.pop();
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

  void _openPeople(List<String> names) => showModalBottomSheet(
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
                trailing: _hands.contains(n) ? const Text('✋', style: TextStyle(fontSize: 20)) : null,
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(classProvider(widget.classId)).valueOrNull;
    final user = ref.watch(currentUserProvider).valueOrNull;
    final isHost = _access?.isHost ?? false;
    final elapsed = DateTime.now().difference(_started);
    final clock =
        '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';

    // Participants for the strip and the people list.
    final List<Widget> tiles;
    final List<String> names;
    Widget stage;
    if (_demo) {
      names = ['The K53 Guru (host)', user?.name ?? 'You', 'Thabo', 'Naledi', 'Sipho', 'Ayanda', 'Lerato'];
      stage = _DemoStage(speaking: elapsed.inSeconds % 6 < 4);
      tiles = [
        _Tile(name: user?.name ?? 'You', muted: !_mic, camOff: !_cam, highlight: _hand),
        for (final n in names.skip(2)) _Tile(name: n, muted: true, camOff: true, highlight: _hands.contains(n)),
      ];
    } else {
      final room = _room;
      final remotes = room?.remoteParticipants.values.toList() ?? const <RemoteParticipant>[];
      final host = remotes.where((p) => p.identity.startsWith('host:')).firstOrNull;
      final local = room?.localParticipant;
      names = [
        if (local != null) '${local.name} (you)',
        for (final p in remotes) p.name.isEmpty ? p.identity : p.name,
      ];
      // Stage: screen share first, then the host's camera, then the Guru's picture.
      VideoTrack? stageTrack;
      final candidates = <Participant>[if (host != null) host, ...remotes, if (isHost && local != null) local];
      for (final p in candidates) {
        for (final pub in p.videoTrackPublications) {
          if (pub.source == TrackSource.screenShareVideo && pub.track != null) stageTrack ??= pub.track as VideoTrack;
        }
      }
      final Participant? camOwner = isHost ? local : host;
      final hostCam = camOwner
          ?.videoTrackPublications
          .where((p) => p.source == TrackSource.camera && p.track != null && !p.muted)
          .map((p) => p.track as VideoTrack)
          .firstOrNull;
      stageTrack ??= hostCam;
      stage = stageTrack == null
          ? const _DemoStage(speaking: false, waiting: true)
          : ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: VideoTrackRenderer(stageTrack, fit: VideoViewFit.contain),
            );
      tiles = [
        if (local != null && !isHost) _ParticipantTile(participant: local, highlight: _hand),
        for (final p in remotes)
          if (p != host) _ParticipantTile(participant: p, highlight: _hands.contains(p.name)),
      ];
    }

    return Scaffold(
      backgroundColor: K53Colors.asphalt,
      body: SafeArea(
        child: _connecting
            ? const Center(child: CircularProgressIndicator(color: K53Colors.yellow))
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: K53Colors.white)),
                        const SizedBox(height: 16),
                        K53Button(label: 'Back', onPressed: () => context.pop()),
                      ]),
                    ),
                  )
                : Column(children: [
                    // Top bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
                      child: Row(children: [
                        const Tag('● LIVE', color: K53Colors.red, textColor: K53Colors.white),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(session?.title ?? 'Live class',
                              overflow: TextOverflow.ellipsis,
                              style: K53Style.display(22, color: K53Colors.white)),
                        ),
                        Text(clock, style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 8),
                        TextButton.icon(
                          onPressed: () => _openPeople(names),
                          icon: const Icon(Icons.people, color: K53Colors.yellow),
                          label: Text('${_demo ? (session?.attendees ?? names.length) : names.length}',
                              style: const TextStyle(color: K53Colors.yellow, fontWeight: FontWeight.w900)),
                        ),
                      ]),
                    ),
                    if (_hands.isNotEmpty && isHost)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 14),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: K53Colors.yellow, borderRadius: BorderRadius.circular(10)),
                        child: Text('✋ Raised hands: ${_hands.join(', ')}',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    Expanded(child: Padding(padding: const EdgeInsets.all(12), child: stage)),
                    if (tiles.isNotEmpty)
                      SizedBox(
                        height: 96,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          itemCount: tiles.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, i) => tiles[i],
                        ),
                      ),
                    // Controls
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _Control(icon: _mic ? Icons.mic : Icons.mic_off, label: _mic ? 'Mute' : 'Unmute', on: _mic, onTap: _toggleMic),
                          _Control(icon: _cam ? Icons.videocam : Icons.videocam_off, label: 'Camera', on: _cam, onTap: _toggleCam),
                          if (isHost)
                            _Control(icon: Icons.present_to_all, label: 'Share', on: _screen, onTap: _toggleScreen),
                          if (!isHost) _Control(icon: Icons.back_hand, label: 'Hand', on: _hand, onTap: _toggleHand),
                          _Control(icon: Icons.chat, label: 'Chat', on: false, onTap: _openChat),
                          _Control(
                            icon: Icons.call_end,
                            label: isHost ? 'End' : 'Leave',
                            on: false,
                            danger: true,
                            onTap: () async {
                              if (!isHost) return _leave();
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
                        ],
                      ),
                    ),
                  ]),
      ),
    );
  }
}

class _Control extends StatelessWidget {
  const _Control({required this.icon, required this.label, required this.on, required this.onTap, this.danger = false});
  final IconData icon;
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
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: 64,
            height: 60,
            decoration: BoxDecoration(
              color: danger ? K53Colors.red : (on ? K53Colors.yellow : const Color(0xFF333333)),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: K53Colors.ink, width: 2),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: on ? K53Colors.ink : K53Colors.white),
              Text(label,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: on ? K53Colors.ink : K53Colors.white)),
            ]),
          ),
        ),
      );
}

/// Placeholder stage: the Guru's picture, with a ring while "speaking".
class _DemoStage extends StatelessWidget {
  const _DemoStage({required this.speaking, this.waiting = false});
  final bool speaking;
  final bool waiting;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: const Color(0xFF262626),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: speaking ? K53Colors.yellow : const Color(0xFF3A3A3A), width: 3),
        ),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const GuruPortrait(size: 150),
            const SizedBox(height: 10),
            Text(waiting ? 'Waiting for the Guru to start…' : 'The K53 Guru',
                style: const TextStyle(color: K53Colors.white, fontWeight: FontWeight.w800)),
            if (speaking)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('speaking', style: TextStyle(color: K53Colors.yellow, fontSize: 12)),
              ),
          ]),
        ),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.name, required this.muted, required this.camOff, this.highlight = false, this.video});
  final String name;
  final bool muted;
  final bool camOff;
  final bool highlight;
  final Widget? video;

  @override
  Widget build(BuildContext context) => Container(
        width: 120,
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
                    radius: 22,
                    backgroundColor: K53Colors.yellow,
                    child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                        style: const TextStyle(color: K53Colors.ink, fontWeight: FontWeight.w900, fontSize: 18)),
                  ),
                ),
          ),
          Positioned(
            left: 6,
            right: 6,
            bottom: 4,
            child: Row(children: [
              if (muted) const Icon(Icons.mic_off, size: 14, color: K53Colors.white),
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
    final cam = participant.videoTrackPublications
        .where((p) => p.source == TrackSource.camera && p.track != null && !p.muted)
        .map((p) => p.track as VideoTrack)
        .firstOrNull;
    return _Tile(
      name: participant.name.isEmpty ? participant.identity : participant.name,
      muted: !participant.isMicrophoneEnabled(),
      camOff: cam == null,
      highlight: highlight || participant.isSpeaking,
      video: cam == null ? null : VideoTrackRenderer(cam, fit: VideoViewFit.cover),
    );
  }
}
