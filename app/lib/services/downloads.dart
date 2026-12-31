import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A lesson video saved on the phone for watching without data.
class DownloadedLesson {
  const DownloadedLesson({required this.id, required this.title, required this.bytes});
  final String id;
  final String title;
  final int bytes;

  String get size => bytes > 1024 * 1024 ? '${(bytes / 1024 / 1024).toStringAsFixed(0)} MB' : '${(bytes / 1024).ceil()} KB';
}

/// Offline lessons (premium). Files live in the app's private folder.
class Downloads {
  static const _key = 'downloads.v1';
  static bool get supported => !kIsWeb;

  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/lessons');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> _file(String lessonId) async => File('${(await _dir()).path}/$lessonId.mp4');

  /// The saved file for a lesson, or null.
  static Future<File?> fileFor(String lessonId) async {
    if (!supported) return null;
    final f = await _file(lessonId);
    return await f.exists() ? f : null;
  }

  static Future<Map<String, String>> _titles() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    return raw == null ? {} : Map<String, String>.from(jsonDecode(raw) as Map);
  }

  static Future<void> _saveTitles(Map<String, String> t) async =>
      (await SharedPreferences.getInstance()).setString(_key, jsonEncode(t));

  /// Downloads [url] for [lessonId]. [onProgress] gets 0..1 (or -1 when the size is unknown).
  static Future<void> download({
    required String lessonId,
    required String title,
    required String url,
    void Function(double progress)? onProgress,
  }) async {
    final target = await _file(lessonId);
    final part = File('${target.path}.part');
    final client = HttpClient();
    try {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      if (res.statusCode != 200) throw HttpException('Download failed (${res.statusCode})');
      final total = res.contentLength;
      var got = 0;
      final sink = part.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(total > 0 ? got / total : -1);
      }
      await sink.close();
      await part.rename(target.path);
      final titles = await _titles();
      titles[lessonId] = title;
      await _saveTitles(titles);
    } catch (_) {
      if (await part.exists()) await part.delete();
      rethrow;
    } finally {
      client.close();
    }
  }

  static Future<void> remove(String lessonId) async {
    final f = await fileFor(lessonId);
    if (f != null) await f.delete();
    final titles = await _titles()..remove(lessonId);
    await _saveTitles(titles);
  }

  static Future<List<DownloadedLesson>> list() async {
    if (!supported) return const [];
    final titles = await _titles();
    final out = <DownloadedLesson>[];
    for (final e in titles.entries) {
      final f = await fileFor(e.key);
      if (f != null) out.add(DownloadedLesson(id: e.key, title: e.value, bytes: await f.length()));
    }
    return out;
  }
}
