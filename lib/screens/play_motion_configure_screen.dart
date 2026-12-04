import '../models/motion.dart';

/// Configuration for one motion inside the playback sequence.
///
/// The old configure and review pages that lived in this file were merged
/// into the single Play Motion page (play_motion_list_screen.dart).
class MotionPlaybackConfig {
  final SavedMotion motion;
  final PlaybackMode mode;
  final double thresholdKg; // legacy compatibility: first directional threshold
  final List<double> directionalThresholds;
  final double speedFactor;
  final int sets;
  final int reps;
  final int restSeconds;

  /// Rest after this motion, before the next one starts. When null, the
  /// session-wide rest passed to PlayingMotionScreen is used.
  final int? restAfterMotionSeconds;

  const MotionPlaybackConfig({
    required this.motion,
    required this.mode,
    required this.thresholdKg,
    this.directionalThresholds = const [1, 1, 1, 1, 1, 1],
    this.speedFactor = 1.0,
    required this.sets,
    required this.reps,
    required this.restSeconds,
    this.restAfterMotionSeconds,
  });
}
