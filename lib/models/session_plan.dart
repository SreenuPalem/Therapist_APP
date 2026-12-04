import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/motion.dart';
import '../widgets/motion_session_ui.dart';

/// Kinds of steps that can go in a session. Each one runs an existing mode
/// of the app with its usual robot commands.
enum StepKind { trajectory, playMotion, freeMode, strength, rest }

extension StepKindX on StepKind {
  String get label => switch (this) {
        StepKind.trajectory => 'Trajectory Motion',
        StepKind.playMotion => 'Play Motion',
        StepKind.freeMode => 'Free Mode',
        StepKind.strength => 'Strength Test',
        StepKind.rest => 'Rest',
      };

  String get short => switch (this) {
        StepKind.trajectory => 'Trajectory',
        StepKind.playMotion => 'Play Motion',
        StepKind.freeMode => 'Free Mode',
        StepKind.strength => 'Strength Test',
        StepKind.rest => 'Rest',
      };

  String get blurb => switch (this) {
        StepKind.trajectory => 'Path-based motion',
        StepKind.playMotion => 'Replay saved motion',
        StepKind.freeMode => 'Force guided movement',
        StepKind.strength => 'Isometric / Isokinetic / Elastic',
        StepKind.rest => 'Recovery interval',
      };

  IconData get icon => switch (this) {
        StepKind.trajectory => Icons.timeline_rounded,
        StepKind.playMotion => Icons.play_arrow_rounded,
        StepKind.freeMode => Icons.all_inclusive_rounded,
        StepKind.strength => Icons.fitness_center_rounded,
        StepKind.rest => Icons.timer_outlined,
      };

  Color get color => switch (this) {
        StepKind.trajectory => const Color(0xFF1E6FD9),
        StepKind.playMotion => const Color(0xFF3B9BF5),
        StepKind.freeMode => const Color(0xFF7C5CDB),
        StepKind.strength => const Color(0xFF12A06A),
        StepKind.rest => const Color(0xFF1E6FD9),
      };

  bool get usesMotionSettings => this == StepKind.trajectory || this == StepKind.playMotion;
}

/// Free Mode variants, as on the Free Mode page.
const freeModeKinds = {'free': 'Independent', 'restricted': 'Restricted', 'motion': 'Play in Motion'};

/// Strength tests, as on the Strength Test page.
const strengthKinds = {'isometric': 'Isometric', 'isokinetic': 'Isokinetic', 'elastic': 'Elastic'};

/// Visual-feedback games a step can be paired with. The choice is saved with
/// the step; during the step the app streams the robot position to the
/// Unity computer as Free Mode already does.
class GameOption {
  final String id;
  final String name;
  final IconData icon;
  final List<Color> colors;
  const GameOption(this.id, this.name, this.icon, this.colors);
}

const games = [
  GameOption('none', 'None', Icons.block_rounded, [Color(0xFFF1F4F9), Color(0xFFE3E9F2)]),
  GameOption('tunnel', 'Tunnel Drive', Icons.blur_circular_rounded, [Color(0xFF6A5AF9), Color(0xFFE5508C)]),
  GameOption('balloon', 'Balloon Pop', Icons.bubble_chart_rounded, [Color(0xFFFF8A8A), Color(0xFFE53958)]),
  GameOption('target', 'Target Hit', Icons.gps_fixed_rounded, [Color(0xFFFFB4B4), Color(0xFFD7263D)]),
  GameOption('fruit', 'Fruit Catch', Icons.eco_rounded, [Color(0xFFB6E36B), Color(0xFF3DA35D)]),
];

GameOption gameById(String id) => games.firstWhere((g) => g.id == id, orElse: () => games.first);

/// One step in the session.
class SessionStep {
  final Key key = UniqueKey();
  final StepKind kind;

  /// Saved trajectory name or saved motion id (Trajectory, Play Motion,
  /// Isokinetic, and the path for Play in Motion).
  String? refId;

  /// Display name of [refId].
  String? refName;

  /// Mode, thresholds, speed, sets, reps and rests (Trajectory / Play Motion,
  /// and sets / reps for Isokinetic).
  MotionSettings settings;

  /// Free Mode variant ('free', 'restricted', 'motion') or strength test
  /// ('isometric', 'isokinetic', 'elastic').
  String variant;

  /// Run time for timed steps (Free Mode, Isometric, Elastic), in minutes.
  int plannedMinutes;

  /// Length of a Rest step, or rest after a Free Mode / Strength step.
  int restSeconds;

  /// Free Mode: six thresholds (M1 fwd, M1 bwd, M2 fwd, M2 bwd, M3 fwd, M3 bwd).
  List<double> freeThresholds;

  /// Free Mode Restricted: X, Y, Z limits in cm.
  List<double> limitsCm;

  /// Free Mode speed (0.5 to 2.0) or Play in Motion speed (0.5 to 20).
  double freeSpeed;
  double motionSpeed;

  /// Unity computer for the game stream.
  String unityIp;

  /// Elastic test inputs.
  double elasticInitialKg;
  double elasticIncrementKg;

  /// Game picked for visual feedback ('none' for no game).
  String game;

  /// One value for all motors in the threshold editor.
  bool commonThresholds;

  SessionStep({
    required this.kind,
    this.refId,
    this.refName,
    MotionSettings? settings,
    String? variant,
    int? plannedMinutes,
    int? restSeconds,
    List<double>? freeThresholds,
    List<double>? limitsCm,
    this.freeSpeed = 1.0,
    this.motionSpeed = 2.0,
    this.unityIp = '192.168.0.14',
    this.elasticInitialKg = 1.0,
    this.elasticIncrementKg = 1.0,
    this.game = 'none',
    this.commonThresholds = false,
  })  : settings = settings ?? MotionSettings(sets: 1, reps: 10, restAfterSeconds: 30),
        variant = variant ?? (kind == StepKind.strength ? 'isometric' : 'free'),
        plannedMinutes = plannedMinutes ?? 2,
        restSeconds = restSeconds ?? (kind == StepKind.rest ? 60 : 30),
        freeThresholds = freeThresholds ?? [1.0, 1.5, 1.2, 1.8, 0.8, 1.1],
        limitsCm = limitsCm ?? [15, 15, 15];

  SessionStep copy() => SessionStep.fromJson(toJson());

  /// Rest that follows this step in the runner.
  int get restAfter => switch (kind) {
        StepKind.rest => 0,
        StepKind.trajectory || StepKind.playMotion => settings.restAfterSeconds,
        _ => restSeconds,
      };

  bool get isTimed =>
      kind == StepKind.freeMode || (kind == StepKind.strength && variant != 'isokinetic');

  /// Rough length in seconds, for the totals. Motion length depends on the
  /// recorded path, so it is estimated at about 6 s a repetition at 1x speed.
  int estimateSeconds() {
    int motion() => (settings.sets * settings.reps * 6 / settings.speed).round() + settings.setRestTotal;
    switch (kind) {
      case StepKind.trajectory:
      case StepKind.playMotion:
        return motion() + settings.restAfterSeconds;
      case StepKind.freeMode:
        return plannedMinutes * 60 + restSeconds;
      case StepKind.strength:
        return (variant == 'isokinetic' ? motion() : plannedMinutes * 60) + restSeconds;
      case StepKind.rest:
        return restSeconds;
    }
  }

  String get title => kind.label;

  /// Short facts for the step row: "Assistive | Side Arc | Tunnel Drive".
  List<String> get facts {
    final g = game == 'none' ? null : gameById(game).name;
    switch (kind) {
      case StepKind.trajectory:
      case StepKind.playMotion:
        return [
          settings.mode.label,
          refName ?? 'Choose ${kind == StepKind.trajectory ? 'a path' : 'a motion'}',
          '${settings.sets} × ${settings.reps}',
          if (g != null) g,
        ];
      case StepKind.freeMode:
        return [
          freeModeKinds[variant] ?? variant,
          if (variant == 'motion') refName ?? 'Choose a path',
          '$plannedMinutes min',
          if (g != null) g,
        ];
      case StepKind.strength:
        return [
          strengthKinds[variant] ?? variant,
          if (variant == 'elastic') '${elasticInitialKg.toStringAsFixed(1)} kg +${elasticIncrementKg.toStringAsFixed(1)}',
          if (variant == 'isokinetic') ...[refName ?? 'Choose a motion', '${settings.sets} × ${settings.reps}'],
          if (variant != 'isokinetic') '$plannedMinutes min',
          if (g != null) g,
        ];
      case StepKind.rest:
        return ['Recovery before the next step'];
    }
  }

  /// A problem that stops the session from starting, or null.
  String? validate() {
    bool badKg(double v) => !v.isFinite || v <= 0 || v > 50;
    switch (kind) {
      case StepKind.trajectory:
      case StepKind.playMotion:
        if (refId == null) {
          return kind == StepKind.trajectory ? 'choose a saved path' : 'choose a recorded motion';
        }
        return settings.validate();
      case StepKind.freeMode:
        if (freeThresholds.length != 6 || freeThresholds.any(badKg)) {
          return 'all six thresholds must be above 0 and at most 50 kg';
        }
        if (variant == 'restricted' && limitsCm.any((v) => !v.isFinite || v <= 0)) {
          return 'enter X, Y and Z limits above 0 cm';
        }
        if (variant == 'motion' && refId == null) return 'choose a saved path for Play in Motion';
        if (!RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').hasMatch(unityIp.trim())) {
          return 'enter the Unity computer IP address (Advanced options)';
        }
        return null;
      case StepKind.strength:
        if (variant == 'isokinetic' && refId == null) return 'choose a recorded motion';
        if (variant == 'elastic' && (elasticInitialKg <= 0 || elasticIncrementKg < 0)) {
          return 'initial threshold must be above 0 kg and increment 0 kg or more';
        }
        return null;
      case StepKind.rest:
        return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'refId': refId,
        'refName': refName,
        'variant': variant,
        'plannedMinutes': plannedMinutes,
        'restSeconds': restSeconds,
        'freeThresholds': freeThresholds,
        'limitsCm': limitsCm,
        'freeSpeed': freeSpeed,
        'motionSpeed': motionSpeed,
        'unityIp': unityIp,
        'elasticInitialKg': elasticInitialKg,
        'elasticIncrementKg': elasticIncrementKg,
        'game': game,
        'commonThresholds': commonThresholds,
        'settings': {
          'mode': settings.mode.name,
          'thresholds': settings.thresholds,
          'speed': settings.speed,
          'sets': settings.sets,
          'reps': settings.reps,
          'setRest': settings.setRestSeconds,
          'restAfter': settings.restAfterSeconds,
        },
      };

  factory SessionStep.fromJson(Map<String, dynamic> j) {
    // Older templates had a separate 'game' kind: that was Free Mode.
    final rawKind = j['kind'] == 'game' ? 'freeMode' : j['kind'];
    final kind = StepKind.values.firstWhere((k) => k.name == rawKind, orElse: () => StepKind.rest);
    final s = Map<String, dynamic>.from((j['settings'] as Map?) ?? const {});
    final mode = PlaybackMode.values.firstWhere((m) => m.name == s['mode'], orElse: () => PlaybackMode.passive);
    List<double>? nums(Object? v) => (v as List?)?.map((e) => (e as num).toDouble()).toList();
    double num_(Object? v, double d) => (v as num?)?.toDouble() ?? d;
    return SessionStep(
      kind: kind,
      refId: j['refId'] as String?,
      refName: j['refName'] as String?,
      variant: j['variant'] as String?,
      plannedMinutes: (j['plannedMinutes'] as num?)?.toInt(),
      restSeconds: (j['restSeconds'] as num?)?.toInt(),
      freeThresholds: nums(j['freeThresholds']),
      limitsCm: nums(j['limitsCm']),
      freeSpeed: num_(j['freeSpeed'], 1.0),
      motionSpeed: num_(j['motionSpeed'], 2.0),
      unityIp: j['unityIp']?.toString() ?? '192.168.0.14',
      elasticInitialKg: num_(j['elasticInitialKg'], 1.0),
      elasticIncrementKg: num_(j['elasticIncrementKg'], 1.0),
      game: j['game']?.toString() ?? (j['kind'] == 'game' ? 'balloon' : 'none'),
      commonThresholds: j['commonThresholds'] == true,
      settings: MotionSettings(
        mode: mode,
        thresholds: nums(s['thresholds']),
        speed: num_(s['speed'], 1.0),
        sets: (s['sets'] as num?)?.toInt() ?? 1,
        reps: (s['reps'] as num?)?.toInt() ?? 10,
        setRestSeconds: (s['setRest'] as num?)?.toInt() ?? 0,
        restAfterSeconds: (s['restAfter'] as num?)?.toInt() ?? 30,
      ),
    );
  }
}

/// A named session saved for reuse.
class SessionTemplate {
  final String name;
  final DateTime savedAt;
  final List<SessionStep> steps;

  SessionTemplate(this.name, this.savedAt, this.steps);

  Map<String, dynamic> toJson() => {
        'name': name,
        'savedAt': savedAt.toIso8601String(),
        'steps': steps.map((s) => s.toJson()).toList(),
      };

  factory SessionTemplate.fromJson(Map<String, dynamic> j) => SessionTemplate(
        j['name']?.toString() ?? 'Session',
        DateTime.tryParse(j['savedAt']?.toString() ?? '') ?? DateTime.now(),
        [
          for (final s in (j['steps'] as List? ?? const []))
            if (s is Map) SessionStep.fromJson(Map<String, dynamic>.from(s)),
        ],
      );
}

/// Saved session templates, kept on this tablet.
class SessionTemplateStore {
  SessionTemplateStore._();
  static final SessionTemplateStore instance = SessionTemplateStore._();

  static const _key = 'therabot_session_templates_v1';

  Future<List<SessionTemplate>> list() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return [];
      final data = jsonDecode(raw);
      if (data is! List) return [];
      return [
        for (final t in data)
          if (t is Map) SessionTemplate.fromJson(Map<String, dynamic>.from(t)),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> save(SessionTemplate t) async {
    final all = (await list()).where((e) => e.name != t.name).toList()..insert(0, t);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(all.map((e) => e.toJson()).toList()));
  }

  Future<void> delete(String name) async {
    final all = (await list()).where((e) => e.name != name).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(all.map((e) => e.toJson()).toList()));
  }
}
