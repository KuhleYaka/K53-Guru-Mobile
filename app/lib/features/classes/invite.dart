import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import 'classes_screens.dart' show classWhen;

/// Web page that opens the class in the app, or shows where to download it.
const inviteBase = String.fromEnvironment('INVITE_BASE', defaultValue: 'https://kuhleyaka.github.io/K53-Guru-Mobile/join/');

/// Link to a class that anyone can open: in the app if installed, else the download page.
String classInviteUrl(ClassSession c) => Uri.parse(inviteBase).replace(queryParameters: {
      'c': c.id,
      't': c.title,
      'w': classWhen(c),
    }).toString();

String classInviteText(ClassSession c) =>
    'Join my K53 Guru live class "${c.title}" (${classWhen(c)}). Tap to join: ${classInviteUrl(c)}';

/// Share sheet: copy the link or send it on WhatsApp, SMS or email.
Future<void> showClassInvite(BuildContext context, ClassSession c) => showModalBottomSheet(
      context: context,
      backgroundColor: K53Colors.paper,
      showDragHandle: true,
      builder: (sheet) {
        final url = classInviteUrl(c);
        final text = classInviteText(c);
        Future<void> open(Uri uri) async {
          if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && sheet.mounted) {
            showSnack(sheet, 'No app found for that. Copy the link instead.');
          }
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('INVITE TO CLASS', style: K53Style.display(26)),
            const Text('Anyone with the link can join in the K53 Guru app. '
                'People without the app get a download link first.'),
            const SizedBox(height: 10),
            K53Card(
              padding: const EdgeInsets.all(10),
              child: SelectableText(url, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 12),
            K53Button(
              label: 'Copy link',
              icon: Icons.link,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (sheet.mounted) showSnack(sheet, 'Link copied. Paste it in any chat.');
              },
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.chat),
                  label: const Text('WhatsApp'),
                  onPressed: () => open(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.sms),
                  label: const Text('SMS'),
                  onPressed: () => open(Uri(scheme: 'sms', queryParameters: {'body': text})),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.email),
                  label: const Text('Email'),
                  onPressed: () => open(Uri(scheme: 'mailto', queryParameters: {
                    'subject': 'K53 Guru live class: ${c.title}',
                    'body': text,
                  })),
                ),
              ),
            ]),
          ]),
        );
      },
    );
