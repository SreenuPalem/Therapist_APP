import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'patient_store.dart';

/// One therapy session run in a mode (Play Motion, Trajectory, Free Mode...)
/// for a patient. Strength tests and recordings are stored separately.
class TherapySession {
  final String id;
  final String patientId;
  final String mode;
  final DateTime startedAt;
  final Duration duration;
  final bool completed;

  /// One-line description, e.g. "2 motions · Assistive · 3 × 10".
  final String summary;

  /// Plain JSON settings and results (motions, sets, reps, speed, range...).
  final Map<String, dynamic> details;

  const TherapySession({
    required this.id,
    required this.patientId,
    required this.mode,
    required this.startedAt,
    required this.duration,
    required this.completed,
    this.summary = '',
    this.details = const {},
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'patientId': patientId,
        'mode': mode,
        'startedAt': startedAt.toIso8601String(),
        'durationMs': duration.inMilliseconds,
        'completed': completed,
        'summary': summary,
        'details': details,
      };

  factory TherapySession.fromJson(Map<String, dynamic> j) => TherapySession(
        id: j['id'].toString(),
        patientId: j['patientId'].toString(),
        mode: j['mode']?.toString() ?? 'Session',
        startedAt: DateTime.parse(j['startedAt'] as String),
        duration: Duration(milliseconds: (j['durationMs'] as num?)?.toInt() ?? 0),
        completed: j['completed'] != false,
        summary: j['summary']?.toString() ?? '',
        details: Map<String, dynamic>.from((j['details'] as Map?) ?? const {}),
      );
}

/// Stores therapy sessions as one JSON file each in the documents folder.
class SessionLogStorage {
  SessionLogStorage._();
  static final SessionLogStorage instance = SessionLogStorage._();

  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/sessions');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> save(TherapySession s) async {
    final dir = await _dir();
    await File('${dir.path}/${s.id}.json').writeAsString(jsonEncode(s.toJson()));
  }

  Future<List<TherapySession>> listAll() async {
    final dir = await _dir();
    final out = <TherapySession>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        out.add(TherapySession.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>));
      } catch (_) {}
    }
    out.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return out;
  }

  Future<void> deleteForPatient(String patientId) async {
    for (final s in await listAll()) {
      if (s.patientId != patientId) continue;
      final dir = await _dir();
      final f = File('${dir.path}/${s.id}.json');
      if (await f.exists()) await f.delete();
    }
  }

  Future<void> clearAll() async {
    final dir = await _dir();
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

/// Times one session in a mode and saves it for the active patient.
///
/// Call [begin] when the robot starts and [end] when it stops, finishes or
/// the page closes. Nothing is saved when no patient is active or the
/// session lasted under [minDuration].
class SessionLogger {
  SessionLogger(this.mode);

  static const Duration minDuration = Duration(seconds: 5);

  final String mode;
  DateTime? _startedAt;
  Map<String, dynamic> _details = {};

  bool get active => _startedAt != null;

  void begin([Map<String, dynamic> details = const {}]) {
    _startedAt = DateTime.now();
    _details = Map.of(details);
  }

  Future<TherapySession?> end({
    bool completed = true,
    String summary = '',
    Map<String, dynamic> details = const {},
  }) async {
    final started = _startedAt;
    _startedAt = null;
    if (started == null) return null;
    final patient = PatientStore.instance.activePatient.value;
    final duration = DateTime.now().difference(started);
    if (patient == null || duration < minDuration) return null;
    final session = TherapySession(
      id: '${started.millisecondsSinceEpoch}_${mode.hashCode.abs()}',
      patientId: patient.id,
      mode: mode,
      startedAt: started,
      duration: duration,
      completed: completed,
      summary: summary,
      details: {..._details, ...details},
    );
    try {
      await SessionLogStorage.instance.save(session);
    } catch (_) {
      return null;
    }
    return session;
  }
}
