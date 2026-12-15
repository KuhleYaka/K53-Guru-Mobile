import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

/// The learner's location, if they allow it. Used to sort schools by distance.
final positionProvider = FutureProvider<Position?>((ref) async {
  if (!await Geolocator.isLocationServiceEnabled()) return null;
  var p = await Geolocator.checkPermission();
  if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
  if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
  return Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
  );
});

double? distanceKm(Position? me, School s) {
  if (me == null || s.lat == null || s.lng == null) return null;
  return Geolocator.distanceBetween(me.latitude, me.longitude, s.lat!, s.lng!) / 1000;
}

class SchoolsScreen extends ConsumerStatefulWidget {
  const SchoolsScreen({super.key});

  @override
  ConsumerState<SchoolsScreen> createState() => _SchoolsScreenState();
}

class _SchoolsScreenState extends ConsumerState<SchoolsScreen> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(positionProvider).valueOrNull;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
          children: [
            Text('SCHOOLS', style: K53Style.display(44)),
            const Text('Every school here is checked by the K53 Guru: registration, instructors, cars.',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Area or town, e.g. Soweto'),
              onChanged: (v) => setState(() => _q = v.toLowerCase()),
            ),
            const SizedBox(height: 14),
            AsyncBody(
              value: ref.watch(schoolsProvider),
              data: (all) {
                final list = all
                    .where((s) =>
                        _q.isEmpty ||
                        s.area.toLowerCase().contains(_q) ||
                        s.province.toLowerCase().contains(_q) ||
                        s.name.toLowerCase().contains(_q))
                    .toList()
                  ..sort((a, b) =>
                      (distanceKm(me, a) ?? double.infinity).compareTo(distanceKm(me, b) ?? double.infinity));
                if (list.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No vetted schools here yet. Try a nearby town.', textAlign: TextAlign.center),
                  );
                }
                return Column(children: [
                  for (final s in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _SchoolCard(school: s, km: distanceKm(me, s)),
                    ),
                ]);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SchoolCard extends StatelessWidget {
  const _SchoolCard({required this.school, this.km});
  final School school;
  final double? km;

  @override
  Widget build(BuildContext context) => K53Card(
        semanticLabel: '${school.name}, ${school.area}${km == null ? '' : ', ${km!.toStringAsFixed(1)} kilometres away'}, vetted',
        onTap: () => context.push('/school/${school.id}'),
        child: Row(children: [
          const K53Logo(size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(school.name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
              Text(
                [
                  school.area,
                  if (km != null) '${km!.toStringAsFixed(1)} km',
                  if (school.priceFrom != null) 'from R${school.priceFrom}',
                ].join(' · '),
                style: const TextStyle(color: K53Colors.muted, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [for (final c in school.codes) Tag('CODE $c')]),
            ]),
          ),
          const Icon(Icons.chevron_right),
        ]),
      );
}

class SchoolProfileScreen extends ConsumerWidget {
  const SchoolProfileScreen({super.key, required this.schoolId});
  final String schoolId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: const K53TopBar(title: 'Driving school'),
      body: AsyncBody(
        value: ref.watch(schoolProvider(schoolId)),
        data: (s) {
          if (s == null) return const Center(child: Text('School not found.'));
          final v = s.vettedAt;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
            children: [
              Text(s.name.toUpperCase(), style: K53Style.display(40)),
              Text('${s.area}, ${s.province}', style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              K53Card(
                color: K53Colors.yellow,
                child: Row(children: [
                  const K53Logo(size: 30),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Vetted by K53 Guru${v == null ? '' : ' · checked ${v.month}/${v.year}'}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ]),
              ),
              if (s.about.isNotEmpty) ...[
                const SectionTitle('About'),
                Text(s.about, style: const TextStyle(fontSize: 16, height: 1.4)),
              ],
              const SectionTitle('Licence codes'),
              Wrap(spacing: 8, children: [for (final c in s.codes) Tag('CODE $c')]),
              if (s.priceFrom != null) ...[
                const SectionTitle('Price'),
                Text('Lessons from R${s.priceFrom}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ],
              const SizedBox(height: 24),
              K53Button(label: 'Request a booking', onPressed: () => context.push('/school/${s.id}/book')),
              if (s.phone != null) ...[
                const SizedBox(height: 12),
                K53Button(
                  label: 'Call the school',
                  icon: Icons.call,
                  background: K53Colors.white,
                  foreground: K53Colors.ink,
                  shadow: K53Colors.ink,
                  onPressed: () => launchUrl(Uri.parse('tel:${s.phone}')),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class BookingScreen extends ConsumerStatefulWidget {
  const BookingScreen({super.key, required this.schoolId});
  final String schoolId;

  @override
  ConsumerState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends ConsumerState<BookingScreen> {
  String? _code;
  DateTime? _date;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final school = ref.watch(schoolProvider(widget.schoolId)).valueOrNull;
    final user = ref.watch(currentUserProvider).valueOrNull;
    return Scaffold(
      appBar: K53TopBar(title: 'Booking request', subtitle: school?.name),
      body: school == null || user == null
          ? const Center(child: CircularProgressIndicator(color: K53Colors.ink))
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              children: [
                const Text('Which licence?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  for (final c in school.codes)
                    ChoiceChip(
                      label: Text('Code $c', style: const TextStyle(fontWeight: FontWeight.w800)),
                      selected: (_code ?? school.codes.firstOrNull) == c,
                      selectedColor: K53Colors.yellow,
                      side: const BorderSide(color: K53Colors.ink, width: 2),
                      onSelected: (_) => setState(() => _code = c),
                    ),
                ]),
                const SizedBox(height: 18),
                K53Card(
                  semanticLabel: 'Choose preferred start date',
                  onTap: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(
                      context: context,
                      firstDate: now,
                      lastDate: now.add(const Duration(days: 120)),
                      initialDate: _date ?? now.add(const Duration(days: 3)),
                    );
                    if (d != null) setState(() => _date = d);
                  },
                  child: Row(children: [
                    const Icon(Icons.event),
                    const SizedBox(width: 10),
                    Text(_date == null ? 'Preferred start date' : '${_date!.day}/${_date!.month}/${_date!.year}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ]),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _note,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Anything the school should know? (optional)'),
                ),
                const SizedBox(height: 8),
                Text(
                  user.phone == null
                      ? 'The school will reply here. Track the status under Me.'
                      : 'The school will call you on ${user.phone}.',
                  style: const TextStyle(color: K53Colors.muted),
                ),
                const SizedBox(height: 22),
                K53Button(
                  label: 'Send request',
                  busy: _busy,
                  onPressed: () async {
                    setState(() => _busy = true);
                    try {
                      await ref.read(repoProvider).requestBooking(
                            school: school,
                            learner: user,
                            code: _code ?? school.codes.firstOrNull ?? user.licenceCode,
                            preferredDate: _date,
                            note: _note.text.trim(),
                          );
                      if (!context.mounted) return;
                      showSnack(context, 'Request sent. ${school.name} will contact you.');
                      context.pop();
                    } catch (e) {
                      if (context.mounted) showSnack(context, 'Could not send: $e');
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
                ),
              ],
            ),
    );
  }
}
