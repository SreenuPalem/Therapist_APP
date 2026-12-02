import 'dart:async';

import 'package:flutter/material.dart';

import '../models/motion.dart';
import '../services/ble_link.dart';
import '../services/motion_storage.dart';
import '../services/unity_position_link.dart';
import 'dashboard_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class FreeModeScreen extends StatefulWidget {
  final String patientName;

  const FreeModeScreen({
    super.key,
    required this.patientName,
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
  List<SavedMotion> _savedMotions = [];
  SavedMotion? _selectedMotion;
  bool _motionsLoading = true;

  StreamSubscription<List<double>>? _positionSub;

  bool _running = false;
  bool _busy = false;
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

  Future<void> _loadSavedMotions() async {
    final motions = await MotionStorage.instance.listAll();
    if (!mounted) return;
    setState(() {
      _savedMotions = motions;
      if (_selectedMotion != null) {
        for (final m in motions) {
          if (m.id == _selectedMotion!.id) {
            _selectedMotion = m;
            break;
          }
        }
      }
      _motionsLoading = false;
    });
  }

  List<MotionSample> _pathForDevice(SavedMotion motion) {
    final source = motion.samples;
    if (source.length <= 150) return List<MotionSample>.from(source);
    final result = <MotionSample>[];
    for (int i = 0; i < 150; i++) {
      final idx = ((i * (source.length - 1)) / 149).round();
      result.add(source[idx]);
    }
    return result;
  }

  Future<void> _stopMotionFreeMode() async {
    setState(() => _busy = true);
    try {
      await BleLink.instance.stopMotionFreeMode();
      await UnityPositionLink.instance.stop();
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
    final motion = _selectedMotion;
    if (motion == null || motion.samples.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Select a recorded motion with at least 2 points')));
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
      await BleLink.instance.startMotionFreeMode(
        directionalThresholds: thresholds,
        speedFactor: _motionSpeed,
        samples: _pathForDevice(motion),
      );
      await UnityPositionLink.instance.start();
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
    if (!_running || _sendingSpeed) return;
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
                    style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink)),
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
                  style: const TextStyle(color: _primaryColor, fontWeight: FontWeight.w800),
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
            onChanged: (_busy || _homing)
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
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        height: 132,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.6 : 1,
          ),
          boxShadow: selected ? AppShadows.card : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    gradient: selected ? AppColors.buttonGradient : null,
                    color: selected ? null : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 21, color: selected ? Colors.white : AppColors.primary),
                ),
                const Spacer(),
                AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Icon(Icons.check_circle_rounded, size: 20, color: AppColors.primary),
                ),
              ],
            ),
            const Spacer(),
            Text(
              title,
              maxLines: 2,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.15,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.2,
                color: AppColors.muted,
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
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(motor, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: forwardController,
                  enabled: enabled,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Forward (− force)',
                    suffixText: 'kg',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: backwardController,
                  enabled: enabled,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Backward (+ force)',
                    suffixText: 'kg',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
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

  Widget _sectionTitle(
    String title,
    String subtitle,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 13,
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }

  // ============================================================
  // POSITION CARD
  // ============================================================

  Widget _positionCard(
    String axis,
    double value,
    IconData icon,
  ) {
    return Expanded(
      child: Container(
        margin: EdgeInsets.only(
          right: axis == 'Z' ? 0 : 8,
        ),
        padding: const EdgeInsets.symmetric(
          vertical: 18,
          horizontal: 8,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: AppColors.border,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.025),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: _primaryColor.withOpacity(0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 20,
                color: _primaryColor,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              axis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              value.toStringAsFixed(2),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'cm',
              style: TextStyle(
                fontSize: 11,
                color: Colors.grey.shade500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // MAXIMUM VALUE CARD
  // ============================================================

  Widget _maxValueCard(
    String axis,
    double positive,
    double negative,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _primaryColor.withOpacity(0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              axis,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: _primaryColor,
              ),
            ),
          ),

          const SizedBox(width: 14),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Positive',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '+ ${positive.toStringAsFixed(2)} cm',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),

          Container(
            width: 1,
            height: 38,
            color: AppColors.border,
          ),

          const SizedBox(width: 16),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Negative',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  negative.toStringAsFixed(2),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // BUILD UI
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _backgroundColor,

      appBar: AppBar(flexibleSpace: const AppBarGradient(), 
        elevation: 0,
        
        
        title: const Text(
          'Free Mode',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
      ),

      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            20,
            8,
            20,
            30,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ====================================================
              // STATUS CARD
              // ====================================================

              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: _running
                        ? [
                            const Color(0xFF0E8A5B),
                            AppColors.success,
                          ]
                        : [
                            AppColors.primaryBright,
                            AppColors.primary,
                          ],
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: _primaryColor.withOpacity(0.20),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _running
                            ? Icons.play_circle_fill
                            : Icons.accessibility_new_rounded,
                        color: Colors.white,
                        size: 31,
                      ),
                    ),

                    const SizedBox(width: 16),

                    Expanded(
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Text(
                            _running
                                ? 'Free Mode Active'
                                : 'Ready for Free Mode',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),

                          const SizedBox(height: 5),

                          Text(
                            _running
                                ? 'The system is responding to applied force.'
                                : 'Configure the force threshold and start therapy.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color:
                                  Colors.white.withOpacity(0.85),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 26),

              // ====================================================
              // FORCE CONFIGURATION
              // ====================================================

              _sectionTitle(
                'Free Mode Configuration',
                'Choose unrestricted movement or set independent XYZ limits',
              ),

              const SizedBox(height: 12),

              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.border,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _modeButton(
                            title: 'Independent',
                            subtitle: 'No XYZ boundary',
                            selected: !_restricted && !_motionFree,
                            icon: Icons.all_inclusive_rounded,
                            onTap: (_running || _busy || _homing)
                                ? null
                                : () => setState(() { _restricted = false; _motionFree = false; }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _modeButton(
                            title: 'Restricted',
                            subtitle: 'Set XYZ limits',
                            selected: _restricted,
                            icon: Icons.crop_free_rounded,
                            onTap: (_running || _busy || _homing)
                                ? null
                                : () => setState(() { _restricted = true; _motionFree = false; }),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _modeButton(
                            title: 'Play in Motion',
                            subtitle: 'Follow recorded path',
                            selected: _motionFree,
                            icon: Icons.route_rounded,
                            onTap: (_running || _busy || _homing) ? null : () => setState(() { _motionFree = true; _restricted = false; }),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    if (_motionFree) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Recorded Motion', style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            if (_motionsLoading)
                              const LinearProgressIndicator()
                            else if (_savedMotions.isEmpty)
                              const Text('No saved motions found. Record and save a motion first.')
                            else
                              DropdownButtonFormField<String>(
                                value: _selectedMotion?.id,
                                isExpanded: true,
                                decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Select a motion'),
                                items: _savedMotions.map((m) => DropdownMenuItem<String>(value: m.id, child: Text('${m.name} (${m.sampleCount} points)'))).toList(),
                                onChanged: (_running || _busy || _homing) ? null : (id) {
                                  if (id == null) return;
                                  setState(() => _selectedMotion = _savedMotions.firstWhere((m) => m.id == id));
                                },
                              ),
                            if (_selectedMotion != null) ...[
                              const SizedBox(height: 8),
                              Text('Device path points: ${_pathForDevice(_selectedMotion!).length} / 150'),
                              const Text('Force is projected onto the recorded path. Unrelated-axis force is ignored; the path endpoints are hard limits.'),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    ...[
                      _sectionTitle('Directional Force Thresholds', 'Set separate forward and backward force limits for each motor'),
                      const SizedBox(height: 12),
                      _motorThresholdRow(
                        motor: 'Motor 1 (X)',
                        forwardController: _m1ForwardController,
                        backwardController: _m1BackwardController,
                      ),
                      const SizedBox(height: 10),
                      _motorThresholdRow(
                        motor: 'Motor 2 (Z)',
                        forwardController: _m2ForwardController,
                        backwardController: _m2BackwardController,
                      ),
                      const SizedBox(height: 10),
                      _motorThresholdRow(
                        motor: 'Motor 3 (Y)',
                        forwardController: _m3ForwardController,
                        backwardController: _m3BackwardController,
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Forward threshold: negative force. Backward threshold: positive force. The motor remains stopped between the two thresholds.',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600, height: 1.4),
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),
                    _speedCard(),

                    const SizedBox(height: 16),

                    TextField(
                      controller: _unityIpController,
                      enabled: !_running && !_busy && !_homing,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Unity Computer IP Address',
                        hintText: 'Example: 192.168.0.14',
                        prefixIcon: const Icon(
                          Icons.computer_rounded,
                          color: _primaryColor,
                        ),
                        suffixIcon: IconButton(
                          tooltip: 'Reset IP',
                          onPressed: (_running || _busy || _homing)
                              ? null
                              : () {
                                  _unityIpController.text = '192.168.0.14';
                                },
                          icon: const Icon(Icons.refresh_rounded),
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
                    ),

                    const SizedBox(height: 8),

                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Unity receives XYZ data over UDP port 5005.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ),

                    if (_restricted) ...[
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: _limitField(
                              controller: _xLimitController,
                              axis: 'X',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _limitField(
                              controller: _yLimitController,
                              axis: 'Y',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _limitField(
                              controller: _zLimitController,
                              axis: 'Z',
                            ),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 12),

                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 17,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _restricted
                                ? 'X and Y can move ± their limits from the start position. Z can move only from 0 to +Z limit. Force threshold behavior remains unchanged.'
                                : 'The motor moves only when the applied force exceeds the configured threshold.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.grey.shade600,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // CURRENT POSITION
              // ====================================================

              _sectionTitle(
                'Current Position',
                'Live position of the rehabilitation mechanism',
              ),

              const SizedBox(height: 12),

              Row(
                children: [
                  _positionCard(
                    'X',
                    _x,
                    Icons.swap_horiz_rounded,
                  ),
                  _positionCard(
                    'Y',
                    _y,
                    Icons.swap_vert_rounded,
                  ),
                  _positionCard(
                    'Z',
                    _z,
                    Icons.height_rounded,
                  ),
                ],
              ),

              const SizedBox(height: 28),

              // ====================================================
              // MAXIMUM REACHED
              // ====================================================

              _sectionTitle(
                'Maximum Reached',
                'Highest positive and negative positions recorded',
              ),

              const SizedBox(height: 12),

              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.border,
                  ),
                ),
                child: Column(
                  children: [
                    _maxValueCard(
                      'X',
                      _maxPositiveX,
                      _maxNegativeX,
                    ),
                    _maxValueCard(
                      'Y',
                      _maxPositiveY,
                      _maxNegativeY,
                    ),
                    _maxValueCard(
                      'Z',
                      _maxPositiveZ,
                      _maxNegativeZ,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // ====================================================
              // START / STOP FREE MODE
              // ====================================================

              SizedBox(
                height: 58,
                child: ElevatedButton(
                  onPressed: _busy || _homing
                      ? null
                      : _running
                          ? (_motionFree ? _stopMotionFreeMode : _stopFreeMode)
                          : (_motionFree ? _startMotionFreeMode : _startFreeMode),
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: _running
                        ? const Color(0xFFDC2626)
                        : _primaryColor,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor:
                        Colors.grey.shade300,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(17),
                    ),
                  ),
                  child: _busy
                      ? Row(
                          mainAxisAlignment:
                              MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              _running
                                  ? 'Stopping...'
                                  : 'Starting...',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        )
                      : Row(
                          mainAxisAlignment:
                              MainAxisAlignment.center,
                          children: [
                            Icon(
                              _running
                                  ? Icons.stop_rounded
                                  : Icons.play_arrow_rounded,
                              size: 25,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _running
                                  ? 'STOP FREE MODE'
                                  : 'START FREE MODE',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                ),
              ),

              const SizedBox(height: 16),

              // ====================================================
              // UPDATE HOME
              // ====================================================

              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.border,
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color:
                                _primaryColor.withOpacity(0.10),
                            borderRadius:
                                BorderRadius.circular(13),
                          ),
                          child: const Icon(
                            Icons.home_rounded,
                            color: _primaryColor,
                          ),
                        ),

                        const SizedBox(width: 13),

                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Update Home',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.ink,
                                ),
                              ),

                              const SizedBox(height: 3),

                              Text(
                                'Move the system to its Home position.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: OutlinedButton.icon(
                        onPressed:
                            _busy || _homing || _running
                                ? null
                                : _updateHome,
                        icon: _homing
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(
                                  strokeWidth: 2.3,
                                ),
                              )
                            : const Icon(
                                Icons.home_rounded,
                              ),
                        label: Text(
                          _homing
                              ? 'HOMING...'
                              : 'UPDATE HOME',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _primaryColor,
                          side: const BorderSide(
                            color: _primaryColor,
                            width: 1.5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}