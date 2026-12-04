import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/motion.dart';
import '../services/ble_link.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/motion_session_ui.dart';

/// A trajectory waypoint. Coordinates are in cm, matching the existing
/// BloomRehab trajectory/BLE interface.
class TrajectoryPoint {
  final double x;
  final double y;
  final double z;
  final bool captured;

  const TrajectoryPoint(this.x, this.y, this.z, {this.captured = false});

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
        'z': z,
        'captured': captured,
      };

  factory TrajectoryPoint.fromJson(Map<String, dynamic> json) {
    return TrajectoryPoint(
      (json['x'] as num?)?.toDouble() ?? 0,
      (json['y'] as num?)?.toDouble() ?? 0,
      (json['z'] as num?)?.toDouble() ?? 0,
      captured: json['captured'] == true,
    );
  }
}

class SavedTrajectory {
  String name;
  final List<TrajectoryPoint> points;
  int sets;
  int reps;
  int restSeconds;

  SavedTrajectory({
    required this.name,
    required List<TrajectoryPoint> points,
    this.sets = 1,
    this.reps = 1,
    this.restSeconds = 0,
  }) : points = List.unmodifiable(points);

  Map<String, dynamic> toJson() => {
        'name': name,
        'points': points.map((p) => p.toJson()).toList(),
        'sets': sets,
        'reps': reps,
        'restSeconds': restSeconds,
      };

  factory SavedTrajectory.fromJson(Map<String, dynamic> json) {
    final raw = json['points'];
    final parsed = <TrajectoryPoint>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          parsed.add(
            TrajectoryPoint.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    return SavedTrajectory(
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : 'Saved Trajectory',
      points: parsed,
      sets: (((json['sets'] as num?)?.toInt() ?? 1).clamp(1, 20)).toInt(),
      reps: (((json['reps'] as num?)?.toInt() ?? 1).clamp(1, 50)).toInt(),
      restSeconds: (((json['restSeconds'] as num?)?.toInt() ?? 0).clamp(0, 600)).toInt(),
    );
  }
}

enum PathType { none, line, arc, mixed }

extension PathTypeLabel on PathType {
  String get label {
    switch (this) {
      case PathType.none:
        return 'NONE';
      case PathType.line:
        return 'LINE';
      case PathType.arc:
        return 'ARC';
      case PathType.mixed:
        return 'MIXED';
    }
  }

  String get description {
    switch (this) {
      case PathType.none:
        return 'Add at least two points.';
      case PathType.line:
        return 'The points are collinear and form a straight path.';
      case PathType.arc:
        return 'The points fit a circular arc within the selected tolerance.';
      case PathType.mixed:
        return 'The points do not fit one straight line or one circular arc.';
    }
  }
}

class _V3 {
  final double x;
  final double y;
  final double z;

  const _V3(this.x, this.y, this.z);

  _V3 operator +(_V3 o) => _V3(x + o.x, y + o.y, z + o.z);
  _V3 operator -(_V3 o) => _V3(x - o.x, y - o.y, z - o.z);
  _V3 operator -() => _V3(-x, -y, -z);
  _V3 operator *(double s) => _V3(x * s, y * s, z * s);

  double dot(_V3 o) => x * o.x + y * o.y + z * o.z;

  _V3 cross(_V3 o) => _V3(
        y * o.z - z * o.y,
        z * o.x - x * o.z,
        x * o.y - y * o.x,
      );

  double get length => math.sqrt(x * x + y * y + z * z);

  _V3 normalized() {
    final l = length;
    if (l < 1e-12) return const _V3(0, 0, 0);
    return this * (1 / l);
  }

  double distanceTo(_V3 o) => (this - o).length;
}

_V3 _v(TrajectoryPoint p) => _V3(p.x, p.y, p.z);

TrajectoryPoint _p(_V3 v, {bool captured = false}) =>
    TrajectoryPoint(v.x, v.y, v.z, captured: captured);

double _clampDouble(double v, double lo, double hi) =>
    math.max(lo, math.min(hi, v)).toDouble();

class PathAnalysis {
  final PathType type;
  final List<TrajectoryPoint> generated;
  final _V3? center;
  final double? radius;
  final double startAngle;
  final double endAngle;
  final double sweepAngle;
  final double pathLength;
  final double maxDeviation;
  final bool valid;

  const PathAnalysis({
    required this.type,
    required this.generated,
    required this.center,
    required this.radius,
    required this.startAngle,
    required this.endAngle,
    required this.sweepAngle,
    required this.pathLength,
    required this.maxDeviation,
    required this.valid,
  });

  factory PathAnalysis.empty() => const PathAnalysis(
        type: PathType.none,
        generated: <TrajectoryPoint>[],
        center: null,
        radius: null,
        startAngle: 0,
        endAngle: 0,
        sweepAngle: 0,
        pathLength: 0,
        maxDeviation: 0,
        valid: false,
      );
}

/// Geometry engine used only by the Flutter trajectory planner.
/// It never changes the existing ESP/Mega protocol.
class PathPlanner {
  static PathAnalysis analyze(
    List<TrajectoryPoint> points, {
    double tolerance = 1.0,
    double spacing = 1.0,
    String smoothing = 'Medium',
  }) {
    if (points.isEmpty) return PathAnalysis.empty();

    final double safeTolerance = math.max(0.01, tolerance).toDouble();
    final double safeSpacing = math.max(0.05, spacing).toDouble();

    if (points.length == 1) {
      return PathAnalysis(
        type: PathType.none,
        generated: List.of(points),
        center: null,
        radius: null,
        startAngle: 0,
        endAngle: 0,
        sweepAngle: 0,
        pathLength: 0,
        maxDeviation: 0,
        valid: true,
      );
    }

    final vs = points.map(_v).toList();
    final lineResult = _lineFit(vs);

    if (points.length == 2 || lineResult.maxDeviation <= safeTolerance) {
      final generated = smoothing == 'Off'
          ? List<TrajectoryPoint>.of(points)
          : _sampleLine(vs, safeSpacing);
      return PathAnalysis(
        type: PathType.line,
        generated: generated,
        center: null,
        radius: null,
        startAngle: 0,
        endAngle: 0,
        sweepAngle: 0,
        pathLength: _polylineLength(vs),
        maxDeviation: lineResult.maxDeviation,
        valid: true,
      );
    }

    final circle = _circleFit(vs);
    if (circle != null) {
      final fit = _circleDeviation(vs, circle);
      final planeError = _planeDeviation(vs, circle.normal);
      final double deviation = math.max(fit, planeError).toDouble();

      if (deviation <= safeTolerance) {
        final angles = _unwrapAngles(vs, circle.center, circle.e1, circle.e2);
        final generated = smoothing == 'Off'
            ? List<TrajectoryPoint>.of(points)
            : _sampleArc(
                circle,
                angles.first,
                angles.last,
                safeSpacing,
              );
        final sweep = (angles.last - angles.first);
        return PathAnalysis(
          type: PathType.arc,
          generated: generated,
          center: circle.center,
          radius: circle.radius,
          startAngle: _radToDeg(angles.first),
          endAngle: _radToDeg(angles.last),
          sweepAngle: _radToDeg(sweep),
          pathLength: circle.radius * sweep.abs(),
          maxDeviation: deviation,
          valid: true,
        );
      }
    }

    final generated = smoothing == 'Off'
        ? List<TrajectoryPoint>.of(points)
        : _sampleCatmullRom(vs, safeSpacing, smoothing);
    return PathAnalysis(
      type: PathType.mixed,
      generated: generated,
      center: null,
      radius: null,
      startAngle: 0,
      endAngle: 0,
      sweepAngle: 0,
      pathLength: _polylineLength(generated.map(_v).toList()),
      maxDeviation: smoothing == 'Off'
          ? 0.0
          : _mixedDeviation(vs, generated.map(_v).toList()),
      valid: generated.length >= 2,
    );
  }

  static ({double maxDeviation, _V3 origin, _V3 direction}) _lineFit(
    List<_V3> pts,
  ) {
    final a = pts.first;
    final b = pts.last;
    final d = (b - a).normalized();
    if (d.length < 1e-12) {
      return (
        maxDeviation: pts.skip(1).fold<double>(
              0,
              (m, p) => math.max(m, p.distanceTo(a)).toDouble(),
            ),
        origin: a,
        direction: const _V3(1, 0, 0),
      );
    }

    double maxDev = 0;
    for (final p in pts) {
      final rel = p - a;
      final projected = a + d * rel.dot(d);
      maxDev = math.max(maxDev, p.distanceTo(projected)).toDouble();
    }

    return (maxDeviation: maxDev, origin: a, direction: d);
  }

  static List<TrajectoryPoint> _sampleLine(
    List<_V3> pts,
    double spacing,
  ) {
    final a = pts.first;
    final b = pts.last;
    final distance = a.distanceTo(b);
    final int count = math.max(2, (distance / spacing).ceil() + 1).toInt();
    return List.generate(
      count,
      (i) => _p(a + (b - a) * (i / (count - 1))),
    );
  }

  static _CircleFit? _circleFit(List<_V3> pts) {
    if (pts.length < 3) return null;

    final a = pts.first;
    final c = pts.last;

    // Choose a middle point with the strongest non-collinearity.
    int bestIndex = pts.length ~/ 2;
    double bestCross = 0;
    for (int i = 1; i < pts.length - 1; i++) {
      final cross = (pts[i] - a).cross(c - a).length;
      if (cross > bestCross) {
        bestCross = cross;
        bestIndex = i;
      }
    }

    final b = pts[bestIndex];
    final u = b - a;
    final v = c - a;
    final n = u.cross(v);
    final n2 = n.dot(n);
    if (n2 < 1e-10) return null;

    // Circumcenter in the plane through a,b,c.
    final term1 = v.cross(n) * u.dot(u);
    final term2 = n.cross(u) * v.dot(v);
    final center = a + (term1 + term2) * (1 / (2 * n2));
    final radius = center.distanceTo(a);
    if (radius < 1e-8) return null;

    final normal = n.normalized();
    final e1 = (a - center).normalized();
    final e2 = normal.cross(e1).normalized();
    return _CircleFit(center, radius, normal, e1, e2);
  }

  static double _circleDeviation(List<_V3> pts, _CircleFit c) {
    double maxDev = 0;
    for (final p in pts) {
      maxDev = math.max(maxDev, (p.distanceTo(c.center) - c.radius).abs()).toDouble();
    }
    return maxDev;
  }

  static double _planeDeviation(List<_V3> pts, _V3 normal) {
    final a = pts.first;
    double maxDev = 0;
    for (final p in pts) {
      maxDev = math.max(maxDev, (p - a).dot(normal).abs()).toDouble();
    }
    return maxDev;
  }

  static List<double> _unwrapAngles(
    List<_V3> pts,
    _V3 center,
    _V3 e1,
    _V3 e2,
  ) {
    final result = <double>[];
    for (final p in pts) {
      final r = p - center;
      final raw = math.atan2(r.dot(e2), r.dot(e1));
      if (result.isEmpty) {
        result.add(raw);
      } else {
        var a = raw;
        while (a - result.last > math.pi) {
          a -= 2 * math.pi;
        }
        while (a - result.last < -math.pi) {
          a += 2 * math.pi;
        }
        result.add(a);
      }
    }
    return result;
  }

  static List<TrajectoryPoint> _sampleArc(
    _CircleFit c,
    double start,
    double end,
    double spacing,
  ) {
    final arcLength = c.radius * (end - start).abs();
    final int count = math.max(2, (arcLength / spacing).ceil() + 1).toInt();

    return List.generate(count, (i) {
      final t = i / (count - 1);
      final a = start + (end - start) * t;
      final q = c.center +
          c.e1 * (c.radius * math.cos(a)) +
          c.e2 * (c.radius * math.sin(a));
      return _p(q);
    });
  }

  static List<TrajectoryPoint> _sampleCatmullRom(
    List<_V3> pts,
    double spacing,
    String smoothing,
  ) {
    if (pts.length < 2) return pts.map(_p).toList();

    final density = switch (smoothing) {
      'Low' => 1.0,
      'High' => 2.4,
      _ => 1.6,
    };

    final result = <_V3>[];
    for (int i = 0; i < pts.length - 1; i++) {
      final p0 = pts[math.max(0, i - 1).toInt()];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = pts[math.min(pts.length - 1, i + 2).toInt()];

      final segmentLength = p1.distanceTo(p2);
      final int count = math.max(2, (segmentLength / spacing * density).ceil() + 1).toInt();

      for (int j = 0; j < count; j++) {
        if (i > 0 && j == 0) continue;
        final t = j / (count - 1);
        final t2 = t * t;
        final t3 = t2 * t;

        final q = (p1 * 2 +
                (p2 - p0) * t +
                (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 +
                (-p0 + p1 * 3 - p2 * 3 + p3) * t3) *
            0.5;
        result.add(q);
      }
    }

    return result.map(_p).toList();
  }

  static double _polylineLength(List<_V3> pts) {
    double total = 0;
    for (int i = 1; i < pts.length; i++) {
      total += pts[i - 1].distanceTo(pts[i]);
    }
    return total;
  }

  static double _mixedDeviation(List<_V3> original, List<_V3> generated) {
    if (original.length < 2 || generated.isEmpty) return 0;
    double maxDev = 0;
    for (final p in original) {
      double best = double.infinity;
      for (final q in generated) {
        best = math.min(best, p.distanceTo(q)).toDouble();
      }
      maxDev = math.max(maxDev, best).toDouble();
    }
    return maxDev;
  }

  static double _radToDeg(double r) => r * 180 / math.pi;
}

class _CircleFit {
  final _V3 center;
  final double radius;
  final _V3 normal;
  final _V3 e1;
  final _V3 e2;

  const _CircleFit(
    this.center,
    this.radius,
    this.normal,
    this.e1,
    this.e2,
  );
}

/// One motion in a trajectory session: a path plus its own settings.
class _TrajSessionEntry {
  final Key key = UniqueKey();
  final String name;
  final List<TrajectoryPoint> points;
  final MotionSettings settings;

  _TrajSessionEntry(this.name, List<TrajectoryPoint> points, this.settings)
      : points = List.unmodifiable(points);
}

class TrajectoryModeScreen extends StatefulWidget {
  const TrajectoryModeScreen({super.key});

  @override
  State<TrajectoryModeScreen> createState() => _TrajectoryModeScreenState();
}

class _TrajectoryModeScreenState extends State<TrajectoryModeScreen> {
  static const int maxPoints = 20;
  static const int maxExecutionPoints = 150;
  static const String storageKey = 'bloom_rehab_saved_trajectories_v4';

  final _xController = TextEditingController(text: '40');
  final _yController = TextEditingController(text: '0');
  final _zController = TextEditingController(text: '0');

  final List<TrajectoryPoint> _points = [];
  final List<SavedTrajectory> _saved = [];

  StreamSubscription<String>? _lineSub;
  StreamSubscription<List<double>>? _freeSub;

  double? _freeX;
  double? _freeY;
  double? _freeZ;

  int _sets = 1;
  int _reps = 1;
  int _restSeconds = 0;

  int _currentSet = 1;
  int _currentRep = 1;
  int _completed = 0;
  int _restRemaining = 0;

  bool _busy = false;
  bool _started = false;
  bool _resting = false;
  bool _capturing = false;
  bool _generatedReady = false;
  bool _sendingGenerated = false;

  String _inputTab = 'Manual';
  String _view = '3D';
  String _sideView = 'XZ';
  String _smoothing = 'Medium';
  String _spacingMode = 'Auto';
  double _customSpacing = 1.0;
  double _tolerance = 1.0;
  String _speed = 'Normal';

  // Trajectory force-control mode. PASSIVE keeps the current trajectory
  // behavior; the other modes reuse the same force/trigger logic as
  // recorded playback.
  String _trajectoryMode = 'Passive';
  final List<TextEditingController> _trajectoryThresholdControllers =
      List.generate(6, (_) => TextEditingController(text: '1.00'));

  double get _trajectorySpeedFactor => switch (_speed) {
        'Slow' => 0.65,
        'Fast' => 1.65,
        _ => 1.0,
      };

  String _status = 'Ready to create a trajectory.';
  String _search = '';

  int _captureCount = 0;

  PathAnalysis _analysis = PathAnalysis.empty();

  Completer<void>? _trajectoryDone;
  Timer? _restTimer;

  // Multi-motion session: Motion 1, Motion 2, ... each with its own settings
  // and a rest before the next motion. Runs one trajectory after another.
  final List<_TrajSessionEntry> _session = [];
  Key? _sessionExpanded;
  bool _sessionRunning = false;
  bool _sessionStopRequested = false;
  int _sessionIndex = -1;
  int? _betweenRestRemaining;
  Timer? _betweenTimer;
  Completer<void>? _betweenDone;

  @override
  void initState() {
    super.initState();
    _lineSub = BleLink.instance.lines.listen(_handleLine);
    _freeSub = BleLink.instance.freePositions.listen(_handleFreePosition);
    _loadSaved();
  }

  @override
  void dispose() {
    _lineSub?.cancel();
    _freeSub?.cancel();
    _restTimer?.cancel();
    _betweenTimer?.cancel();
    _xController.dispose();
    _yController.dispose();
    _zController.dispose();
    for (final c in _trajectoryThresholdControllers) { c.dispose(); }
    super.dispose();
  }

  void _handleFreePosition(List<double> v) {
    if (v.length != 3 || !mounted) return;
    setState(() {
      _freeX = v[0];
      _freeY = v[1];
      _freeZ = v[2];
    });
  }

  void _handleLine(String line) {
    if (!mounted) return;

    if (line.startsWith('TRAJ_POINT_DONE,')) {
      final p = line.split(',');
      final n = p.length > 1 ? int.tryParse(p[1]) : null;
      setState(() {
        if (n != null) _completed = n;
        _status = 'Moving to point $_completed/${_executionPoints.length}...';
        _started = true;
        _sendingGenerated = false;
      });
      return;
    }

    // The current ESP32 owns the complete sets/repetitions/rest session.
    // Mega sends TRAJ_DONE for one repetition; ESP converts that to
    // TRAJ_REP_DONE and starts the next repetition/set as required.
    if (line.startsWith('TRAJ_REP_DONE,')) {
      final p = line.split(',');
      final rep = p.length > 1 ? int.tryParse(p[1]) : null;
      final reps = p.length > 2 ? int.tryParse(p[2]) : null;
      final set = p.length > 3 ? int.tryParse(p[3]) : null;
      final sets = p.length > 4 ? int.tryParse(p[4]) : null;

      setState(() {
        if (rep != null) _currentRep = rep;
        if (set != null) _currentSet = set;
        _completed = _executionPoints.length;
        _started = false;
        _sendingGenerated = false;
        _status = 'Set ${set ?? _currentSet} / ${sets ?? _sets} • '
            'Rep ${rep ?? _currentRep} / ${reps ?? _reps} complete.';
      });
      return;
    }

    if (line.startsWith('TRAJ_RESTING,')) {
      final p = line.split(',');
      final set = p.length > 1 ? int.tryParse(p[1]) : null;
      final sets = p.length > 2 ? int.tryParse(p[2]) : null;
      final seconds = p.length > 3 ? int.tryParse(p[3]) : null;

      setState(() {
        if (set != null) _currentSet = set;
        _resting = true;
        _started = false;
        _sendingGenerated = false;
        _status = 'Rest before Set ${set ?? _currentSet} / '
            '${sets ?? _sets} • ${seconds ?? _restSeconds}s';
      });
      return;
    }

    if (line.startsWith('TRAJ_SET_STARTED,')) {
      final p = line.split(',');
      final set = p.length > 1 ? int.tryParse(p[1]) : null;
      final sets = p.length > 2 ? int.tryParse(p[2]) : null;

      setState(() {
        if (set != null) _currentSet = set;
        _currentRep = 1;
        _resting = false;
        _started = false;
        _sendingGenerated = true;
        _completed = 0;
        _status = 'Set ${set ?? _currentSet} / ${sets ?? _sets} • '
            'Starting next repetition...';
      });
      return;
    }

    // With the current ESP32 firmware, TRAJ_DONE is an internal Mega event.
    // It is normally consumed by ESP and converted to TRAJ_REP_DONE. Keep
    // this handler only for compatibility with an older ESP firmware.
    if (line == 'TRAJ_DONE') {
      if (_trajectoryDone != null && !_trajectoryDone!.isCompleted) {
        _trajectoryDone!.complete();
      }
      setState(() {
        _completed = _executionPoints.length;
        _started = false;
        _sendingGenerated = false;
        _status = 'Repetition complete.';
      });
      return;
    }

    // THIS is the completion message emitted by the current ESP32 after all
    // configured sets and repetitions are finished.
    if (line == 'TRAJ_ALL_COMPLETE') {
      if (_trajectoryDone != null && !_trajectoryDone!.isCompleted) {
        _trajectoryDone!.complete();
      }
      setState(() {
        _busy = false;
        _started = false;
        _resting = false;
        _sendingGenerated = false;
        _completed = _executionPoints.length;
        _status = 'Trajectory session complete.';
      });
      return;
    }

    if (line == 'TRAJ_STOPPED') {
      if (_trajectoryDone != null && !_trajectoryDone!.isCompleted) {
        _trajectoryDone!.completeError(StateError('Trajectory stopped.'));
      }
      _trajectoryDone = null;
      setState(() {
        _busy = false;
        _started = false;
        _resting = false;
        _sendingGenerated = false;
        _status = 'Trajectory stopped.';
      });
      return;
    }

    if (line.startsWith('ERR:') && _busy) {
      if (_trajectoryDone != null && !_trajectoryDone!.isCompleted) {
        _trajectoryDone!.completeError(StateError(line));
      }
      _trajectoryDone = null;
      setState(() {
        _busy = false;
        _started = false;
        _resting = false;
        _sendingGenerated = false;
        _status = line;
      });
    }
  }

  Future<void> _loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return;

      final decoded = jsonDecode(raw);
      if (decoded is! List) return;

      final items = <SavedTrajectory>[];
      for (final item in decoded) {
        try {
          if (item is Map) {
            final t =
                SavedTrajectory.fromJson(Map<String, dynamic>.from(item));
            if (t.points.isNotEmpty) items.add(t);
          }
        } catch (e) {
          debugPrint('Skipping malformed trajectory: $e');
        }
      }

      if (!mounted) return;
      setState(() {
        _saved
          ..clear()
          ..addAll(items);
      });
    } catch (e, st) {
      debugPrint('Trajectory storage load failed: $e');
      debugPrintStack(stackTrace: st);
    }
  }

  Future<bool> _persistSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload =
          jsonEncode(_saved.map((t) => t.toJson()).toList(growable: false));

      final ok = await prefs.setString(storageKey, payload);
      if (!ok) {
        _show('Could not save trajectories. Storage write failed.');
        return false;
      }

      if (prefs.getString(storageKey) != payload) {
        _show('Could not save trajectories. Storage verification failed.');
        return false;
      }
      return true;
    } catch (e, st) {
      debugPrint('Trajectory storage save failed: $e');
      debugPrintStack(stackTrace: st);
      if (mounted) _show('Could not save trajectories: $e');
      return false;
    }
  }

  void _invalidatePath({String? status}) {
    setState(() {
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      if (status != null) _status = status;
    });
  }

  void _addPoint() {
    if (_busy) return;

    final x = double.tryParse(_xController.text.trim());
    final y = double.tryParse(_yController.text.trim());
    final z = double.tryParse(_zController.text.trim());

    if (x == null || y == null || z == null) {
      _show('Enter valid numeric X, Y and Z values.');
      return;
    }
    if (!_validPoint(x, y, z)) return;
    if (_points.length >= maxPoints) {
      _show('Maximum 20 input points.');
      return;
    }

    setState(() {
      _points.add(TrajectoryPoint(x, y, z));
      _completed = 0;
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      _status = 'Point ${_points.length} added.';
    });
  }

  bool _validPoint(double x, double y, double z) {
    if (x < 0) {
      _show('X must be >= 0 cm.');
      return false;
    }
    if (z < -40 || z > 40) {
      _show('Z must be between -40 cm and +40 cm.');
      return false;
    }
    return true;
  }

  void _addCurrentPosition() {
    if (_busy) return;

    if (!_capturing) {
      _show('Click Start Capturing first. Free Mode itself is not changed.');
      return;
    }

    if (_freeX == null || _freeY == null || _freeZ == null) {
      _show('No FREE_POS received. Start Free Mode and move once.');
      return;
    }

    if (_points.length >= maxPoints) {
      _show('Maximum 20 input points.');
      return;
    }

    if (!_validPoint(_freeX!, _freeY!, _freeZ!)) return;

    setState(() {
      _points.add(
        TrajectoryPoint(
          _freeX!,
          _freeY!,
          _freeZ!,
          captured: true,
        ),
      );
      _captureCount++;
      _completed = 0;
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      _status = 'Point ${_points.length} captured from Free Mode.';
    });
  }

  void _startCapturing() {
    if (_busy) return;
    setState(() {
      _capturing = true;
      _inputTab = 'Free Mode';
      _status =
          'Capturing enabled. Move the device in Free Mode and click Add Point.';
    });
  }

  void _stopCapturing() {
    if (_busy) return;
    setState(() {
      _capturing = false;
      _status = 'Free Mode capture stopped.';
    });
  }

  void _clearCaptured() {
    if (_busy) return;
    final before = _points.length;
    setState(() {
      _points.removeWhere((p) => p.captured);
      _captureCount = 0;
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      _completed = 0;
      _status = before == _points.length
          ? 'No captured points to clear.'
          : 'Captured Free Mode points cleared.';
    });
  }

  void _editPoint(int index) {
    if (_busy) return;
    final p = _points[index];
    final x = TextEditingController(text: p.x.toStringAsFixed(2));
    final y = TextEditingController(text: p.y.toStringAsFixed(2));
    final z = TextEditingController(text: p.z.toStringAsFixed(2));

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Edit Point ${index + 1}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogField('X (cm)', x),
            const SizedBox(height: 10),
            _dialogField('Y (cm)', y),
            const SizedBox(height: 10),
            _dialogField('Z (cm)', z),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final nx = double.tryParse(x.text.trim());
              final ny = double.tryParse(y.text.trim());
              final nz = double.tryParse(z.text.trim());
              if (nx == null || ny == null || nz == null) {
                _show('Enter valid numeric values.');
                return;
              }
              if (!_validPoint(nx, ny, nz)) return;

              setState(() {
                _points[index] = TrajectoryPoint(
                  nx,
                  ny,
                  nz,
                  captured: p.captured,
                );
                _generatedReady = false;
                _analysis = PathAnalysis.empty();
                _status = 'Point ${index + 1} updated.';
              });
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ).then((_) {
      x.dispose();
      y.dispose();
      z.dispose();
    });
  }

  Widget _dialogField(String label, TextEditingController c) {
    return TextField(
      controller: c,
      keyboardType:
          const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _removePoint(int index) {
    if (_busy) return;
    final wasCaptured = _points[index].captured;
    setState(() {
      _points.removeAt(index);
      if (wasCaptured && _captureCount > 0) _captureCount--;
      _completed = 0;
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      _status = '${_points.length} points.';
    });
  }

  void _movePoint(int index, int delta) {
    if (_busy) return;
    final ni = index + delta;
    if (ni < 0 || ni >= _points.length) return;

    setState(() {
      final p = _points.removeAt(index);
      _points.insert(ni, p);
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      _status = 'Point order updated.';
    });
  }

  void _clearAll() {
    if (_busy) return;
    setState(() {
      _points.clear();
      _captureCount = 0;
      _completed = 0;
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      _status = 'All trajectory points cleared.';
    });
  }

  void _generatePath() {
    if (_busy) return;
    if (_points.isEmpty) {
      _show('Add at least one point first.');
      return;
    }

    final spacing = _effectiveSpacing;
    final result = PathPlanner.analyze(
      _points,
      tolerance: _tolerance,
      spacing: spacing,
      smoothing: _smoothing,
    );

    setState(() {
      _analysis = result;
      _generatedReady = result.generated.isNotEmpty;
      _status = result.valid
          ? 'Path generated: ${result.type.label}. Ready to preview/send.'
          : 'Path needs more points.';
    });
  }

  double get _effectiveSpacing => _spacingFor(_points);

  double _spacingFor(List<TrajectoryPoint> pts) {
    if (_spacingMode == 'Auto') {
      if (pts.length < 2) return 1.0;
      final total = PathPlanner.analyze(
        pts,
        tolerance: _tolerance,
        spacing: 1,
        smoothing: _smoothing,
      ).pathLength;
      return _clampDouble(total / 55.0, 0.25, 3.0);
    }
    return _customSpacing.clamp(0.25, 10.0).toDouble();
  }

  /// User-defined waypoints remain limited to 20.
  /// The generated path sent to the device can contain up to 150 points.
  List<TrajectoryPoint> get _executionPoints {
    final source =
        _generatedReady && _analysis.generated.isNotEmpty
            ? _analysis.generated
            : _points;

    if (source.length <= maxExecutionPoints) return source;

    final result = <TrajectoryPoint>[];
    for (int i = 0; i < maxExecutionPoints; i++) {
      final t = i / (maxExecutionPoints - 1);
      final index = (t * (source.length - 1)).round();
      result.add(source[index]);
    }
    return result;
  }

  Future<void> _home() async {
    if (_busy) return;
    if (!BleLink.instance.isConnected) {
      _show('Connect to the ESP32 first.');
      return;
    }

    setState(() {
      _busy = true;
      _status = 'Moving to / setting Home...';
    });

    try {
      await BleLink.instance.home();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _started = false;
        _completed = 0;
        _status = 'Home position ready.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = e.toString();
      });
    }
  }

  Future<void> _startTrajectory() async {
    if (_busy) return;

    if (!BleLink.instance.isConnected) {
      _show('Connect to the ESP32 first.');
      return;
    }

    if (_points.isEmpty) {
      _show('Add at least one trajectory point.');
      return;
    }

    if (!_generatedReady) {
      _generatePath();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    if (!_analysis.valid && _points.length > 1) {
      _show('Generate a valid path before sending to the device.');
      return;
    }

    final execution = _executionPoints;
    if (execution.isEmpty) {
      _show('No executable trajectory points.');
      return;
    }

    setState(() {
      _busy = true;
      _started = false;
      _resting = false;
      _sendingGenerated = true;
      _currentSet = 1;
      _currentRep = 1;
      _completed = 0;
      _status = '$_trajectoryMode • Set 1 / $_sets • Rep 1 / $_reps • '
          '${execution.length} device points...';
    });

    try {
      // If Free Mode is currently ON, stop it first. If it is already OFF,
      // do not send FREE_STOP.
      if (BleLink.instance.isFreeModeActive) {
        if (mounted) {
          setState(() {
            _status = 'Free Mode is ON — stopping Free Mode...';
          });
        }
        await BleLink.instance.stopFreeMode();
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      // The CURRENT ESP32 firmware owns sets/repetitions/rest. Therefore the
      // complete session is sent once, and Flutter waits for
      // TRAJ_ALL_COMPLETE. Do NOT loop sets/reps here and do NOT send a
      // second TRAJ_BEGIN for every repetition.
      final done = Completer<void>();
      _trajectoryDone = done;

      final thresholds = _trajectoryThresholdControllers
          .map((c) => double.tryParse(c.text.trim()) ?? 0.0)
          .toList();
      if (_trajectoryMode != 'Passive' &&
          (thresholds.length != 6 || thresholds.any((v) => !v.isFinite || v <= 0))) {
        throw Exception('Enter all six positive directional thresholds.');
      }

      await BleLink.instance.startTrajectory(
        execution.map((p) => [p.x, p.y, p.z]).toList(),
        mode: _trajectoryMode.toUpperCase(),
        thresholdKg: thresholds.isNotEmpty ? thresholds.first : 1.0,
        directionalThresholds: thresholds,
        speedFactor: _trajectorySpeedFactor,
        sets: _sets,
        reps: _reps,
        restSeconds: _restSeconds,
        onPointSent: (sent, total) {
          if (!mounted) return;
          setState(() {
            _status = 'Set 1 / $_sets • Rep 1 / $_reps • '
                'Sending $sent/$total...';
          });
        },
      );

      if (mounted) {
        setState(() {
          _started = true;
          _sendingGenerated = false;
          _status = 'Set 1 / $_sets • Rep 1 / $_reps • Trajectory started.';
        });
      }

      await done.future.timeout(
        const Duration(minutes: 30),
        onTimeout: () => throw TimeoutException('Trajectory timed out.'),
      );

      _trajectoryDone = null;

      // TRAJ_ALL_COMPLETE has already stopped the session on the ESP side.
      // Do not send another TRAJ_STOP here; doing so can race the final ACK.
      if (!mounted) return;
      setState(() {
        _busy = false;
        _started = false;
        _resting = false;
        _sendingGenerated = false;
        _completed = execution.length;
        _status = 'Trajectory session complete.';
      });
    } catch (e) {
      _trajectoryDone = null;
      if (!mounted) return;
      setState(() {
        _busy = false;
        _started = false;
        _resting = false;
        _sendingGenerated = false;
        _status = e.toString();
      });
    }
  }

  // ------------------------------------------------------------------
  // Multi-motion session
  // ------------------------------------------------------------------

  /// The points sent to the device for a path, generated with the current
  /// path options and limited to [maxExecutionPoints]. Returns null when the
  /// path cannot be generated.
  List<TrajectoryPoint>? _executionFor(List<TrajectoryPoint> pts) {
    if (pts.isEmpty) return null;
    final a = PathPlanner.analyze(
      pts,
      tolerance: _tolerance,
      spacing: _spacingFor(pts),
      smoothing: _smoothing,
    );
    if (!a.valid && pts.length > 1) return null;
    final source = a.generated.isNotEmpty ? a.generated : pts;
    if (source.length <= maxExecutionPoints) return source;
    return List.generate(maxExecutionPoints, (i) {
      final t = i / (maxExecutionPoints - 1);
      return source[(t * (source.length - 1)).round()];
    });
  }

  MotionSettings _newSessionSettings({SavedTrajectory? from}) {
    final base = _session.isEmpty ? MotionSettings() : _session.last.settings.copy();
    if (from != null) {
      base
        ..sets = from.sets
        ..reps = from.reps
        ..setRestSeconds = from.restSeconds;
    }
    return base;
  }

  void _addEntry(_TrajSessionEntry e) {
    setState(() {
      _session.add(e);
      _sessionExpanded = e.key;
      _status = '"${e.name}" added as Motion ${_session.length}.';
    });
  }

  void _addCurrentPathToSession() {
    if (_points.isEmpty) {
      _show('Add points or load a saved trajectory first.');
      return;
    }
    if (_executionFor(_points) == null) {
      _show('This path cannot be generated. Add more points or adjust the tolerance.');
      return;
    }
    _addEntry(_TrajSessionEntry(
      'Path ${_session.length + 1} (${_points.length} points)',
      _points,
      _newSessionSettings(),
    ));
  }

  void _addSavedToSession(SavedTrajectory t) {
    _addEntry(_TrajSessionEntry(t.name, t.points, _newSessionSettings(from: t)));
  }

  Future<void> _pickSavedForSession() async {
    if (_saved.isEmpty) {
      _show('No saved trajectories yet. Save a path first.');
      return;
    }
    final picked = <SavedTrajectory>[];
    final result = await showModalBottomSheet<List<SavedTrajectory>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text('Add saved trajectories',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Text('Select one or more. They are added in the order you tick them.',
                      style: TextStyle(color: AppColors.muted)),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final t in _saved)
                        CheckboxListTile(
                          value: picked.contains(t),
                          onChanged: (v) => setSheet(() {
                            v == true ? picked.add(t) : picked.remove(t);
                          }),
                          secondary: picked.contains(t)
                              ? CircleAvatar(
                                  radius: 14,
                                  backgroundColor: AppColors.primary,
                                  child: Text('${picked.indexOf(t) + 1}',
                                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                                )
                              : const Icon(Icons.route_rounded, color: AppColors.primary),
                          title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${t.points.length} points • ${t.sets} sets × ${t.reps} reps'),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: FilledButton.icon(
                    onPressed: picked.isEmpty ? null : () => Navigator.pop(ctx, List.of(picked)),
                    icon: const Icon(Icons.playlist_add_rounded),
                    label: Text(picked.isEmpty
                        ? 'Select trajectories'
                        : 'Add ${picked.length} to session'),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    for (final t in result) {
      _addSavedToSession(t);
    }
  }

  void _previewSessionEntry(_TrajSessionEntry e) {
    if (_busy) return;
    setState(() {
      _points
        ..clear()
        ..addAll(e.points);
      _captureCount = _points.where((p) => p.captured).length;
      _completed = 0;
    });
    _generatePath();
    setState(() => _status = '"${e.name}" shown in the preview.');
  }

  Future<void> _runSession() async {
    if (_busy || _sessionRunning) return;
    if (!BleLink.instance.isConnected) {
      _show('Connect to the ESP32 first.');
      return;
    }
    if (_session.isEmpty) {
      // Keep the old one-path flow: running with an empty session plays the
      // current path as Motion 1.
      _addCurrentPathToSession();
      if (_session.isEmpty) return;
    }
    final plans = <List<TrajectoryPoint>>[];
    for (var i = 0; i < _session.length; i++) {
      final e = _session[i];
      final err = e.settings.validate();
      if (err != null) {
        setState(() => _sessionExpanded = e.key);
        _show('Motion ${i + 1}: $err');
        return;
      }
      final exec = _executionFor(e.points);
      if (exec == null || exec.isEmpty) {
        _show('Motion ${i + 1} ("${e.name}") has no valid path.');
        return;
      }
      plans.add(exec);
    }

    setState(() {
      _sessionRunning = true;
      _sessionStopRequested = false;
      _sessionExpanded = null;
    });

    try {
      for (var i = 0; i < _session.length; i++) {
        if (_sessionStopRequested || !mounted) break;
        final e = _session[i];
        final st = e.settings;
        final exec = plans[i];
        final tag = 'Motion ${i + 1}/${_session.length}';

        setState(() {
          _sessionIndex = i;
          _busy = true;
          _started = false;
          _resting = false;
          _sendingGenerated = true;
          _sets = st.sets;
          _reps = st.reps;
          _restSeconds = st.setRestSeconds;
          _currentSet = 1;
          _currentRep = 1;
          _completed = 0;
          _points
            ..clear()
            ..addAll(e.points);
          _captureCount = _points.where((p) => p.captured).length;
          _analysis = PathPlanner.analyze(
            _points,
            tolerance: _tolerance,
            spacing: _spacingFor(_points),
            smoothing: _smoothing,
          );
          _generatedReady = _analysis.generated.isNotEmpty;
          _status = '$tag • ${e.name} • sending ${exec.length} points...';
        });

        if (BleLink.instance.isFreeModeActive) {
          await BleLink.instance.stopFreeMode();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }

        final done = Completer<void>();
        _trajectoryDone = done;

        await BleLink.instance.startTrajectory(
          exec.map((p) => [p.x, p.y, p.z]).toList(),
          mode: st.mode.wire.toUpperCase(),
          thresholdKg: st.thresholds.first,
          directionalThresholds: st.mode.needsThreshold
              ? List<double>.of(st.thresholds)
              : List<double>.filled(6, 1.0),
          speedFactor: st.speed,
          sets: st.sets,
          reps: st.reps,
          restSeconds: st.setRestSeconds,
          onPointSent: (sent, total) {
            if (!mounted) return;
            setState(() => _status = '$tag • ${e.name} • sending $sent/$total...');
          },
        );
        if (!mounted) return;
        setState(() {
          _started = true;
          _sendingGenerated = false;
          _status = '$tag • ${e.name} • running';
        });

        await done.future.timeout(
          const Duration(minutes: 30),
          onTimeout: () => throw TimeoutException('Trajectory timed out.'),
        );
        _trajectoryDone = null;

        final last = i == _session.length - 1;
        if (!last && st.restAfterSeconds > 0 && !_sessionStopRequested) {
          await _restBetweenMotions(st.restAfterSeconds, i + 1);
        } else if (!last) {
          // The ESP sends TRAJ_ALL_COMPLETE the moment the Mega reports
          // TRAJ_DONE. Give the Mega a moment before the next TRAJ_BEGIN.
          await Future<void>.delayed(const Duration(milliseconds: 800));
        }
      }
      if (!mounted) return;
      setState(() {
        _status = _sessionStopRequested
            ? 'Session stopped.'
            : 'Session complete • ${_session.length} motions done.';
      });
    } catch (e) {
      _trajectoryDone = null;
      if (mounted) setState(() => _status = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      _betweenTimer?.cancel();
      if (mounted) {
        setState(() {
          _sessionRunning = false;
          _sessionIndex = -1;
          _betweenRestRemaining = null;
          _busy = false;
          _started = false;
          _resting = false;
          _sendingGenerated = false;
        });
      }
    }
  }

  Future<void> _restBetweenMotions(int seconds, int nextIndex) async {
    final done = Completer<void>();
    _betweenDone = done;
    setState(() {
      _betweenRestRemaining = seconds;
      _status = 'Rest before Motion ${nextIndex + 1} • ${seconds}s';
    });
    _betweenTimer?.cancel();
    _betweenTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _sessionStopRequested) {
        t.cancel();
        if (!done.isCompleted) done.complete();
        return;
      }
      final left = (_betweenRestRemaining ?? 0) - 1;
      setState(() {
        _betweenRestRemaining = left;
        _status = 'Rest before Motion ${nextIndex + 1} • ${left}s';
      });
      if (left <= 0) {
        t.cancel();
        if (!done.isCompleted) done.complete();
      }
    });
    await done.future;
    _betweenDone = null;
    if (mounted) setState(() => _betweenRestRemaining = null);
  }

  void _skipBetweenRest() {
    _betweenTimer?.cancel();
    final d = _betweenDone;
    if (d != null && !d.isCompleted) d.complete();
  }

  Future<void> _stopSession() async {
    _sessionStopRequested = true;
    _skipBetweenRest();
    if (_trajectoryDone != null) {
      await _stopTrajectory();
    }
  }

  Future<void> _runRest() async {
    _restRemaining = _restSeconds;
    _resting = true;

    if (mounted) {
      setState(() {
        _status = 'Rest between sets...';
      });
    }

    final completer = Completer<void>();
    _restTimer?.cancel();

    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_busy) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete();
        return;
      }

      _restRemaining--;
      if (mounted) {
        setState(() {
          _status = 'Rest between sets • $_restRemaining sec remaining';
        });
      }

      if (_restRemaining <= 0) {
        timer.cancel();
        if (!completer.isCompleted) completer.complete();
      }
    });

    await completer.future;
    _resting = false;
  }

  Future<void> _stopTrajectory() async {
    _restTimer?.cancel();

    try {
      await BleLink.instance.stopTrajectory();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _started = false;
        _resting = false;
        _sendingGenerated = false;
        _status = e.toString();
      });
    }
  }

  Future<void> _saveTrajectory() async {
    if (_points.isEmpty || !mounted) {
      _show('Add points before saving.');
      return;
    }

    // IMPORTANT: do not create/dispose a TextEditingController in the parent
    // State around a dialog. Let the dialog's TextFormField own its internal
    // editing state. Also use the dialog's own BuildContext for Navigator.
    String draftName = 'Trajectory ${_saved.length + 1}';

    final name = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Save Current Trajectory'),
          content: TextFormField(
            initialValue: draftName,
            autofocus: false,
            textCapitalization: TextCapitalization.words,
            onChanged: (value) => draftName = value,
            decoration: InputDecoration(
              labelText: 'Trajectory name',
              hintText: 'e.g. Shoulder Flexion',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final n = draftName.trim();
                if (n.isNotEmpty) {
                  Navigator.of(dialogContext).pop(n);
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    if (!mounted || name == null || name.trim().isEmpty) return;

    final t = SavedTrajectory(
      name: name.trim(),
      points: List.of(_points),
      sets: _sets,
      reps: _reps,
      restSeconds: _restSeconds,
    );

    setState(() {
      _saved.add(t);
      _status = 'Saving "${t.name}"...';
    });

    final savedOk = await _persistSaved();
    if (!mounted) return;

    if (savedOk) {
      setState(() => _status = '"${t.name}" saved successfully.');
    } else {
      setState(() {
        _saved.remove(t);
        _status = 'Save failed. Trajectory was not stored.';
      });
    }
  }

  void _loadTrajectory(SavedTrajectory t) {
    if (_busy) return;

    setState(() {
      _points
        ..clear()
        ..addAll(t.points);
      _sets = t.sets;
      _reps = t.reps;
      _restSeconds = t.restSeconds;
      _captureCount = _points.where((p) => p.captured).length;
      _completed = 0;
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      _status = '"${t.name}" loaded. Generate the path to preview.';
    });
  }

  void _renameTrajectory(int index) {
    final c = TextEditingController(text: _saved[index].name);

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Rename Trajectory'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Name',
            border:
                OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final n = c.text.trim();
              if (n.isEmpty) return;

              final oldName = _saved[index].name;
              setState(() => _saved[index].name = n);
              Navigator.pop(context);

              _persistSaved().then((ok) {
                if (!ok && mounted) {
                  setState(() => _saved[index].name = oldName);
                  _show('Rename was not saved.');
                }
              });
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    ).then((_) => c.dispose());
  }

  void _deleteTrajectory(int index) {
    final name = _saved[index].name;

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete trajectory?'),
        content: Text('Delete "$name"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade600,
            ),
            onPressed: () {
              final removed = _saved[index];
              setState(() => _saved.removeAt(index));
              Navigator.pop(context);

              _persistSaved().then((ok) {
                if (!ok && mounted) {
                  final int insertAt = math.min(index, _saved.length).toInt();
                  setState(() => _saved.insert(insertAt, removed));
                  _show('Delete was not saved.');
                }
              });
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _loadExample() {
    if (_busy) return;

    const example = <TrajectoryPoint>[
      TrajectoryPoint(60, 0, 0),
      TrajectoryPoint(50, 10, 0),
      TrajectoryPoint(40, 20, 0),
      TrajectoryPoint(30, 30, 0),
      TrajectoryPoint(20, 40, 0),
    ];

    setState(() {
      _points
        ..clear()
        ..addAll(example);
      _captureCount = 0;
      _sets = 1;
      _reps = 1;
      _restSeconds = 0;
      _generatedReady = false;
      _analysis = PathAnalysis.empty();
      _status = 'Example loaded. Click Generate Path & Preview.';
    });
  }

  Future<void> _importTrajectory() async {
    if (_busy) return;

    final c = TextEditingController(
      text: jsonEncode(
        _points
            .map((p) => {'x': p.x, 'y': p.y, 'z': p.z})
            .toList(),
      ),
    );

    final raw = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Import Trajectory JSON'),
        content: SizedBox(
          width: 650,
          child: TextField(
            controller: c,
            maxLines: 12,
            decoration: InputDecoration(
              hintText:
                  '[{"x":60,"y":0,"z":0},{"x":50,"y":10,"z":0}]',
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, c.text.trim()),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    c.dispose();

    if (raw == null || raw.isEmpty || !mounted) return;

    try {
      final decoded = jsonDecode(raw);
      dynamic data = decoded;
      if (decoded is Map && decoded['points'] is List) {
        data = decoded['points'];
      }

      if (data is! List) {
        throw const FormatException('Expected a JSON list of points.');
      }

      final imported = <TrajectoryPoint>[];
      for (final item in data) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final p = TrajectoryPoint.fromJson(m);
        if (!_validPointSilent(p.x, p.y, p.z)) {
          throw const FormatException('A point is outside the allowed limits.');
        }
        imported.add(p);
      }

      if (imported.isEmpty) {
        throw const FormatException('No valid points found.');
      }
      if (imported.length > maxPoints) {
        throw const FormatException('Maximum 20 input points.');
      }

      setState(() {
        _points
          ..clear()
          ..addAll(imported);
        _captureCount = imported.where((p) => p.captured).length;
        _generatedReady = false;
        _analysis = PathAnalysis.empty();
        _status = '${imported.length} points imported.';
      });
    } catch (e) {
      _show('Import failed: $e');
    }
  }

  bool _validPointSilent(double x, double y, double z) =>
      x >= 0 && z >= -40 && z <= 40;

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _showHelp() {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Trajectory Motion — Help'),
        content: const SingleChildScrollView(
          child: Text(
            '1. Add waypoints manually or select From Free Mode.\\n\\n'
            '2. For Free Mode capture, click Start Capturing. Move the device '
            'in Free Mode and click Add Point for each waypoint. This screen '
            'only reads FREE_POS; it does not start or change Free Mode.\\n\\n'
            '3. Click Generate Path & Preview. The planner classifies the '
            'points as LINE, ARC, or MIXED and generates a dense preview path.\\n\\n'
            '4. Use tolerance, smoothing and point spacing to adjust the '
            'preview.\\n\\n'
            '5. Click Start Trajectory to send the generated path. Up to 150 '
            'execution points can be sent to the device; if the generated path '
            'is longer, it is resampled to 150 execution points.\\n\\n'
            '6. Use Stop Trajectory at any time to stop the active motion. Sets, '
            'repetitions and rest time are applied to the execution. '
            'Saved trajectories keep the original input waypoints and settings.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  List<SavedTrajectory> get _filteredSaved {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return _saved;
    return _saved.where((t) => t.name.toLowerCase().contains(q)).toList();
  }

  double get _estimatedSeconds {
    final speedFactor = switch (_speed) {
      'Slow' => 0.65,
      'Fast' => 1.65,
      _ => 1.0,
    };
    final base = _analysis.pathLength <= 0 ? 0 : _analysis.pathLength / 4.5;
    return base / speedFactor;
  }

  @override
  Widget build(BuildContext context) {
    final connected = BleLink.instance.isConnected;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(84),
        child: LayoutBuilder(
          builder: (context, c) {
            final narrow = c.maxWidth < 760;
            Widget pillButton({required IconData icon, required String label, VoidCallback? onTap}) {
              final enabled = onTap != null;
              final btn = Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  side: const BorderSide(color: AppColors.border),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  onTap: onTap,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: narrow ? 10 : 14, vertical: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, color: enabled ? AppColors.primary : AppColors.faint, size: 20),
                        if (!narrow) ...[
                          const SizedBox(width: 8),
                          Text(label,
                              style: TextStyle(
                                  color: enabled ? AppColors.ink : AppColors.faint, fontWeight: FontWeight.w700)),
                        ],
                      ],
                    ),
                  ),
                ),
              );
              return Tooltip(message: label, child: btn);
            }

            return Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [Colors.white, Color(0xFFF2F8FF), Color(0xFFE6F1FE)],
                ),
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
                      ),
                      if (!narrow) ...[
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: AppColors.buttonGradient,
                            borderRadius: BorderRadius.circular(AppRadii.md),
                            boxShadow: AppShadows.raised,
                          ),
                          child: const Icon(Icons.timeline_rounded, color: Colors.white, size: 24),
                        ),
                        const SizedBox(width: 12),
                      ] else
                        const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Trajectory Motion',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: AppColors.ink, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4),
                            ),
                            if (!narrow)
                              const Text(
                                'Create a custom path. Add points, preview the path, and run the motion.',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12.5, color: AppColors.muted),
                              ),
                          ],
                        ),
                      ),
                      pillButton(icon: Icons.help_outline_rounded, label: 'Help', onTap: _showHelp),
                      const SizedBox(width: 8),
                      pillButton(icon: Icons.folder_open_outlined, label: 'Load Example', onTap: _busy ? null : _loadExample),
                      const SizedBox(width: 10),
                      StatusPill(
                        label: connected ? 'Connected' : (narrow ? 'Offline' : 'Disconnected'),
                        color: connected ? AppColors.success : AppColors.danger,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1150;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              wide ? 16 : 10,
              12,
              wide ? 16 : 10,
              24,
            ),
            child: Column(
              children: [
                _buildSteps(),
                const SizedBox(height: 12),
                if (wide)
                  _buildWide()
                else
                  _buildCompact(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSteps() {
    final steps = [
      (1, 'Define Points', 'Add or capture waypoints', true),
      (2, 'Generate Path', 'Line / Arc / Mixed', _generatedReady),
      (3, 'Build Session', 'Add & configure motions', _session.isNotEmpty),
      (4, 'Run Session', 'Motions run in order', _sessionRunning || _started),
    ];
    return _card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: LayoutBuilder(
          builder: (context, c) {
            final narrow = c.maxWidth < 640;
            final children = <Widget>[];
            for (var i = 0; i < steps.length; i++) {
              final st = steps[i];
              children.add(_step(st.$1, st.$2, st.$3, st.$4, compact: narrow));
              if (i < steps.length - 1) children.add(_stepConnector(active: steps[i + 1].$4, compact: narrow));
            }
            return Row(children: children);
          },
        ),
      ),
    );
  }

  Widget _step(int n, String title, String subtitle, bool active, {bool compact = false}) {
    final badge = AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: active ? AppColors.buttonGradient : null,
        color: active ? null : AppColors.surfaceMuted,
        border: Border.all(color: active ? Colors.transparent : AppColors.border, width: 1.5),
        boxShadow: active ? AppShadows.raised : null,
      ),
      child: Text(
        '$n',
        style: TextStyle(
          color: active ? Colors.white : AppColors.faint,
          fontWeight: FontWeight.w800,
          fontSize: 15,
        ),
      ),
    );
    if (compact) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          badge,
          const SizedBox(height: 6),
          SizedBox(
            width: 64,
            child: Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 10.5,
                height: 1.2,
                color: active ? AppColors.ink : AppColors.muted,
              ),
            ),
          ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        badge,
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: active ? AppColors.ink : AppColors.muted,
              ),
            ),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ],
        ),
      ],
    );
  }

  Widget _stepConnector({bool active = false, bool compact = false}) => Expanded(
        child: Container(
          height: 3,
          margin: EdgeInsets.only(left: 10, right: 10, bottom: compact ? 28 : 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(2),
            gradient: active ? AppColors.buttonGradient : null,
            color: active ? null : AppColors.divider,
          ),
        ),
      );

  Widget _stage(int n, String title, String subtitle, IconData icon, {bool done = false}) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, top: 6, bottom: 10),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: done ? AppColors.buttonGradient : null,
              color: done ? null : AppColors.primarySoft,
            ),
            child: done
                ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
                : Text('$n',
                    style: const TextStyle(
                        color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 13)),
          ),
          const SizedBox(width: 10),
          Icon(icon, size: 18, color: AppColors.primary),
          const SizedBox(width: 6),
          Text(title,
              style: const TextStyle(
                  fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink, letterSpacing: -0.2)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
        ],
      ),
    );
  }

  Widget _buildWide() {
    const gap = SizedBox(height: 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left: build the path
            SizedBox(
              width: 380,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _stage(1, 'Define Points', 'Manual or captured', Icons.add_location_alt_outlined),
                  _buildInputPanel(),
                  gap,
                  _buildPointsCard(),
                  gap,
                  _buildAdvancedOptions(),
                ],
              ),
            ),
            const SizedBox(width: 16),
            // Right: preview workspace
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _stage(2, 'Preview Path', 'Live 3D and plane views', Icons.view_in_ar_outlined,
                      done: _generatedReady),
                  _build3DCard(),
                  gap,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildXYCard()),
                      const SizedBox(width: 12),
                      Expanded(child: _buildSideViewsCard()),
                    ],
                  ),
                  gap,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildAnalysisCard()),
                      const SizedBox(width: 12),
                      Expanded(child: _buildPathInfoCard()),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        gap,
        _buildBottomActions(),
        const SizedBox(height: 8),
        _stage(3, 'Session', 'Motion 1, Motion 2 … each with its own settings and rest between',
            Icons.playlist_play_rounded,
            done: _session.isNotEmpty),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: _buildSessionCard()),
            const SizedBox(width: 16),
            SizedBox(width: 460, child: _buildSavedCard()),
          ],
        ),
      ],
    );
  }

  Widget _buildCompact() {
    const gap = SizedBox(height: 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stage(1, 'Define Points', 'Manual or captured', Icons.add_location_alt_outlined),
        _buildInputPanel(),
        gap,
        _buildPointsCard(),
        const SizedBox(height: 8),
        _stage(2, 'Preview Path', 'Live 3D and plane views', Icons.view_in_ar_outlined,
            done: _generatedReady),
        _build3DCard(),
        gap,
        _buildXYCard(),
        gap,
        _buildSideViewsCard(),
        gap,
        _buildAnalysisCard(),
        gap,
        _buildPathInfoCard(),
        const SizedBox(height: 8),
        _buildAdvancedOptions(),
        gap,
        _buildBottomActions(),
        const SizedBox(height: 8),
        _stage(3, 'Session', 'Each motion has its own settings', Icons.playlist_play_rounded,
            done: _session.isNotEmpty),
        _buildSessionCard(),
        gap,
        _buildSavedCard(),
      ],
    );
  }

  Widget _buildInputPanel() {
    return _card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _title('Input Points', Icons.list_alt_outlined),
                ),
                _tabButton('Manual', Icons.edit_outlined),
                const SizedBox(width: 5),
                _tabButton('Free Mode', Icons.my_location),
              ],
            ),
            const SizedBox(height: 12),
            if (_inputTab == 'Manual')
              _buildManualInput()
            else
              _buildFreeCapture(),
          ],
        ),
      ),
    );
  }

  Widget _tabButton(String text, IconData icon) {
    final active = _inputTab == text;
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: _busy
          ? null
          : () => setState(() {
                _inputTab = text;
                if (text == 'Manual') _capturing = false;
              }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.background,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: active ? Colors.white : AppColors.muted,
            ),
            const SizedBox(width: 5),
            Text(
              text,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color:
                    active ? Colors.white : AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManualInput() {
    return Column(
      children: [
        Row(
          children: [
            _compactField('X (cm)', _xController),
            const SizedBox(width: 7),
            _compactField('Y (cm)', _yController),
            const SizedBox(width: 7),
            _compactField('Z (cm)', _zController),
          ],
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : _addPoint,
                icon: const Icon(Icons.add),
                label: const Text('Add Point'),
              ),
            ),
            const SizedBox(width: 7),
            OutlinedButton.icon(
              onPressed: _busy ? null : _importTrajectory,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Import'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Limits: X ≥ 0 cm • Z = -40…+40 cm • max 20 input points • max 150 device points',
            style: const TextStyle(
              fontSize: 10,
              color: Color(0xFF78879A),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFreeCapture() {
    final connected = BleLink.instance.isConnected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _title(
                'Capture Points from Free Mode',
                Icons.my_location,
              ),
            ),
            _statusBadge(
              connected ? 'Connected' : 'Disconnected',
              connected ? Colors.green : Colors.red,
            ),
          ],
        ),
        const SizedBox(height: 5),
        const Text(
          'Move the device in Free Mode. This screen only reads the current '
          'FREE_POS; it does not start or change Free Mode.',
          style: TextStyle(fontSize: 10.5, color: Color(0xFF68778C)),
        ),
        const SizedBox(height: 9),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF1F3),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: const Color(0xFFFFB8C0)),
          ),
          child: const Row(
            children: [
              Icon(Icons.info, size: 18, color: Color(0xFFE11D48)),
              SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Free Mode is NOT changed by this screen.',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFBE123C),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFD8E7FB)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.gps_fixed,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 7),
                  const Expanded(
                    child: Text(
                      'Current Position (Live)',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Text(
                    connected ? 'Live' : 'Waiting',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: connected ? Colors.green : Colors.orange,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  _valueBox('X', _freeX, const Color(0xFFE7F1FF)),
                  const SizedBox(width: 5),
                  _valueBox('Y', _freeY, const Color(0xFFE7F7F0)),
                  const SizedBox(width: 5),
                  _valueBox('Z', _freeZ, const Color(0xFFFFF0E2)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy || _capturing ? null : _startCapturing,
                icon: const Icon(Icons.fiber_manual_record, size: 17),
                label: const Text('Start Capturing'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy || !_capturing ? null : _stopCapturing,
                icon: const Icon(Icons.stop),
                label: const Text('Stop'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _busy || !_capturing ? null : _addCurrentPosition,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Add Point'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
          ),
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            Expanded(
              child: _smallInfoRow(
                Icons.format_list_numbered,
                'Captured Points',
                '$_captureCount',
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy || _captureCount == 0
                    ? null
                    : _clearCaptured,
                icon: const Icon(Icons.delete_outline, size: 17),
                label: const Text('Clear Captured'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPointsCard() {
    return _card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _title(
                    'Input Points (${_points.length}/$maxPoints)',
                    Icons.list_alt,
                  ),
                ),
                IconButton(
                  tooltip: 'Clear all points',
                  onPressed: _busy || _points.isEmpty ? null : _clearAll,
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
              ],
            ),
            const SizedBox(height: 5),
            if (_points.isEmpty)
              const SizedBox(
                height: 150,
                child: Center(
                  child: Text(
                    'No points added yet',
                    style: TextStyle(color: Color(0xFF8793A3)),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _points.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 5),
                  itemBuilder: (_, i) {
                    final p = _points[i];
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: i < _completed && _started
                            ? const Color(0xFFEAF8F4)
                            : AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: AppColors.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: i < _completed && _started
                                ? const Color(0xFF0F9F72)
                                : AppColors.border,
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: i < _completed && _started
                                    ? Colors.white
                                    : AppColors.inkSoft,
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${p.x.toStringAsFixed(1)}   ${p.y.toStringAsFixed(1)}   ${p.z.toStringAsFixed(1)} cm',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (p.captured)
                                  const Text(
                                    'Free Mode capture',
                                    style: TextStyle(
                                      fontSize: 9,
                                      color: AppColors.primary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Move up',
                            onPressed:
                                _busy || i == 0 ? null : () => _movePoint(i, -1),
                            icon: const Icon(
                              Icons.keyboard_arrow_up,
                              size: 17,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Move down',
                            onPressed: _busy || i == _points.length - 1
                                ? null
                                : () => _movePoint(i, 1),
                            icon: const Icon(
                              Icons.keyboard_arrow_down,
                              size: 17,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Edit',
                            onPressed:
                                _busy ? null : () => _editPoint(i),
                            icon: const Icon(
                              Icons.edit_outlined,
                              size: 17,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Delete',
                            onPressed:
                                _busy ? null : () => _removePoint(i),
                            icon: const Icon(
                              Icons.delete_outline,
                              size: 17,
                              color: Colors.red,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 7),
            Text(
              _generatedReady
                  ? 'Generated preview: ${_analysis.generated.length} points • '
                      'device execution: ${_executionPoints.length} points'
                  : 'Input waypoints are kept exactly as entered/captured.',
              style: const TextStyle(
                fontSize: 9.5,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnalysisCard() {
    final a = _analysis;
    final arc = a.type == PathType.arc;
    final color = a.type == PathType.none
        ? AppColors.muted
        : a.valid
            ? const Color(0xFF0B8F55)
            : const Color(0xFFB45309);

    return _card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title('Path Analysis', Icons.timeline),
            const SizedBox(height: 9),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 12,
              ),
              decoration: BoxDecoration(
                color: a.valid
                    ? AppColors.successSoft
                    : AppColors.background,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Column(
                children: [
                  const Text(
                    'Detected Path Type',
                    style: TextStyle(
                      fontSize: 10,
                      color: Color(0xFF65758B),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    a.type.label,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    a.type.description,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 9.5,
                      color: Color(0xFF557064),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 9),
            if (arc && a.center != null)
              ..._analysisRows([
                _pair(
                  'Center (X, Y, Z)',
                  '(${a.center!.x.toStringAsFixed(2)}, '
                      '${a.center!.y.toStringAsFixed(2)}, '
                      '${a.center!.z.toStringAsFixed(2)}) cm',
                ),
                _pair('Radius', '${a.radius!.toStringAsFixed(2)} cm'),
                _pair('Start Angle', '${a.startAngle.toStringAsFixed(1)}°'),
                _pair('End Angle', '${a.endAngle.toStringAsFixed(1)}°'),
                _pair('Sweep Angle', '${a.sweepAngle.abs().toStringAsFixed(1)}°'),
              ]),
            ..._analysisRows([
              _pair('Total Path Length', '${a.pathLength.toStringAsFixed(1)} cm'),
              _pair('Generated Points', '${a.generated.length}'),
              _pair(
                'Max Deviation (error)',
                '${a.maxDeviation.toStringAsFixed(2)} cm',
              ),
            ]),
            const SizedBox(height: 7),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: a.valid
                    ? AppColors.successSoft
                    : const Color(0xFFFFF7E8),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    a.valid ? Icons.check_circle : Icons.warning_amber,
                    size: 17,
                    color: a.valid
                        ? const Color(0xFF0B8F55)
                        : const Color(0xFFB45309),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      a.valid
                          ? 'Path is valid and ready to run.'
                          : 'Generate a path with enough valid points.',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: a.valid
                            ? const Color(0xFF0B7B4A)
                            : const Color(0xFF9A5B00),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _analysisRows(List<_Pair> rows) => rows
      .map(
        (r) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  r.left,
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: Color(0xFF66768B),
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  r.right,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      )
      .toList();

  Widget _build3DCard() {
    return _card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _title(
                    '3D Trajectory Preview',
                    Icons.view_in_ar_outlined,
                  ),
                ),
                _viewSelector(),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 365,
              child: CustomPaint(
                painter: _TrajectoryPainter(
                  input: _points,
                  generated:
                      _generatedReady ? _analysis.generated : const [],
                  freeX: _freeX,
                  freeY: _freeY,
                  freeZ: _freeZ,
                  view: _view,
                  completed: _completed,
                  running: _started,
                ),
                child: const SizedBox.expand(),
              ),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _dotLabel(AppColors.success, 'Start Point'),
                _dotLabel(Colors.red, 'End Point'),
                _dotLabel(AppColors.primary, 'Generated Path'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _viewSelector() {
    return Wrap(
      spacing: 2,
      children: ['3D', 'XY', 'XZ', 'YZ']
          .map(
            (v) => InkWell(
              onTap: () => setState(() => _view = v),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: _view == v
                      ? AppColors.primary
                      : AppColors.background,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  v,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: _view == v
                        ? Colors.white
                        : AppColors.muted,
                  ),
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildXYCard() {
    return _graphCard(
      title: 'Generated Path (Top View - XY)',
      icon: Icons.gps_fixed,
      painter: _PlanarPainter(
        input: _points,
        generated: _generatedReady ? _analysis.generated : const [],
        plane: 'XY',
      ),
    );
  }

  Widget _buildSideViewsCard() {
    return _card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _title(
                    'Generated Path (Side Views)',
                    Icons.center_focus_strong,
                  ),
                ),
                Wrap(
                  spacing: 3,
                  children: ['XZ', 'YZ', '3D']
                      .map(
                        (v) => InkWell(
                          onTap: () => setState(() => _sideView = v),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: _sideView == v
                                  ? AppColors.primary
                                  : AppColors.background,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              v == '3D' ? '3D View' : '$v View',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: _sideView == v
                                    ? Colors.white
                                    : AppColors.muted,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
            const SizedBox(height: 7),
            SizedBox(
              height: 210,
              child: CustomPaint(
                painter: _sideView == '3D'
                    ? _TrajectoryPainter(
                        input: _points,
                        generated:
                            _generatedReady ? _analysis.generated : const [],
                        freeX: _freeX,
                        freeY: _freeY,
                        freeZ: _freeZ,
                        view: '3D',
                        completed: _completed,
                        running: _started,
                      )
                    : _PlanarPainter(
                        input: _points,
                        generated:
                            _generatedReady ? _analysis.generated : const [],
                        plane: _sideView,
                      ),
                child: const SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _graphCard({
    required String title,
    required IconData icon,
    required CustomPainter painter,
  }) {
    return _card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(title, icon),
            const SizedBox(height: 7),
            SizedBox(
              height: 230,
              child: CustomPaint(
                painter: painter,
                child: const SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPathInfoCard() {
    final a = _analysis;
    return _card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title('Path Information', Icons.info_outline),
            const SizedBox(height: 10),
            _infoLine('Path Type', a.type.label, badge: a.valid),
            _infoLine('Total Input Points', '${_points.length}'),
            _infoLine('Total Generated Points', '${a.generated.length}'),
            _infoLine('Path Length', '${a.pathLength.toStringAsFixed(1)} cm'),
            _infoLine(
              'Estimated Time ($_speed)',
              a.pathLength > 0
                  ? '~ ${_estimatedSeconds.toStringAsFixed(1)} s'
                  : '--',
            ),
            _infoLine(
              'Max Deviation',
              '${a.maxDeviation.toStringAsFixed(2)} cm',
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                _generatedReady
                    ? 'Preview uses ${a.generated.length} generated points. '
                        'Device uses ${_executionPoints.length}/$maxExecutionPoints points '
                        '(maximum 150 device points).'
                    : 'Generate the path to calculate preview and execution points.',
                style: const TextStyle(
                  fontSize: 9.5,
                  color: AppColors.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoLine(String label, String value, {bool badge = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                color: Color(0xFF66768B),
              ),
            ),
          ),
          if (badge)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE7F8EF),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF07804B),
                ),
              ),
            )
          else
            Text(
              value,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAdvancedOptions() {
    return _card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title('Path Options', Icons.tune),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 12,
              children: [
                _dropdownBox(
                  'Path Smoothing',
                  _smoothing,
                  const ['Off', 'Low', 'Medium', 'High'],
                  (v) {
                    setState(() {
                      _smoothing = v!;
                      _generatedReady = false;
                      _analysis = PathAnalysis.empty();
                    });
                  },
                ),
                _doubleStepper(
                  'Tolerance (cm)',
                  _tolerance,
                  min: 0.1,
                  max: 10,
                  step: 0.1,
                  onMinus: () => setState(() {
                    _tolerance =
                        (_tolerance - 0.1).clamp(0.1, 10.0).toDouble();
                    _generatedReady = false;
                    _analysis = PathAnalysis.empty();
                  }),
                  onPlus: () => setState(() {
                    _tolerance =
                        (_tolerance + 0.1).clamp(0.1, 10.0).toDouble();
                    _generatedReady = false;
                    _analysis = PathAnalysis.empty();
                  }),
                ),
                _dropdownBox(
                  'Point Spacing',
                  _spacingMode,
                  const ['Auto', 'Custom'],
                  (v) => setState(() {
                    _spacingMode = v!;
                    _generatedReady = false;
                    _analysis = PathAnalysis.empty();
                  }),
                ),
                if (_spacingMode == 'Custom')
                  _doubleStepper(
                    'Spacing (cm)',
                    _customSpacing,
                    min: 0.25,
                    max: 10,
                    step: 0.25,
                    onMinus: () => setState(() {
                      _customSpacing =
                          (_customSpacing - 0.25).clamp(0.25, 10.0).toDouble();
                      _generatedReady = false;
                      _analysis = PathAnalysis.empty();
                    }),
                    onPlus: () => setState(() {
                      _customSpacing =
                          (_customSpacing + 0.25).clamp(0.25, 10.0).toDouble();
                      _generatedReady = false;
                      _analysis = PathAnalysis.empty();
                    }),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActions() {
    final ready = _generatedReady && _analysis.valid && _points.isNotEmpty;
    final lock = _busy || _sessionRunning;

    Widget outlined(String label, IconData icon, VoidCallback? onTap, {Color? color}) {
      return OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: OutlinedButton.styleFrom(
          foregroundColor: color ?? AppColors.primary,
          side: BorderSide(color: (color ?? AppColors.primary).withOpacity(0.35)),
          padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            onPressed: lock ? null : _generatePath,
            icon: const Icon(Icons.auto_graph_rounded),
            label: const Text('Generate Path & Preview'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.success,
              padding: const EdgeInsets.symmetric(vertical: 17),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: FilledButton.icon(
            onPressed: lock || !ready ? null : _addCurrentPathToSession,
            icon: const Icon(Icons.playlist_add_rounded),
            label: Text('Add Path as Motion ${_session.length + 1}'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 17),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: outlined('Clear Points', Icons.delete_outline, lock || _points.isEmpty ? null : _clearAll,
              color: AppColors.danger),
        ),
        const SizedBox(width: 10),
        Expanded(child: outlined('Home', Icons.home_outlined, lock ? null : _home)),
      ],
    );
  }

  Widget _buildSessionCard() {
    final running = _sessionRunning;
    int totalReps = 0;
    int totalRest = 0;
    for (var i = 0; i < _session.length; i++) {
      final st = _session[i].settings;
      totalReps += st.sets * st.reps;
      totalRest += st.setRestTotal;
      if (i < _session.length - 1) totalRest += st.restAfterSeconds;
    }

    Widget header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
      child: Row(
        children: [
          Expanded(child: _title('Motion Sequence', Icons.playlist_play_rounded)),
          OutlinedButton.icon(
            onPressed: running || _busy ? null : _pickSavedForSession,
            icon: const Icon(Icons.folder_open_outlined, size: 18),
            label: const Text('Add saved'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: running || _busy || _points.isEmpty ? null : _addCurrentPathToSession,
            icon: const Icon(Icons.add_road_rounded, size: 18),
            label: const Text('Add current path'),
          ),
          if (_session.isNotEmpty && !running) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Clear session',
              onPressed: () => setState(() {
                _session.clear();
                _sessionExpanded = null;
              }),
              icon: const Icon(Icons.refresh_rounded, color: AppColors.muted),
            ),
          ],
        ],
      ),
    );

    Widget statusBanner() {
      final resting = _betweenRestRemaining != null;
      final color = resting ? AppColors.mint : AppColors.success;
      final total = _session.isEmpty ? 1 : _session.length;
      final progress = ((_sessionIndex < 0 ? 0 : _sessionIndex) +
              (_executionPoints.isEmpty ? 0 : _completed / _executionPoints.length).clamp(0.0, 1.0)) /
          total;
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(resting ? Icons.hourglass_bottom_rounded : Icons.play_circle_fill_rounded, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    resting
                        ? 'Resting • next: Motion ${_sessionIndex + 2}'
                        : 'Motion ${_sessionIndex + 1} of ${_session.length} • Set $_currentSet/$_sets • Rep $_currentRep/$_reps',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink),
                  ),
                ),
                if (resting) ...[
                  Text(formatDuration(_betweenRestRemaining!.clamp(0, 9999).toInt()),
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: color)),
                  const SizedBox(width: 8),
                  TextButton(onPressed: _skipBetweenRest, child: const Text('Skip rest')),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(_status, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress.isFinite ? progress.clamp(0.0, 1.0).toDouble() : 0,
                minHeight: 6,
                color: color,
                backgroundColor: color.withOpacity(0.15),
              ),
            ),
          ],
        ),
      );
    }

    Widget body;
    if (_session.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.fromLTRB(24, 18, 24, 26),
        child: Column(
          children: [
            IconBadge(icon: Icons.playlist_add_rounded, color: AppColors.primary, size: 60),
            SizedBox(height: 12),
            Text('No motions in the session yet',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5, color: AppColors.ink)),
            SizedBox(height: 6),
            Text(
              'Add the current path or pick saved trajectories. Each becomes Motion 1, Motion 2 …\n'
              'with its own mode, thresholds, speed, sets, reps and rest before the next motion.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, height: 1.4),
            ),
          ],
        ),
      );
    } else {
      body = ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        itemCount: _session.length,
        onReorder: (oldIndex, newIndex) {
          if (running) return;
          setState(() {
            if (newIndex > oldIndex) newIndex--;
            _session.insert(newIndex, _session.removeAt(oldIndex));
          });
        },
        itemBuilder: (context, i) {
          final e = _session[i];
          final isRunning = running && _sessionIndex == i && _betweenRestRemaining == null;
          return Column(
            key: e.key,
            children: [
              SessionMotionTile(
                index: i,
                name: e.name,
                detail: '${e.points.length} pts',
                icon: Icons.route_rounded,
                settings: e.settings,
                expanded: _sessionExpanded == e.key,
                enabled: !running,
                running: isRunning,
                done: running && i < _sessionIndex,
                onToggle: () => setState(() => _sessionExpanded = _sessionExpanded == e.key ? null : e.key),
                onRemove: () => setState(() {
                  _session.remove(e);
                  if (_sessionExpanded == e.key) _sessionExpanded = null;
                }),
                onChanged: () => setState(() {}),
                onApplyToAll: _session.length > 1
                    ? () {
                        setState(() {
                          for (final o in _session) {
                            if (!identical(o, e)) o.settings.applyFrom(e.settings);
                          }
                        });
                        _show('Settings copied to all ${_session.length} motions.');
                      }
                    : null,
                extraActions: [
                  IconButton(
                    tooltip: 'Show in preview',
                    onPressed: running || _busy ? null : () => _previewSessionEntry(e),
                    icon: const Icon(Icons.visibility_outlined, color: AppColors.muted),
                  ),
                ],
                dragHandle: running
                    ? null
                    : ReorderableDragStartListener(
                        index: i,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_indicator_rounded, color: AppColors.faint),
                        ),
                      ),
              ),
              if (i < _session.length - 1)
                RestBetweenConnector(
                  seconds: e.settings.restAfterSeconds,
                  enabled: !running,
                  active: running && _sessionIndex == i + 1 && _betweenRestRemaining != null,
                  remaining: _betweenRestRemaining,
                  onChanged: (v) => setState(() => e.settings.restAfterSeconds = v),
                )
              else
                const SizedBox(height: 8),
            ],
          );
        },
      );
    }

    return _card(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (running) statusBanner(),
            body,
            SessionActionBar(
              motionCount: _session.length,
              totalReps: totalReps,
              totalRestSeconds: totalRest,
              // Also show Stop while a single saved trajectory is being tested.
              running: running || _busy,
              startLabel: _session.isEmpty ? 'Run Current Path' : 'Start Session',
              onStart: _busy || (_session.isEmpty && !(_generatedReady && _analysis.valid))
                  ? null
                  : _runSession,
              onStop: _stopSession,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSavedCard() {
    final items = _filteredSaved;

    return _card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _title(
                    'Saved Trajectories',
                    Icons.folder_special_outlined,
                  ),
                ),
                Text(
                  '${_saved.length} saved',
                  style: const TextStyle(
                    fontSize: 10,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search, size: 19),
                hintText: 'Search trajectory...',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 9),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(
                  child: Text(
                    'No saved trajectories',
                    style: TextStyle(color: Color(0xFF7B8794)),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 7),
                itemBuilder: (_, filteredIndex) {
                  final t = items[filteredIndex];
                  final realIndex = _saved.indexOf(t);

                  return Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F9FB),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: const Color(0xFFE4E8EE),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.route,
                          color: Color(0xFF126CE5),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${t.points.length} points • '
                                '${t.sets} sets × ${t.reps} reps • '
                                '${t.restSeconds}s rest',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF7B8794),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Add to session',
                          onPressed: _busy || _sessionRunning
                              ? null
                              : () => _addSavedToSession(t),
                          icon: const Icon(
                            Icons.playlist_add_rounded,
                            color: AppColors.success,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Load',
                          onPressed:
                              _busy ? null : () => _loadTrajectory(t),
                          icon: const Icon(
                            Icons.download_outlined,
                            color: AppColors.primary,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Test',
                          onPressed: _busy
                              ? null
                              : () async {
                                  _loadTrajectory(t);
                                  await Future<void>.delayed(
                                    const Duration(milliseconds: 80),
                                  );
                                  if (mounted) _startTrajectory();
                                },
                          icon: const Icon(
                            Icons.play_circle_fill,
                            color: AppColors.primary,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Rename',
                          onPressed: _busy
                              ? null
                              : () => _renameTrajectory(realIndex),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Delete',
                          onPressed: _busy
                              ? null
                              : () => _deleteTrajectory(realIndex),
                          icon: const Icon(
                            Icons.delete_outline,
                            color: Colors.red,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            const SizedBox(height: 9),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed:
                    _busy || _points.isEmpty ? null : _saveTrajectory,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save Current Trajectory'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _doubleStepper(
    String label,
    double value, {
    required double min,
    required double max,
    required double step,
    required VoidCallback onMinus,
    required VoidCallback onPlus,
  }) {
    return SizedBox(
      width: 205,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              _smallButton(Icons.remove, onMinus),
              SizedBox(
                width: 72,
                child: Center(
                  child: Text(
                    value.toStringAsFixed(step < 0.5 ? 1 : 2),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              _smallButton(Icons.add, onPlus),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dropdownBox(
    String label,
    String value,
    List<String> values,
    ValueChanged<String?> onChanged,
  ) {
    return SizedBox(
      width: 180,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            value: value,
            isDense: true,
            decoration: InputDecoration(
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
            items: values
                .map(
                  (v) => DropdownMenuItem<String>(
                    value: v,
                    child: Text(v, style: const TextStyle(fontSize: 11)),
                  ),
                )
                .toList(),
            onChanged: _busy ? null : onChanged,
          ),
        ],
      ),
    );
  }

  Widget _smallInfoRow(IconData icon, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F7FA),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusBadge(String text, MaterialColor color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.shade50,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.shade200),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: color.shade700,
        ),
      ),
    );
  }

  Widget _title(String text, IconData icon) {
    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: AppColors.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ],
    );
  }


  Widget _valueBox(String label, double? value, Color bg) {
    return Expanded(
      child: Container(
        height: 66,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(color: AppColors.divider),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 9,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value == null ? '--' : value.toStringAsFixed(1),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: AppColors.navy,
              ),
            ),
            const Text(
              'cm',
              style: TextStyle(fontSize: 8),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compactField(String label, TextEditingController c) {
    return Expanded(
      child: TextField(
        controller: c,
        keyboardType:
            const TextInputType.numberWithOptions(decimal: true, signed: true),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
        ),
      ),
    );
  }

  Widget _smallButton(IconData icon, VoidCallback onPressed) {
    return SizedBox(
      width: 31,
      height: 31,
      child: OutlinedButton(
        onPressed: _busy ? null : onPressed,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        child: Icon(icon, size: 16),
      ),
    );
  }

  Widget _dotLabel(Color color, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          text,
          style: const TextStyle(fontSize: 10),
        ),
      ],
    );
  }

  _Pair _pair(String left, String right) => _Pair(left, right);

  Widget _card({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: child,
    );
  }

}

class _Pair {
  final String left;
  final String right;

  const _Pair(this.left, this.right);
}

class _TrajectoryPainter extends CustomPainter {
  final List<TrajectoryPoint> input;
  final List<TrajectoryPoint> generated;
  final double? freeX;
  final double? freeY;
  final double? freeZ;
  final String view;
  final int completed;
  final bool running;

  const _TrajectoryPainter({
    required this.input,
    required this.generated,
    required this.freeX,
    required this.freeY,
    required this.freeZ,
    required this.view,
    required this.completed,
    required this.running,
  });

  Offset _project(TrajectoryPoint p, Size size) {
    final double minX = input.isEmpty
        ? 0.0
        : input.map((q) => q.x).reduce((a, b) => math.min(a, b).toDouble());
    final double maxX = input.isEmpty
        ? 60.0
        : input.map((q) => q.x).reduce((a, b) => math.max(a, b).toDouble());
    final double minY = input.isEmpty
        ? -40.0
        : input.map((q) => q.y).reduce((a, b) => math.min(a, b).toDouble());
    final double maxY = input.isEmpty
        ? 40.0
        : input.map((q) => q.y).reduce((a, b) => math.max(a, b).toDouble());
    final double minZ = input.isEmpty
        ? -40.0
        : input.map((q) => q.z).reduce((a, b) => math.min(a, b).toDouble());
    final double maxZ = input.isEmpty
        ? 40.0
        : input.map((q) => q.z).reduce((a, b) => math.max(a, b).toDouble());

    final all = [
      ...input,
      ...generated,
      if (freeX != null && freeY != null && freeZ != null)
        TrajectoryPoint(freeX!, freeY!, freeZ!),
    ];

    double lo(String axis) {
      final values = all.map((q) {
        switch (axis) {
          case 'x':
            return q.x;
          case 'y':
            return q.y;
          default:
            return q.z;
        }
      });
      return values.reduce((a, b) => math.min(a, b).toDouble());
    }

    double hi(String axis) {
      final values = all.map((q) {
        switch (axis) {
          case 'x':
            return q.x;
          case 'y':
            return q.y;
          default:
            return q.z;
        }
      });
      return values.reduce((a, b) => math.max(a, b).toDouble());
    }

    final double x0 = math.min(minX, lo('x')).toDouble();
    final double x1 = math.max(maxX, hi('x')).toDouble();
    final double y0 = math.min(minY, lo('y')).toDouble();
    final double y1 = math.max(maxY, hi('y')).toDouble();
    final double z0 = math.min(minZ, lo('z')).toDouble();
    final double z1 = math.max(maxZ, hi('z')).toDouble();

    double norm(double v, double a, double b) {
      final double d = math.max(1.0, b - a).toDouble();
      return (v - a) / d;
    }

    if (view == 'XY') {
      return Offset(
        28 + norm(p.x, x0, x1) * (size.width - 55),
        size.height - 25 - norm(p.y, y0, y1) * (size.height - 45),
      );
    }

    if (view == 'XZ') {
      return Offset(
        28 + norm(p.x, x0, x1) * (size.width - 55),
        size.height - 25 - norm(p.z, z0, z1) * (size.height - 45),
      );
    }

    if (view == 'YZ') {
      return Offset(
        28 + norm(p.y, y0, y1) * (size.width - 55),
        size.height - 25 - norm(p.z, z0, z1) * (size.height - 45),
      );
    }

    // 3D oblique projection.
    final xn = norm(p.x, x0, x1) - 0.5;
    final yn = norm(p.y, y0, y1) - 0.5;
    final zn = norm(p.z, z0, z1) - 0.5;
    final double scale = math.min(size.width, size.height).toDouble() * 0.72;

    return Offset(
      size.width * 0.50 + (xn * 0.95 + yn * 0.60) * scale,
      size.height * 0.60 +
          (xn * 0.25 + yn * 0.32 - zn * 1.05) * scale,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF6F9FC),
    );

    final grid = Paint()
      ..color = const Color(0x1B8EA0B4)
      ..strokeWidth = 1;

    for (int i = 1; i < 9; i++) {
      final x = i * size.width / 9;
      final y = i * size.height / 9;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final source = generated.isNotEmpty ? generated : input;
    if (source.isNotEmpty) {
      final projected = source.map((p) => _project(p, size)).toList();
      final path = Path()..moveTo(projected.first.dx, projected.first.dy);
      for (final p in projected.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }

      final shadow = Paint()
        ..color = const Color(0x254F8EF7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final line = Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      canvas.drawPath(path, shadow);
      canvas.drawPath(path, line);

      if (input.isNotEmpty) {
        for (final p in input) {
          canvas.drawCircle(
            _project(p, size),
            4.5,
            Paint()..color = Colors.red,
          );
        }
      }

      canvas.drawCircle(
        _project(source.first, size),
        6.5,
        Paint()..color = AppColors.success,
      );
      canvas.drawCircle(
        _project(source.last, size),
        6.5,
        Paint()..color = Colors.red,
      );

      if (running && completed > 0 && completed <= source.length) {
        canvas.drawCircle(
          _project(source[completed - 1], size),
          8,
          Paint()..color = const Color(0xFFFFA600),
        );
      }
    } else {
      _text(
        canvas,
        'Generate a path to preview',
        Offset(size.width * 0.34, size.height * 0.48),
        AppColors.muted,
      );
    }

    if (freeX != null && freeY != null && freeZ != null) {
      final fp = _project(
        TrajectoryPoint(freeX!, freeY!, freeZ!),
        size,
      );
      canvas.drawCircle(
        fp,
        7,
        Paint()..color = const Color(0xFFFFA600),
      );
      canvas.drawCircle(
        fp,
        13,
        Paint()
          ..color = const Color(0x66FFA600)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    _text(
      canvas,
      view == '3D' ? 'X / Y / Z' : view,
      const Offset(10, 8),
      AppColors.inkSoft,
      size: 10,
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Offset pos,
    Color color, {
    double size = 11,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _TrajectoryPainter oldDelegate) {
    return oldDelegate.input != input ||
        oldDelegate.generated != generated ||
        oldDelegate.freeX != freeX ||
        oldDelegate.freeY != freeY ||
        oldDelegate.freeZ != freeZ ||
        oldDelegate.view != view ||
        oldDelegate.completed != completed ||
        oldDelegate.running != running;
  }
}

class _PlanarPainter extends CustomPainter {
  final List<TrajectoryPoint> input;
  final List<TrajectoryPoint> generated;
  final String plane;

  const _PlanarPainter({
    required this.input,
    required this.generated,
    required this.plane,
  });

  List<double> _coords(TrajectoryPoint p) {
    switch (plane) {
      case 'YZ':
        return [p.y, p.z];
      case 'XZ':
        return [p.x, p.z];
      default:
        return [p.x, p.y];
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF7FAFC),
    );

    final all = [...input, ...generated];
    if (all.isEmpty) {
      _text(
        canvas,
        'Generate a path to preview',
        Offset(size.width * 0.27, size.height * 0.45),
      );
      return;
    }

    final xy = all.map(_coords).toList();
    double minX = xy.map((v) => v[0]).reduce((a, b) => math.min(a, b).toDouble());
    double maxX = xy.map((v) => v[0]).reduce((a, b) => math.max(a, b).toDouble());
    double minY = xy.map((v) => v[1]).reduce((a, b) => math.min(a, b).toDouble());
    double maxY = xy.map((v) => v[1]).reduce((a, b) => math.max(a, b).toDouble());

    if ((maxX - minX).abs() < 1) {
      minX -= 1;
      maxX += 1;
    }
    if ((maxY - minY).abs() < 1) {
      minY -= 1;
      maxY += 1;
    }

    final padX = (maxX - minX) * 0.10;
    final padY = (maxY - minY) * 0.10;
    minX -= padX;
    maxX += padX;
    minY -= padY;
    maxY += padY;

    Offset project(List<double> v) {
      final nx = (v[0] - minX) / math.max(1e-6, maxX - minX).toDouble();
      final ny = (v[1] - minY) / math.max(1e-6, maxY - minY).toDouble();
      return Offset(
        32 + nx * (size.width - 45),
        size.height - 28 - ny * (size.height - 45),
      );
    }

    final grid = Paint()
      ..color = const Color(0x1D94A3B8)
      ..strokeWidth = 1;

    for (int i = 0; i <= 5; i++) {
      final x = 32 + i * (size.width - 45) / 5;
      final y = size.height - 28 - i * (size.height - 45) / 5;
      canvas.drawLine(Offset(x, 10), Offset(x, size.height - 28), grid);
      canvas.drawLine(Offset(32, y), Offset(size.width - 13, y), grid);
    }

    final source = generated.isNotEmpty ? generated : input;
    final pts = source.map(_coords).map(project).toList();

    if (pts.length >= 2) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) path.lineTo(p.dx, p.dy);

      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );

      if (generated.isNotEmpty) {
        for (final p in pts) {
          canvas.drawCircle(
            p,
            2.4,
            Paint()..color = AppColors.primary,
          );
        }
      }
    }

    for (final p in input) {
      canvas.drawCircle(
        project(_coords(p)),
        5,
        Paint()..color = Colors.red,
      );
    }

    canvas.drawCircle(
      project(_coords(source.first)),
      6,
      Paint()..color = AppColors.success,
    );
    canvas.drawCircle(
      project(_coords(source.last)),
      6,
      Paint()..color = Colors.red,
    );

    _text(
      canvas,
      plane == 'XY'
          ? 'X (cm) →'
          : plane == 'XZ'
              ? 'X (cm) →'
              : 'Y (cm) →',
      const Offset(35, 2),
    );
    _text(
      canvas,
      plane == 'XY'
          ? 'Y (cm)'
          : plane == 'XZ'
              ? 'Z (cm)'
              : 'Z (cm)',
      const Offset(4, 14),
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Offset pos, [
    Color color = AppColors.muted,
  ]) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _PlanarPainter oldDelegate) {
    return oldDelegate.input != input ||
        oldDelegate.generated != generated ||
        oldDelegate.plane != plane;
  }
}
