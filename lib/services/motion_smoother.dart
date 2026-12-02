import 'dart:math' as math;

import '../models/motion.dart';

/// ============================================================
/// MOTION SMOOTHER
/// ============================================================
///
/// Recording:
///     50 ms/sample
///
/// Playback:
///     100 ms/sample (2 x recording interval)
///
/// Processing:
///
/// 1. Remove initial no-movement period up to 1 second.
/// 2. Detect periods where ALL motors are stopped.
/// 3. Remove those stopped samples.
/// 4. Smooth each motor independently.
/// 5. If only one motor moves, only that motor is smoothed.
/// 6. If two/three motors move together, each motor is still
///    processed independently.
/// 7. No artificial maximum "2 steps" limitation.
/// 8. No samples are artificially inserted.
/// 9. Load-cell data is preserved.
/// ============================================================

class MotionSmoother {
  MotionSmoother._();

  // ============================================================
  // RECORDING SETTINGS
  // ============================================================

  /// ESP recording period.
  static const int sampleIntervalMs = 50;

  /// Ignore/remove initial inactivity for up to 1 second.
  static const int initialIdleTimeMs = 1000;

  /// Number of samples corresponding to initial 1 second.
  static const int initialIdleSamples =
      initialIdleTimeMs ~/ sampleIntervalMs;

  // ============================================================
  // STOP DETECTION
  // ============================================================

  /// Position movement <= this is considered stationary.
  ///
  /// 0 = absolutely no movement.
  /// 1 = allows one encoder-step recording noise.
  static const int stationaryThreshold = 1;

  /// Number of stationary samples before considering the
  /// complete system stopped.
  ///
  /// 3 x 50 ms = 150 ms.
  static const int minimumAllStopSamples = 3;

  // ============================================================
  // SMOOTHING SETTINGS
  // ============================================================

  /// Number of neighboring samples used for smoothing.
  ///
  /// 3 gives:
  ///
  /// previous + current + next
  ///
  /// 5 gives stronger smoothing.
  ///
  /// Start with 5 for your vibration problem.
  static const int smoothingWindow = 7;

  /// How much of the calculated average is applied.
  ///
  /// 0.0 = original
  /// 1.0 = full average
  ///
  /// 0.65 gives a smooth but not overly flattened trajectory.
  static const double smoothingStrength = 1;

  /// Do not smooth a motor if its local movement is below this.
  ///
  /// This is important when only another motor is moving.
  static const int motorMovementThreshold = 1;

  // ============================================================
  // MAIN PROCESS
  // ============================================================

  static List<MotionSample> process(
    List<MotionSample> input,
  ) {
    if (input.length < 3) {
      return List<MotionSample>.from(input);
    }

    // Never modify original recording.
    var samples = List<MotionSample>.from(input);

    // ----------------------------------------------------------
    // STEP 1
    // Remove initial idle period.
    // ----------------------------------------------------------

    samples = _removeInitialIdle(samples);

    if (samples.length < 3) {
      return samples;
    }

    // ----------------------------------------------------------
    // STEP 2
    // Remove periods where ALL motors stopped.
    // ----------------------------------------------------------

    samples = _removeAllMotorStops(samples);

    if (samples.length < 3) {
      return samples;
    }

    // ----------------------------------------------------------
    // STEP 3
    // Smooth each motor independently.
    // ----------------------------------------------------------

    final p1 = samples.map((s) => s.p1).toList();

    final p2 = samples.map((s) => s.p2).toList();

    final p3 = samples.map((s) => s.p3).toList();

    final smoothP1 = _smoothMotor(p1);

    final smoothP2 = _smoothMotor(p2);

    final smoothP3 = _smoothMotor(p3);

    // ----------------------------------------------------------
    // STEP 4
    // Rebuild samples.
    //
    // Load cells remain untouched.
    // ----------------------------------------------------------

    final result = <MotionSample>[];

    for (int i = 0; i < samples.length; i++) {
      result.add(
        MotionSample(
          samples[i].w1,
          samples[i].w2,
          samples[i].w3,
          smoothP1[i],
          smoothP2[i],
          smoothP3[i],
        ),
      );
    }

    return result;
  }

  // ============================================================
  // STEP 1
  // REMOVE INITIAL IDLE
  // ============================================================

  static List<MotionSample> _removeInitialIdle(
    List<MotionSample> samples,
  ) {
    if (samples.length <= 1) {
      return samples;
    }

    final maximumCheck = math.min(
      initialIdleSamples,
      samples.length - 1,
    );

    int firstMovementIndex = -1;

    // ----------------------------------------------------------
    // Look for first meaningful movement within first 1 second.
    // ----------------------------------------------------------

    for (int i = 1; i <= maximumCheck; i++) {
      final previous = samples[i - 1];

      final current = samples[i];

      final d1 = (current.p1 - previous.p1).abs();

      final d2 = (current.p2 - previous.p2).abs();

      final d3 = (current.p3 - previous.p3).abs();

      if (d1 > stationaryThreshold ||
          d2 > stationaryThreshold ||
          d3 > stationaryThreshold) {
        firstMovementIndex = i;
        break;
      }
    }

    // ----------------------------------------------------------
    // No movement during first 1 second.
    //
    // In this case we remove the first 1 second and keep the
    // first remaining sample as the starting point.
    // ----------------------------------------------------------

    if (firstMovementIndex == -1) {
      if (samples.length > initialIdleSamples) {
        return samples.sublist(
          initialIdleSamples,
        );
      }

      return samples;
    }

    // ----------------------------------------------------------
    // Movement started before 1 second.
    //
    // Keep from the first movement point.
    // ----------------------------------------------------------

    return samples.sublist(
      firstMovementIndex,
    );
  }

  // ============================================================
  // STEP 2
  // REMOVE ALL-MOTOR STOP PERIODS
  // ============================================================

  static List<MotionSample> _removeAllMotorStops(
    List<MotionSample> samples,
  ) {
    if (samples.length < 4) {
      return samples;
    }

    final remove = List<bool>.filled(
      samples.length,
      false,
    );

    int i = 1;

    while (i < samples.length) {
      int j = i;

      // --------------------------------------------------------
      // Find continuous period where ALL THREE motors are
      // stationary.
      // --------------------------------------------------------

      while (j < samples.length) {
        final previous = samples[j - 1];

        final current = samples[j];

        final d1 = (current.p1 - previous.p1).abs();

        final d2 = (current.p2 - previous.p2).abs();

        final d3 = (current.p3 - previous.p3).abs();

        final allStopped =
            d1 <= stationaryThreshold &&
            d2 <= stationaryThreshold &&
            d3 <= stationaryThreshold;

        if (!allStopped) {
          break;
        }

        j++;
      }

      final count = j - i;

      // --------------------------------------------------------
      // Remove only meaningful all-motor stops.
      //
      // We don't remove a single stationary sample because
      // that may simply be encoder sampling behavior.
      // --------------------------------------------------------

      if (count >= minimumAllStopSamples) {
        for (int k = i; k < j; k++) {
          remove[k] = true;
        }
      }

      i = math.max(
        j,
        i + 1,
      );
    }

    final result = <MotionSample>[];

    for (int k = 0; k < samples.length; k++) {
      if (!remove[k]) {
        result.add(samples[k]);
      }
    }

    return result;
  }

  // ============================================================
  // STEP 3
  // SMOOTH ONE MOTOR
  // ============================================================
  ///
  /// Each motor is processed independently.
  ///
  /// Example:
  ///
  /// Motor 1:
  ///     100 105 110 110 115 120
  ///
  /// Motor 2:
  ///     200 200 200 200 200 200
  ///
  /// Motor 3:
  ///     50  55  60  65  70  75
  ///
  /// Motor 2 stays unchanged.
  /// ============================================================

  static List<int> _smoothMotor(
    List<int> positions,
  ) {
    if (positions.length < 3) {
      return List<int>.from(
        positions,
      );
    }

    final original = List<int>.from(positions);

    final result = List<int>.from(positions);

    final halfWindow = smoothingWindow ~/ 2;

    // ----------------------------------------------------------
    // Determine whether this motor actually moves.
    // ----------------------------------------------------------

    int totalMovement = 0;

    for (int i = 1; i < original.length; i++) {
      totalMovement +=
          (original[i] - original[i - 1]).abs();
    }

    // Motor didn't meaningfully move.
    //
    // Do not touch it.
    if (totalMovement <= motorMovementThreshold) {
      return original;
    }

    // ----------------------------------------------------------
    // Calculate local average.
    // ----------------------------------------------------------

    for (int i = 1; i < original.length - 1; i++) {
      final current = original[i];

      // --------------------------------------------------------
      // Check local movement.
      // --------------------------------------------------------

      final localBefore =
          (original[i] - original[i - 1]).abs();

      final localAfter =
          (original[i + 1] - original[i]).abs();

      final localMovement =
          localBefore + localAfter;

      // --------------------------------------------------------
      // If this point is already moving smoothly, don't
      // unnecessarily change it.
      // --------------------------------------------------------

      if (localMovement <= motorMovementThreshold) {
        continue;
      }

      final start = math.max(
        0,
        i - halfWindow,
      );

      final end = math.min(
        original.length - 1,
        i + halfWindow,
      );

      double sum = 0;
      int count = 0;

      for (int j = start; j <= end; j++) {
        sum += original[j];
        count++;
      }

      if (count == 0) {
        continue;
      }

      final average = sum / count;

      // --------------------------------------------------------
      // Blend original value with local average.
      // --------------------------------------------------------

      final smoothed =
          current +
          (average - current) *
              smoothingStrength;

      result[i] = smoothed.round();
    }

    // ----------------------------------------------------------
    // Preserve original first and last positions.
    // ----------------------------------------------------------

    result[0] = original[0];

    result[result.length - 1] =
        original[original.length - 1];

    // ----------------------------------------------------------
    // Final gentle correction.
    //
    // Prevent averaging from creating tiny backward movements
    // when the original section is clearly moving in one
    // direction.
    // ----------------------------------------------------------

    _preserveDirection(
      original,
      result,
    );

    return result;
  }

  // ============================================================
  // PRESERVE MOVEMENT DIRECTION
  // ============================================================

  static void _preserveDirection(
    List<int> original,
    List<int> result,
  ) {
    if (original.length < 3) {
      return;
    }

    for (int i = 1; i < original.length - 1; i++) {
      final before = original[i - 1];

      final current = original[i];

      final after = original[i + 1];

      final directionBefore =
          current - before;

      final directionAfter =
          after - current;

      // --------------------------------------------------------
      // Only correct obvious small reversals.
      //
      // Don't destroy a real direction change.
      // --------------------------------------------------------

      final reversal =
          (directionBefore > 0 &&
              directionAfter < 0) ||
          (directionBefore < 0 &&
              directionAfter > 0);

      if (!reversal) {
        continue;
      }

      if (directionBefore.abs() <=
              reversalNoiseSteps &&
          directionAfter.abs() <=
              reversalNoiseSteps) {
        result[i] = current;
      }
    }
  }

  // ============================================================
  // CONSTANT
  // ============================================================

  static const int reversalNoiseSteps = 2;
}