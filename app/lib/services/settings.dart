import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Per-device accessibility and data settings (Access screen).
class AccessSettings {
  const AccessSettings({
    this.textScale = 1.0,
    this.readAloud = false,
    this.captions = true,
    this.highContrast = false,
    this.colourBlindMarks = true,
    this.reduceMotion = false,
    this.dataSaver = true,
    this.offline = false,
  });

  final double textScale;
  final bool readAloud;
  final bool captions;
  final bool highContrast;
  final bool colourBlindMarks;
  final bool reduceMotion;
  final bool dataSaver;
  final bool offline;

  AccessSettings copyWith({
    double? textScale,
    bool? readAloud,
    bool? captions,
    bool? highContrast,
    bool? colourBlindMarks,
    bool? reduceMotion,
    bool? dataSaver,
    bool? offline,
  }) =>
      AccessSettings(
        textScale: textScale ?? this.textScale,
        readAloud: readAloud ?? this.readAloud,
        captions: captions ?? this.captions,
        highContrast: highContrast ?? this.highContrast,
        colourBlindMarks: colourBlindMarks ?? this.colourBlindMarks,
        reduceMotion: reduceMotion ?? this.reduceMotion,
        dataSaver: dataSaver ?? this.dataSaver,
        offline: offline ?? this.offline,
      );
}

class AccessSettingsNotifier extends StateNotifier<AccessSettings> {
  AccessSettingsNotifier() : super(const AccessSettings()) {
    _load();
  }

  SharedPreferences? _prefs;

  Future<void> _load() async {
    final p = _prefs = await SharedPreferences.getInstance();
    state = AccessSettings(
      textScale: p.getDouble('textScale') ?? 1.0,
      readAloud: p.getBool('readAloud') ?? false,
      captions: p.getBool('captions') ?? true,
      highContrast: p.getBool('highContrast') ?? false,
      colourBlindMarks: p.getBool('colourBlindMarks') ?? true,
      reduceMotion: p.getBool('reduceMotion') ?? false,
      dataSaver: p.getBool('dataSaver') ?? true,
      offline: p.getBool('offline') ?? false,
    );
  }

  Future<void> update(AccessSettings next) async {
    state = next;
    final p = _prefs ??= await SharedPreferences.getInstance();
    await Future.wait([
      p.setDouble('textScale', next.textScale),
      p.setBool('readAloud', next.readAloud),
      p.setBool('captions', next.captions),
      p.setBool('highContrast', next.highContrast),
      p.setBool('colourBlindMarks', next.colourBlindMarks),
      p.setBool('reduceMotion', next.reduceMotion),
      p.setBool('dataSaver', next.dataSaver),
      p.setBool('offline', next.offline),
    ]);
  }
}

final accessSettingsProvider =
    StateNotifierProvider<AccessSettingsNotifier, AccessSettings>((_) => AccessSettingsNotifier());
