/// Which strength test produced a result.
enum StrengthTestType { isometric, isokinetic, elastic }

extension StrengthTestTypeX on StrengthTestType {
  String get label {
    switch (this) {
      case StrengthTestType.isometric:
        return 'Isometric';
      case StrengthTestType.isokinetic:
        return 'Isokinetic';
      case StrengthTestType.elastic:
        return 'Elastic';
    }
  }

  static StrengthTestType parse(String? value) {
    return StrengthTestType.values.firstWhere(
      (t) => t.name == value,
      orElse: () => StrengthTestType.isometric,
    );
  }
}

/// Summary of one load-cell channel over a whole test.
class ChannelStats {
  final String label;
  final double peakKg;
  final double meanKg;

  const ChannelStats({
    required this.label,
    required this.peakKg,
    required this.meanKg,
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'peakKg': peakKg,
        'meanKg': meanKg,
      };

  factory ChannelStats.fromJson(Map<String, dynamic> j) => ChannelStats(
        label: j['label']?.toString() ?? '',
        peakKg: (j['peakKg'] as num?)?.toDouble() ?? 0,
        meanKg: (j['meanKg'] as num?)?.toDouble() ?? 0,
      );
}

/// One completed (or stopped early) strength test for a patient.
class StrengthTestResult {
  final String id;
  final String patientId;
  final StrengthTestType type;
  final DateTime startedAt;
  final Duration duration;
  final int sampleCount;

  /// One entry per load cell, in display order.
  final List<ChannelStats> channels;

  /// Test-specific settings, e.g. elastic thresholds or the isokinetic
  /// motion sequence. Values are plain JSON types.
  final Map<String, dynamic> parameters;

  /// False when the therapist stopped the test before it finished.
  final bool completed;

  const StrengthTestResult({
    required this.id,
    required this.patientId,
    required this.type,
    required this.startedAt,
    required this.duration,
    required this.sampleCount,
    required this.channels,
    this.parameters = const {},
    this.completed = true,
  });

  double get peakKg => channels.isEmpty
      ? 0
      : channels.map((c) => c.peakKg).reduce((a, b) => a > b ? a : b);

  Map<String, dynamic> toJson() => {
        'id': id,
        'patientId': patientId,
        'type': type.name,
        'startedAt': startedAt.toIso8601String(),
        'durationMs': duration.inMilliseconds,
        'sampleCount': sampleCount,
        'channels': channels.map((c) => c.toJson()).toList(),
        'parameters': parameters,
        'completed': completed,
      };

  factory StrengthTestResult.fromJson(Map<String, dynamic> j) =>
      StrengthTestResult(
        id: j['id'] as String,
        patientId: j['patientId'] as String,
        type: StrengthTestTypeX.parse(j['type'] as String?),
        startedAt: DateTime.parse(j['startedAt'] as String),
        duration: Duration(milliseconds: (j['durationMs'] as num?)?.toInt() ?? 0),
        sampleCount: (j['sampleCount'] as num?)?.toInt() ?? 0,
        channels: ((j['channels'] as List?) ?? const [])
            .map((e) => ChannelStats.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        parameters: Map<String, dynamic>.from((j['parameters'] as Map?) ?? const {}),
        completed: j['completed'] as bool? ?? true,
      );
}
