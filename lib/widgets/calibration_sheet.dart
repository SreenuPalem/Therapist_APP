import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/robot_calibration.dart';
import '../services/calibration_controller.dart';
import '../theme/app_theme.dart';

/// Opens the Robot setup sheet: HOME, limb + gravity LUT, start position
/// and patient calibration. Returns the new calibration, or null if the
/// therapist closed the sheet before it finished.
Future<RobotCalibrationStatus?> showCalibrationSheet(
  BuildContext context, {
  required CalibrationMode mode,
  String patientName = '',
  Limb? initialLimb,
  String? initialSide,
  CalibrationController? controller,
}) {
  return showDialog<RobotCalibrationStatus>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CalibrationSheet(
      mode: mode,
      patientName: patientName,
      initialLimb: initialLimb,
      initialSide: initialSide,
      controller: controller,
    ),
  );
}

class CalibrationSheet extends StatefulWidget {
  const CalibrationSheet({
    super.key,
    required this.mode,
    this.patientName = '',
    this.initialLimb,
    this.initialSide,
    this.controller,
  });

  final CalibrationMode mode;
  final String patientName;
  final Limb? initialLimb;
  final String? initialSide;

  /// For tests and previews; created from [mode] otherwise.
  final CalibrationController? controller;

  @override
  State<CalibrationSheet> createState() => _CalibrationSheetState();
}

class _CalibrationSheetState extends State<CalibrationSheet> {
  late final CalibrationController _c;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _c = widget.controller ??
        CalibrationController(mode: widget.mode, initialLimb: widget.initialLimb, side: widget.initialSide);
    if (_ownsController) _c.init();
  }

  @override
  void dispose() {
    if (_ownsController) _c.dispose();
    super.dispose();
  }

  String get _title => switch (widget.mode) {
        CalibrationMode.initialSetup => 'Robot calibration',
        CalibrationMode.changePatient => 'Change patient',
        CalibrationMode.recalibrate => 'Recalibrate patient',
      };

  void _close() {
    if (_c.busy) return;
    Navigator.of(context).pop(_c.result);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(horizontal: size.width < 700 ? 12 : 28, vertical: 20),
        backgroundColor: AppColors.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.xl)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 980, maxHeight: size.height > size.width ? 1100 : 720),
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(),
                const Divider(height: 1, color: AppColors.divider),
                Flexible(child: _body()),
                const Divider(height: 1, color: AppColors.divider),
                _footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // Header / footer
  // ------------------------------------------------------------------

  Widget _header() {
    final subtitle = widget.patientName.isEmpty ? 'Therabot' : widget.patientName;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(22, 16, 12, 16),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(13)),
            child: const Icon(Icons.tune_rounded, color: AppColors.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_title,
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.ink, letterSpacing: -0.3)),
                Text(subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: AppColors.muted)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: _c.busy ? null : _close,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _footer() {
    final (String label, IconData icon, VoidCallback? onTap) = switch (_c.phase) {
      CalibrationPhase.setup when _c.hasFailure => ('Retry', Icons.refresh_rounded, _c.retry),
      CalibrationPhase.setup => ('Start', Icons.play_arrow_rounded, _c.canStart ? _c.runRobotSteps : null),
      CalibrationPhase.robotRunning => ('Working…', Icons.hourglass_top_rounded, null),
      CalibrationPhase.awaitingPatient => (
          'Calibrate patient',
          Icons.person_pin_circle_outlined,
          _c.runPatientCalibration
        ),
      CalibrationPhase.patientRunning => ('Calibrating…', Icons.hourglass_top_rounded, null),
      CalibrationPhase.done => ('Continue', Icons.check_rounded, _close),
    };
    final moving = _c.phase == CalibrationPhase.robotRunning &&
        (_c.steps[CalibrationStep.home] == CalibrationStepState.running ||
            _c.steps[CalibrationStep.startPosition] == CalibrationStepState.running);
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
      child: Row(
        children: [
          if (moving)
            OutlinedButton.icon(
              onPressed: _c.stop,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                side: const BorderSide(color: AppColors.danger),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              ),
              icon: const Icon(Icons.stop_rounded),
              label: const Text('Stop robot'),
            )
          else if (_c.phase != CalibrationPhase.done)
            TextButton(onPressed: _c.busy ? null : _close, child: const Text('Cancel')),
          const Spacer(),
          FilledButton.icon(
            onPressed: onTap,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
              textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800, fontSize: 15),
            ),
            icon: Icon(icon, size: 20),
            label: Text(label),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // Body
  // ------------------------------------------------------------------

  Widget _body() {
    if (_c.loading) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 760) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 11,
              child: SingleChildScrollView(padding: const EdgeInsets.all(22), child: _setupPanel()),
            ),
            const VerticalDivider(width: 1, color: AppColors.divider),
            Expanded(
              flex: 9,
              child: SingleChildScrollView(padding: const EdgeInsets.all(22), child: _progressPanel()),
            ),
          ],
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _setupPanel(),
            const SizedBox(height: 20),
            _progressPanel(),
          ],
        ),
      );
    });
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: AppColors.muted)),
      );

  Widget _setupPanel() {
    final limb = _c.limb;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_c.robotInfoFailed) ...[
          _notice(
            Icons.info_outline_rounded,
            'The robot did not report its LUT. Saved LUTs need the latest ESP32 firmware.',
            AppColors.warning,
            AppColors.warningSoft,
          ),
          const SizedBox(height: 16),
        ],
        _label('Limb'),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final l in Limb.values) ...[
                if (l != Limb.values.first) const SizedBox(width: 12),
                Expanded(child: _limbCard(l)),
              ],
            ],
          ),
        ),
        if (widget.mode != CalibrationMode.recalibrate) ...[
          const SizedBox(height: 18),
          _label('Side'),
          Row(
            children: [
              for (final s in const ['Left', 'Right']) ...[
                if (s == 'Right') const SizedBox(width: 10),
                Expanded(
                  child: _chip(
                    s,
                    s == 'Left' ? Icons.swipe_left_rounded : Icons.swipe_right_rounded,
                    _c.side == s,
                    _c.setupLocked ? null : () => _c.selectSide(s),
                  ),
                ),
              ],
            ],
          ),
        ],
        if (limb != null) ...[
          const SizedBox(height: 18),
          _label('Gravity LUT · ${limb.label}'),
          for (final choice in _c.choicesFor(limb)) ...[
            _lutOption(limb, choice),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 10),
          _label('Patient start position'),
          _startPositionRow(limb),
        ],
      ],
    );
  }

  Widget _limbCard(Limb l) {
    final selected = _c.limb == l;
    final saved = _c.savedLuts[l];
    final onRobot = _c.robotHasLutFor(l);
    final enabled = !_c.setupLocked;
    return Material(
      color: selected ? AppColors.primarySoft : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.6 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: enabled ? () => _c.selectLimb(l) : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(l == Limb.arm ? Icons.front_hand_outlined : Icons.directions_walk_rounded,
                      color: selected ? AppColors.primary : AppColors.inkSoft),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(l.label,
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
                  ),
                  if (selected) const Icon(Icons.check_circle_rounded, color: AppColors.primary, size: 20),
                ],
              ),
              const SizedBox(height: 8),
              _lutStatusLine(saved),
              if (onRobot) ...[
                const SizedBox(height: 4),
                const Text('Loaded on robot now',
                    style: TextStyle(fontSize: 12, color: AppColors.primary, fontWeight: FontWeight.w700)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _lutStatusLine(GravityLut? saved) {
    final ok = saved != null;
    return Row(
      children: [
        Icon(ok ? Icons.check_circle_outline_rounded : Icons.radio_button_unchecked_rounded,
            size: 16, color: ok ? AppColors.success : AppColors.faint),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            ok ? 'LUT saved ${_date(saved.recordedAt)}' : 'No saved LUT',
            maxLines: 2,
            style:
                TextStyle(fontSize: 12.5, color: ok ? AppColors.success : AppColors.muted, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _lutOption(Limb limb, LutChoice choice) {
    final selected = _c.lutChoice == choice;
    final saved = _c.savedLuts[limb];
    final (String title, String sub, IconData icon) = switch (choice) {
      LutChoice.keepOnRobot => (
          'Keep LUT on robot',
          'Fastest. Uses the ${limb.label.toLowerCase()} LUT already loaded in this session.',
          Icons.memory_rounded
        ),
      LutChoice.saved => (
          'Load saved LUT',
          'About 10 s. Recorded ${saved == null ? '' : _date(saved.recordedAt)}.',
          Icons.download_for_offline_outlined
        ),
      LutChoice.recordNew => (
          'Record new LUT live',
          'About 4 min. The robot sweeps the linkage, then the LUT is saved for next time.',
          Icons.fiber_manual_record_outlined
        ),
    };
    return Material(
      color: selected ? Colors.white : AppColors.surfaceMuted,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.6 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: _c.setupLocked ? null : () => _c.selectLutChoice(choice),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: selected ? AppColors.primary : AppColors.inkSoft),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink)),
                    const SizedBox(height: 2),
                    Text(sub, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: selected ? AppColors.primary : AppColors.faint),
            ],
          ),
        ),
      ),
    );
  }

  Widget _startPositionRow(Limb limb) {
    final p = _c.startPositions[limb]!;
    final isDefault = p == LimbStartPositions.defaults[limb];
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.place_outlined, color: AppColors.inkSoft),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('X ${_n(p.x)}  ·  Y ${_n(p.y)}  ·  Z ${_n(p.z)} cm',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink)),
                Text(p.isHome ? 'Same as HOME' : (isDefault ? 'Default for ${limb.label.toLowerCase()}' : 'Custom'),
                    style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
              ],
            ),
          ),
          TextButton(
            onPressed: _c.setupLocked ? null : () => _editStartPosition(limb),
            child: const Text('Edit'),
          ),
        ],
      ),
    );
  }

  Widget _progressPanel() {
    final rows = [
      (CalibrationStep.home, 'Move to HOME', 'Robot returns to ${RobotPosition.home.label} cm'),
      (CalibrationStep.lut, 'Gravity LUT', _lutStepHint()),
      (
        CalibrationStep.startPosition,
        'Move to start position',
        _c.limb == null ? 'Per limb' : '${_c.startPosition.label} cm'
      ),
      (CalibrationStep.patient, 'Patient calibration', 'Patient relaxed and still'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label('Steps'),
        for (var i = 0; i < rows.length; i++)
          _stepRow(i + 1, rows[i].$1, rows[i].$2, rows[i].$3, last: i == rows.length - 1),
        if (_c.phase == CalibrationPhase.setup && _c.limb != null && !_c.hasFailure) ...[
          const SizedBox(height: 14),
          _notice(
            Icons.back_hand_outlined,
            _c.lutChoice == LutChoice.keepOnRobot
                ? 'The robot will move to HOME and then to the start position. Keep the area clear.'
                : 'Take the patient\'s limb out of the attachment first. The robot moves to HOME and zeroes '
                    'the load cells before the LUT.',
            AppColors.primary,
            AppColors.primarySoft,
          ),
        ],
        if (_c.phase == CalibrationPhase.awaitingPatient && _c.error == null) ...[
          const SizedBox(height: 14),
          _notice(
            Icons.event_seat_outlined,
            'Seat the patient and attach their ${_c.limb!.label.toLowerCase()}. '
            'Ask them to relax and keep still, then tap Calibrate patient.',
            AppColors.success,
            AppColors.successSoft,
          ),
        ],
        if (_c.phase == CalibrationPhase.done) ...[
          const SizedBox(height: 14),
          _notice(Icons.check_circle_outline_rounded, 'Calibration complete. You can start therapy.', AppColors.success,
              AppColors.successSoft),
        ],
        if (_c.error != null) ...[
          const SizedBox(height: 14),
          _notice(Icons.error_outline_rounded, _c.error!, AppColors.danger, AppColors.dangerSoft),
        ],
        if (_c.warning != null) ...[
          const SizedBox(height: 10),
          _notice(Icons.warning_amber_rounded, _c.warning!, AppColors.warning, AppColors.warningSoft),
        ],
      ],
    );
  }

  String _lutStepHint() => switch (_c.lutChoice) {
        LutChoice.keepOnRobot => 'Keep the LUT on the robot',
        LutChoice.saved => 'Load the saved LUT',
        LutChoice.recordNew => 'Record a new LUT live',
        null => 'Choose a limb',
      };

  Widget _stepRow(int number, CalibrationStep step, String title, String hint, {bool last = false}) {
    final state = _c.steps[step]!;
    final running = state == CalibrationStepState.running;
    final detail = switch (state) {
      CalibrationStepState.running => _c.status,
      CalibrationStepState.done => _c.stepDetail[step] ?? 'Done',
      CalibrationStepState.failed => 'Failed',
      CalibrationStepState.pending => hint,
    };
    final Color tone = switch (state) {
      CalibrationStepState.done => AppColors.success,
      CalibrationStepState.failed => AppColors.danger,
      CalibrationStepState.running => AppColors.primary,
      CalibrationStepState.pending => AppColors.faint,
    };
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(color: running ? AppColors.primary : AppColors.border, width: running ? 1.4 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 30,
                  height: 30,
                  child: switch (state) {
                    CalibrationStepState.running => const Padding(
                        padding: EdgeInsets.all(5),
                        child: CircularProgressIndicator(strokeWidth: 2.6),
                      ),
                    CalibrationStepState.done => const CircleAvatar(
                        backgroundColor: AppColors.success,
                        child: Icon(Icons.check_rounded, color: Colors.white, size: 18)),
                    CalibrationStepState.failed => const CircleAvatar(
                        backgroundColor: AppColors.danger,
                        child: Icon(Icons.priority_high_rounded, color: Colors.white, size: 18)),
                    CalibrationStepState.pending => CircleAvatar(
                        backgroundColor: AppColors.primarySoft,
                        child: Text('$number',
                            style:
                                const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 13))),
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.ink)),
                      Text(detail,
                          style: TextStyle(
                              fontSize: 12.5,
                              color: state == CalibrationStepState.pending ? AppColors.muted : tone,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
            if (running && _c.progress != null) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: _c.progress!.clamp(0.0, 1.0),
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
                backgroundColor: AppColors.primarySoft,
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // Small pieces
  // ------------------------------------------------------------------

  Widget _chip(String label, IconData icon, bool selected, VoidCallback? onTap) {
    return Material(
      color: selected ? AppColors.primary : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: selected ? Colors.white : AppColors.inkSoft),
              const SizedBox(width: 8),
              Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: selected ? Colors.white : AppColors.ink, fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _notice(IconData icon, String text, Color color, Color background) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style:
                    const TextStyle(fontSize: 13, color: AppColors.inkSoft, height: 1.4, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }

  static String _n(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  static String _date(DateTime d) => DateFormat('d MMM yyyy, HH:mm').format(d);

  Future<void> _editStartPosition(Limb limb) async {
    final result = await showDialog<_StartPositionResult>(
      context: context,
      builder: (_) => _StartPositionDialog(limb: limb, initial: _c.startPositions[limb]!),
    );
    if (result == null || !mounted) return;
    try {
      if (result.reset) {
        await _c.resetStartPosition(limb);
      } else {
        await _c.saveStartPosition(limb, result.position!);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

class _StartPositionResult {
  const _StartPositionResult.position(RobotPosition this.position) : reset = false;
  const _StartPositionResult.reset()
      : position = null,
        reset = true;

  final RobotPosition? position;
  final bool reset;
}

class _StartPositionDialog extends StatefulWidget {
  const _StartPositionDialog({required this.limb, required this.initial});

  final Limb limb;
  final RobotPosition initial;

  @override
  State<_StartPositionDialog> createState() => _StartPositionDialogState();
}

class _StartPositionDialogState extends State<_StartPositionDialog> {
  late final List<TextEditingController> _fields = [
    for (final v in widget.initial.toList()) TextEditingController(text: _CalibrationSheetState._n(v)),
  ];
  String? _error;

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  void _save() {
    final values = _fields.map((f) => double.tryParse(f.text.trim())).toList();
    if (values.any((v) => v == null)) {
      setState(() => _error = 'Enter numbers for X, Y and Z.');
      return;
    }
    final p = RobotPosition(values[0]!, values[1]!, values[2]!);
    final error = RobotLimits.validateStartPosition(p);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_StartPositionResult.position(p));
  }

  @override
  Widget build(BuildContext context) {
    final d = LimbStartPositions.defaults[widget.limb]!;
    return AlertDialog(
      title: Text('${widget.limb.label} start position'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Where the robot waits for the patient before patient calibration, in cm. '
              'HOME is ${RobotPosition.home.label}. Default for ${widget.limb.label.toLowerCase()}: ${d.label}.',
              style: const TextStyle(color: AppColors.muted, height: 1.4),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _fields[i],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[-0-9.]'))],
                      decoration: InputDecoration(labelText: const ['X', 'Y', 'Z'][i], suffixText: 'cm'),
                    ),
                  ),
                ],
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(const _StartPositionResult.reset()),
          child: const Text('Use default'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
