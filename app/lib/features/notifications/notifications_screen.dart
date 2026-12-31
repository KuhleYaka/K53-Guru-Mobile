import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../services/push.dart';

/// Which push notifications this phone gets.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _on = <String, bool>{};

  static const _items = [
    (PushTopic.classes, 'Live classes', 'New classes, a reminder 10 minutes before, and "live now".'),
    (PushTopic.news, 'News from the K53 Guru', 'New lessons, tips and announcements.'),
  ];

  @override
  void initState() {
    super.initState();
    for (final i in _items) {
      Push.wants(i.$1).then((v) {
        if (mounted) setState(() => _on[i.$1] = v);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const K53TopBar(title: 'Notifications'),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            for (final i in _items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: K53Card(
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _on[i.$1] ?? true,
                    title: Text(i.$2, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(i.$3),
                    onChanged: (v) {
                      setState(() => _on[i.$1] = v);
                      Push.setWants(i.$1, v);
                    },
                  ),
                ),
              ),
            const SizedBox(height: 8),
            const Text('Booking and lay-buy updates are always sent, so you never miss a payment.',
                style: TextStyle(color: K53Colors.muted)),
          ],
        ),
      );
}
