import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

/// The learner's location, if they allow it. Used to sort schools by distance.
final positionProvider = FutureProvider<Position?>((ref) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.low),
    );
  } catch (_) {
    return null;
  }
});

double? distanceKm(Position? me, School s) {
  if (me == null || s.lat == null || s.lng == null) return null;
  return Geolocator.distanceBetween(me.latitude, me.longitude, s.lat!, s.lng!) / 1000;
}

String rand(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return 'R$b';
}

Future<void> openDirections(School s) {
  final q = s.lat != null ? '${s.lat},${s.lng}' : Uri.encodeComponent('${s.address} ${s.area} ${s.province}');
  return launchUrl(Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$q'),
      mode: LaunchMode.externalApplication);
}

/// OpenStreetMap map of driving schools. Tap a pin to open the school.
class SchoolsMap extends StatelessWidget {
  const SchoolsMap({super.key, required this.schools, this.me, this.height = 420, this.onTap});
  final List<School> schools;
  final Position? me;
  final double height;
  final void Function(School)? onTap;

  @override
  Widget build(BuildContext context) {
    final pins = schools.where((s) => s.lat != null && s.lng != null).toList();
    final center = me != null
        ? LatLng(me!.latitude, me!.longitude)
        : pins.isNotEmpty
            ? LatLng(pins.first.lat!, pins.first.lng!)
            : const LatLng(-28.5, 25.0); // South Africa
    return Container(
      height: height,
      decoration: K53Style.card(),
      clipBehavior: Clip.antiAlias,
      child: FlutterMap(
        options: MapOptions(initialCenter: center, initialZoom: me != null ? 10 : (pins.length == 1 ? 13 : 5)),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'za.co.k53guru.app',
          ),
          MarkerLayer(markers: [
            if (me != null)
              Marker(
                point: LatLng(me!.latitude, me!.longitude),
                width: 22,
                height: 22,
                child: Container(
                  decoration: BoxDecoration(
                    color: K53Colors.blue,
                    shape: BoxShape.circle,
                    border: Border.all(color: K53Colors.white, width: 3),
                  ),
                ),
              ),
            for (final s in pins)
              Marker(
                point: LatLng(s.lat!, s.lng!),
                width: 46,
                height: 46,
                child: Semantics(
                  button: onTap != null,
                  label: s.name,
                  child: GestureDetector(
                    onTap: onTap == null ? null : () => onTap!(s),
                    child: const K53Logo(size: 46),
                  ),
                ),
              ),
          ]),
          const RichAttributionWidget(attributions: [TextSourceAttribution('OpenStreetMap contributors')]),
        ],
      ),
    );
  }
}

class SchoolsScreen extends ConsumerStatefulWidget {
  const SchoolsScreen({super.key});

  @override
  ConsumerState<SchoolsScreen> createState() => _SchoolsScreenState();
}

class _SchoolsScreenState extends ConsumerState<SchoolsScreen> {
  String _q = '';
  bool _map = false;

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
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.list), label: Text('LIST')),
                ButtonSegment(value: true, icon: Icon(Icons.map), label: Text('MAP')),
              ],
              selected: {_map},
              onSelectionChanged: (v) => setState(() => _map = v.first),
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
                if (_map) {
                  return SchoolsMap(schools: list, me: me, onTap: (s) => context.push('/school/${s.id}'));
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
        semanticLabel:
            '${school.name}, ${school.area}${km == null ? '' : ', ${km!.toStringAsFixed(1)} kilometres away'}, vetted',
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
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final c in school.codes) Tag('CODE $c'),
                if (school.packages.isNotEmpty) const Tag('LAY-BUY', color: K53Colors.greenDark, textColor: K53Colors.white),
              ]),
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
              Text([if (s.address.isNotEmpty) s.address, s.area, s.province].join(', '),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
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
              if (s.packages.isNotEmpty) ...[
                const SectionTitle('Lesson packages'),
                const Text('Pay in full, or use lay-buy: pay monthly and start once it is paid off.',
                    style: TextStyle(color: K53Colors.muted)),
                const SizedBox(height: 8),
                for (final p in s.packages)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: K53Card(
                      semanticLabel: '${p.name}, ${rand(p.priceZar)}. Book or lay-buy.',
                      onTap: () => context.push('/school/${s.id}/book?package=${p.id}'),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(p.name, style: const TextStyle(fontWeight: FontWeight.w900)),
                            Text('or ${rand((p.priceZar / 3).ceil())}/month for 3 months',
                                style: const TextStyle(color: K53Colors.muted, fontWeight: FontWeight.w600)),
                          ]),
                        ),
                        Text(rand(p.priceZar), style: K53Style.display(26)),
                      ]),
                    ),
                  ),
              ] else if (s.priceFrom != null) ...[
                const SectionTitle('Price'),
                Text('Lessons from R${s.priceFrom}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ],
              if (s.lat != null) ...[
                const SectionTitle('Where'),
                SchoolsMap(schools: [s], height: 200),
                const SizedBox(height: 10),
                K53Button(
                  label: 'Directions',
                  icon: Icons.directions,
                  background: K53Colors.white,
                  foreground: K53Colors.ink,
                  shadow: K53Colors.ink,
                  onPressed: () => openDirections(s),
                ),
              ],
              const SizedBox(height: 16),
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

/// Booking request, with an optional lesson package paid in full or on lay-buy.
class BookingScreen extends ConsumerStatefulWidget {
  const BookingScreen({super.key, required this.schoolId, this.packageId});
  final String schoolId;
  final String? packageId;

  @override
  ConsumerState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends ConsumerState<BookingScreen> {
  String? _code;
  DateTime? _date;
  late String? _packageId = widget.packageId;
  int _months = 1; // 1 = pay in full
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit(School school, AppUser user) async {
    setState(() => _busy = true);
    final repo = ref.read(repoProvider);
    try {
      final pkg = school.packages.where((p) => p.id == _packageId).firstOrNull;
      await repo.requestBooking(
        school: school,
        learner: user,
        code: _code ?? school.codes.firstOrNull ?? user.licenceCode,
        preferredDate: _date,
        note: [if (pkg != null) '${pkg.name} (${_months == 1 ? 'pay in full' : 'lay-buy $_months months'})', _note.text.trim()]
            .where((t) => t.isNotEmpty)
            .join(' · '),
      );
      if (pkg != null) {
        final checkout = await repo.createLaybyPlan(school: school, package: pkg, months: _months);
        if (!checkout.startsWith('demo:')) {
          await launchUrl(Uri.parse(checkout), mode: LaunchMode.externalApplication);
        }
      }
      if (!mounted) return;
      showSnack(
          context,
          pkg == null
              ? 'Request sent. ${school.name} will contact you.'
              : 'Payment plan started. Track it under Me > Payment plans.');
      context.pop();
    } catch (e) {
      if (mounted) showSnack(context, 'Could not send: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = ref.watch(schoolProvider(widget.schoolId)).valueOrNull;
    final user = ref.watch(currentUserProvider).valueOrNull;
    final pkg = school?.packages.where((p) => p.id == _packageId).firstOrNull;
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
                if (school.packages.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text('Lesson package (optional)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 8),
                  for (final p in [null, ...school.packages])
                    RadioListTile<String?>(
                      contentPadding: EdgeInsets.zero,
                      value: p?.id,
                      groupValue: _packageId,
                      onChanged: (v) => setState(() => _packageId = v),
                      title: Text(p == null ? 'Just ask them to contact me' : '${p.name} · ${rand(p.priceZar)}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                ],
                if (pkg != null) ...[
                  const SizedBox(height: 10),
                  const Text('How do you want to pay?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final m in const [1, 2, 3, 6])
                      ChoiceChip(
                        label: Text(m == 1 ? 'Pay in full' : 'Lay-buy $m months',
                            style: const TextStyle(fontWeight: FontWeight.w800)),
                        selected: _months == m,
                        selectedColor: K53Colors.yellow,
                        side: const BorderSide(color: K53Colors.ink, width: 2),
                        onSelected: (_) => setState(() => _months = m),
                      ),
                  ]),
                  const SizedBox(height: 10),
                  K53Card(
                    color: const Color(0xFFFFF1C2),
                    child: Text(
                      _months == 1
                          ? 'You pay ${rand(pkg.priceZar)} now through PayFast.'
                          : 'You pay ${rand((pkg.priceZar / _months).ceil())} a month for $_months months '
                              '(${rand(pkg.priceZar)} in total). The first payment is today. '
                              'Lessons are released once the package is paid off.',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                K53Card(
                  semanticLabel: 'Choose preferred start date',
                  onTap: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(
                      context: context,
                      firstDate: now,
                      lastDate: now.add(const Duration(days: 240)),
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
                const SizedBox(height: 22),
                K53Button(
                  label: pkg == null ? 'Send request' : (_months == 1 ? 'Pay with PayFast' : 'Start lay-buy'),
                  busy: _busy,
                  onPressed: () => _submit(school, user),
                ),
              ],
            ),
    );
  }
}
