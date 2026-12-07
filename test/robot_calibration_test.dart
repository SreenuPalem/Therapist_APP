import 'dart:async';

import 'package:bloomrehab/models/robot_calibration.dart';
import 'package:bloomrehab/services/ble_link.dart';
import 'package:bloomrehab/services/calibration_controller.dart';
import 'package:bloomrehab/services/robot_calibration_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers BLE commands the way the ESP32 firmware does.
class FakeRobot {
  FakeRobot(this.link) {
    link.sendOverride = _onCommand;
  }

  final BleLink link;
  final List<String> commands = [];
  // Four decimals, as the firmware sends them.
  List<List<double>> lut = [
    for (var i = 0; i < 161; i++) [i / 100, -i / 50, 0.5],
  ];
  bool lutValid = false;
  final List<List<double>?> loaded = List.filled(161, null);

  /// Command prefix -> ERR reply, consumed once.
  final Map<String, String> failOnce = {};

  Future<void> _onCommand(String c) async {
    commands.add(c);
    final fail = failOnce.keys.where(c.startsWith).firstOrNull;
    if (fail != null) {
      _reply(failOnce.remove(fail)!);
      return;
    }
    if (c == 'LUT_INFO') {
      _reply('LUT_INFO,${lutValid ? 1 : 0},161,25,2000,0');
    } else if (c == 'MOVE_HOME' || c.startsWith('MOVE_XYZ,')) {
      _reply('MOVE_STARTED');
      _reply('MOVE_DONE');
    } else if (c == 'LUT_START') {
      _reply('TARE_PENDING');
      _reply('TARE_DONE');
      _reply('GRAVITY_CAL_STARTED');
      for (var i = 1; i <= 161; i += 40) {
        _reply('LUT_PROGRESS,$i,161');
      }
      lutValid = true;
      _reply('GRAVITY_CAL_COMPLETE');
    } else if (c.startsWith('LUT_GET,')) {
      final p = c.split(',');
      final start = int.parse(p[1]), count = int.parse(p[2]);
      final values = lut.sublist(start, start + count).expand((r) => r).map((v) => v.toStringAsFixed(4));
      _reply('LUT_ROWS,$start,$count,${values.join(',')}');
    } else if (c == 'LUT_LOAD_BEGIN') {
      _reply('TARE_PENDING');
      _reply('TARE_DONE');
      _reply('LUT_LOAD_READY');
    } else if (c.startsWith('LUT_ROWS,')) {
      final p = c.split(',');
      final start = int.parse(p[1]), count = int.parse(p[2]);
      for (var r = 0; r < count; r++) {
        loaded[start + r] = [for (var k = 0; k < 3; k++) double.parse(p[3 + r * 3 + k])];
      }
      _reply('LUT_ROWS_OK,$start,$count');
    } else if (c == 'LUT_LOAD_END') {
      if (loaded.every((r) => r != null)) {
        lutValid = true;
        _reply('LUT_LOADED');
      } else {
        _reply('ERR:LUT_INCOMPLETE');
      }
    } else if (c == 'PATIENT_CALIBRATE') {
      _reply('PATIENT_CAL_PENDING');
      for (var i = 1; i < 20; i++) {
        _reply('PATIENT_CAL_PROGRESS,$i,20');
      }
      _reply('PATIENT_CALIBRATION_DONE');
    }
  }

  // Replies arrive after the command call returns, like real notifications.
  void _reply(String line) => scheduleMicrotask(() => link.debugReceive(line));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeRobot robot;
  final link = BleLink.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    link.calibration.value = null;
    robot = FakeRobot(link);
  });

  tearDown(() => link.sendOverride = null);

  group('models', () {
    test('GravityLut round-trips through JSON', () {
      final lut = GravityLut(limb: Limb.leg, rows: robot.lut, recordedAt: DateTime(2026, 12, 7, 10, 30));
      final back = GravityLut.fromJson(lut.toJson())!;
      expect(back.limb, Limb.leg);
      expect(back.rows, robot.lut);
      expect(back.matches(size: 161, step: 25, limit: 2000), isTrue);
    });

    test('GravityLut rejects a short table', () {
      final json = GravityLut(limb: Limb.arm, rows: robot.lut, recordedAt: DateTime(2026)).toJson();
      json['rows'] = (json['rows'] as List).take(100).toList();
      expect(GravityLut.fromJson(json), isNull);
    });

    test('LUT_INFO parses', () {
      final info = RobotLutInfo.parse('LUT_INFO,1,161,25,2000,0')!;
      expect(info.lutValid, isTrue);
      expect(info.size, 161);
      expect(info.patientCalibrated, isFalse);
      expect(RobotLutInfo.parse('OK'), isNull);
    });

    test('start positions: defaults and validation', () {
      expect(LimbStartPositions.defaults[Limb.arm], const RobotPosition(30, 0, 0));
      expect(LimbStartPositions.defaults[Limb.leg], const RobotPosition(50, 0, 0));
      expect(RobotLimits.validateStartPosition(const RobotPosition(50, 0, 0)), isNull);
      expect(RobotLimits.validateStartPosition(const RobotPosition(80, 0, 0)), isNotNull);
      expect(RobotLimits.validateStartPosition(const RobotPosition(40, 0, 5)), isNotNull);
    });
  });

  group('store', () {
    test('keeps one LUT per limb and custom start positions', () async {
      final store = RobotCalibrationStore.instance;
      await store.saveLut(GravityLut(limb: Limb.arm, rows: robot.lut, recordedAt: DateTime(2026, 12, 1)));
      expect(await store.loadLut(Limb.arm), isNotNull);
      expect(await store.loadLut(Limb.leg), isNull);

      await store.saveStartPosition(Limb.leg, const RobotPosition(45, 0, 0));
      expect(await store.startPosition(Limb.leg), const RobotPosition(45, 0, 0));
      await store.resetStartPosition(Limb.leg);
      expect(await store.startPosition(Limb.leg), const RobotPosition(50, 0, 0));
    });
  });

  group('calibration flow', () {
    test('record new LEG LUT: HOME, record, save, move to 50,0,0, calibrate', () async {
      final c = CalibrationController(mode: CalibrationMode.changePatient, link: link);
      await c.init();
      c.selectLimb(Limb.leg);
      expect(c.choicesFor(Limb.leg), [LutChoice.recordNew]);
      expect(c.lutChoice, LutChoice.recordNew);

      await c.runRobotSteps();
      expect(c.error, isNull);
      expect(c.phase, CalibrationPhase.awaitingPatient);
      expect(robot.commands.first, 'LUT_INFO');
      expect(robot.commands[1], 'MOVE_HOME');
      expect(robot.commands[2], 'LUT_START');
      expect(robot.commands.where((x) => x.startsWith('LUT_GET,')).length, 33);
      expect(robot.commands.last, 'MOVE_XYZ,50.00,0.00,0.00');

      final saved = await RobotCalibrationStore.instance.loadLut(Limb.leg);
      expect(saved!.rows, robot.lut);

      await c.runPatientCalibration();
      expect(c.phase, CalibrationPhase.done);
      expect(robot.commands.last, 'PATIENT_CALIBRATE');
      expect(link.calibration.value!.limb, Limb.leg);
      expect(c.result!.lutSource, LutSource.recorded);
    });

    test('load saved ARM LUT: rows sent back exactly, start stays at HOME', () async {
      await RobotCalibrationStore.instance
          .saveLut(GravityLut(limb: Limb.arm, rows: robot.lut, recordedAt: DateTime(2026, 12, 1)));
      final c = CalibrationController(mode: CalibrationMode.initialSetup, initialLimb: Limb.arm, link: link);
      await c.init();
      expect(c.lutChoice, LutChoice.saved);

      await c.runRobotSteps();
      expect(c.error, isNull);
      expect(robot.commands.where((x) => x.startsWith('LUT_ROWS,')).length, 33);
      expect(robot.commands, contains('LUT_LOAD_END'));
      expect(robot.loaded, robot.lut);
      expect(robot.commands.last, 'MOVE_XYZ,30.00,0.00,0.00');
    });

    test('recalibrate can keep the LUT already on the robot', () async {
      robot.lutValid = true;
      link.calibration.value = RobotCalibrationStatus(
        limb: Limb.arm,
        lutSource: LutSource.saved,
        calibratedAt: DateTime(2026, 12, 7),
        startPosition: RobotPosition.home,
      );
      final c = CalibrationController(mode: CalibrationMode.recalibrate, link: link);
      await c.init();
      expect(c.limb, Limb.arm);
      expect(c.lutChoice, LutChoice.keepOnRobot);

      await c.runRobotSteps();
      await c.runPatientCalibration();
      expect(robot.commands, ['LUT_INFO', 'MOVE_HOME', 'MOVE_XYZ,30.00,0.00,0.00', 'PATIENT_CALIBRATE']);
      expect(c.phase, CalibrationPhase.done);
    });

    test('a robot error stops the flow and Retry continues from that step', () async {
      robot.failOnce['MOVE_XYZ'] = 'ERR:MOVE_BUSY';
      final c = CalibrationController(mode: CalibrationMode.changePatient, initialLimb: Limb.leg, link: link);
      await c.init();
      await c.runRobotSteps();
      expect(c.steps[CalibrationStep.startPosition], CalibrationStepState.failed);
      expect(c.error, contains('busy'));
      expect(c.setupLocked, isTrue);

      robot.commands.clear();
      await c.retry();
      expect(robot.commands, ['MOVE_XYZ,50.00,0.00,0.00']);
      expect(c.phase, CalibrationPhase.awaitingPatient);
    });
  });
}
