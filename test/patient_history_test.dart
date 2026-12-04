import 'package:bloomrehab/models/motion.dart';
import 'package:bloomrehab/models/strength_test_result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('motions saved before patient linking still load, unlinked', () {
    final legacy = {
      'id': '1',
      'name': 'Ankle circle',
      'createdAt': '2026-11-01T10:00:00.000',
      'samples': [
        {'w1': 0.1, 'w2': 0.2, 'w3': 0.3, 'p1': 1, 'p2': 2, 'p3': 3},
      ],
    };
    final m = SavedMotion.fromJson(legacy);
    expect(m.patientId, isNull);
    expect(m.toJson().containsKey('patientId'), isFalse);
  });

  test('motion patientId round-trips', () {
    final m = SavedMotion(
      id: '2',
      name: 'Flexion',
      createdAt: DateTime(2026, 12, 2),
      samples: const [],
      patientId: 'p1',
    );
    expect(SavedMotion.fromJson(m.toJson()).patientId, 'p1');
  });

  test('strength test result round-trips', () {
    final r = StrengthTestResult(
      id: 'r1',
      patientId: 'p1',
      type: StrengthTestType.elastic,
      startedAt: DateTime(2026, 12, 2, 11),
      duration: const Duration(seconds: 42),
      sampleCount: 840,
      channels: const [
        ChannelStats(label: 'X', peakKg: 3.5, meanKg: 1.2),
        ChannelStats(label: 'Z', peakKg: 5.25, meanKg: 2.0),
      ],
      parameters: const {'initialThresholdKg': 1.0},
      completed: false,
    );
    final back = StrengthTestResult.fromJson(r.toJson());
    expect(back.type, StrengthTestType.elastic);
    expect(back.duration, const Duration(seconds: 42));
    expect(back.peakKg, 5.25);
    expect(back.completed, isFalse);
    expect(back.parameters['initialThresholdKg'], 1.0);
  });
}
