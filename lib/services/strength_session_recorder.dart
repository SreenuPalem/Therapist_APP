import '../models/strength_test_result.dart';
import 'patient_store.dart';
import 'test_result_storage.dart';

/// Accumulates load-cell statistics over a whole strength test.
///
/// The test screens only keep the last ~200 samples for their live charts,
/// so peaks and means are tracked here over every sample instead.
class StrengthSessionRecorder {
  StrengthSessionRecorder({
    required this.type,
    this.channelLabels = const ['LC1', 'LC2', 'LC3'],
  });

  /// Tests shorter than this (about one second at ~20 Hz) are not saved,
  /// so opening and immediately closing a test screen leaves no history.
  static const int minSamplesToSave = 20;

  final StrengthTestType type;

  /// Labels for the incoming sample channels, in sample order.
  final List<String> channelLabels;

  DateTime? _startedAt;
  int _count = 0;
  late List<double> _peaks = List.filled(channelLabels.length, 0);
  late List<double> _sums = List.filled(channelLabels.length, 0);

  bool get isRecording => _startedAt != null;
  int get sampleCount => _count;

  void start() {
    _startedAt = DateTime.now();
    _count = 0;
    _peaks = List.filled(channelLabels.length, 0);
    _sums = List.filled(channelLabels.length, 0);
  }

  void add(List<double> sample) {
    if (_startedAt == null || sample.length != channelLabels.length) return;
    _count++;
    for (var i = 0; i < sample.length; i++) {
      final v = sample[i];
      // Peak is the largest magnitude, so pulls (negative readings) count.
      if (v.abs() > _peaks[i]) _peaks[i] = v.abs();
      _sums[i] += v;
    }
  }

  /// Saves the test for the active patient and resets the recorder.
  /// Returns the saved result, or null when there is no active patient or
  /// too little data.
  Future<StrengthTestResult?> finish({
    bool completed = true,
    Map<String, dynamic> parameters = const {},
  }) async {
    final startedAt = _startedAt;
    _startedAt = null;

    final patient = PatientStore.instance.activePatient.value;
    if (startedAt == null || patient == null || _count < minSamplesToSave) {
      return null;
    }

    final result = StrengthTestResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      patientId: patient.id,
      type: type,
      startedAt: startedAt,
      duration: DateTime.now().difference(startedAt),
      sampleCount: _count,
      channels: [
        for (var i = 0; i < channelLabels.length; i++)
          ChannelStats(
            label: channelLabels[i],
            peakKg: _peaks[i],
            meanKg: _sums[i] / _count,
          ),
      ],
      parameters: parameters,
      completed: completed,
    );

    await TestResultStorage.instance.save(result);
    return result;
  }
}
