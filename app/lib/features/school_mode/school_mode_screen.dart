import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

final ownedSchoolProvider = StreamProvider<School?>((ref) {
  final uid = ref.watch(authProvider).valueOrNull;
  if (uid == null) return Stream.value(null);
  return ref.watch(repoProvider).watchOwnedSchool(uid);
});

final schoolPlansProvider = StreamProvider<List<LaybyPlan>>((ref) {
  final uid = ref.watch(authProvider).valueOrNull;
  if (uid == null) return Stream.value(const []);
  return ref.watch(repoProvider).watchSchoolPlans(uid);
});

/// Documents a school must send with its application.
const schoolDocKinds = {
  'registration': 'Driving school registration (required)',
  'instructors': 'Instructor certificates',
  'vehicles': 'Vehicle roadworthy certificates',
};

final schoolBookingsProvider = StreamProvider<List<Booking>>((ref) {
  final uid = ref.watch(authProvider).valueOrNull;
  if (uid == null) return Stream.value(const []);
  return ref.watch(repoProvider).watchSchoolBookings(uid);
});

/// For driving-school owners: apply to be listed, then manage booking requests.
class SchoolModeScreen extends ConsumerWidget {
  const SchoolModeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: const K53TopBar(title: 'School mode'),
      body: AsyncBody(
        value: ref.watch(ownedSchoolProvider),
        data: (school) {
          if (school == null) return const _ApplyForm();
          return switch (school.status) {
            SchoolStatus.pending => const _Message(
                'APPLICATION RECEIVED',
                'The K53 Guru team is checking your registration, instructors and cars. '
                    'You will appear in the app once you are approved.'),
            SchoolStatus.rejected => const _Message(
                'NOT APPROVED',
                'Your listing was not approved. Contact support to find out what to fix.'),
            SchoolStatus.suspended => const _Message(
                'LISTING PAUSED', 'Your listing is paused. Contact support.'),
            SchoolStatus.approved => _Bookings(school: school),
          };
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.title, this.body);
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const K53Logo(size: 90),
          const SizedBox(height: 16),
          Text(title, style: K53Style.display(36), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(body, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        ]),
      );
}

class _Bookings extends ConsumerWidget {
  const _Bookings({required this.school});
  final School school;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repoProvider);
    return AsyncBody(
      value: ref.watch(schoolBookingsProvider),
      data: (list) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          Text(school.name.toUpperCase(), style: K53Style.display(32)),
          const SizedBox(height: 4),
          K53Card(
            color: K53Colors.yellow,
            child: Row(children: [
              const K53Logo(size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Vetted by K53 Guru${school.vettedAt == null ? '' : ' · renew by ${school.vettedAt!.month}/${school.vettedAt!.year + 1}'}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ]),
          ),
          SectionTitle('Booking requests (${list.where((b) => b.status == BookingStatus.requested).length} new)'),
          if (list.isEmpty) const Text('No booking requests yet.'),
          for (final b in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: K53Card(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(b.learnerName, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                    Tag(b.status.name.toUpperCase()),
                  ]),
                  Text([
                    'Code ${b.code}',
                    if (b.preferredDate != null)
                      'from ${b.preferredDate!.day}/${b.preferredDate!.month}',
                  ].join(' · ')),
                  if (b.note.isNotEmpty) Text('"${b.note}"', style: const TextStyle(fontStyle: FontStyle.italic)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (b.learnerPhone != null)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.call),
                        label: const Text('Call'),
                        onPressed: () => launchUrl(Uri.parse('tel:${b.learnerPhone}')),
                      ),
                    if (b.status == BookingStatus.requested) ...[
                      FilledButton(
                        onPressed: () => repo.setBookingStatus(b.id, BookingStatus.accepted),
                        child: const Text('ACCEPT'),
                      ),
                      OutlinedButton(
                        onPressed: () => repo.setBookingStatus(b.id, BookingStatus.declined),
                        child: const Text('Decline'),
                      ),
                    ],
                    if (b.status == BookingStatus.accepted)
                      FilledButton(
                        onPressed: () => repo.setBookingStatus(b.id, BookingStatus.completed),
                        child: const Text('MARK COMPLETED'),
                      ),
                  ]),
                ]),
              ),
            ),
          ...() {
            final plans = ref.watch(schoolPlansProvider).valueOrNull ?? const <LaybyPlan>[];
            if (plans.isEmpty) return const <Widget>[];
            return <Widget>[
              SectionTitle('Lay-buy plans (${plans.length})'),
              for (final p in plans)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: K53Card(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${p.learnerName} · ${p.packageName}', style: const TextStyle(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 6),
                      K53Progress(p.progress, label: 'Paid'),
                      Text('R${p.paidZar} of R${p.totalZar} paid${p.status == PlanStatus.paid ? ' · ready to start' : ''}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
            ];
          }(),
          const SizedBox(height: 8),
          const Text(
            'Completed bookings are invoiced at the agreed commission. The listing fee is billed once.',
            style: TextStyle(color: K53Colors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _ApplyForm extends ConsumerStatefulWidget {
  const _ApplyForm();

  @override
  ConsumerState<_ApplyForm> createState() => _ApplyFormState();
}

class _ApplyFormState extends ConsumerState<_ApplyForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _area = TextEditingController();
  final _phone = TextEditingController();
  final _price = TextEditingController();
  final _about = TextEditingController();
  final _address = TextEditingController();
  final _docs = <String, PlatformFile>{};
  double? _lat;
  double? _lng;
  String _province = 'Gauteng';
  final _codes = <String>{'B'};
  bool _busy = false;

  static const provinces = [
    'Eastern Cape', 'Free State', 'Gauteng', 'KwaZulu-Natal', 'Limpopo',
    'Mpumalanga', 'North West', 'Northern Cape', 'Western Cape',
  ];

  @override
  void dispose() {
    for (final c in [_name, _area, _phone, _price, _about, _address]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String? req(String? v) => (v ?? '').trim().isEmpty ? 'Required' : null;
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          Text('LIST YOUR DRIVING SCHOOL', style: K53Style.display(34)),
          const Text(
            'Learners book you straight from the app. We check your registration, instructors and cars first.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'School name'), validator: req),
          const SizedBox(height: 12),
          TextFormField(controller: _address, decoration: const InputDecoration(labelText: 'Street address'), validator: req),
          const SizedBox(height: 12),
          TextFormField(controller: _area, decoration: const InputDecoration(labelText: 'Area or town'), validator: req),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: Icon(_lat == null ? Icons.my_location : Icons.check_circle),
            label: Text(_lat == null ? 'Pin the school on the map (use my location)' : 'Location pinned'),
            onPressed: () async {
              try {
                var perm = await Geolocator.checkPermission();
                if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
                final pos = await Geolocator.getCurrentPosition();
                setState(() {
                  _lat = pos.latitude;
                  _lng = pos.longitude;
                });
              } catch (_) {
                if (context.mounted) showSnack(context, 'Could not get your location. Turn on location and try again.');
              }
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: _province,
            decoration: const InputDecoration(labelText: 'Province'),
            items: [for (final p in provinces) DropdownMenuItem(value: p, child: Text(p))],
            onChanged: (v) => setState(() => _province = v ?? _province),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _phone,
            decoration: const InputDecoration(labelText: 'Phone number'),
            keyboardType: TextInputType.phone,
            validator: req,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _price,
            decoration: const InputDecoration(labelText: 'Lessons from (R, optional)'),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 12),
          const Text('Codes you teach', style: TextStyle(fontWeight: FontWeight.w800)),
          Wrap(spacing: 8, children: [
            for (final c in const ['A', 'B', 'EB', 'C1', 'C', 'EC'])
              FilterChip(
                label: Text(c),
                selected: _codes.contains(c),
                selectedColor: K53Colors.yellow,
                onSelected: (v) => setState(() => v ? _codes.add(c) : _codes.remove(c)),
              ),
          ]),
          const SizedBox(height: 12),
          TextFormField(controller: _about, maxLines: 3, decoration: const InputDecoration(labelText: 'About your school')),
          const SizedBox(height: 16),
          const Text('Documents for vetting', style: TextStyle(fontWeight: FontWeight.w800)),
          const Text('Photos or PDFs, up to 10 MB each.', style: TextStyle(color: K53Colors.muted)),
          for (final e in schoolDocKinds.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(_docs.containsKey(e.key) ? Icons.check_circle : Icons.upload_file,
                  color: _docs.containsKey(e.key) ? K53Colors.greenDark : K53Colors.ink),
              title: Text(e.value, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: _docs[e.key] == null ? null : Text(_docs[e.key]!.name),
              onTap: () async {
                final f = await FilePicker.platform.pickFiles(
                  type: FileType.custom,
                  allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png'],
                  withData: true,
                );
                final file = f?.files.single;
                if (file?.bytes != null) setState(() => _docs[e.key] = file!);
              },
            ),
          const SizedBox(height: 22),
          K53Button(
            label: 'Apply',
            busy: _busy,
            onPressed: () async {
              if (!_form.currentState!.validate() || _codes.isEmpty) return;
              if (!_docs.containsKey('registration')) {
                showSnack(context, 'Add your driving school registration document.');
                return;
              }
              final uid = ref.read(authProvider).valueOrNull;
              if (uid == null) return;
              setState(() => _busy = true);
              final repo = ref.read(repoProvider);
              try {
                final id = await repo.applySchool(
                  ownerUid: uid,
                  name: _name.text.trim(),
                  area: _area.text.trim(),
                  province: _province,
                  phone: _phone.text.trim(),
                  codes: _codes.toList(),
                  priceFrom: int.tryParse(_price.text.trim()),
                  about: _about.text.trim(),
                  address: _address.text.trim(),
                  lat: _lat,
                  lng: _lng,
                );
                for (final e in _docs.entries) {
                  final ext = (e.value.extension ?? 'pdf').toLowerCase();
                  final type = ext == 'pdf' ? 'application/pdf' : 'image/${ext == 'jpg' ? 'jpeg' : ext}';
                  final url = await repo.uploadBytes('schools/$id/docs/${e.key}.$ext', e.value.bytes!, type);
                  await repo.setSchoolDoc(id, e.key, url);
                }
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
