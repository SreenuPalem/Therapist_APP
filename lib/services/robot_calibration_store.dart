import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/robot_calibration.dart';

/// Saves one gravity LUT per attachment and the per-limb patient start
/// positions on the tablet, so a known attachment can be re-loaded into the
/// robot in seconds instead of re-recorded every session.
class RobotCalibrationStore {
  RobotCalibrationStore._();

  static final RobotCalibrationStore instance = RobotCalibrationStore._();

  static const String _lutKeyPrefix = 'therabot_gravity_lut_v1_';
  static const String _startKeyPrefix = 'therabot_start_position_v1_';

  /// Bumped on every save or delete so open screens can refresh.
  final ValueNotifier<int> revision = ValueNotifier(0);

  Future<GravityLut?> loadLut(Limb limb) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_lutKeyPrefix${limb.code}');
      if (raw == null || raw.isEmpty) return null;
      final lut = GravityLut.fromJson(jsonDecode(raw));
      return lut?.limb == limb ? lut : null;
    } catch (e) {
      debugPrint('RobotCalibrationStore: could not read ${limb.code} LUT: $e');
      return null;
    }
  }

  Future<Map<Limb, GravityLut?>> loadAllLuts() async => {
        for (final limb in Limb.values) limb: await loadLut(limb),
      };

  Future<void> saveLut(GravityLut lut) async {
    final error = GravityLut.validateRows(lut.rows, expectedSize: 2 * lut.limit ~/ lut.step + 1);
    if (error != null) throw ArgumentError('Gravity LUT not saved: $error');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_lutKeyPrefix${lut.limb.code}', jsonEncode(lut.toJson()));
    revision.value++;
  }

  Future<void> deleteLut(Limb limb) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_lutKeyPrefix${limb.code}');
    revision.value++;
  }

  /// The saved start position for [limb], or the default.
  Future<RobotPosition> startPosition(Limb limb) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_startKeyPrefix${limb.code}');
      final saved = raw == null ? null : RobotPosition.fromJson(jsonDecode(raw));
      if (saved != null && RobotLimits.validateStartPosition(saved) == null) return saved;
    } catch (e) {
      debugPrint('RobotCalibrationStore: could not read ${limb.code} start position: $e');
    }
    return LimbStartPositions.defaults[limb]!;
  }

  Future<void> saveStartPosition(Limb limb, RobotPosition position) async {
    final error = RobotLimits.validateStartPosition(position);
    if (error != null) throw ArgumentError(error);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_startKeyPrefix${limb.code}', jsonEncode(position.toJson()));
    revision.value++;
  }

  Future<void> resetStartPosition(Limb limb) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_startKeyPrefix${limb.code}');
    revision.value++;
  }
}
