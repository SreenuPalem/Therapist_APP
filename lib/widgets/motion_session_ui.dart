import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/motion.dart';
import '../theme/app_theme.dart';

/// Editable settings for one motion in a session.
///
/// Used by both Play Motion (recorded motions) and Trajectory (generated
/// paths), so both screens configure a motion with exactly the same options:
/// control mode, six directional thresholds, speed, sets, reps, rest between
/// sets, and the rest before the next motion.
class MotionSettings {
  PlaybackMode mode;
  List<double> thresholds;
  double speed;
  int sets;
  int reps;
  int setRestSeconds;
  int restAfterSeconds;

  MotionSettings({
    this.mode = PlaybackMode.passive,
    List<double>? thresholds,
    this.speed = 1.0,
    this.sets = 1,
    this.reps = 1,
    this.setRestSeconds = 0,
    this.restAfterSeconds = 30,
  }) : thresholds = thresholds ?? List<double>.filled(6, 1.0);

  MotionSettings copy() => MotionSettings(
        mode: mode,
        thresholds: List<double>.of(thresholds),
        speed: speed,
        sets: sets,
        reps: reps,
        setRestSeconds: setRestSeconds,
        restAfterSeconds: restAfterSeconds,
      );

  /// Copies everything except the rest before the next motion, which belongs
  /// to the gap between two motions rather than to the motion itself.
  void applyFrom(MotionSettings other) {
    mode = other.mode;
    thresholds = List<double>.of(other.thresholds);
    speed = other.speed;
    sets = other.sets;
    reps = other.reps;
    setRestSeconds = other.setRestSeconds;
  }

  void setMode(PlaybackMode m) {
    mode = m;
    if (m.needsThreshold) {
      thresholds = List<double>.filled(6, m.defaultThresholdKg);
    }
  }

  /// Returns a message when the settings cannot be sent to the device.
  String? validate() {
    if (mode.needsThreshold &&
        thresholds.any((v) => !v.isFinite || v <= 0 || v > 50)) {
      return 'Thresholds must be above 0 and at most 50 kg.';
    }
    if (speed < 0.5 || speed > 2.0) return 'Speed must be 0.5 to 2.0.';
    return null;
  }

  String get summary {
    final parts = <String>[
      mode.label,
      '$sets × $reps',
      '${speed.toStringAsFixed(2)}x',
      if (setRestSeconds > 0) '${setRestSeconds}s set rest',
    ];
    return parts.join('  •  ');
  }

  /// Rough seconds spent resting inside this motion.
  int get setRestTotal => setRestSeconds * (sets - 1);
}

String formatDuration(int seconds) {
  if (seconds < 60) return '${seconds}s';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return s == 0 ? '${m}m' : '${m}m ${s}s';
}

IconData modeIcon(PlaybackMode m) {
  switch (m) {
    case PlaybackMode.passive:
      return Icons.eco_outlined;
    case PlaybackMode.assistive:
      return Icons.volunteer_activism_outlined;
    case PlaybackMode.resistive:
      return Icons.shield_outlined;
    case PlaybackMode.triggered:
      return Icons.track_changes_outlined;
  }
}

Color modeColor(PlaybackMode m) {
  switch (m) {
    case PlaybackMode.passive:
      return AppColors.success;
    case PlaybackMode.assistive:
      return AppColors.primary;
    case PlaybackMode.resistive:
      return AppColors.warning;
    case PlaybackMode.triggered:
      return const Color(0xFF7C5CDB);
  }
}

/// Inline editor for one [MotionSettings]. Changes are written straight into
/// the settings object, then [onChanged] is called so the parent can redraw
/// summaries.
class MotionConfigEditor extends StatefulWidget {
  final MotionSettings settings;
  final VoidCallback onChanged;
  final bool enabled;
  final VoidCallback? onApplyToAll;

  /// Only sets, reps and rest between sets (for tests where the robot's
  /// mode and speed are fixed, such as Isokinetic).
  final bool countsOnly;

  const MotionConfigEditor({
    super.key,
    required this.settings,
    required this.onChanged,
    this.enabled = true,
    this.onApplyToAll,
    this.countsOnly = false,
  });

  @override
  State<MotionConfigEditor> createState() => _MotionConfigEditorState();
}

class _MotionConfigEditorState extends State<MotionConfigEditor> {
  late final List<TextEditingController> _thresholds;

  MotionSettings get s => widget.settings;

  @override
  void initState() {
    super.initState();
    _thresholds = List.generate(
      6,
      (i) => TextEditingController(text: _fmt(s.thresholds[i])),
    );
  }

  @override
  void didUpdateWidget(covariant MotionConfigEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncControllers();
  }

  void _syncControllers() {
    for (var i = 0; i < 6; i++) {
      final parsed = double.tryParse(_thresholds[i].text.trim());
      if (parsed != s.thresholds[i]) {
        _thresholds[i].text = _fmt(s.thresholds[i]);
      }
    }
  }

  @override
  void dispose() {
    for (final c in _thresholds) {
      c.dispose();
    }
    super.dispose();
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toString();

  void _update(VoidCallback fn) {
    setState(fn);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 620;
      final modePicker = _section(
        'Control mode',
        _ModePicker(
          value: s.mode,
          enabled: widget.enabled,
          onChanged: (m) => _update(() {
            s.setMode(m);
            _syncControllers();
          }),
        ),
      );
      final speed = _section(
        'Speed',
        _SpeedSlider(
          value: s.speed,
          enabled: widget.enabled,
          onChanged: (v) => _update(() => s.speed = v),
        ),
      );
      final counts = _section(
        'Sets, repetitions and rest between sets',
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            NumberStepper(
              label: 'Sets',
              value: s.sets,
              min: 1,
              max: 20,
              enabled: widget.enabled,
              onChanged: (v) => _update(() => s.sets = v),
            ),
            NumberStepper(
              label: 'Reps',
              value: s.reps,
              min: 1,
              max: 50,
              enabled: widget.enabled,
              onChanged: (v) => _update(() => s.reps = v),
            ),
            NumberStepper(
              label: 'Set rest',
              value: s.setRestSeconds,
              min: 0,
              max: 600,
              step: 5,
              suffix: 's',
              enabled: widget.enabled,
              onChanged: (v) => _update(() => s.setRestSeconds = v),
            ),
          ],
        ),
      );

      if (widget.countsOnly) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            counts,
            if (widget.onApplyToAll != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: widget.enabled ? widget.onApplyToAll : null,
                  icon: const Icon(Icons.copy_all_rounded, size: 18),
                  label: const Text('Use these settings for all motions'),
                ),
              ),
          ],
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          modePicker,
          if (s.mode.needsThreshold) ...[
            const SizedBox(height: 14),
            _section(
              'Force thresholds (kg)',
              _thresholdGrid(wide),
            ),
          ],
          const SizedBox(height: 14),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: speed),
                const SizedBox(width: 18),
                Expanded(child: counts),
              ],
            )
          else ...[
            speed,
            const SizedBox(height: 14),
            counts,
          ],
          if (widget.onApplyToAll != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: widget.enabled ? widget.onApplyToAll : null,
                icon: const Icon(Icons.copy_all_rounded, size: 18),
                label: const Text('Use these settings for all motions'),
              ),
            ),
          ],
        ],
      );
    });
  }

  Widget _section(String label, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppColors.inkSoft,
          ),
        ),
        const SizedBox(height: 8),
        child,
      ],
    );
  }

  Widget _thresholdGrid(bool wide) {
    Widget field(int i, String label) {
      return Expanded(
        child: TextField(
          controller: _thresholds[i],
          enabled: widget.enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          onChanged: (t) {
            final v = double.tryParse(t.trim());
            if (v != null) {
              s.thresholds[i] = v;
              widget.onChanged();
            }
          },
          decoration: InputDecoration(
            labelText: label,
            suffixText: 'kg',
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.sm),
              borderSide: const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadii.sm),
              borderSide: const BorderSide(color: AppColors.border),
            ),
          ),
        ),
      );
    }

    Widget motor(int m) {
      return Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppRadii.sm),
            ),
            child: Text(
              'M${m + 1}',
              style: const TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          field(m * 2, wide ? 'Fwd' : 'Forward'),
          const SizedBox(width: 8),
          field(m * 2 + 1, wide ? 'Back' : 'Backward'),
        ],
      );
    }

    if (wide) {
      return Row(
        children: [
          for (var m = 0; m < 3; m++) ...[
            Expanded(child: motor(m)),
            if (m < 2) const SizedBox(width: 14),
          ],
        ],
      );
    }
    return Column(
      children: [
        for (var m = 0; m < 3; m++) ...[
          motor(m),
          if (m < 2) const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _ModePicker extends StatelessWidget {
  final PlaybackMode value;
  final bool enabled;
  final ValueChanged<PlaybackMode> onChanged;

  const _ModePicker({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        children: [
          for (final m in PlaybackMode.values)
            Expanded(
              child: GestureDetector(
                onTap: enabled ? () => onChanged(m) : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: m == value ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    boxShadow: m == value
                        ? [BoxShadow(color: AppColors.navy.withOpacity(0.08), blurRadius: 8, offset: const Offset(0, 2))]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(modeIcon(m), size: 17, color: m == value ? modeColor(m) : AppColors.faint),
                      const SizedBox(width: 6),
                      Text(
                        m.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: m == value ? FontWeight.w600 : FontWeight.w500,
                          color: m == value ? AppColors.ink : AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SpeedSlider extends StatelessWidget {
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;

  const _SpeedSlider({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final label = value < 0.95
        ? 'Slower'
        : value > 1.05
            ? 'Faster'
            : 'Normal';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.speed_rounded, size: 20, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(
                '${value.toStringAsFixed(2)}x',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
              const Spacer(),
              for (final preset in const [0.75, 1.0, 1.5])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _Chip(
                    text: '${preset}x',
                    selected: (value - preset).abs() < 0.001,
                    onTap: enabled ? () => onChanged(preset) : null,
                  ),
                ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 5,
              activeTrackColor: AppColors.primary,
              inactiveTrackColor: AppColors.primarySoft,
              thumbColor: AppColors.primary,
              overlayColor: AppColors.primary.withOpacity(0.12),
            ),
            child: Slider(
              value: value.clamp(0.5, 2.0).toDouble(),
              min: 0.5,
              max: 2.0,
              divisions: 30,
              onChanged: enabled
                  ? (v) => onChanged(double.parse(v.toStringAsFixed(2)))
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String text;
  final bool selected;
  final VoidCallback? onTap;

  const _Chip({required this.text, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: selected ? AppColors.primary : AppColors.border),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.inkSoft,
          ),
        ),
      ),
    );
  }
}

/// Compact − value + control. Tapping the value lets the therapist type it.
class NumberStepper extends StatelessWidget {
  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final String? suffix;
  final bool enabled;
  final ValueChanged<int> onChanged;
  final bool dense;

  const NumberStepper({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.suffix,
    this.enabled = true,
    this.dense = false,
  });

  Future<void> _type(BuildContext context) async {
    var draft = '$value';
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            suffixText: suffix,
            helperText: 'Between $min and $max',
          ),
          onChanged: (v) => draft = v,
          onFieldSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(draft)),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (result != null) onChanged(result.clamp(min, max).toInt());
  }

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, int next) {
      final ok = enabled && next != value;
      return InkWell(
        onTap: ok ? () => onChanged(next) : null,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        child: Container(
          width: dense ? 30 : 36,
          height: dense ? 30 : 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: ok ? AppColors.primarySoft : AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppRadii.sm),
          ),
          child: Icon(icon, size: 18, color: ok ? AppColors.primary : AppColors.faint),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(dense ? 4 : 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(Icons.remove_rounded, (value - step).clamp(min, max).toInt()),
          InkWell(
            onTap: enabled ? () => _type(context) : null,
            child: SizedBox(
              width: dense ? 64 : 74,
              child: Column(
                children: [
                  Text(
                    suffix == 's' ? formatDuration(value) : '$value',
                    style: TextStyle(
                      fontSize: dense ? 14 : 16,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  if (!dense)
                    Text(label, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                ],
              ),
            ),
          ),
          btn(Icons.add_rounded, (value + step).clamp(min, max).toInt()),
        ],
      ),
    );
  }
}

/// One motion card inside a session list: number, name and a one-line
/// summary; tapping it expands the inline editor. Secondary actions sit in a
/// single overflow menu to keep the card calm.
class SessionMotionTile extends StatelessWidget {
  final int index;
  final String name;
  final String? detail;
  final IconData icon;
  final MotionSettings settings;
  final bool expanded;
  final bool enabled;
  final bool running;
  final bool done;
  final VoidCallback onToggle;
  final VoidCallback onRemove;
  final VoidCallback onChanged;
  final VoidCallback? onApplyToAll;
  final Widget? dragHandle;

  /// Extra overflow-menu entries: (label, icon, action).
  final List<(String, IconData, VoidCallback?)> menuActions;
  final bool countsOnly;

  const SessionMotionTile({
    super.key,
    required this.index,
    required this.name,
    required this.settings,
    required this.expanded,
    required this.onToggle,
    required this.onRemove,
    required this.onChanged,
    this.detail,
    this.icon = Icons.show_chart_rounded,
    this.enabled = true,
    this.running = false,
    this.done = false,
    this.onApplyToAll,
    this.dragHandle,
    this.menuActions = const [],
    this.countsOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final error = countsOnly ? null : settings.validate();
    final summary = [
      if (!countsOnly) settings.mode.label,
      '${settings.sets} ${settings.sets == 1 ? 'set' : 'sets'} × ${settings.reps} ${settings.reps == 1 ? 'rep' : 'reps'}',
      if (!countsOnly) '${settings.speed.toStringAsFixed(2)}x',
      if (settings.setRestSeconds > 0) '${formatDuration(settings.setRestSeconds)} set rest',
    ].join('  ·  ');

    final badgeColor = done
        ? AppColors.success
        : running
            ? AppColors.success
            : AppColors.primary;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(
          color: running
              ? AppColors.success
              : expanded
                  ? AppColors.primary.withOpacity(0.55)
                  : Colors.transparent,
          width: 1.4,
        ),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: badgeColor.withOpacity(0.10),
                      shape: BoxShape.circle,
                    ),
                    child: done
                        ? const Icon(Icons.check_rounded, size: 18, color: AppColors.success)
                        : Text(
                            '${index + 1}',
                            style: TextStyle(color: badgeColor, fontWeight: FontWeight.w700, fontSize: 14),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15.5,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            if (detail != null) ...[
                              const SizedBox(width: 8),
                              Text(detail!, style: const TextStyle(fontSize: 12, color: AppColors.faint)),
                            ],
                            if (running) ...[
                              const SizedBox(width: 8),
                              const _Tag(text: 'Running', color: AppColors.success),
                            ],
                            if (error != null) ...[
                              const SizedBox(width: 8),
                              const _Tag(text: 'Check settings', color: AppColors.danger),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (!countsOnly) ...[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: modeColor(settings.mode),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 7),
                            ],
                            Flexible(
                              child: Text(
                                summary,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.expand_more_rounded, color: AppColors.faint),
                  ),
                  PopupMenuButton<int>(
                    tooltip: 'More',
                    enabled: enabled,
                    icon: const Icon(Icons.more_horiz_rounded, color: AppColors.faint),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                    onSelected: (i) {
                      if (i == -1) {
                        onRemove();
                      } else if (i == -2) {
                        onApplyToAll?.call();
                      } else {
                        menuActions[i].$3?.call();
                      }
                    },
                    itemBuilder: (_) => [
                      for (var i = 0; i < menuActions.length; i++)
                        PopupMenuItem(
                          value: i,
                          enabled: menuActions[i].$3 != null,
                          child: Row(children: [
                            Icon(menuActions[i].$2, size: 19, color: AppColors.inkSoft),
                            const SizedBox(width: 10),
                            Text(menuActions[i].$1),
                          ]),
                        ),
                      if (onApplyToAll != null)
                        const PopupMenuItem(
                          value: -2,
                          child: Row(children: [
                            Icon(Icons.copy_all_rounded, size: 19, color: AppColors.inkSoft),
                            SizedBox(width: 10),
                            Text('Use settings for all motions'),
                          ]),
                        ),
                      const PopupMenuItem(
                        value: -1,
                        child: Row(children: [
                          Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.danger),
                          SizedBox(width: 10),
                          Text('Remove', style: TextStyle(color: AppColors.danger)),
                        ]),
                      ),
                    ],
                  ),
                  if (dragHandle != null) dragHandle!,
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(error, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
                    ),
                  if (expanded)
                    MotionConfigEditor(
                      settings: settings,
                      onChanged: onChanged,
                      enabled: enabled,
                      countsOnly: countsOnly,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;

  const _Tag({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

/// The gap between two motions: a quiet line with an editable rest pill.
class RestBetweenConnector extends StatelessWidget {
  final int seconds;
  final bool enabled;
  final bool active;
  final int? remaining;
  final ValueChanged<int> onChanged;

  const RestBetweenConnector({
    super.key,
    required this.seconds,
    required this.onChanged,
    this.enabled = true,
    this.active = false,
    this.remaining,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.mint : AppColors.muted;
    Widget step(IconData icon, int next) {
      final ok = enabled && next != seconds;
      return InkWell(
        customBorder: const CircleBorder(),
        onTap: ok ? () => onChanged(next) : null,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 16, color: ok ? AppColors.primary : AppColors.faint),
        ),
      );
    }

    return SizedBox(
      height: 48,
      child: Row(
        children: [
          const SizedBox(width: 32),
          Container(width: 2, color: active ? AppColors.mint : AppColors.divider),
          const SizedBox(width: 20),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
            decoration: BoxDecoration(
              color: active ? AppColors.mintSoft : Colors.white,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(color: active ? AppColors.mint.withOpacity(0.4) : AppColors.divider),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.timer_outlined, size: 15, color: color),
                const SizedBox(width: 6),
                Text(
                  active && remaining != null
                      ? 'Resting · ${formatDuration(remaining!)} left'
                      : 'Rest ${formatDuration(seconds)}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: active ? AppColors.mint : AppColors.inkSoft),
                ),
                const SizedBox(width: 4),
                step(Icons.remove_rounded, (seconds - 5).clamp(0, 900).toInt()),
                step(Icons.add_rounded, (seconds + 5).clamp(0, 900).toInt()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Summary + primary action shown at the bottom of a session builder.
class SessionActionBar extends StatelessWidget {
  final int motionCount;
  final int totalReps;
  final int totalRestSeconds;
  final String startLabel;
  final bool running;
  final VoidCallback? onStart;
  final VoidCallback? onStop;
  final List<Widget> leading;

  const SessionActionBar({
    super.key,
    required this.motionCount,
    required this.totalReps,
    required this.totalRestSeconds,
    required this.onStart,
    this.onStop,
    this.running = false,
    this.startLabel = 'Start Session',
    this.leading = const [],
  });

  @override
  Widget build(BuildContext context) {
    Widget stat(String value, String label) => Padding(
          padding: const EdgeInsets.only(right: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink)),
              Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, c) {
          final narrow = c.maxWidth < 560;
          final button = running
              ? FilledButton.icon(
                  onPressed: onStop,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Stop'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.danger,
                    minimumSize: const Size(160, 54),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                  ),
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: onStart == null ? AppColors.border : AppColors.primary,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    boxShadow: onStart == null ? null : AppShadows.raised,
                  ),
                  child: FilledButton.icon(
                    onPressed: onStart,
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(startLabel),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      disabledBackgroundColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                      minimumSize: const Size(200, 54),
                      textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                    ),
                  ),
                );
          return Row(
            children: [
              ...leading,
              if (!narrow) ...[
                stat('$motionCount', motionCount == 1 ? 'motion' : 'motions'),
                stat('$totalReps', 'total reps'),
                stat(formatDuration(totalRestSeconds), 'planned rest'),
              ] else
                stat('$motionCount', 'motions'),
              const Spacer(),
              button,
            ],
          );
        }),
      ),
    );
  }
}
