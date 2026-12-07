import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ble_link.dart';
import '../services/session_log.dart';
import '../services/unity_position_link.dart';
import 'dashboard_screen.dart';
import 'trajectory_mode_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

/// Free Mode settings from a session step, so the page can start by itself.
class FreeModePreset {
  /// 'free', 'restricted' or 'motion' (Play in Motion).
  final String mode;

  /// M1 forward, M1 backward, M2 forward, M2 backward, M3 forward, M3 backward (kg).
  final List<double> thresholds;

  /// X, Y, Z limits in cm (Restricted).
  final List<double> limitsCm;

  /// Free / Restricted speed, 0.5 to 2.0.
  final double speed;

  /// Play in Motion speed, 0.5 to 20.
  final double motionSpeed;

  /// Saved trajectory name for Play in Motion.
  final String? pathName;

  final String unityIp;

  const FreeModePreset({
    required this.mode,
    required this.thresholds,
    this.limitsCm = const [15, 15, 15],
    this.speed = 1.0,
    this.motionSpeed = 2.0,
    this.pathName,
    this.unityIp = '192.168.0.14',
  });
}

class FreeModeScreen extends StatefulWidget {
  final String patientName;

  /// 'free', 'restricted', 'motion' (Play in Motion) or 'assist'
  /// (Assisted Game) to preselect a mode.
  final String? initialMode;

  /// When true (session cart), Continue after homing closes this page
  /// instead of reopening the dashboard.
  final bool popOnDone;

  /// Settings to fill in (session cart).
  final FreeModePreset? preset;

  /// With [preset]: start by itself, run for [runSeconds], stop and close
  /// the page (returning true).
  final bool autoStart;
  final int? runSeconds;

  const FreeModeScreen({
    super.key,
    required this.patientName,
    this.initialMode,
    this.popOnDone = false,
    this.preset,
    this.autoStart = false,
    this.runSeconds,
  });

  @override
  State<FreeModeScreen> createState() => _FreeModeScreenState();
}

class _FreeModeScreenState extends State<FreeModeScreen> {
  // Six directional thresholds, used by Free Mode, Restricted Free Mode
  // and Play in Motion.
  final TextEditingController _m1ForwardController =
      TextEditingController(text: '1.0');
  final TextEditingController _m1BackwardController =
      TextEditingController(text: '1.5');
  final TextEditingController _m2ForwardController =
      TextEditingController(text: '1.2');
  final TextEditingController _m2BackwardController =
      TextEditingController(text: '1.8');
  final TextEditingController _m3ForwardController =
      TextEditingController(text: '0.8');
  final TextEditingController _m3BackwardController =
      TextEditingController(text: '1.1');
  final TextEditingController _xLimitController =
      TextEditingController(text: '15.0');
  final TextEditingController _yLimitController =
      TextEditingController(text: '15.0');
  final TextEditingController _zLimitController =
      TextEditingController(text: '15.0');
  final TextEditingController _unityIpController =
      TextEditingController(text: '192.168.0.14');

  // Free Mode / Restricted Free Mode speed: SPEED,<0.5-2.0>.
  double _freeSpeed = 1.0;
  // Play in Motion speed: MFREE_BEGIN / MFREE_SPEED, 0.5-20.
  double _motionSpeed = 2.0;
  bool _sendingSpeed = false;

  bool _restricted = false;
  bool _motionFree = false;

  // ---------------- Assisted Game Mode ----------------
  // Point 1 = start position, the rest are targets (X, Y, Z in cm).
  // The Mega assists [_assistPercent] % of the REMAINING distance each
  // time the patient's force crosses a threshold toward the target.
  bool _assistGame = false;
  final List<List<TextEditingController>> _agPoints = [
    for (final p in const [[30.0, 0.0, 0.0], [50.0, 20.0, 0.0]])
      [for (final v in p) TextEditingController(text: v.toStringAsFixed(1))],
  ];
  double _assistPercent = 20;
  bool _agFollow = true;
  StreamSubscription<String>? _agLineSub;
  String _agState = '';
  int _agTarget = 0;
  int _agTargets = 0;
  double? _agRemainingMm;
  double? _agStartMm;
  int _agAssists = 0;
  int _agTotalAssists = 0;
  bool _agDone = false;
  // Play in Motion follows a saved trajectory (points already in XYZ cm).
  List<SavedTrajectory> _savedPaths = [];
  SavedTrajectory? _selectedPath;
  bool _motionsLoading = true;

  StreamSubscription<List<double>>? _positionSub;

  bool _running = false;
  bool _busy = false;
  SessionLogger? _log;
  bool _homing = false;

  double _x = 0.0;
  double _y = 0.0;
  double _z = 0.0;

  double _maxPositiveX = 0.0;
  double _maxNegativeX = 0.0;
  double _maxPositiveY = 0.0;
  double _maxNegativeY = 0.0;
  double _maxPositiveZ = 0.0;
  double _maxNegativeZ = 0.0;

  static const Color _primaryColor = AppColors.primary;
  static const Color _backgroundColor = AppColors.background;

  @override
  void initState() {
    super.initState();
    _restricted = widget.initialMode == 'restricted';
    _motionFree = widget.initialMode == 'motion';
    _assistGame = widget.initialMode == 'assist';
    _agLineSub = BleLink.instance.lines.listen(_onAgameLine);
    final p = widget.preset;
    if (p != null) {
      _restricted = p.mode == 'restricted';
      _motionFree = p.mode == 'motion';
      final ctrls = [
        _m1ForwardController, _m1BackwardController,
        _m2ForwardController, _m2BackwardController,
        _m3ForwardController, _m3BackwardController,
      ];
      for (var i = 0; i < 6 && i < p.thresholds.length; i++) {
        ctrls[i].text = p.thresholds[i].toString();
      }
      if (p.limitsCm.length == 3) {
        _xLimitController.text = p.limitsCm[0].toString();
        _yLimitController.text = p.limitsCm[1].toString();
        _zLimitController.text = p.limitsCm[2].toString();
      }
      _freeSpeed = p.speed.clamp(0.5, 2.0).toDouble();
      _motionSpeed = p.motionSpeed.clamp(0.5, 20.0).toDouble();
      _unityIpController.text = p.unityIp;
      if (widget.autoStart) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _autoRun());
      }
    }
    _loadSavedMotions();
    UnityPositionLink.instance.status.listen((status) {
      if (!mounted) return;
      final msg = switch (status) {
        UnityStatus.connecting => 'Connecting to Unity...',
        UnityStatus.connected => 'Unity connected successfully',
        UnityStatus.failed => 'Failed to connect to Unity',
        UnityStatus.disconnected => 'Unity disconnected',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    });
    _positionSub = BleLink.instance.freePositions.listen((position) {
      if (position.length != 3 || !mounted) return;
      final x = position[0], y = position[1], z = position[2];
      setState(() {
        _x = x; _y = y; _z = z;
        if (x > _maxPositiveX) _maxPositiveX = x;
        if (x < _maxNegativeX) _maxNegativeX = x;
        if (y > _maxPositiveY) _maxPositiveY = y;
        if (y < _maxNegativeY) _maxNegativeY = y;
        if (z > _maxPositiveZ) _maxPositiveZ = z;
        if (z < _maxNegativeZ) _maxNegativeZ = z;
      });
    });
  }

  // ------------------------------------------------------------
  // Assisted Game Mode
  // ------------------------------------------------------------

  void _onAgameLine(String line) {
    if (!mounted || !line.startsWith('AGAME_')) return;
    final parts = line.split(',');
    setState(() {
      if (parts[0] == 'AGAME_STATE' && parts.length >= 6) {
        final target = int.tryParse(parts[2]) ?? _agTarget;
        if (target != _agTarget) _agStartMm = null;
        _agState = parts[1];
        _agTarget = target;
        _agTargets = int.tryParse(parts[3]) ?? _agTargets;
        _agRemainingMm = double.tryParse(parts[4]);
        _agAssists = int.tryParse(parts[5]) ?? _agAssists;
        if (_agState != 'POSITIONING' && _agStartMm == null) _agStartMm = _agRemainingMm;
        if (_agState != 'DONE') _agDone = false;
      } else if (parts[0] == 'AGAME_ASSIST_DONE') {
        _agTotalAssists++;
      } else if (parts[0] == 'AGAME_DONE') {
        _agDone = true;
      } else if (parts[0] == 'AGAME_LIMIT') {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('A motor limit stopped the assistance. The robot is holding.')));
      }
    });
  }

  /// Points as [x, y, z] in cm, or null with a message if a field is not a number.
  List<List<double>>? _readAgPoints() {
    final out = <List<double>>[];
    for (var i = 0; i < _agPoints.length; i++) {
      final v = _agPoints[i].map((c) => double.tryParse(c.text.trim())).toList();
      if (v.any((e) => e == null || !e.isFinite)) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Point ${i + 1}: enter numbers for X, Y and Z.')));
        return null;
      }
      if (v[0]! < 0 || v[2]!.abs() > 30) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Point ${i + 1}: X must be 0 or more and Z between -30 and 30 cm.')));
        return null;
      }
      out.add(v.cast<double>());
    }
    return out;
  }

  Future<void> _startAssistGame() async {
    final thresholds = _readThresholds();
    if (thresholds == null || thresholds.any((v) => v > 50)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enter six thresholds between 0 and 50 kg.')));
      return;
    }
    final points = _readAgPoints();
    if (points == null) return;
    if (points.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Add a start point and at least one target.')));
      return;
    }
    setState(() {
      _busy = true;
      _resetPositionStats();
      _agState = 'STARTING';
      _agTarget = 0;
      _agTargets = points.length - 1;
      _agRemainingMm = null;
      _agStartMm = null;
      _agAssists = 0;
      _agTotalAssists = 0;
      _agDone = false;
    });
    try {
      await BleLink.instance.startAssistedGame(
        directionalThresholds: thresholds,
        pointsCm: points,
        assistPercent: _assistPercent,
        speedFactor: _freeSpeed,
        followBetweenAssists: _agFollow,
      );
      _beginLog('Assisted Game', {
        'points': points,
        'assistPercent': _assistPercent,
        'follow': _agFollow,
        'speed': _freeSpeed,
        'thresholdsKg': thresholds,
      });
      if (!mounted) return;
      setState(() { _running = true; _busy = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _busy = false; _agState = ''; });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not start Assisted Game: $e')));
    }
  }

  Future<void> _stopAssistGame() async {
    setState(() => _busy = true);
    try {
      await BleLink.instance.stopAssistedGame();
      _endLog();
      if (!mounted) return;
      setState(() { _running = false; _busy = false; _agState = ''; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not stop Assisted Game: $e')));
    }
  }

  // ------------------------------------------------------------
  // Session cart: start with the preset, run for a set time, then stop.
  // ------------------------------------------------------------

  Timer? _autoTimer;
  int? _autoLeft;

  Future<void> _autoRun() async {
    if (_motionFree) {
      await _loadSavedMotions();
      final name = widget.preset?.pathName;
      final match = _savedPaths.where((t) => t.name == name);
      if (mounted) setState(() => _selectedPath = match.isEmpty ? null : match.first);
      if (!mounted) return;
      await _startMotionFreeMode();
    } else {
      await _startFreeMode();
    }
    if (!mounted || !_running) return;
    final seconds = widget.runSeconds ?? 0;
    if (seconds <= 0) return;
    setState(() => _autoLeft = seconds);
    _autoTimer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (!_running) {
        // Stopped by hand: keep the page open.
        t.cancel();
        setState(() => _autoLeft = null);
        return;
      }
      final left = (_autoLeft ?? 0) - 1;
      setState(() => _autoLeft = left);
      if (left > 0) return;
      t.cancel();
      if (_motionFree) {
        await _stopMotionFreeMode();
      } else {
        await _stopFreeMode();
      }
      if (mounted && !_running) Navigator.of(context).pop(true);
    });
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    if (_assistGame && _running) {
      unawaited(BleLink.instance.stopAssistedGame().catchError((_) {}));
    }
    _agLineSub?.cancel();
    for (final row in _agPoints) {
      for (final c in row) {
        c.dispose();
      }
    }
    // Leaving a session step while it runs stops it, with the same
    // commands as the Stop button.
    if (widget.preset != null && _running) {
      final motion = _motionFree;
      unawaited(() async {
        try {
          if (motion) {
            await BleLink.instance.stopMotionFreeMode();
          } else {
            await BleLink.instance.stopFreeMode();
          }
          await UnityPositionLink.instance.stop();
        } catch (_) {}
      }());
    }
    _endLog();
    _positionSub?.cancel();
    super.dispose();
  }

  void _beginLog(String mode, Map<String, dynamic> details) {
    _log = SessionLogger(mode)..begin(details);
  }

  /// Saves the Free Mode session with the range of motion reached per axis.
  void _endLog() {
    final log = _log;
    _log = null;
    if (log == null || !log.active) return;
    double r(double a, double b) => double.parse((a - b).toStringAsFixed(1));
    final rx = r(_maxPositiveX, _maxNegativeX), ry = r(_maxPositiveY, _maxNegativeY), rz = r(_maxPositiveZ, _maxNegativeZ);
    log.end(
      summary: 'Range of motion  X ${rx.toStringAsFixed(1)}  ·  Y ${ry.toStringAsFixed(1)}  ·  Z ${rz.toStringAsFixed(1)} cm',
      details: {
        'rangeCm': {'x': rx, 'y': ry, 'z': rz},
        'maxCm': {
          'x': [_maxNegativeX, _maxPositiveX],
          'y': [_maxNegativeY, _maxPositiveY],
          'z': [_maxNegativeZ, _maxPositiveZ],
        },
      },
    );
  }

  Future<void> _loadSavedMotions() async {
    final paths = await loadSavedTrajectories();
    if (!mounted) return;
    setState(() {
      _savedPaths = paths;
      if (_selectedPath != null) {
        final match = paths.where((t) => t.name == _selectedPath!.name);
        _selectedPath = match.isEmpty ? null : match.first;
      }
      _motionsLoading = false;
    });
  }

  List<TrajectoryPoint> _pathForDevice(SavedTrajectory path) =>
      trajectoryDevicePoints(path.points);

  Future<void> _stopMotionFreeMode() async {
    setState(() => _busy = true);
    try {
      await BleLink.instance.stopMotionFreeMode();
      await UnityPositionLink.instance.stop();
      _endLog();
      if (!mounted) return;
      setState(() { _running = false; _busy = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not stop Play in Motion: $e')));
    }
  }

  Future<void> _startMotionFreeMode() async {
    final thresholds = _readThresholds();
    if (thresholds == null || thresholds.any((v) => v > 50)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enter six thresholds between 0 and 50 kg.')));
      return;
    }
    final path = _selectedPath;
    if (path == null || path.points.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Select a saved trajectory with at least 2 points')));
      return;
    }
    final unityIp = _unityIpController.text.trim();
    if (!_isValidIPv4(unityIp)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid Unity computer IPv4 address')));
      return;
    }
    setState(() { _busy = true; _resetPositionStats(); });
    try {
      UnityPositionLink.instance.setUnityDevice(ip: unityIp, port: 5005);
      await BleLink.instance.startMotionFreeModeXyz(
        directionalThresholds: thresholds,
        speedFactor: _motionSpeed,
        pointsCm: _pathForDevice(path).map((p) => [p.x, p.y, p.z]).toList(),
      );
      await UnityPositionLink.instance.start();
      _beginLog('Play in Motion', {'trajectory': path.name, 'points': path.points.length, 'speed': _motionSpeed, 'thresholdsKg': thresholds});
      if (!mounted) return;
      setState(() { _running = true; _busy = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not start Play in Motion: $e')));
    }
  }

  /// The six thresholds in ESP order, or null if any is not a positive number.
  List<double>? _readThresholds() {
    final values = [
      _m1ForwardController, _m1BackwardController,
      _m2ForwardController, _m2BackwardController,
      _m3ForwardController, _m3BackwardController,
    ].map((c) => double.tryParse(c.text.trim())).toList();
    if (values.any((v) => v == null || !v.isFinite || v <= 0)) return null;
    return values.cast<double>();
  }

  /// Sends a new speed to the device while a mode is running.
  Future<void> _applyLiveSpeed() async {
    if (!_running || _sendingSpeed || _assistGame) return;
    setState(() => _sendingSpeed = true);
    try {
      if (_motionFree) {
        await BleLink.instance.updateMotionFreeSpeed(_motionSpeed);
      } else {
        await BleLink.instance.updateGlobalSpeed(_freeSpeed);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not change speed: $e')));
      }
    } finally {
      if (mounted) setState(() => _sendingSpeed = false);
    }
  }

  Widget _speedCard() {
    final motion = _motionFree;
    final value = motion ? _motionSpeed : _freeSpeed;
    final min = 0.5;
    final max = motion ? 20.0 : 2.0;
    final divisions = motion ? 39 : 15;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.speed_rounded, color: _primaryColor, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Speed',
                    style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
              ),
              if (_sendingSpeed)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SizedBox(
                      width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: Text(
                  '${value.toStringAsFixed(motion ? 1 : 2)}x',
                  style: const TextStyle(color: _primaryColor, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            label: '${value.toStringAsFixed(motion ? 1 : 2)}x',
            onChanged: (_busy || _homing || (_assistGame && _running))
                ? null
                : (v) => setState(() {
                      if (motion) {
                        _motionSpeed = v;
                      } else {
                        _freeSpeed = v;
                      }
                    }),
            onChangeEnd: (_) => _applyLiveSpeed(),
          ),
          Text(
            motion
                ? 'Play in Motion speed, 0.5 to 20. You can change it while running.'
                : _assistGame
                    ? 'Assistance speed, 0.5 to 2.0 (1.0 is normal). Set it before you start.'
                    : 'Movement speed, 0.5 to 2.0 (1.0 is normal). You can change it while running.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.4),
          ),
        ],
      ),
    );
  }

  void _resetPositionStats() {
    _x = 0.0;
    _y = 0.0;
    _z = 0.0;

    _maxPositiveX = 0.0;
    _maxNegativeX = 0.0;

    _maxPositiveY = 0.0;
    _maxNegativeY = 0.0;

    _maxPositiveZ = 0.0;
    _maxNegativeZ = 0.0;
  }

  bool _isValidIPv4(String ip) {
    final value = ip.trim();
    final parts = value.split('.');

    if (parts.length != 4) return false;

    for (final part in parts) {
      if (part.isEmpty) return false;

      final number = int.tryParse(part);
      if (number == null || number < 0 || number > 255) {
        return false;
      }
    }

    return true;
  }

  // ============================================================
  // START FREE MODE
  // ============================================================

  Future<void> _startFreeMode() async {
    final m1Forward = double.tryParse(_m1ForwardController.text.trim());
    final m1Backward = double.tryParse(_m1BackwardController.text.trim());
    final m2Forward = double.tryParse(_m2ForwardController.text.trim());
    final m2Backward = double.tryParse(_m2BackwardController.text.trim());
    final m3Forward = double.tryParse(_m3ForwardController.text.trim());
    final m3Backward = double.tryParse(_m3BackwardController.text.trim());

    final thresholds = [
      m1Forward, m1Backward, m2Forward,
      m2Backward, m3Forward, m3Backward,
    ];
    if (thresholds.any((value) => value == null || !value.isFinite || value <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter valid positive values for all six motor thresholds.'),
        ),
      );
      return;
    }

    final unityIp = _unityIpController.text.trim();

    if (!_isValidIPv4(unityIp)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid Unity computer IPv4 address'),
        ),
      );
      return;
    }

    double xLimit = 0.0;
    double yLimit = 0.0;
    double zLimit = 0.0;

    if (_restricted) {
      xLimit = double.tryParse(_xLimitController.text.trim()) ?? 0.0;
      yLimit = double.tryParse(_yLimitController.text.trim()) ?? 0.0;
      zLimit = double.tryParse(_zLimitController.text.trim()) ?? 0.0;

      if (xLimit <= 0 || yLimit <= 0 || zLimit <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Enter valid X, Y and Z limits'),
          ),
        );
        return;
      }
    }

    setState(() {
      _busy = true;
      _resetPositionStats();
    });

    try {
      UnityPositionLink.instance.setUnityDevice(
        ip: unityIp,
        port: 5005,
      );

      await BleLink.instance.updateGlobalSpeed(_freeSpeed);

      await BleLink.instance.startFreeMode(
        m1ForwardKg: m1Forward!,
        m1BackwardKg: m1Backward!,
        m2ForwardKg: m2Forward!,
        m2BackwardKg: m2Backward!,
        m3ForwardKg: m3Forward!,
        m3BackwardKg: m3Backward!,
        restricted: _restricted,
        xLimitCm: xLimit,
        yLimitCm: yLimit,
        zLimitCm: zLimit,
      );

      await UnityPositionLink.instance.start();

      _beginLog(_restricted ? 'Restricted Free Mode' : 'Free Mode', {
        'speed': _freeSpeed,
        'thresholdsKg': thresholds,
        if (_restricted) 'limitsCm': [xLimit, yLimit, zLimit],
      });

      if (!mounted) return;

      setState(() {
        _running = true;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => _busy = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not start Free Mode: $e'),
        ),
      );
    }
  }

  // ============================================================
  // STOP FREE MODE
  // ============================================================

  Future<void> _stopFreeMode() async {
    setState(() => _busy = true);

    try {
      await BleLink.instance.stopFreeMode();

      await UnityPositionLink.instance.stop();
      _endLog();

      if (!mounted) return;

      setState(() {
        _running = false;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => _busy = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not stop Free Mode: $e'),
        ),
      );
    }
  }

  // ============================================================
  // UPDATE HOME
  // SAME FUNCTIONALITY AS HOME BUTTON
  // ============================================================

  Future<void> _updateHome() async {
    if (_homing || _busy) return;

    if (_running) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please stop Free Mode before updating Home.',
          ),
        ),
      );
      return;
    }

    setState(() {
      _homing = true;
    });

    try {
      // EXACT SAME HOME COMMAND LOGIC AS BLUETOOTH HOME BUTTON
      await BleLink.instance.sendAndWait(
        'HOME',
        (line) => line.trim() == 'OK',
        timeout: const Duration(seconds: 70),
      );

      if (!mounted) return;

      setState(() {
        _homing = false;
      });

      await _showHomingDoneDialog();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _homing = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'HOME confirmation failed: $e',
          ),
        ),
      );
    }
  }

  // ============================================================
  // HOMING DONE POPUP
  // CONTINUE -> PATIENTS PAGE
  // ============================================================

  Future<void> _showHomingDoneDialog() async {
    if (!mounted) return;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return PopScope(
          canPop: false,
          child: Dialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(28),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                24,
                28,
                24,
                24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 82,
                    height: 82,
                    decoration: const BoxDecoration(
                      color: Color(0xFFEAF8EF),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_circle_rounded,
                      color: Color(0xFF16A34A),
                      size: 58,
                    ),
                  ),

                  const SizedBox(height: 22),

                  const Text(
                    'Homing Done',
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.bold,
                      color: AppColors.ink,
                    ),
                  ),

                  const SizedBox(height: 10),

                  Text(
                    'Home position has been updated successfully.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey.shade600,
                      height: 1.5,
                    ),
                  ),

                  const SizedBox(height: 26),

                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(dialogContext).pop();

                        if (widget.popOnDone) {
                          Navigator.of(context).pop(true);
                          return;
                        }
                        Navigator.of(context).pushAndRemoveUntil(
  MaterialPageRoute(
    builder: (_) => DashboardScreen(
      patientName: widget.patientName,
    ),
  ),
  (route) => false,
);
                      },
                      style: ElevatedButton.styleFrom(
                        elevation: 0,
                        backgroundColor: _primaryColor,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15),
                        ),
                      ),
                      child: const Text(
                        'CONTINUE',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _modeButton({
    required String title,
    required String subtitle,
    required bool selected,
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadii.md),
          boxShadow: selected
              ? [BoxShadow(color: AppColors.navy.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 2))]
              : null,
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: selected ? AppColors.primary : AppColors.faint),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: selected ? AppColors.ink : AppColors.muted)),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.faint)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _motorThresholdRow({
    required String motor,
    required TextEditingController forwardController,
    required TextEditingController backwardController,
  }) {
    final enabled = !_running && !_busy && !_homing;
    Widget field(TextEditingController c, String label) => Expanded(
          child: TextField(
            controller: c,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label, suffixText: 'kg', isDense: true),
          ),
        );
    return Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(motor, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
        ),
        field(forwardController, 'Forward (−)'),
        const SizedBox(width: 10),
        field(backwardController, 'Backward (+)'),
      ],
    );
  }

  Widget _limitField({
    required TextEditingController controller,
    required String axis,
  }) {
    return TextField(
      controller: controller,
      enabled: !_running && !_busy && !_homing,
      keyboardType:
          const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: '$axis Limit',
        suffixText: 'cm',
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 12, right: 4),
          child: Text(
            axis,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: _primaryColor,
            ),
          ),
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 0,
          minHeight: 0,
        ),
        filled: true,
        fillColor: AppColors.surfaceMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: AppColors.border,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: _primaryColor,
            width: 1.5,
          ),
        ),
      ),
    );
  }

  // ============================================================
  // SECTION TITLE
  // ============================================================

  // ============================================================
  // BUILD — one clean page: setup on the left, live panel on the right
  // ============================================================

  bool get _locked => _running || _busy || _homing;

  String get _modeName => _assistGame
      ? 'Assisted Game'
      : _motionFree
      ? 'Play in Motion'
      : _restricted
          ? 'Restricted Free Mode'
          : 'Free Mode';

  Widget _panel({
    required String title,
    required IconData icon,
    String? subtitle,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconBadge(icon: icon, size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15.5, color: AppColors.ink)),
                    if (subtitle != null)
                      Text(subtitle,
                          style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _modePanel() {
    return _panel(
      title: 'Mode',
      icon: Icons.tune_rounded,
      subtitle: 'How the robot responds to the patient',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppRadii.lg),
              border: Border.all(color: AppColors.divider),
            ),
            child: Row(
            children: [
              Expanded(
                child: _modeButton(
                  title: 'Independent',
                  subtitle: 'No XYZ boundary',
                  selected: !_restricted && !_motionFree && !_assistGame,
                  icon: Icons.all_inclusive_rounded,
                  onTap: _locked
                      ? null
                      : () => setState(() {
                            _restricted = false;
                            _motionFree = false;
                            _assistGame = false;
                          }),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _modeButton(
                  title: 'Restricted',
                  subtitle: 'Stay inside XYZ limits',
                  selected: _restricted,
                  icon: Icons.crop_free_rounded,
                  onTap: _locked
                      ? null
                      : () => setState(() {
                            _restricted = true;
                            _motionFree = false;
                            _assistGame = false;
                          }),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _modeButton(
                  title: 'Play in Motion',
                  subtitle: 'Follow a saved trajectory',
                  selected: _motionFree,
                  icon: Icons.route_rounded,
                  onTap: _locked
                      ? null
                      : () => setState(() {
                            _motionFree = true;
                            _restricted = false;
                            _assistGame = false;
                          }),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _modeButton(
                  title: 'Assisted Game',
                  subtitle: 'Force-triggered assist',
                  selected: _assistGame,
                  icon: Icons.sports_esports_rounded,
                  onTap: _locked
                      ? null
                      : () => setState(() {
                            _assistGame = true;
                            _motionFree = false;
                            _restricted = false;
                          }),
                ),
              ),
            ],
          ),
          ),
          if (_restricted) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: _limitField(controller: _xLimitController, axis: 'X')),
                const SizedBox(width: 10),
                Expanded(child: _limitField(controller: _yLimitController, axis: 'Y')),
                const SizedBox(width: 10),
                Expanded(child: _limitField(controller: _zLimitController, axis: 'Z')),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'X and Y can move ± their limit from the start position. Z moves from 0 to +Z.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
          if (_motionFree) ...[
            const SizedBox(height: 16),
            _trajectoryPicker(),
          ],
          if (_assistGame) ...[
            const SizedBox(height: 16),
            _assistGameSetup(),
          ],
        ],
      ),
    );
  }

  Widget _assistGameSetup() {
    final enabled = !_locked;
    Widget coord(TextEditingController c, String axis) => Expanded(
          child: TextField(
            controller: c,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: InputDecoration(labelText: axis, suffixText: 'cm', isDense: true),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('TARGET POINTS',
            style: TextStyle(
                fontSize: 10.5, letterSpacing: 0.6, fontWeight: FontWeight.w700, color: AppColors.muted)),
        const SizedBox(height: 8),
        for (var i = 0; i < _agPoints.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Container(
                  width: 74,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == 0 ? AppColors.mintSoft : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Text(i == 0 ? 'Start' : 'Target $i',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: i == 0 ? AppColors.mint : AppColors.primary)),
                ),
                const SizedBox(width: 10),
                coord(_agPoints[i][0], 'X'),
                const SizedBox(width: 8),
                coord(_agPoints[i][1], 'Y'),
                const SizedBox(width: 8),
                coord(_agPoints[i][2], 'Z'),
                IconButton(
                  tooltip: 'Remove point',
                  onPressed: !enabled || _agPoints.length <= 2
                      ? null
                      : () => setState(() {
                            final row = _agPoints.removeAt(i);
                            for (final c in row) {
                              c.dispose();
                            }
                          }),
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                  color: AppColors.danger,
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: !enabled || _agPoints.length >= 20
                ? null
                : () => setState(() {
                      final last = _agPoints.last.map((c) => c.text).toList();
                      _agPoints.add([for (final t in last) TextEditingController(text: t)]);
                    }),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add target'),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Expanded(
              child: Text('Assistance per trigger',
                  style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
            ),
            Text('${_assistPercent.round()} % of remaining',
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
          ],
        ),
        Slider(
          value: _assistPercent,
          min: 5,
          max: 50,
          divisions: 9,
          label: '${_assistPercent.round()} %',
          onChanged: enabled ? (v) => setState(() => _assistPercent = v) : null,
        ),
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Patient can move between assists',
                      style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
                  SizedBox(height: 2),
                  Text(
                      'On: the robot follows a lighter push along the line, slowly. Off: it holds still between assists.',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(
              value: _agFollow,
              onChanged: enabled ? (v) => setState(() => _agFollow = v) : null,
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text(
          'The robot first moves to the start point. Each push past a threshold toward the target moves it that share of the distance left; the patient must relax before the next assist. It never goes past a target.',
          style: TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ],
    );
  }

  static const Map<String, String> _agStateLabels = {
    'STARTING': 'Starting',
    'POSITIONING': 'Moving to start point',
    'WAIT_FOR_FORCE': 'Waiting for patient force',
    'FORCE_TRIGGERED': 'Force detected',
    'ASSIST_SEGMENT': 'Assisting',
    'ASSISTANCE_COMPLETED': 'Assist complete',
    'WAIT_FOR_FORCE_RELEASE': 'Relax to re-arm',
    'DONE': 'All targets reached',
  };

  Widget _assistGameStatus() {
    final label = _agDone ? 'All targets reached' : (_agStateLabels[_agState] ?? _agState);
    final assisting = _agState == 'ASSIST_SEGMENT';
    final color = _agDone
        ? AppColors.success
        : assisting
            ? AppColors.primary
            : _agState == 'WAIT_FOR_FORCE_RELEASE'
                ? AppColors.warning
                : AppColors.mint;
    final start = _agStartMm;
    final rem = _agRemainingMm;
    final progress = (start != null && rem != null && start > 0)
        ? (1 - rem / start).clamp(0.0, 1.0).toDouble()
        : 0.0;
    Widget stat(String value, String caption) => Expanded(
          child: Column(
            children: [
              Text(value,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.ink)),
              Text(caption, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(assisting ? Icons.bolt_rounded : Icons.sports_esports_rounded, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(label,
                    style: TextStyle(fontWeight: FontWeight.w700, color: color, fontSize: 15)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: Colors.white,
              color: color,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              stat(_agTargets == 0 ? '-' : '${_agTarget.clamp(0, _agTargets)}/$_agTargets', 'Target'),
              stat(rem == null ? '-' : '${rem.toStringAsFixed(0)} mm', 'Remaining'),
              stat('$_agAssists', 'Assists (target)'),
              stat('$_agTotalAssists', 'Assists (total)'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _trajectoryPicker() {
    if (_motionsLoading) return const LinearProgressIndicator();
    if (_savedPaths.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.warningSoft,
          borderRadius: BorderRadius.circular(AppRadii.md),
        ),
        child: const Text(
          'No saved trajectories yet. Create and save one on the Trajectory page first.',
          style: TextStyle(color: AppColors.inkSoft),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('SAVED TRAJECTORY',
            style: TextStyle(
                fontSize: 10.5, letterSpacing: 0.6, fontWeight: FontWeight.w700, color: AppColors.muted)),
        const SizedBox(height: 8),
        for (final t in _savedPaths)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Material(
              color: identical(t, _selectedPath) ? AppColors.primarySoft : AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppRadii.md),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.md),
                onTap: _locked ? null : () => setState(() => _selectedPath = t),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(
                      color: identical(t, _selectedPath) ? AppColors.primary : AppColors.border,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        identical(t, _selectedPath)
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: identical(t, _selectedPath) ? AppColors.primary : AppColors.faint,
                      ),
                      const SizedBox(width: 10),
                      const Icon(Icons.route_rounded, size: 18, color: AppColors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(t.name,
                            style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
                      ),
                      Text('${t.points.length} points',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_selectedPath != null)
          Text(
            'Exactly ${_pathForDevice(_selectedPath!).length} saved points will be sent, nothing added in between. Force is projected onto the path; its ends are hard limits.',
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
      ],
    );
  }

  Widget _thresholdPanel() {
    return _panel(
      title: 'Force thresholds',
      icon: Icons.compress_rounded,
      subtitle: 'Forward = negative force, Backward = positive force',
      child: Column(
        children: [
          _motorThresholdRow(
            motor: 'Motor 1 (X)',
            forwardController: _m1ForwardController,
            backwardController: _m1BackwardController,
          ),
          const SizedBox(height: 12),
          _motorThresholdRow(
            motor: 'Motor 2 (Z)',
            forwardController: _m2ForwardController,
            backwardController: _m2BackwardController,
          ),
          const SizedBox(height: 12),
          _motorThresholdRow(
            motor: 'Motor 3 (Y)',
            forwardController: _m3ForwardController,
            backwardController: _m3BackwardController,
          ),
        ],
      ),
    );
  }

  Widget _unityPanel() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.border),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          shape: const RoundedRectangleBorder(),
          leading: const Icon(Icons.computer_rounded, color: AppColors.primary),
          title: const Text('Unity connection',
              style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, color: AppColors.ink)),
          subtitle: Text('${_unityIpController.text} • UDP 5005',
              style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.muted)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            TextField(
              controller: _unityIpController,
              enabled: !_locked,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Unity computer IP address',
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: 'Reset IP',
                  onPressed: _locked
                      ? null
                      : () => setState(() => _unityIpController.text = '192.168.0.14'),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _livePanel() {
    final color = _running ? AppColors.success : AppColors.primary;
    Widget axis(String label, double v, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              color: c.withOpacity(0.07),
              borderRadius: BorderRadius.circular(AppRadii.md),
            ),
            child: Column(
              children: [
                Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: c)),
                const SizedBox(height: 4),
                Text(v.toStringAsFixed(1),
                    style: const TextStyle(
                        fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.ink)),
                const Text('cm', style: TextStyle(fontSize: 11, color: AppColors.muted)),
              ],
            ),
          ),
        );
    Widget range(String label, double neg, double pos) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(label,
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
              ),
              Expanded(
                child: Text('${neg.toStringAsFixed(1)} cm',
                    textAlign: TextAlign.right,
                    style: const TextStyle(color: AppColors.inkSoft, fontWeight: FontWeight.w600)),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: Icon(Icons.swap_horiz_rounded, size: 18, color: AppColors.faint),
              ),
              Expanded(
                child: Text('+${pos.toStringAsFixed(1)} cm',
                    style: const TextStyle(color: AppColors.inkSoft, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            
            boxShadow: AppShadows.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  StatusPill(label: _running ? 'Running' : 'Ready', color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_modeName,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.ink)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  axis('X', _x, AppColors.primary),
                  const SizedBox(width: 8),
                  axis('Y', _y, AppColors.mint),
                  const SizedBox(width: 8),
                  axis('Z', _z, AppColors.warning),
                ],
              ),
              if (_assistGame && (_running || _agState.isNotEmpty)) ...[
                const SizedBox(height: 16),
                _assistGameStatus(),
              ],
              const SizedBox(height: 16),
              const Text('MAXIMUM REACHED',
                  style: TextStyle(
                      fontSize: 10.5, letterSpacing: 0.6, fontWeight: FontWeight.w700, color: AppColors.muted)),
              const SizedBox(height: 4),
              range('X', _maxNegativeX, _maxPositiveX),
              range('Y', _maxNegativeY, _maxPositiveY),
              range('Z', _maxNegativeZ, _maxPositiveZ),
              const SizedBox(height: 16),
              _speedCard(),
              const SizedBox(height: 16),
              SizedBox(
                height: 58,
                child: FilledButton.icon(
                  onPressed: _busy || _homing
                      ? null
                      : _running
                          ? (_assistGame
                              ? _stopAssistGame
                              : _motionFree ? _stopMotionFreeMode : _stopFreeMode)
                          : (_assistGame
                              ? _startAssistGame
                              : _motionFree ? _startMotionFreeMode : _startFreeMode),
                  icon: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                      : Icon(_running ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 26),
                  label: Text(
                    _busy
                        ? (_running ? 'Stopping...' : 'Starting...')
                        : _running
                            ? 'Stop $_modeName'
                            : 'Start $_modeName',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: _running ? AppColors.danger : AppColors.primary,
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 50,
                child: OutlinedButton.icon(
                  onPressed: _busy || _homing || _running ? null : _updateHome,
                  icon: _homing
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
                      : const Icon(Icons.home_rounded),
                  label: Text(_homing ? 'Homing...' : 'Update Home'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = BleLink.instance.isConnected;
    return Scaffold(
      backgroundColor: _backgroundColor,
      appBar: AppBar(
        flexibleSpace: const AppBarGradient(),
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Free Mode', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
            Text('Choose a mode, set the forces and start',
                style: TextStyle(fontSize: 11.5, color: AppColors.muted, fontWeight: FontWeight.normal)),
          ],
        ),
        actions: [
          if (_autoLeft != null)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(
                child: StatusPill(
                  label: 'Auto stop in ${_autoLeft! ~/ 60}:${(_autoLeft! % 60).toString().padLeft(2, '0')}',
                  color: AppColors.primary,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: StatusPill(
                label: connected ? 'Connected' : 'Disconnected',
                color: connected ? AppColors.success : AppColors.danger,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, c) {
          const gap = SizedBox(height: 14);
          final setup = [
            _modePanel(),
            gap,
            _thresholdPanel(),
            gap,
            _unityPanel(),
          ];
          if (c.maxWidth >= 900) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 18, 9, 24),
                    children: setup,
                  ),
                ),
                SizedBox(
                  width: c.maxWidth >= 1200 ? 440 : 380,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(9, 18, 18, 24),
                    children: [_livePanel()],
                  ),
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
            children: [_livePanel(), gap, ...setup],
          );
        }),
      ),
    );
  }

}
