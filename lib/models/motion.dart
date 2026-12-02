/// A single recorded sample: 3 load-cell weights + the 3-axis motor
/// position at that instant. This mirrors the ESP32's `RecordData` struct.
class MotionSample {
  final double w1, w2, w3;
  final int p1, p2, p3;

  const MotionSample(this.w1, this.w2, this.w3, this.p1, this.p2, this.p3);

  Map<String, dynamic> toJson() => {
        'w1': w1, 'w2': w2, 'w3': w3,
        'p1': p1, 'p2': p2, 'p3': p3,
      };

  factory MotionSample.fromJson(Map<String, dynamic> j) => MotionSample(
        (j['w1'] as num).toDouble(),
        (j['w2'] as num).toDouble(),
        (j['w3'] as num).toDouble(),
        (j['p1'] as num).toInt(),
        (j['p2'] as num).toInt(),
        (j['p3'] as num).toInt(),
      );

  /// Wire format for GETDATA and UPLOAD: w1,w2,w3,p1,p2,p3
  String encode() =>
      '${w1.toStringAsFixed(3)},${w2.toStringAsFixed(3)},${w3.toStringAsFixed(3)},$p1,$p2,$p3';

  factory MotionSample.decode(String s) {
    final t = s.split(',');
    if (t.length != 6) {
      throw FormatException('Expected 6 motion sample fields, got ${t.length}');
    }
    return MotionSample(
      double.parse(t[0]), double.parse(t[1]), double.parse(t[2]),
      int.parse(t[3]), int.parse(t[4]), int.parse(t[5]),
    );
  }
}

/// A saved motion stored locally on the phone/tablet.
class SavedMotion {
  final String id;
  String name;
  final DateTime createdAt;
  final List<MotionSample> samples;

  /// Patient this motion was recorded for. Null for motions recorded before
  /// per-patient history existed, or ones unlinked when a patient was deleted.
  String? patientId;

  SavedMotion({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.samples,
    this.patientId,
  });

  int get sampleCount => samples.length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        if (patientId != null) 'patientId': patientId,
        'samples': samples.map((s) => s.toJson()).toList(),
      };

  factory SavedMotion.fromJson(Map<String, dynamic> j) => SavedMotion(
        id: j['id'] as String,
        name: j['name'] as String,
        createdAt: DateTime.parse(j['createdAt'] as String),
        samples: (j['samples'] as List)
            .map((e) => MotionSample.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        patientId: j['patientId'] as String?,
      );
}

enum PlaybackMode { passive, assistive, resistive, triggered }

extension PlaybackModeX on PlaybackMode {
  String get wire => name;
  String get label {
    switch (this) {
      case PlaybackMode.passive: return 'Passive';
      case PlaybackMode.assistive: return 'Assistive';
      case PlaybackMode.resistive: return 'Resistive';
      case PlaybackMode.triggered: return 'Triggered';
    }
  }

  double get defaultThresholdKg {
    switch (this) {
      case PlaybackMode.passive: return 0;
      case PlaybackMode.assistive: return 1.0;
      case PlaybackMode.resistive: return 2.5;
      case PlaybackMode.triggered: return 1.5;
    }
  }

  bool get needsThreshold => this != PlaybackMode.passive;
}
