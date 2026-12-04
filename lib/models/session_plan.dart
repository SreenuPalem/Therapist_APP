import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/motion.dart';
import '../widgets/motion_session_ui.dart';

/// Kinds of steps that can go in a session cart. Each one runs an existing
/// mode of the app with its usual robot commands.
enum StepKind { trajectory, playMotion, freeMode, game, strength, rest }

extension StepKindX on StepKind {
  String get label => switch (this) {
        StepKind.trajectory => 'Trajectory Motion',
        StepKind.playMotion => 'Play Motion',
        StepKind.freeMode => 'Free Mode',
        StepKind.game => 'Game Mode',
        StepKind.strength => 'Strength Test',
        StepKind.rest => 'Rest',
      };

  String get blurb => switch (this) {
        StepKind.trajectory => 'Run a saved path\n(Passive / Assistive / Resistive)',
        StepKind.playMotion => 'Run a recorded motion\n(Passive / Assistive / Resistive)',
        StepKind.freeMode => 'Patient-guided movement\n(Free / Restricted)',
        StepKind.game => 'Free Mode with the Unity game\nor Play in Motion',
        StepKind.strength => 'Isometric / Isokinetic / Elastic',
        StepKind.rest => 'Add a rest interval',
      };

  IconData get icon => switch (this) {
        StepKind.trajectory => Icons.timeline_rounded,
        StepKind.playMotion => Icons.play_arrow_rounded,
        StepKind.freeMode => Icons.all_inclusive_rounded,
        StepKind.game => Icons.sports_esports_rounded,
        StepKind.strength => Icons.fitness_center_rounded,
        StepKind.rest => Icons.schedule_rounded,
      };

  Color get color => switch (this) {
        StepKind.trajectory => const Color(0xFF1E6FD9),
        StepKind.playMotion => const Color(0xFF3B9BF5),
        StepKind.freeMode => const Color(0xFF7C5CDB),
        StepKind.game => const Color(0xFF9B5CDB),
        StepKind.strength => const Color(0xFF12A06A),
        StepKind.rest => const Color(0xFF66768F),
      };

  bool get usesMotionSettings => this == StepKind.trajectory || this == StepKind.playMotion;
}

/// Free Mode variants, as on the Free Mode page.
const freeModeKinds = {'free': 'Free', 'restricted': 'Restricted', 'motion': 'Play in Motion'};

/// Strength tests, as on the Strength Test page.
const strengthKinds = {'isometric': 'Isometric', 'isokinetic': 'Isokinetic', 'elastic': 'Elastic'};

/// One step in the cart.
class SessionStep {
  final Key key = UniqueKey();
  final StepKind kind;

  /// Saved trajectory name or saved motion id.
  String? refId;

  /// Display name of [refId].
  String? refName;

  /// Mode, thresholds, speed, sets, reps and rests (Trajectory / Play Motion).
  MotionSettings settings;

  /// Free Mode / Game variant ('free', 'restricted', 'motion') or strength
  /// test ('isometric', 'isokinetic', 'elastic').
  String variant;

  /// Planned minutes for therapist-led steps (Free Mode, Game, Strength).
  int plannedMinutes;

  /// Length of a Rest step, or rest after this step for other steps.
  int restSeconds;

  SessionStep({
    required this.kind,
    this.refId,
    this.refName,
    MotionSettings? settings,
    String? variant,
    int? plannedMinutes,
    int? restSeconds,
  })  : settings = settings ?? MotionSettings(sets: 1, reps: 10, restAfterSeconds: 30),
        variant = variant ??
            switch (kind) {
              StepKind.strength => 'isometric',
              StepKind.game => 'free',
              _ => 'free',
            },
        plannedMinutes = plannedMinutes ?? (kind == StepKind.strength ? 3 : 2),
        restSeconds = restSeconds ?? (kind == StepKind.rest ? 60 : 0);

  SessionStep copy() => SessionStep(
        kind: kind,
        refId: refId,
        refName: refName,
        settings: settings.copy()..restAfterSeconds = settings.restAfterSeconds,
        variant: variant,
        plannedMinutes: plannedMinutes,
        restSeconds: restSeconds,
      );

  /// Rest that follows this step in the runner.
  int get restAfter => kind.usesMotionSettings ? settings.restAfterSeconds : (kind == StepKind.rest ? 0 : restSeconds);

  /// Rough length in seconds, for the totals. Motion length depends on the
  /// recorded path, so it is estimated at about 6 s a repetition at 1x speed.
  int estimateSeconds() {
    switch (kind) {
      case StepKind.trajectory:
      case StepKind.playMotion:
        final reps = settings.sets * settings.reps;
        final work = (reps * 6 / settings.speed).round();
        return work + settings.setRestTotal + settings.restAfterSeconds;
      case StepKind.freeMode:
      case StepKind.game:
      case StepKind.strength:
        return plannedMinutes * 60 + restSeconds;
      case StepKind.rest:
        return restSeconds;
    }
  }

  String get title => switch (kind) {
        StepKind.game => 'Free Mode – Game',
        _ => kind.label,
      };

  /// Short facts for the step row, like the reference: "Passive | 3 × 10 | Rest 30 s".
  List<String> get facts {
    switch (kind) {
      case StepKind.trajectory:
      case StepKind.playMotion:
        return [
          settings.mode.label,
          refName ?? 'Choose ${kind == StepKind.trajectory ? 'a path' : 'a motion'}',
          '${settings.sets} × ${settings.reps}',
          '${settings.speed.toStringAsFixed(1)}x',
          if (settings.restAfterSeconds > 0) 'Rest ${settings.restAfterSeconds} s',
        ];
      case StepKind.freeMode:
      case StepKind.game:
        return [
          freeModeKinds[variant] ?? variant,
          if (kind == StepKind.game) variant == 'motion' ? 'Play in Motion' : 'Unity game',
          '$plannedMinutes min',
          if (restSeconds > 0) 'Rest $restSeconds s',
        ];
      case StepKind.strength:
        return [
          strengthKinds[variant] ?? variant,
          '$plannedMinutes min',
          if (restSeconds > 0) 'Rest $restSeconds s',
        ];
      case StepKind.rest:
        return ['Pause before the next step'];
    }
  }

  /// A problem that stops the session from starting, or null.
  String? validate() {
    if (kind.usesMotionSettings) {
      if (refId == null) {
        return kind == StepKind.trajectory ? 'choose a saved path' : 'choose a recorded motion';
      }
      return settings.validate();
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'refId': refId,
        'refName': refName,
        'variant': variant,
        'plannedMinutes': plannedMinutes,
        'restSeconds': restSeconds,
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
    final kind = StepKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => StepKind.rest);
    final s = Map<String, dynamic>.from((j['settings'] as Map?) ?? const {});
    final mode = PlaybackMode.values.firstWhere((m) => m.name == s['mode'], orElse: () => PlaybackMode.passive);
    return SessionStep(
      kind: kind,
      refId: j['refId'] as String?,
      refName: j['refName'] as String?,
      variant: j['variant'] as String?,
      plannedMinutes: (j['plannedMinutes'] as num?)?.toInt(),
      restSeconds: (j['restSeconds'] as num?)?.toInt(),
      settings: MotionSettings(
        mode: mode,
        thresholds: (s['thresholds'] as List?)?.map((e) => (e as num).toDouble()).toList(),
        speed: (s['speed'] as num?)?.toDouble() ?? 1.0,
        sets: (s['sets'] as num?)?.toInt() ?? 1,
        reps: (s['reps'] as num?)?.toInt() ?? 10,
        setRestSeconds: (s['setRest'] as num?)?.toInt() ?? 0,
        restAfterSeconds: (s['restAfter'] as num?)?.toInt() ?? 30,
      ),
    );
  }
}

/// A named cart saved for reuse.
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
