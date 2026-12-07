/// Calibration data the app keeps for the Therabot robot: one gravity LUT
/// per attachment (arm or leg) and the per-limb patient start position.
library;

import 'dart:math' as math;

/// The two Therabot attachments. Each has its own linkage weight, so each
/// needs its own gravity LUT and its own patient start position.
enum Limb {
  arm('Arm', 'ARM'),
  leg('Leg', 'LEG');

  const Limb(this.label, this.code);

  /// Shown in the UI.
  final String label;

  /// Stable id used in storage keys.
  final String code;

  static Limb? fromLabel(String? value) {
    if (value == null) return null;
    final v = value.trim().toLowerCase();
    for (final limb in Limb.values) {
      if (limb.label.toLowerCase() == v || limb.code.toLowerCase() == v) return limb;
    }
    return null;
  }
}

/// A point in the robot's absolute XYZ frame, in cm. HOME is (30, 0, 0):
/// the 30 cm link straight out, level, facing forward.
class RobotPosition {
  const RobotPosition(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  static const RobotPosition home = RobotPosition(30, 0, 0);

  bool get isHome => this == home;

  List<double> toList() => [x, y, z];

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'z': z};

  static RobotPosition? fromJson(Object? json) {
    if (json is! Map) return null;
    final x = (json['x'] as num?)?.toDouble();
    final y = (json['y'] as num?)?.toDouble();
    final z = (json['z'] as num?)?.toDouble();
    if (x == null || y == null || z == null) return null;
    return RobotPosition(x, y, z);
  }

  /// "30, 0, 0" style label.
  String get label => [x, y, z].map(_fmt).join(', ');

  static String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  @override
  bool operator ==(Object other) => other is RobotPosition && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);
}

/// Geometry limits the Mega accepts for a start position. Keeps a typo in
/// the settings from sending the robot somewhere it cannot go.
class RobotLimits {
  RobotLimits._();

  /// The link length; |z| can never exceed it.
  static const double linkLengthCm = 30;

  /// M1 travel: -1365 .. +25 steps at 40 steps/cm => about 34 cm of
  /// radial extension beyond HOME.
  static const double maxRadialExtensionCm = 34;

  static String? validateStartPosition(RobotPosition p) {
    if (![p.x, p.y, p.z].every((v) => v.isFinite)) return 'Enter numbers for X, Y and Z.';
    if (p.x <= 0) return 'X must be greater than 0 cm.';
    if (p.z.abs() > linkLengthCm) return 'Z must be between -30 and 30 cm.';
    if (p.z.abs() > 0.5) {
      return 'Z must be 0. Patient calibration needs the arm of the robot level.';
    }
    final radial = math.sqrt(p.x * p.x + p.y * p.y) - linkLengthCm;
    if (radial < -0.5 || radial > maxRadialExtensionCm) {
      return 'Distance from the robot must be between 30 and ${(linkLengthCm + maxRadialExtensionCm).toStringAsFixed(0)} cm.';
    }
    return null;
  }
}

/// Default patient start positions. Change these, or override them in the
/// app (Robot setup > Start position), when the seating changes.
class LimbStartPositions {
  LimbStartPositions._();

  static const Map<Limb, RobotPosition> defaults = {
    Limb.arm: RobotPosition(30, 0, 0),
    Limb.leg: RobotPosition(50, 0, 0),
  };
}

/// The gravity look-up table the ESP32 records by sweeping the linkage:
/// one row of three load-cell values (kg) per M2 step position, from
/// +[limit] down to -[limit] in [step] increments.
class GravityLut {
  GravityLut({
    required this.limb,
    required List<List<double>> rows,
    required this.recordedAt,
    this.deviceName = '',
    this.step = defaultStep,
    this.limit = defaultLimit,
  }) : rows = List.unmodifiable(rows.map((r) => List<double>.unmodifiable(r)));

  static const int defaultSize = 161;
  static const int defaultStep = 25;
  static const int defaultLimit = 2000;

  final Limb limb;
  final List<List<double>> rows;
  final DateTime recordedAt;
  final String deviceName;
  final int step;
  final int limit;

  int get size => rows.length;

  /// True when the shape matches what the robot reports in LUT_INFO.
  bool matches({required int size, required int step, required int limit}) =>
      this.size == size && this.step == step && this.limit == limit;

  /// Null when the table is usable, otherwise why not.
  static String? validateRows(List<List<double>> rows, {int expectedSize = defaultSize}) {
    if (rows.length != expectedSize) return 'Expected $expectedSize rows, got ${rows.length}.';
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      if (r.length != 3 || r.any((v) => !v.isFinite)) return 'Row ${i + 1} is not three numbers.';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'limb': limb.code,
        'recordedAt': recordedAt.toIso8601String(),
        'deviceName': deviceName,
        'step': step,
        'limit': limit,
        'rows': rows,
      };

  static GravityLut? fromJson(Object? json) {
    if (json is! Map) return null;
    final limb = Limb.fromLabel(json['limb'] as String?);
    final recordedAt = DateTime.tryParse(json['recordedAt'] as String? ?? '');
    final rawRows = json['rows'];
    if (limb == null || recordedAt == null || rawRows is! List) return null;
    final rows = <List<double>>[];
    for (final r in rawRows) {
      if (r is! List) return null;
      rows.add([for (final v in r) (v as num).toDouble()]);
    }
    final step = (json['step'] as num?)?.toInt() ?? defaultStep;
    final limit = (json['limit'] as num?)?.toInt() ?? defaultLimit;
    if (validateRows(rows, expectedSize: 2 * limit ~/ step + 1) != null) return null;
    return GravityLut(
      limb: limb,
      rows: rows,
      recordedAt: recordedAt,
      deviceName: json['deviceName'] as String? ?? '',
      step: step,
      limit: limit,
    );
  }
}

/// What the ESP32 reports in reply to LUT_INFO.
class RobotLutInfo {
  const RobotLutInfo({
    required this.lutValid,
    required this.size,
    required this.step,
    required this.limit,
    required this.patientCalibrated,
  });

  final bool lutValid;
  final int size;
  final int step;
  final int limit;
  final bool patientCalibrated;

  /// Parses "LUT_INFO,<valid>,<size>,<step>,<limit>,<patientCal>".
  static RobotLutInfo? parse(String line) {
    if (!line.startsWith('LUT_INFO,')) return null;
    final p = line.substring('LUT_INFO,'.length).split(',');
    if (p.length < 5) return null;
    final values = p.map((v) => int.tryParse(v.trim())).toList();
    if (values.any((v) => v == null)) return null;
    return RobotLutInfo(
      lutValid: values[0] == 1,
      size: values[1]!,
      step: values[2]!,
      limit: values[3]!,
      patientCalibrated: values[4] == 1,
    );
  }
}

/// Where the gravity LUT now on the robot came from.
enum LutSource { saved, recorded, keptOnRobot }

/// What the app knows about the robot's calibration in this connection.
class RobotCalibrationStatus {
  const RobotCalibrationStatus({
    required this.limb,
    required this.lutSource,
    required this.calibratedAt,
    required this.startPosition,
    this.side,
  });

  final Limb limb;

  /// 'Left' or 'Right', when chosen.
  final String? side;
  final LutSource lutSource;
  final DateTime calibratedAt;
  final RobotPosition startPosition;
}
