import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/motion.dart';
import '../models/robot_calibration.dart';

/// Wraps the BLE connection + the Nordic-UART-style command protocol
/// spoken by esp32_hx711_mega_ble.ino.
///
/// Protocol summary (see the .ino header comment for full detail):
///   PING / RECORD / STOP / GETDATA / CLEARRECORD /
///   UPLOAD_BEGIN,<n> / U,<samples> / UPLOAD_END /
///   PLAYUPLOADED:<mode>,<6 thresholds>,<speed>,<sets>,<reps>,<rest>
///   (PASSIVE: <speed>,<sets>,<reps>,<rest>) / CLEAR /
///   FREE,<M1_FWD>,<M1_BWD>,<M2_FWD>,<M2_BWD>,<M3_FWD>,<M3_BWD>,<mode>,<X>,<Y>,<Z> / FREE_STOP
///   SPEED,<0.5-2.0> (live speed for playback and Free Mode)
///   MFREE_BEGIN,<M1F>,<M1B>,<M2F>,<M2B>,<M3F>,<M3B>,<speed> / MFREE_POINT,x,y,z /
///   MFREE_END / MFREE_SPEED,<0.5-20> / MFREE_STOP
class BleLink {
  BleLink._() {
    // Strength Test data ("SD,<w1>,<w2>,<w3>") rides on the same
    // notify channel as everything else - peel it off into its own
    // stream so screens don't have to parse raw protocol lines.
    lines.listen((line) {
      // ============================================================
      // Z-AXIS LOAD-CELL CALIBRATION
      // CAL_POINT,step,lc1,lc2,lc3
      // ============================================================
      if (line.startsWith('CAL_POINT,')) {
        final parts = line.substring('CAL_POINT,'.length).split(',');
        if (parts.length == 4) {
          final values =
              parts.map((p) => double.tryParse(p) ?? 0.0).toList();
          _calibrationSamples.add(values);
        }
        return;
      }

      // ============================================================
      // FREE MODE LIVE XYZ POSITION
      // FREE_POS,x,y,z
      // ============================================================
      if (line.startsWith('FREE_POS,')) {
        final parts = line.substring('FREE_POS,'.length).split(',');

        if (parts.length == 3) {
          final values =
              parts.map((p) => double.tryParse(p) ?? 0.0).toList();

          _freePositions.add(values);
        }

        return;
      }

      // ============================================================
      // ANKLE LC4 LIVE FORCE
      // ANKLE_FORCE,signedKg
      // ============================================================
      if (line.startsWith('ANKLE_FORCE,')) {
        final value = double.tryParse(line.substring('ANKLE_FORCE,'.length));
        if (value != null) _ankleForce.add(value);
        return;
      }

      // ============================================================
      // STRENGTH TEST
      // SD,w1,w2,w3
      // ============================================================
      if (!line.startsWith('SD,')) return;

      final parts = line.substring(3).split(',');
      if (parts.length != 3) return;

      final values = parts.map((p) => double.tryParse(p) ?? 0.0).toList();
      _strengthSamples.add(values);
    });
  }

  static final BleLink instance = BleLink._();

  static const String deviceNamePrefix = 'BloomRehab';
  static const String serviceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const String rxCharUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e'; // we write here
  static const String txCharUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e'; // we notify from here

  BluetoothDevice? device;
  BluetoothCharacteristic? _rxChar;
  BluetoothCharacteristic? _txChar;
  StreamSubscription? _notifySub;

  final StreamController<String> _lines = StreamController<String>.broadcast();
  Stream<String> get lines => _lines.stream;

  final StreamController<bool> _connectionState = StreamController<bool>.broadcast();
  Stream<bool> get connectionState => _connectionState.stream;

  /// Live [weight1, weight2, weight3] samples while a Strength Test
  /// (Isometric/Elastic) is running. One event per "SD,..." line.
  final StreamController<List<double>> _strengthSamples = StreamController<List<double>>.broadcast();
  Stream<List<double>> get strengthSamples => _strengthSamples.stream;

  // Z-axis load-cell calibration progress: [step, LC1, LC2, LC3]
  final StreamController<List<double>> _calibrationSamples =
      StreamController<List<double>>.broadcast();
  Stream<List<double>> get calibrationSamples => _calibrationSamples.stream;

  // Live [x, y, z] position in cm while Free Mode is running.
  // These values are relative to Home and are sent as:
  // FREE_POS,x,y,z
  final StreamController<List<double>> _freePositions =
      StreamController<List<double>>.broadcast();
  Stream<List<double>> get freePositions => _freePositions.stream;

  final StreamController<double> _ankleForce =
      StreamController<double>.broadcast();
  Stream<double> get ankleForce => _ankleForce.stream;

  bool _freeModeActive = false;

  /// True when Free Mode was successfully started through this BleLink.
  /// The Trajectory screen uses this to stop Free Mode only when necessary.
  bool get isFreeModeActive => _freeModeActive;

  bool get isConnected => device != null;
  String get deviceName => device?.platformName ?? '';

  // ============================================================
  // PERMISSIONS + SCAN + CONNECT
  // ============================================================

  Future<void> ensureReady() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    if (statuses.values.any((s) => !s.isGranted)) {
      throw Exception('Bluetooth/Location permissions denied. Enable them in app settings.');
    }

    if (await FlutterBluePlus.adapterState.first != BluetoothAdapterState.on) {
      throw Exception('Bluetooth is turned off on this phone.');
    }
  }

  Future<void> startScan() async {
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 12));
  }

  Stream<List<ScanResult>> get scanResults => FlutterBluePlus.scanResults;
  Stream<bool> get isScanning => FlutterBluePlus.isScanning;

  Future<void> stopScan() => FlutterBluePlus.stopScan();

  Future<void> connectTo(BluetoothDevice d) async {
    await stopScan();
    device = d;

    await d.connect(timeout: const Duration(seconds: 12));

    try {
      final mtu = await d.requestMtu(517);
      print('Negotiated MTU: $mtu');
    } catch (e) {
      print('MTU negotiation failed: $e — falling back to default 23');
    }

    final services = await d.discoverServices();
    final svc = services.firstWhere(
      (s) => s.uuid.toString().toLowerCase() == serviceUuid,
      orElse: () => throw Exception('BLE service not found on device.'),
    );

    for (final c in svc.characteristics) {
      final u = c.uuid.toString().toLowerCase();
      if (u == rxCharUuid) _rxChar = c;
      if (u == txCharUuid) _txChar = c;
    }

    if (_rxChar == null || _txChar == null) {
      throw Exception('Required characteristics not found on device.');
    }

    await _txChar!.setNotifyValue(true);
    await _notifySub?.cancel();
    // BLE notifications can contain more than one protocol line.
    // Split them so messages such as CALIBRATION_DONE are matched correctly.
    _notifySub = _txChar!.lastValueStream.listen((value) {
      final text = String.fromCharCodes(value);

      for (final line in text.split(RegExp(r'[\r\n]+'))) {
        final trimmed = line.trim();
        if (trimmed.isNotEmpty) {
          _lines.add(trimmed);
        }
      }
    });

    _connectionState.add(true);
  }

  Future<void> disconnect() async {
    await _notifySub?.cancel();
    _notifySub = null;
    await device?.disconnect();
    device = null;
    _rxChar = null;
    _txChar = null;
    _freeModeActive = false;
    calibration.value = null;
    homeSet = false;
    _connectionState.add(false);
  }

  // ============================================================
  // LOW-LEVEL SEND / WAIT
  // ============================================================

  /// Test seam: when set, commands go here instead of over BLE. Feed the
  /// robot's replies back with [debugReceive].
  @visibleForTesting
  Future<void> Function(String command)? sendOverride;

  @visibleForTesting
  void debugReceive(String line) => _lines.add(line);

  Future<void> send(String command) async {
    final override = sendOverride;
    if (override != null) return override(command);
    if (_rxChar == null) throw Exception('Not connected to device.');
    await _rxChar!.write(command.codeUnits, withoutResponse: false);
  }

  Future<String> sendAndWait(
    String command,
    bool Function(String line) accept, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final completer = Completer<String>();
    late final StreamSubscription sub;

    sub = lines.listen((line) {
      if (accept(line) && !completer.isCompleted) {
        completer.complete(line);
      }
    });

    await send(command);

    try {
      return await completer.future.timeout(timeout);
    } finally {
      await sub.cancel();
    }
  }

  Future<void> ping() async {
    await sendAndWait('PING', (l) => l == 'OK');
  }

  // ============================================================
  // RECORDING
  // ============================================================

  Future<void> startRecording({
    List<double> directionalThresholds = const [1.5, 1.5, 1.5, 1.5, 1.5, 1.5],
    double speedFactor = 1.0,
  }) async {
    _validateSixThresholds(directionalThresholds, 'Recording');
    _validateSpeed(speedFactor);
    final config = 'RECORD_CONFIG,' +
        directionalThresholds.map((v) => v.toStringAsFixed(2)).join(',') +
        ',${speedFactor.toStringAsFixed(2)}';
    final configured = await sendAndWait(
      config,
      (l) => l == 'RECORD_CONFIG_OK' || l.startsWith('ERR:'),
    );
    if (configured.startsWith('ERR:')) {
      throw Exception('ESP rejected recording configuration: $configured');
    }
    final started = await sendAndWait(
      'RECORD',
      (l) => l == 'RECORDING_STARTED' || l.startsWith('ERR:'),
    );
    if (started.startsWith('ERR:')) {
      throw Exception('ESP rejected recording start: $started');
    }
  }

  void _validateSixThresholds(List<double> values, String label) {
    if (values.length != 6 || values.any((v) => !v.isFinite || v <= 0)) {
      throw ArgumentError('$label requires six positive directional thresholds.');
    }
  }

  void _validateSpeed(double speedFactor) {
    if (!speedFactor.isFinite || speedFactor < 0.5 || speedFactor > 2.0) {
      throw ArgumentError('Speed factor must be between 0.5 and 2.0.');
    }
  }

  Future<void> updateGlobalSpeed(double speedFactor) async {
    _validateSpeed(speedFactor);
    final line = await sendAndWait(
      'SPEED,${speedFactor.toStringAsFixed(2)}',
      (l) => l == 'SPEED_OK' || l.startsWith('ERR:'),
    );
    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected speed update: $line');
    }
  }

  /// Stops recording on the ESP. Returns the sample count it reports
  /// (0 if nothing was recorded).
  Future<int> stopRecording() async {
    final line = await sendAndWait(
      'STOP',
      (l) => l.startsWith('RECORD_STOPPED') || l == 'STOPPED',
    );
    if (line == 'STOPPED') return 0;
    return int.tryParse(line.split(',')[1]) ?? 0;
  }

  /// Downloads the just-recorded samples from the ESP (after stopRecording),
  /// using the ACK'd flow-control protocol:
  ///
  ///   ESP  -> D,<seq>,<sample1>;<sample2>;...   (packet, then waits)
  ///   Phone-> ACK,<seq>
  ///   ESP  -> D,<seq+1>,...                     (only after ACK)
  ///   ...
  ///   ESP  -> DATA_END,<total>
  ///
  /// A duplicate/stale packet (the ESP resending after an ACK it never
  /// received) is re-ACKed but not re-appended, so a lost ACK can never
  /// desync the transfer or double-count samples. If the ESP gives up
  /// after its own retries it sends ERR:TRANSFER_TIMEOUT, which fails
  /// this call immediately rather than waiting out the full timeout.
  Future<List<MotionSample>> fetchRecordedData({
    void Function(int received, int? total)? onProgress,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final samples = <MotionSample>[];
    int? expectedCount;
    int expectedSeq = 0;
    final completer = Completer<void>();

    late final StreamSubscription sub;
    sub = lines.listen((line) {
      if (line.startsWith('DATA_END')) {
        final parts = line.split(',');
        expectedCount = parts.length > 1 ? int.tryParse(parts[1]) : samples.length;
        if (!completer.isCompleted) completer.complete();
        return;
      }

      if (line.startsWith('ERR:')) {
        if (!completer.isCompleted) {
          completer.completeError(Exception('ESP reported an error during transfer: $line'));
        }
        return;
      }

      if (!line.startsWith('D,')) return;

      // "D,<seq>,<batch>"
      final body = line.substring(2);
      final seqEnd = body.indexOf(',');
      if (seqEnd < 0) return; // malformed packet, drop it

      final seq = int.tryParse(body.substring(0, seqEnd));
      final batch = body.substring(seqEnd + 1);
      if (seq == null) return;

      if (seq != expectedSeq) {
        // Stale resend of the packet we already ACKed and consumed
        // (our ACK must have been lost) - re-ACK it so the ESP can
        // move on, but don't append these samples again.
        if (seq == expectedSeq - 1) {
          unawaited(send('ACK,$seq'));
        }
        return;
      }

      for (final chunk in batch.split(';')) {
        if (chunk.isEmpty) continue;
        samples.add(MotionSample.decode(chunk));
      }
      onProgress?.call(samples.length, expectedCount);

      expectedSeq++;
      unawaited(send('ACK,$seq'));
    });

    await send('GETDATA');

    try {
      await completer.future.timeout(timeout);
    } finally {
      await sub.cancel();
    }

    if (expectedCount != null && samples.length != expectedCount) {
      throw Exception('Data transfer incomplete (${samples.length}/$expectedCount).');
    }

    return samples;
  }

  Future<void> clearRecordedOnEsp() async {
    await sendAndWait('CLEARRECORD', (l) => l == 'CLEARED_RECORD');
  }

  // ============================================================
  // UPLOAD (phone -> ESP) FOR PLAYBACK
  // ============================================================

  Future<void> uploadMotion(
    List<MotionSample> samples, {
    void Function(int sent, int total)? onProgress,
  }) async {
    final beginLine = await sendAndWait(
      'UPLOAD_BEGIN,${samples.length}',
      (l) => l == 'UPLOAD_READY' || l.startsWith('ERR:'),
    );
    if (beginLine.startsWith('ERR:')) {
      throw Exception('ESP rejected upload: $beginLine');
    }

    const batchSize = 4;
    for (int i = 0; i < samples.length; i += batchSize) {
      final end = (i + batchSize < samples.length) ? i + batchSize : samples.length;
      final batch = samples.sublist(i, end).map((s) => s.encode()).join(';');
      await send('U,$batch');
      onProgress?.call(end, samples.length);
      // small gap so slower BLE stacks don't drop writes under load
      await Future.delayed(const Duration(milliseconds: 10));
    }

    final endLine = await sendAndWait(
      'UPLOAD_END',
      (l) => l.startsWith('UPLOAD_OK') || l.startsWith('ERR:'),
    );
    if (endLine.startsWith('ERR:')) {
      throw Exception('Upload verification failed: $endLine');
    }
  }

  Future<void> playUploaded({
    required PlaybackMode mode,
    required double thresholdKg,
    List<double>? directionalThresholds,
    double speedFactor = 1.0,
    required int sets,
    required int reps,
    required int restSeconds,
  }) async {
    _validateSpeed(speedFactor);
    if (sets < 1 || reps < 1 || restSeconds < 0) {
      throw ArgumentError('Invalid playback sets/repetitions/rest settings.');
    }

    String params;
    if (mode == PlaybackMode.passive) {
      // ESP32 PASSIVE parser: MODE,SPEED,SETS,REPS,REST.
      params = '${mode.wire},${speedFactor.toStringAsFixed(2)},$sets,$reps,$restSeconds';
    } else {
      final values = directionalThresholds ?? List<double>.filled(6, thresholdKg);
      _validateSixThresholds(values, 'Playback');
      params = '${mode.wire},' +
          values.map((v) => v.toStringAsFixed(2)).join(',') +
          ',${speedFactor.toStringAsFixed(2)},$sets,$reps,$restSeconds';
    }

    final line = await sendAndWait(
      'PLAYUPLOADED:$params',
      (l) => l == 'PLAYBACK_STARTED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 15),
    );
    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected playback: $line');
    }
  }

  Future<void> stopPlayback() async {
    // STOP is a real device handshake. The ESP waits for the Mega to
    // acknowledge STOPPED before replying to the phone.
    final line = await sendAndWait(
      'STOP',
      (l) => l == 'STOPPED' || l.startsWith('RECORD_STOPPED') || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 10),
    );

    if (line.startsWith('ERR:')) {
      throw Exception('ESP/Mega rejected playback stop: $line');
    }
  }

    // ============================================================
  // FREE MODE
  // ============================================================

  Future<void> startFreeMode({
    required double m1ForwardKg,
    required double m1BackwardKg,
    required double m2ForwardKg,
    required double m2BackwardKg,
    required double m3ForwardKg,
    required double m3BackwardKg,
    bool restricted = false,
    double xLimitCm = 0,
    double yLimitCm = 0,
    double zLimitCm = 0,
  }) async {
    // ESP32 protocol:
    // FREE,M1_FWD,M1_BWD,M2_FWD,M2_BWD,M3_FWD,M3_BWD,MODE,X,Y,Z
    // Forward thresholds are positive magnitudes for negative force;
    // backward thresholds are positive magnitudes for positive force.
    final thresholds = [
      m1ForwardKg,
      m1BackwardKg,
      m2ForwardKg,
      m2BackwardKg,
      m3ForwardKg,
      m3BackwardKg,
    ];
    if (thresholds.any((value) => !value.isFinite || value <= 0)) {
      throw ArgumentError('All six Free Mode thresholds must be greater than 0 kg.');
    }

    if (restricted &&
        (!xLimitCm.isFinite || !yLimitCm.isFinite || !zLimitCm.isFinite ||
            xLimitCm <= 0 || yLimitCm <= 0 || zLimitCm <= 0)) {
      throw ArgumentError('Restricted Free Mode requires positive X, Y and Z limits.');
    }

    final mode = restricted ? 'RESTRICTED' : 'INDEPENDENT';
    final command = 'FREE,'
        '${m1ForwardKg.toStringAsFixed(2)},'
        '${m1BackwardKg.toStringAsFixed(2)},'
        '${m2ForwardKg.toStringAsFixed(2)},'
        '${m2BackwardKg.toStringAsFixed(2)},'
        '${m3ForwardKg.toStringAsFixed(2)},'
        '${m3BackwardKg.toStringAsFixed(2)},'
        '$mode,'
        '${xLimitCm.toStringAsFixed(2)},'
        '${yLimitCm.toStringAsFixed(2)},'
        '${zLimitCm.toStringAsFixed(2)}';

    final line = await sendAndWait(
      command,
      (l) => l == 'FREE_STARTED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 15),
    );

    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected Free Mode: $line');
    }

    _freeModeActive = true;
  }


  /// Play in Motion (path-constrained free mode).
  /// ESP32 protocol: MFREE_BEGIN,<M1F>,<M1B>,<M2F>,<M2B>,<M3F>,<M3B>,<speed>
  /// then MFREE_POINT,x,y,z for each point and MFREE_END.
  Future<void> startMotionFreeMode({
    required List<double> directionalThresholds,
    double speedFactor = 2.0,
    required List<MotionSample> samples,
  }) {
    return startMotionFreeModeXyz(
      directionalThresholds: directionalThresholds,
      speedFactor: speedFactor,
      pointsCm: samples.map((s) => motorStepsToXyzCm(s.p1, s.p2, s.p3)).toList(),
    );
  }

  /// Play in Motion with a path already in XYZ cm (for example a saved
  /// trajectory). Sends exactly the same MFREE_BEGIN / MFREE_POINT /
  /// MFREE_END sequence as [startMotionFreeMode].
  Future<void> startMotionFreeModeXyz({
    required List<double> directionalThresholds,
    double speedFactor = 2.0,
    required List<List<double>> pointsCm,
  }) async {
    final samples = pointsCm;
    if (samples.length < 2 || samples.length > 150) {
      throw Exception('Motion path must contain 2 to 150 points');
    }
    if (directionalThresholds.length != 6 ||
        directionalThresholds.any((v) => !v.isFinite || v <= 0 || v > 50)) {
      throw ArgumentError('Play in Motion needs six thresholds between 0 and 50 kg.');
    }
    _validateMotionFreeSpeed(speedFactor);

    final begin = await sendAndWait(
      'MFREE_BEGIN,' +
          directionalThresholds.map((v) => v.toStringAsFixed(2)).join(',') +
          ',${speedFactor.toStringAsFixed(2)}',
      (l) => l == 'MFREE_UPLOAD_READY' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );
    if (begin.startsWith('ERR:')) throw Exception('ESP rejected motion path: $begin');

    for (final xyz in samples) {
      await send('MFREE_POINT,'
          '${xyz[0].toStringAsFixed(3)},'
          '${xyz[1].toStringAsFixed(3)},'
          '${xyz[2].toStringAsFixed(3)}');
      await Future.delayed(const Duration(milliseconds: 8));
    }

    final end = await sendAndWait(
      'MFREE_END',
      (l) => l == 'MFREE_STARTED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 10),
    );
    if (end.startsWith('ERR:')) throw Exception('Motion path start failed: $end');
    _freeModeActive = true;
  }

  // ============================================================
  // ASSISTED GAME MODE (under Free Mode)
  // AGAME_BEGIN,<M1F>,<M1B>,<M2F>,<M2B>,<M3F>,<M3B>,<assist%>,<speed>,<follow>
  // AGAME_POINT,x,y,z (cm) ... AGAME_END. Point 1 is the start position,
  // the rest are targets. The Mega runs the force-trigger state machine
  // and reports AGAME_STATE / AGAME_ASSIST_DONE / AGAME_TARGET_REACHED /
  // AGAME_DONE lines (listen to [lines]).
  // ============================================================
  Future<void> startAssistedGame({
    required List<double> directionalThresholds,
    required List<List<double>> pointsCm,
    double assistPercent = 20,
    double speedFactor = 1.0,
    bool followBetweenAssists = true,
  }) async {
    if (pointsCm.length < 2 || pointsCm.length > 20) {
      throw ArgumentError('Assisted Game needs 2 to 20 points (start + targets).');
    }
    if (directionalThresholds.length != 6 ||
        directionalThresholds.any((v) => !v.isFinite || v <= 0 || v > 50)) {
      throw ArgumentError('Assisted Game needs six thresholds between 0 and 50 kg.');
    }
    if (!assistPercent.isFinite || assistPercent < 1 || assistPercent > 100) {
      throw ArgumentError('Assistance per trigger must be 1 to 100 %.');
    }
    if (!speedFactor.isFinite || speedFactor < 0.5 || speedFactor > 2.0) {
      throw ArgumentError('Assist speed must be between 0.5 and 2.0.');
    }

    final begin = await sendAndWait(
      'AGAME_BEGIN,' +
          directionalThresholds.map((v) => v.toStringAsFixed(2)).join(',') +
          ',${assistPercent.toStringAsFixed(1)}'
              ',${speedFactor.toStringAsFixed(2)}'
              ',${followBetweenAssists ? 1 : 0}',
      (l) => l == 'AGAME_READY' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );
    if (begin.startsWith('ERR:')) throw Exception('Assisted Game rejected: $begin');

    for (var i = 0; i < pointsCm.length; i++) {
      final p = pointsCm[i];
      final ok = await sendAndWait(
        'AGAME_POINT,${p[0].toStringAsFixed(2)},${p[1].toStringAsFixed(2)},${p[2].toStringAsFixed(2)}',
        (l) => l.startsWith('AGAME_POINT_OK') || l.startsWith('ERR:'),
        timeout: const Duration(seconds: 5),
      );
      if (ok.startsWith('ERR:')) {
        throw Exception('Point ${i + 1} (${p.map((v) => v.toStringAsFixed(1)).join(', ')}) rejected: $ok');
      }
    }

    final end = await sendAndWait(
      'AGAME_END',
      (l) => l == 'AGAME_STARTED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );
    if (end.startsWith('ERR:')) throw Exception('Assisted Game start failed: $end');
    _freeModeActive = true;
  }

  /// Sends a new live target (for a game later). The robot assists from
  /// where it is now toward this point.
  Future<void> setAssistedGameTarget(List<double> xyzCm) async {
    final line = await sendAndWait(
      'AGAME_TARGET,${xyzCm[0].toStringAsFixed(2)},${xyzCm[1].toStringAsFixed(2)},${xyzCm[2].toStringAsFixed(2)}',
      (l) => l == 'AGAME_TARGET_OK' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 5),
    );
    if (line.startsWith('ERR:')) throw Exception('Target rejected: $line');
  }

  Future<void> stopAssistedGame() async {
    final line = await sendAndWait(
      'AGAME_STOP',
      (l) => l == 'AGAME_STOPPED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );
    if (line.startsWith('ERR:')) throw Exception('Assisted Game stop failed: $line');
    _freeModeActive = false;
  }

  /// Converts recorded motor positions (steps) to Cartesian XYZ in cm.
  /// Mirrors getFreeXYZ() on the Mega, which MFREE_POINT expects as input.
  static List<double> motorStepsToXyzCm(int p1, int p2, int p3) {
    const linkLengthCm = 30.0;
    const m1StepsPerCm = 1000.0 / 25;
    const m2StepsPerDeg = 2000.0 / 90.0;
    const m3StepsPerDeg = 8000.0 / 90.0;
    final thetaV = (p2 / m2StepsPerDeg) * math.pi / 180.0;
    final thetaP = (-p3 / m3StepsPerDeg) * math.pi / 180.0;
    final radialExtension = -p1 / m1StepsPerCm;
    final r = radialExtension + linkLengthCm * math.cos(thetaV);
    return [
      r * math.cos(thetaP),
      r * math.sin(thetaP),
      linkLengthCm * math.sin(thetaV),
    ];
  }

  void _validateMotionFreeSpeed(double speedFactor) {
    if (!speedFactor.isFinite || speedFactor < 0.5 || speedFactor > 20.0) {
      throw ArgumentError('Play in Motion speed must be between 0.5 and 20.');
    }
  }

  /// Changes the Play in Motion speed while it is running.
  /// The ESP forwards MFREE_SPEED to the Mega and sends no reply to the phone.
  Future<void> updateMotionFreeSpeed(double speedFactor) async {
    _validateMotionFreeSpeed(speedFactor);
    await send('MFREE_SPEED,${speedFactor.toStringAsFixed(2)}');
  }

  Future<void> stopMotionFreeMode() async {
    final line = await sendAndWait(
      'MFREE_STOP',
      (l) => l == 'MFREE_STOPPED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );
    if (line.startsWith('ERR:')) throw Exception('ESP rejected motion-free stop: $line');
    _freeModeActive = false;
  }
  Future<void> stopFreeMode() async {
    final line = await sendAndWait(
      'FREE_STOP',
      (l) => l == 'FREE_STOPPED' || l == 'STOPPED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );

    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected Free Mode stop: $line');
    }

    _freeModeActive = false;
  }

  // ============================================================
  // STRENGTH TEST (ISOMETRIC / ELASTIC)
  // Motors stay static on the ESP/Mega side - this only starts/stops
  // the raw load-cell stream. Listen to [strengthSamples] for data.
  // ============================================================

  Future<void> startStrengthTest() async {
    final line = await sendAndWait(
      'STRENGTH_START',
      (l) => l == 'STRENGTH_STARTED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );

    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected Strength Test: $line');
    }
  }

  // ============================================================
  // ROBOT CALIBRATION
  //
  // Gravity LUT (one per attachment, saved on the tablet):
  //   LUT_START                -> TARE_PENDING, TARE_DONE, GRAVITY_CAL_STARTED,
  //                               LUT_PROGRESS,<n>,<total>..., GRAVITY_CAL_COMPLETE
  //   LUT_INFO                 -> LUT_INFO,<valid>,<size>,<step>,<limit>,<patientCal>
  //   LUT_GET,<start>,<count>  -> LUT_ROWS,<start>,<count>,<lc1>,<lc2>,<lc3>,...
  //   LUT_LOAD_BEGIN           -> TARE_PENDING, TARE_DONE, LUT_LOAD_READY
  //   LUT_ROWS,<start>,<count>,<values>  -> LUT_ROWS_OK,<start>,<count>
  //   LUT_LOAD_END             -> LUT_LOADED
  // Patient reference (robot at the limb's start position, Z level):
  //   PATIENT_CALIBRATE        -> PATIENT_CAL_PENDING, PATIENT_CAL_PROGRESS,<n>,<total>...,
  //                               PATIENT_CALIBRATION_DONE
  // Positioning (absolute XYZ cm, HOME = 30,0,0):
  //   MOVE_HOME | MOVE_XYZ,x,y,z -> MOVE_STARTED, MOVE_DONE ;  MOVE_STOP -> MOVE_STOPPED
  // Any step can answer ERR:<code> instead.
  // ============================================================

  /// Rows per LUT_GET / LUT_ROWS line. Must not exceed the firmware's
  /// LUT_TRANSFER_MAX_ROWS (5).
  static const int lutRowsPerPacket = 5;
  static const int _transferRetries = 3;

  /// Calibration done in this connection. Cleared on disconnect, because a
  /// power cycle of the robot loses it.
  final ValueNotifier<RobotCalibrationStatus?> calibration = ValueNotifier(null);

  Future<RobotLutInfo> readLutInfo() async {
    final line = await _request(
      'LUT_INFO',
      (l) => l.startsWith('LUT_INFO,'),
      timeout: const Duration(seconds: 5),
    );
    final info = RobotLutInfo.parse(line);
    if (info == null) throw RobotCommandException('ERR:BAD_LUT_INFO');
    return info;
  }

  /// Records a new gravity LUT live: the ESP tares at HOME, the Mega sweeps
  /// the linkage and the ESP captures [GravityLut.defaultSize] rows.
  Future<void> startGravityLutCalibration({
    void Function(int captured, int total)? onProgress,
    void Function(String status)? onStatus,
    Duration timeout = const Duration(minutes: 12),
  }) async {
    await _runStreamed(
      'LUT_START',
      done: (l) => l == 'GRAVITY_CAL_COMPLETE',
      timeout: timeout,
      onLine: (line) {
        if (line == 'TARE_PENDING' || line == 'TARE_DONE' || line == 'GRAVITY_CAL_STARTED') {
          onStatus?.call(line);
        } else if (line.startsWith('LUT_PROGRESS,')) {
          final p = line.split(',');
          if (p.length >= 3) {
            onProgress?.call(int.tryParse(p[1]) ?? 0, int.tryParse(p[2]) ?? GravityLut.defaultSize);
          }
        }
      },
    );
  }

  /// Reads the LUT now held by the robot, [lutRowsPerPacket] rows at a time.
  Future<List<List<double>>> downloadGravityLut({
    required int size,
    void Function(int received, int total)? onProgress,
  }) async {
    final rows = <List<double>>[];
    for (var start = 0; start < size; start += lutRowsPerPacket) {
      final count = math.min(lutRowsPerPacket, size - start);
      final line = await _withRetry(() => _request(
            'LUT_GET,$start,$count',
            (l) => l.startsWith('LUT_ROWS,$start,$count,'),
            timeout: const Duration(seconds: 4),
          ));
      rows.addAll(_parseLutRows(line, start: start, count: count));
      onProgress?.call(rows.length, size);
    }
    return rows;
  }

  /// Sends a saved LUT back to the robot. The ESP first tares the load
  /// cells at HOME, so the attachment must be empty and still.
  Future<void> uploadGravityLut(
    List<List<double>> rows, {
    void Function(int sent, int total)? onProgress,
    void Function(String status)? onStatus,
  }) async {
    final error = GravityLut.validateRows(rows, expectedSize: rows.length);
    if (error != null || rows.isEmpty) throw ArgumentError('Invalid gravity LUT: ${error ?? 'empty'}');

    await _runStreamed(
      'LUT_LOAD_BEGIN',
      done: (l) => l == 'LUT_LOAD_READY',
      timeout: const Duration(seconds: 20),
      onLine: (line) {
        if (line == 'TARE_PENDING' || line == 'TARE_DONE') onStatus?.call(line);
      },
    );

    for (var start = 0; start < rows.length; start += lutRowsPerPacket) {
      final count = math.min(lutRowsPerPacket, rows.length - start);
      final values = rows
          .sublist(start, start + count)
          .expand((r) => r)
          .map((v) => v.toStringAsFixed(4))
          .join(',');
      await _withRetry(() => _request(
            'LUT_ROWS,$start,$count,$values',
            (l) => l == 'LUT_ROWS_OK,$start,$count',
            timeout: const Duration(seconds: 4),
          ));
      onProgress?.call(start + count, rows.length);
    }

    await _request('LUT_LOAD_END', (l) => l == 'LUT_LOADED', timeout: const Duration(seconds: 5));
  }

  /// Records the patient's limb weight with the robot level at the limb's
  /// start position. The patient must stay relaxed and still.
  Future<void> startPatientCalibration({
    void Function(int captured, int total)? onProgress,
    void Function(String status)? onStatus,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    await _runStreamed(
      'PATIENT_CALIBRATE',
      done: (l) => l == 'PATIENT_CALIBRATION_DONE',
      timeout: timeout,
      onLine: (line) {
        if (line == 'PATIENT_CAL_PENDING') {
          onStatus?.call(line);
        } else if (line.startsWith('PATIENT_CAL_PROGRESS,')) {
          final p = line.split(',');
          if (p.length >= 3) onProgress?.call(int.tryParse(p[1]) ?? 0, int.tryParse(p[2]) ?? 20);
        }
      },
    );
  }

  /// Drives the robot back to the HOME pose (motor steps 0, 0, 0).
  Future<void> moveHome({Duration timeout = const Duration(seconds: 120)}) =>
      _move('MOVE_HOME', timeout);

  /// Drives the robot to an absolute XYZ position in cm (HOME = 30, 0, 0).
  Future<void> moveTo(RobotPosition p, {Duration timeout = const Duration(seconds: 120)}) => _move(
        'MOVE_XYZ,${p.x.toStringAsFixed(2)},${p.y.toStringAsFixed(2)},${p.z.toStringAsFixed(2)}',
        timeout,
      );

  /// Stops a MOVE_HOME / MOVE_XYZ in progress. Safe to call at any time.
  Future<void> stopMove() async {
    if (_rxChar == null) return;
    try {
      await send('MOVE_STOP');
    } catch (e) {
      debugPrint('BleLink: MOVE_STOP failed: $e');
    }
  }

  Future<void> _move(String command, Duration timeout) async {
    try {
      final line = await _request(command, (l) => l == 'MOVE_DONE' || l == 'MOVE_STOPPED', timeout: timeout);
      if (line == 'MOVE_STOPPED') throw RobotCommandException('ERR:MOVE_STOPPED');
    } on TimeoutException {
      await stopMove();
      rethrow;
    }
  }

  /// Sends [command] and returns the first line that [accept]s, or throws a
  /// [RobotCommandException] when the robot answers ERR:...
  Future<String> _request(
    String command,
    bool Function(String line) accept, {
    required Duration timeout,
  }) async {
    final line = await sendAndWait(command, (l) => accept(l) || l.startsWith('ERR:'), timeout: timeout);
    if (line.startsWith('ERR:')) throw RobotCommandException(line);
    return line;
  }

  /// Sends [command], passes every line to [onLine] until [done] matches,
  /// and throws on ERR:... or timeout.
  Future<void> _runStreamed(
    String command, {
    required bool Function(String line) done,
    required Duration timeout,
    void Function(String line)? onLine,
  }) async {
    final completer = Completer<String>();
    final subscription = lines.listen((line) {
      if (completer.isCompleted) return;
      if (done(line) || line.startsWith('ERR:')) {
        completer.complete(line);
      } else {
        onLine?.call(line);
      }
    });
    try {
      await send(command);
      final result = await completer.future.timeout(timeout);
      if (result.startsWith('ERR:')) throw RobotCommandException(result);
    } finally {
      await subscription.cancel();
    }
  }

  Future<T> _withRetry<T>(Future<T> Function() action) async {
    for (var attempt = 1;; attempt++) {
      try {
        return await action();
      } on TimeoutException {
        if (attempt >= _transferRetries) rethrow;
      }
    }
  }

  static List<List<double>> _parseLutRows(String line, {required int start, required int count}) {
    final p = line.split(',');
    // LUT_ROWS, start, count, then count * 3 values.
    if (p.length != 3 + count * 3) throw RobotCommandException('ERR:LUT_ROWS_FORMAT');
    final values = p.skip(3).map((v) => double.tryParse(v.trim())).toList();
    if (values.any((v) => v == null || !v.isFinite)) throw RobotCommandException('ERR:LUT_ROWS_FORMAT');
    return [
      for (var r = 0; r < count; r++) [values[r * 3]!, values[r * 3 + 1]!, values[r * 3 + 2]!],
    ];
  }

  Future<void> stopStrengthTest() async {
    final line = await sendAndWait(
      'STRENGTH_STOP',
      (l) => l == 'STRENGTH_STOPPED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );

    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected Strength Test stop: $line');
    }
  }

  // ============================================================
  // ANKLE MOMENT MODE
  // Phone -> ESP -> Mega
  // One repetition: Home -> +Angle -> Home -> -Angle -> Home
  // ============================================================

  Future<void> startAnkleMoment({
    required double frontDegrees,
    required double backDegrees,
    required String mode,
    required double thresholdKg,
    required int sets,
    required int reps,
    required int restSeconds,
  }) async {
    final line = await sendAndWait(
      'ANKLE_START,${frontDegrees.toStringAsFixed(2)},'
      '${backDegrees.toStringAsFixed(2)},$mode,'
      '${thresholdKg.toStringAsFixed(3)},$sets,$reps,$restSeconds',
      (l) => l == 'ANKLE_STARTED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );
    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected Ankle Moment start: $line');
    }
  }

  Future<void> startAnkleFreeMode({required double thresholdKg}) async {
    final line = await sendAndWait(
      'ANKLE_FREE,${thresholdKg.toStringAsFixed(3)}',
      (l) => l == 'ANKLE_STARTED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );
    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected Ankle Free start: $line');
    }
  }

  Future<void> stopAnkleMoment() async {
    final line = await sendAndWait(
      'ANKLE_STOP',
      (l) => l == 'ANKLE_STOPPED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );
    if (line.startsWith('ERR:')) {
      throw Exception('ESP rejected Ankle stop: $line');
    }
  }

  // ============================================================
  // TRAJECTORY MODE
  // Phone -> ESP -> Mega
  // The Mega performs the XYZ kinematics and synchronized motion.
  // Each point is sent individually so BLE packet size is not a
  // limitation. The Mega queues up to 150 points and executes them
  // in the exact order received.
  // ============================================================

  /// True once HOME has been set in this connection. The robot then knows
  /// where it is, so later steps use MOVE_HOME instead of setting HOME again.
  bool homeSet = false;

  /// Sets the robot's current pose as HOME (no motion). Only valid when the
  /// robot is physically at HOME.
  Future<void> home({Duration timeout = const Duration(seconds: 70)}) async {
    final line = await sendAndWait(
      'HOME',
      (l) => l == 'OK' || l.startsWith('ERR:'),
      timeout: timeout,
    );
    if (line.startsWith('ERR:')) throw RobotCommandException(line);
    homeSet = true;
  }

  Future<void> startTrajectory(
    List<List<double>> points, {
    String mode = 'PASSIVE',
    double thresholdKg = 1.0,
    List<double>? directionalThresholds,
    double speedFactor = 1.0,
    int sets = 1,
    int reps = 1,
    int restSeconds = 0,
    void Function(int sent, int total)? onPointSent,
  }) async {
    if (points.isEmpty) throw Exception('Trajectory must contain at least one point.');
    if (points.length > 150) throw Exception('Maximum 150 trajectory points.');
    final normalizedMode = mode.trim().toUpperCase();
    if (!['PASSIVE', 'ASSISTIVE', 'RESISTIVE', 'TRIGGERED'].contains(normalizedMode)) {
      throw Exception('Invalid trajectory control mode.');
    }
    if (sets < 1 || reps < 1 || restSeconds < 0) {
      throw Exception('Invalid trajectory sets/repetitions/rest settings.');
    }
    _validateSpeed(speedFactor);
    final values = directionalThresholds ?? List<double>.filled(6, thresholdKg);
    if (normalizedMode != 'PASSIVE') _validateSixThresholds(values, 'Trajectory');

    // Correct firmware handshake: begin, await READY, send each point and
    // await its ACK, configure and await Mega ACK, then run.
    final begin = await sendAndWait(
      'TRAJ_BEGIN',
      (l) => l == 'TRAJ_READY' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 10),
    );
    if (begin.startsWith('ERR:')) throw Exception('Trajectory begin failed: $begin');

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      if (p.length != 3 || p.any((v) => !v.isFinite)) {
        throw Exception('Invalid trajectory point ${i + 1}.');
      }
      final line = await sendAndWait(
        'TRAJ_POINT,${p[0].toStringAsFixed(3)},${p[1].toStringAsFixed(3)},${p[2].toStringAsFixed(3)}',
        (l) => l == 'TRAJ_POINT_OK' || l.startsWith('ERR:'),
        timeout: const Duration(seconds: 10),
      );
      if (line.startsWith('ERR:')) throw Exception('Trajectory point ${i + 1} rejected: $line');
      onPointSent?.call(i + 1, points.length);
    }

    final thresholdValues = normalizedMode == 'PASSIVE' ? List<double>.filled(6, 1.0) : values;
    final config = 'TRAJ_CONFIG,$normalizedMode,' +
        thresholdValues.map((v) => v.toStringAsFixed(2)).join(',') +
        ',${speedFactor.toStringAsFixed(2)},$sets,$reps,$restSeconds';
    final configured = await sendAndWait(
      config,
      (l) => l == 'TRAJ_CONFIG_OK' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 15),
    );
    if (configured.startsWith('ERR:')) throw Exception('Trajectory configuration failed: $configured');

    final run = await sendAndWait(
      'TRAJ_RUN',
      (l) => l == 'TRAJ_STARTED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 15),
    );
    if (run.startsWith('ERR:')) throw Exception('Trajectory run failed: $run');
  }

  Future<void> stopTrajectory() async {
    final line = await sendAndWait(
      'TRAJ_STOP',
      (l) => l == 'TRAJ_STOPPED' || l.startsWith('ERR:'),
      timeout: const Duration(seconds: 8),
    );

    if (line.startsWith('ERR:')) {
      throw Exception('ESP/Mega rejected trajectory stop: $line');
    }
  }

}

/// An ERR:... reply from the robot, with a message a therapist can act on.
class RobotCommandException implements Exception {
  RobotCommandException(this.code);

  /// The raw reply, e.g. ERR:NOT_AT_HOME.
  final String code;

  String get message => switch (code) {
        'ERR:BUSY' || 'ERR:MOVE_BUSY' || 'ERR:MEGA_BUSY' =>
          'The robot is busy with another mode. Stop it and try again.',
        'ERR:NOT_AT_HOME' => 'The robot is not at HOME. Move it to HOME first.',
        'ERR:Z_NOT_LEVEL' => 'The robot arm is not level (Z must be 0) for patient calibration.',
        'ERR:HX711_NOT_READY' => 'The load cells are not responding. Check their cables and power.',
        'ERR:LINKAGE_LUT_REQUIRED' => 'Load or record a gravity LUT before patient calibration.',
        'ERR:LUT_INCOMPLETE' => 'The gravity LUT is incomplete. Load or record it again.',
        'ERR:LUT_NOT_VALID' => 'The robot has no gravity LUT to download.',
        'ERR:CALIBRATION' || 'ERR:CAL_CAPTURE_TIMEOUT' =>
          'The gravity sweep stopped before it finished. Try recording again.',
        'ERR:MOVE_LIMIT' || 'ERR:MOVE_KINEMATICS' =>
          'That start position is outside the robot\'s reach. Check the X, Y, Z values.',
        'ERR:MOVE_TIMEOUT' => 'The robot did not reach the position in time.',
        'ERR:MOVE_STOPPED' => 'The move was stopped.',
        'ERR:PATIENT_CALIBRATION_FAILED' => 'Patient calibration failed. Try again.',
        _ => 'The robot replied $code.',
      };

  @override
  String toString() => message;
}
