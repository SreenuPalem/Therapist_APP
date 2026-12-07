import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/robot_calibration.dart';
import 'ble_link.dart';
import 'robot_calibration_store.dart';

/// Why the calibration flow was opened.
enum CalibrationMode {
  /// First setup after connecting and setting HOME.
  initialSetup,

  /// A new patient on the same connection: HOME, limb, LUT, patient.
  changePatient,

  /// Same patient, run patient calibration again (LUT can be kept).
  recalibrate,
}

/// How to get a gravity LUT onto the robot.
enum LutChoice {
  /// Send the LUT saved on this tablet for the chosen limb.
  saved,

  /// Record a new LUT live and save it for the chosen limb.
  recordNew,

  /// The robot already holds a LUT for this limb (this connection).
  keepOnRobot,
}

enum CalibrationStep { home, lut, startPosition, patient }

enum CalibrationStepState { pending, running, done, failed }

enum CalibrationPhase {
  /// Choosing limb, side and LUT.
  setup,

  /// HOME, LUT and start position are running.
  robotRunning,

  /// Robot is at the start position; waiting for the patient.
  awaitingPatient,

  patientRunning,
  done,
}

/// Runs the calibration sequence the therapist sees in the Robot setup
/// sheet:
///
///   1. Move to HOME          (MOVE_HOME)
///   2. Gravity LUT            (load saved, record new, or keep)
///   3. Move to start position (MOVE_XYZ, per limb)
///   4. Patient calibration    (PATIENT_CALIBRATE, after the patient is in)
///
/// Keeps no widgets, so the same flow serves device setup, Change Patient
/// and Recalibrate.
class CalibrationController extends ChangeNotifier {
  CalibrationController({
    required this.mode,
    Limb? initialLimb,
    this.side,
    BleLink? link,
    RobotCalibrationStore? store,
  })  : _link = link ?? BleLink.instance,
        _store = store ?? RobotCalibrationStore.instance {
    // Recalibrate keeps the limb already set up; Change Patient asks again.
    limb = initialLimb ?? (mode == CalibrationMode.changePatient ? null : _link.calibration.value?.limb);
  }

  final CalibrationMode mode;
  final BleLink _link;
  final RobotCalibrationStore _store;

  Limb? limb;
  String? side;
  LutChoice? lutChoice;

  bool loading = true;
  bool _disposed = false;

  Map<Limb, GravityLut?> savedLuts = {};
  Map<Limb, RobotPosition> startPositions = Map.of(LimbStartPositions.defaults);

  /// Null when the robot did not answer LUT_INFO (older firmware).
  RobotLutInfo? robotInfo;
  bool robotInfoFailed = false;

  CalibrationPhase phase = CalibrationPhase.setup;
  final Map<CalibrationStep, CalibrationStepState> steps = {
    for (final s in CalibrationStep.values) s: CalibrationStepState.pending,
  };
  final Map<CalibrationStep, String> stepDetail = {};

  /// 0..1 for the running step, or null when it has no measurable progress.
  double? progress;
  String status = '';
  String? error;

  /// Set when the whole flow has finished.
  RobotCalibrationStatus? result;

  /// A problem that did not stop the flow (e.g. the new LUT could not be
  /// saved on the tablet).
  String? warning;

  RobotPosition get startPosition => startPositions[limb] ?? RobotPosition.home;

  bool get busy => phase == CalibrationPhase.robotRunning || phase == CalibrationPhase.patientRunning;

  /// The robot already holds a LUT recorded or loaded for [limb] in this
  /// connection.
  bool robotHasLutFor(Limb l) => (robotInfo?.lutValid ?? false) && _link.calibration.value?.limb == l;

  List<LutChoice> choicesFor(Limb l) => [
        if (mode != CalibrationMode.initialSetup && robotHasLutFor(l)) LutChoice.keepOnRobot,
        if (savedLuts[l] != null) LutChoice.saved,
        LutChoice.recordNew,
      ];

  /// Limb and LUT can no longer change once a step has finished.
  bool get setupLocked => busy || steps.values.any((s) => s == CalibrationStepState.done);

  bool get hasFailure => steps.values.contains(CalibrationStepState.failed);

  bool get canStart => !loading && limb != null && lutChoice != null && phase == CalibrationPhase.setup;

  Future<void> init() async {
    savedLuts = await _store.loadAllLuts();
    for (final l in Limb.values) {
      startPositions[l] = await _store.startPosition(l);
    }
    try {
      robotInfo = await _link.readLutInfo();
    } catch (e) {
      robotInfoFailed = true;
      debugPrint('CalibrationController: LUT_INFO failed: $e');
    }
    loading = false;
    if (limb != null) _pickDefaultChoice();
    _notify();
  }

  void selectLimb(Limb value) {
    if (setupLocked) return;
    limb = value;
    _pickDefaultChoice();
    _notify();
  }

  void selectSide(String value) {
    side = value;
    _notify();
  }

  void selectLutChoice(LutChoice value) {
    if (setupLocked || limb == null || !choicesFor(limb!).contains(value)) return;
    lutChoice = value;
    _notify();
  }

  void _pickDefaultChoice() {
    final options = choicesFor(limb!);
    if (lutChoice == null || !options.contains(lutChoice)) lutChoice = options.first;
  }

  Future<void> saveStartPosition(Limb l, RobotPosition p) async {
    await _store.saveStartPosition(l, p);
    startPositions[l] = p;
    _notify();
  }

  Future<void> resetStartPosition(Limb l) async {
    await _store.resetStartPosition(l);
    startPositions[l] = LimbStartPositions.defaults[l]!;
    _notify();
  }

  /// Runs HOME, LUT and start position. On failure the failed step is
  /// marked and [retry] continues from it.
  Future<void> runRobotSteps() async {
    if (limb == null || lutChoice == null) return;
    phase = CalibrationPhase.robotRunning;
    error = null;
    _notify();

    try {
      await _runStep(CalibrationStep.home, _moveHome);
      await _runStep(CalibrationStep.lut, _prepareLut);
      await _runStep(CalibrationStep.startPosition, _moveToStart);
      phase = CalibrationPhase.awaitingPatient;
      status = 'Robot is at the ${limb!.label.toLowerCase()} start position.';
      progress = null;
    } catch (e) {
      phase = CalibrationPhase.setup;
      error = _describe(e);
    }
    _notify();
  }

  Future<void> runPatientCalibration() async {
    if (phase != CalibrationPhase.awaitingPatient && steps[CalibrationStep.patient] != CalibrationStepState.failed) {
      return;
    }
    phase = CalibrationPhase.patientRunning;
    error = null;
    _notify();
    try {
      await _runStep(CalibrationStep.patient, _calibratePatient);
      result = RobotCalibrationStatus(
        limb: limb!,
        lutSource: switch (lutChoice!) {
          LutChoice.saved => LutSource.saved,
          LutChoice.recordNew => LutSource.recorded,
          LutChoice.keepOnRobot => LutSource.keptOnRobot,
        },
        calibratedAt: DateTime.now(),
        startPosition: startPosition,
        side: side,
      );
      _link.calibration.value = result;
      phase = CalibrationPhase.done;
      status = 'Calibration complete.';
    } catch (e) {
      phase = CalibrationPhase.awaitingPatient;
      error = _describe(e);
    }
    _notify();
  }

  /// Continues after a failure from the step that failed.
  Future<void> retry() async {
    final failed = steps.entries.where((e) => e.value == CalibrationStepState.failed).map((e) => e.key).firstOrNull;
    if (failed == CalibrationStep.patient) return runPatientCalibration();
    return runRobotSteps();
  }

  /// Stops robot motion if a move is running. LUT recording cannot be
  /// interrupted by the firmware; the sheet keeps that step modal.
  Future<void> stop() => _link.stopMove();

  // ------------------------------------------------------------------
  // Steps
  // ------------------------------------------------------------------

  Future<void> _runStep(CalibrationStep step, Future<void> Function() body) async {
    if (steps[step] == CalibrationStepState.done) return;
    steps[step] = CalibrationStepState.running;
    progress = null;
    _notify();
    try {
      await body();
      steps[step] = CalibrationStepState.done;
      progress = null;
      _notify();
    } catch (_) {
      steps[step] = CalibrationStepState.failed;
      _notify();
      rethrow;
    }
  }

  Future<void> _moveHome() async {
    status = 'Moving the robot to HOME…';
    _notify();
    await _link.moveHome();
    stepDetail[CalibrationStep.home] = 'At HOME (${RobotPosition.home.label})';
  }

  Future<void> _prepareLut() async {
    final l = limb!;
    switch (lutChoice!) {
      case LutChoice.keepOnRobot:
        stepDetail[CalibrationStep.lut] = 'Kept the ${l.label} LUT already on the robot';
        return;

      case LutChoice.saved:
        final lut = savedLuts[l];
        if (lut == null) throw StateError('No saved ${l.label} LUT on this tablet.');
        final info = robotInfo;
        if (info != null && !lut.matches(size: info.size, step: info.step, limit: info.limit)) {
          throw StateError('The saved ${l.label} LUT does not match this robot\'s firmware. Record a new one.');
        }
        status = 'Zeroing the load cells at HOME…';
        _notify();
        await _link.uploadGravityLut(
          lut.rows,
          onStatus: (s) {
            if (s == 'TARE_DONE') status = 'Sending the saved ${l.label} LUT…';
            _notify();
          },
          onProgress: (sent, total) {
            progress = sent / total;
            status = 'Sending the saved ${l.label} LUT… $sent / $total';
            _notify();
          },
        );
        stepDetail[CalibrationStep.lut] = 'Loaded saved ${l.label} LUT';
        return;

      case LutChoice.recordNew:
        status = 'Zeroing the load cells at HOME…';
        _notify();
        await _link.startGravityLutCalibration(
          onStatus: (s) {
            status = switch (s) {
              'TARE_PENDING' => 'Zeroing the load cells at HOME…',
              'TARE_DONE' => 'Load cells zeroed. Starting the gravity sweep…',
              _ => 'Recording the ${l.label} LUT. Keep the attachment clear…',
            };
            _notify();
          },
          onProgress: (captured, total) {
            progress = captured / total;
            status = 'Recording the ${l.label} LUT… $captured / $total';
            _notify();
          },
        );
        await _saveRecordedLut(l);
        stepDetail[CalibrationStep.lut] =
            warning == null ? 'Recorded and saved a new ${l.label} LUT' : 'Recorded a new ${l.label} LUT';
        return;
    }
  }

  Future<void> _saveRecordedLut(Limb l) async {
    try {
      final size = robotInfo?.size ?? GravityLut.defaultSize;
      status = 'Saving the ${l.label} LUT on this tablet…';
      progress = 0;
      _notify();
      final rows = await _link.downloadGravityLut(
        size: size,
        onProgress: (received, total) {
          progress = received / total;
          _notify();
        },
      );
      final lut = GravityLut(
        limb: l,
        rows: rows,
        recordedAt: DateTime.now(),
        deviceName: _link.deviceName,
        step: robotInfo?.step ?? GravityLut.defaultStep,
        limit: robotInfo?.limit ?? GravityLut.defaultLimit,
      );
      await _store.saveLut(lut);
      savedLuts[l] = lut;
    } catch (e) {
      // The LUT is valid on the robot, so calibration can go on.
      warning = 'The new ${l.label} LUT works for this session but could not be saved on the tablet '
          '(${_describe(e)}).';
    }
  }

  Future<void> _moveToStart() async {
    final p = startPosition;
    status = 'Moving to the ${limb!.label.toLowerCase()} start position (${p.label})…';
    _notify();
    await _link.moveTo(p);
    stepDetail[CalibrationStep.startPosition] = 'At ${p.label} cm';
  }

  Future<void> _calibratePatient() async {
    status = 'Measuring the patient\'s ${limb!.label.toLowerCase()}. Keep it relaxed and still…';
    progress = 0;
    _notify();
    await _link.startPatientCalibration(
      onProgress: (captured, total) {
        progress = captured / total;
        _notify();
      },
    );
    stepDetail[CalibrationStep.patient] = 'Patient reference recorded';
  }

  static String _describe(Object e) {
    if (e is RobotCommandException) return e.message;
    if (e is TimeoutException) {
      return 'No reply from the robot. Check the connection and that the latest ESP32 and Mega firmware is installed.';
    }
    if (e is StateError) return e.message;
    if (e is ArgumentError) return '${e.message}';
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
