import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../models/motion.dart';
import '../models/robot_calibration.dart';
import '../models/session_plan.dart';
import '../services/ble_link.dart';
import '../services/calibration_controller.dart';
import '../services/motion_storage.dart';
import '../services/patient_store.dart';
import '../services/session_log.dart';
import '../services/unity_position_link.dart';
import '../theme/app_theme.dart';
import '../widgets/calibration_sheet.dart';
import '../widgets/motion_session_ui.dart';
import '../widgets/patient_picker_dialog.dart';
import 'bluetooth_screen.dart';
import 'elastic_test_screen.dart';
import 'free_mode_screen.dart';
import 'home_screen.dart';
import 'isokinetic_test_screen.dart';
import 'isometric_test_screen.dart';
import 'play_motion_configure_screen.dart';
import 'play_motion_list_screen.dart';
import 'playing_motion_screen.dart';
import 'patients_screen.dart';
import 'strength_test_mode_screen.dart';
import 'trajectory_mode_screen.dart';

enum _Section { dashboard, sessions, patients, library, reports }

/// Single modes on the Dashboard overview. Each opens inside the page.
enum _Quick { none, play, trajectory, free, strength }

/// Therapy dashboard. "Sessions" is the Build Session page: pick modes,
/// set each step up on the right, and run the whole session. Every mode
/// opens inside this page; the side menu stays in place.
class DashboardScreen extends StatefulWidget {
  final String patientName;
  final String therapistName;

  const DashboardScreen({
    super.key,
    required this.patientName,
    this.therapistName = 'Therapist',
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final GlobalKey<NavigatorState> _nav = GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _runNav = GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> _libNav = GlobalKey<NavigatorState>();

  /// Bumped on every change so pages inside nested navigators redraw.
  final ValueNotifier<int> _tick = ValueNotifier(0);

  _Section _section = _Section.sessions;
  _Quick _quick = _Quick.none;
  int _visit = 0;

  // Session
  final List<SessionStep> _steps = [];
  final TextEditingController _name = TextEditingController();
  Key? _selected;
  bool _autoRepeat = false;

  // Data for pickers
  List<SavedMotion> _motions = [];
  List<SavedTrajectory> _paths = [];
  List<SessionTemplate> _templates = [];
  List<TherapySession> _history = [];

  // Runner
  bool _running = false;
  bool _stopRequested = false;
  int _runIndex = -1;
  int _round = 1;
  final Set<int> _doneSteps = {};

  StreamSubscription<bool>? _connSub;

  @override
  void initState() {
    super.initState();
    _name.text = '${widget.patientName.split(' ').first} – ${DateFormat('d MMM').format(DateTime.now())}';
    _connSub = BleLink.instance.connectionState.listen((_) {
      if (mounted) _update(() {});
    });
    _loadData();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _name.dispose();
    _tick.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    List<SavedMotion> motions = [];
    List<SavedTrajectory> paths = [];
    List<SessionTemplate> templates = [];
    List<TherapySession> history = [];
    try {
      motions = await MotionStorage.instance.listAll();
    } catch (_) {}
    try {
      paths = await loadSavedTrajectories();
    } catch (_) {}
    try {
      templates = await SessionTemplateStore.instance.list();
    } catch (_) {}
    try {
      final pid = PatientStore.instance.activePatient.value?.id;
      history = (await SessionLogStorage.instance.listAll()).where((s) => s.patientId == pid).toList();
    } catch (_) {}
    if (!mounted) return;
    _update(() {
      _motions = motions;
      _paths = paths;
      _templates = templates;
      _history = history;
    });
  }

  void _update(VoidCallback f) {
    setState(f);
    _tick.value++;
  }

  void _snack(String msg, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        action: action,
        persist: false,
        duration: const Duration(seconds: 4),
      ));
  }

  SessionStep? get _sel => _steps.where((s) => s.key == _selected).firstOrNull;

  // ---------------------------------------------------------------------
  // Navigation inside the page
  // ---------------------------------------------------------------------

  void _go(_Section s) {
    if (s == _section) return;
    _update(() {
      _section = s;
      _visit++;
    });
    if (s == _Section.dashboard || s == _Section.sessions) _loadData();
  }

  PageRouteBuilder<T> _route<T>(Widget page) => PageRouteBuilder<T>(
        pageBuilder: (_, __, ___) => page,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 180),
        transitionsBuilder: (_, a, __, child) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(a),
            child: child,
          ),
        ),
      );

  Future<T?> _push<T>(GlobalKey<NavigatorState> key, Widget page) {
    final nav = key.currentState!;
    nav.popUntil((r) => r.isFirst);
    return nav.push<T>(_route<T>(page));
  }

  Future<void> _openQuick(_Quick q) async {
    if (_running) {
      _snack('A session is running. Stop it first.');
      return;
    }
    if (q == _Quick.none) {
      _nav.currentState?.popUntil((r) => r.isFirst);
      _update(() => _quick = _Quick.none);
      return;
    }
    _update(() => _quick = q);
    final page = switch (q) {
      _Quick.play => const PlayMotionListScreen(),
      _Quick.trajectory => const TrajectoryModeScreen(),
      _Quick.free => FreeModeScreen(patientName: widget.patientName, popOnDone: true),
      _Quick.strength => const StrengthTestModeScreen(),
      _Quick.none => const SizedBox(),
    };
    await _push<void>(_nav, page);
    if (!mounted) return;
    if (_quick == q) _update(() => _quick = _Quick.none);
    _loadData();
  }

  Future<void> _handleBack() async {
    if (_section == _Section.library && (await _libNav.currentState?.maybePop() ?? false)) return;
    if (_section == _Section.sessions && _running) {
      await _runNav.currentState?.maybePop();
      return;
    }
    if (_section == _Section.dashboard && (await _nav.currentState?.maybePop() ?? false)) return;
    if (_section != _Section.sessions) _go(_Section.sessions);
  }

  /// Closes any single mode that is open, so the robot is free for a
  /// calibration move.
  void _closeQuickMode() {
    _nav.currentState?.popUntil((r) => r.isFirst);
    if (_quick != _Quick.none) _update(() => _quick = _Quick.none);
  }

  /// Picks the next patient while Therabot stays connected, then runs
  /// HOME, limb + LUT, start position and patient calibration.
  Future<void> _changePatient() async {
    if (_running) {
      _snack('Stop the session before changing patient.');
      return;
    }
    final current = PatientStore.instance.activePatient.value;
    final next = await showPatientPicker(context, currentPatientId: current?.id);
    if (next == null || !mounted) return;

    final updated = next.copyWith(lastSessionAt: DateTime.now());

    if (!BleLink.instance.isConnected) {
      // Nothing to keep: set the robot up from scratch for this patient.
      await PatientStore.instance.updatePatient(updated);
      PatientStore.instance.setActivePatient(updated);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => BluetoothScreen(
          therapistName: widget.therapistName,
          patientName: updated.name,
          patientId: updated.id,
        ),
      ));
      return;
    }

    _closeQuickMode();
    final status = await showCalibrationSheet(
      context,
      mode: CalibrationMode.changePatient,
      patientName: updated.name,
      initialSide: updated.affectedSide.isEmpty ? null : _sideFrom(updated.affectedSide),
    );
    if (status == null || !mounted) return;

    await PatientStore.instance.updatePatient(updated);
    PatientStore.instance.setActivePatient(updated);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => DashboardScreen(patientName: updated.name, therapistName: widget.therapistName),
    ));
  }

  static String? _sideFrom(String affectedSide) {
    final v = affectedSide.toLowerCase();
    if (v.contains('left')) return 'Left';
    if (v.contains('right')) return 'Right';
    return null;
  }

  /// Runs patient calibration again for the same patient, at any time
  /// outside a running session.
  Future<void> _recalibrate() async {
    if (_running) {
      _snack('Stop the session before recalibrating.');
      return;
    }
    if (!BleLink.instance.isConnected) {
      _snack('Connect Therabot first.');
      return;
    }
    _closeQuickMode();
    final status = await showCalibrationSheet(
      context,
      mode: CalibrationMode.recalibrate,
      patientName: widget.patientName,
    );
    if (status != null && mounted) {
      _update(() {});
      _snack('Patient recalibrated (${status.limb.label}).');
    }
  }

  // ---------------------------------------------------------------------
  // Session actions
  // ---------------------------------------------------------------------

  void _addStep(StepKind kind) {
    if (_running) return;
    final step = SessionStep(kind: kind);
    if (kind == StepKind.trajectory && _paths.isNotEmpty) {
      step.refId = _paths.first.name;
      step.refName = _paths.first.name;
    }
    if (kind == StepKind.playMotion && _motions.isNotEmpty) {
      step.refId = _motions.first.id;
      step.refName = _motions.first.name;
    }
    _update(() {
      _steps.add(step);
      _selected = step.key;
    });
  }

  void _duplicate(SessionStep s) {
    final i = _steps.indexOf(s);
    final c = s.copy();
    _update(() {
      _steps.insert(i + 1, c);
      _selected = c.key;
    });
  }

  void _remove(SessionStep s) {
    final i = _steps.indexOf(s);
    _update(() {
      _steps.removeAt(i);
      if (_selected == s.key) _selected = null;
    });
    _snack('${s.title} removed',
        action: SnackBarAction(label: 'Undo', onPressed: () => _update(() => _steps.insert(i, s))));
  }

  void _clearAll() {
    if (_steps.isEmpty) return;
    final old = List.of(_steps);
    _update(() {
      _steps.clear();
      _selected = null;
    });
    _snack('Session cleared',
        action: SnackBarAction(label: 'Undo', onPressed: () => _update(() => _steps.addAll(old))));
  }

  int get _totalSeconds {
    var t = 0;
    for (var i = 0; i < _steps.length; i++) {
      t += _steps[i].estimateSeconds();
      if (i == _steps.length - 1) t -= _steps[i].restAfter; // no rest after the last step
    }
    return t < 0 ? 0 : t;
  }

  Future<void> _saveTemplate() async {
    if (_steps.isEmpty) {
      _snack('Add steps before saving a template.');
      return;
    }
    final c = TextEditingController(text: _name.text.trim());
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save as template'),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Template name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await SessionTemplateStore.instance.save(SessionTemplate(name, DateTime.now(), [for (final s in _steps) s.copy()]));
    await _loadData();
    _snack('Template "$name" saved');
  }

  void _loadTemplate(SessionTemplate t) {
    if (_running) return;
    _update(() {
      _steps
        ..clear()
        ..addAll(t.steps.map((s) => s.copy()));
      _name.text = t.name;
      _selected = _steps.isEmpty ? null : _steps.first.key;
      _section = _Section.sessions;
    });
    _snack('Loaded "${t.name}" • ${t.steps.length} steps');
  }

  // ---------------------------------------------------------------------
  // Runner: runs each step on its existing mode page, in order, inside
  // this page. Timed steps start and stop by themselves.
  // ---------------------------------------------------------------------

  Future<void> _startSession() async {
    if (_running) return;
    if (_steps.isEmpty) {
      _snack('Add at least one step to the session.');
      return;
    }
    for (var i = 0; i < _steps.length; i++) {
      final err = _steps[i].validate();
      if (err != null) {
        _update(() => _selected = _steps[i].key);
        _snack('Step ${i + 1} (${_steps[i].title}): $err');
        return;
      }
    }
    final needsRobot = _steps.any((s) => s.kind != StepKind.rest);
    if (needsRobot && !BleLink.instance.isConnected) {
      _snack('Connect the Therabot first (Device setup).');
      return;
    }

    _update(() {
      _running = true;
      _stopRequested = false;
      _round = 1;
      _runIndex = -1;
      _doneSteps.clear();
    });
    // Let the run area (and its navigator) appear before the first step.
    await WidgetsBinding.instance.endOfFrame;

    try {
      do {
        for (var i = 0; i < _steps.length; i++) {
          if (_stopRequested || !mounted) break;
          _update(() => _runIndex = i);
          await _runStep(_steps[i]);
          if (_stopRequested || !mounted) break;
          _update(() => _doneSteps.add(i));
          final last = i == _steps.length - 1;
          final rest = _steps[i].restAfter;
          if (!last && rest > 0) {
            await _push<void>(_runNav, _RestView(seconds: rest, next: _steps[i + 1].title));
          }
        }
        if (_autoRepeat && !_stopRequested && mounted) {
          _update(() {
            _round++;
            _doneSteps.clear();
          });
        }
      } while (_autoRepeat && !_stopRequested && mounted);
    } finally {
      if (mounted) {
        final stopped = _stopRequested;
        _update(() {
          _running = false;
          _runIndex = -1;
        });
        _snack(stopped ? 'Session stopped.' : 'Session complete • ${_steps.length} steps done.');
        _loadData();
      }
    }
  }

  /// Streams the robot position to the Unity computer during steps that
  /// have a game but whose page does not do it already (Free Mode does).
  Future<void> _gameStream(SessionStep s, bool on) async {
    if (s.game == 'none' || s.kind == StepKind.freeMode || s.kind == StepKind.rest) return;
    try {
      if (on) {
        UnityPositionLink.instance.setUnityDevice(ip: s.unityIp, port: 5005);
        await UnityPositionLink.instance.start();
      } else {
        await UnityPositionLink.instance.stop();
      }
    } catch (_) {}
  }

  Future<void> _runStep(SessionStep s) async {
    await _gameStream(s, true);
    try {
      switch (s.kind) {
        case StepKind.trajectory:
          final path = _paths.where((p) => p.name == s.refId).firstOrNull;
          if (path == null) {
            _snack('Saved path "${s.refName}" was not found. Skipping.');
            return;
          }
          await _push<bool>(
              _runNav,
              TrajectoryModeScreen(
                initialPlan: [TrajectoryPlanItem(path.name, path.points, s.settings)],
                autoStart: true,
                closeWhenDone: true,
              ));
        case StepKind.playMotion:
          final m = _motions.where((e) => e.id == s.refId).firstOrNull;
          if (m == null) {
            _snack('Motion "${s.refName}" was not found. Skipping.');
            return;
          }
          final st = s.settings;
          await _push<bool>(
              _runNav,
              PlayingMotionScreen(
                configurations: [
                  MotionPlaybackConfig(
                    motion: m,
                    mode: st.mode,
                    thresholdKg: st.mode.needsThreshold ? st.thresholds.first : 0,
                    directionalThresholds:
                        st.mode.needsThreshold ? List<double>.of(st.thresholds) : const [1, 1, 1, 1, 1, 1],
                    speedFactor: st.speed,
                    sets: st.sets,
                    reps: st.reps,
                    restSeconds: st.setRestSeconds,
                    restAfterMotionSeconds: 0,
                  ),
                ],
                restBetweenMotions: 0,
                closeWhenDone: true,
              ));
        case StepKind.freeMode:
          await _push<bool>(
              _runNav,
              FreeModeScreen(
                patientName: widget.patientName,
                popOnDone: true,
                autoStart: true,
                runSeconds: s.plannedMinutes * 60,
                preset: FreeModePreset(
                  mode: s.variant,
                  thresholds: List.of(s.freeThresholds),
                  limitsCm: List.of(s.limitsCm),
                  speed: s.freeSpeed,
                  motionSpeed: s.motionSpeed,
                  pathName: s.refId,
                  unityIp: s.unityIp,
                ),
              ));
        case StepKind.strength:
          final Widget page;
          switch (s.variant) {
            case 'elastic':
              page = ElasticTestScreen(
                initialKg: s.elasticInitialKg,
                incrementKg: s.elasticIncrementKg,
                autoStart: true,
                runSeconds: s.plannedMinutes * 60,
              );
            case 'isokinetic':
              final m = _motions.where((e) => e.id == s.refId).firstOrNull;
              if (m == null) {
                _snack('Motion "${s.refName}" was not found. Skipping.');
                return;
              }
              page = IsokineticTestScreen(presetMotion: m, presetSettings: s.settings, autoStart: true);
            default:
              page = IsometricTestScreen(runSeconds: s.plannedMinutes * 60);
          }
          await _push<bool>(_runNav, page);
        case StepKind.rest:
          await _push<void>(_runNav, _RestView(seconds: s.restSeconds, next: _nextTitleAfter(s)));
      }
    } finally {
      await _gameStream(s, false);
    }
  }

  String? _nextTitleAfter(SessionStep s) {
    final i = _steps.indexOf(s);
    return i >= 0 && i < _steps.length - 1 ? _steps[i + 1].title : null;
  }

  /// Leaves the current step the same way its own back button does, so a
  /// page that is still moving the robot can ask to stop first.
  Future<void> _nextStep() async {
    await _runNav.currentState?.maybePop();
  }

  Future<void> _stopSession() async {
    _stopRequested = true;
    await _runNav.currentState?.maybePop();
    if (mounted) _update(() {});
  }

  // ---------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: LayoutBuilder(builder: (context, c) {
            final compactMenu = c.maxWidth < 1100 || (_section == _Section.sessions && c.maxWidth < 1440);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Sidebar(
                  compact: compactMenu,
                  section: _section,
                  patientName: widget.patientName,
                  therapistName: widget.therapistName,
                  connected: BleLink.instance.isConnected,
                  deviceName: BleLink.instance.deviceName,
                  onSelect: _go,
                  onSettings: () => showTherabotSettings(context, widget.therapistName, 'Therabot'),
                  onChangePatient: _changePatient,
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(compactMenu ? 16 : 24, 14, compactMenu ? 16 : 24, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _header(),
                        const SizedBox(height: 14),
                        Expanded(
                          child: IndexedStack(
                            index: _section.index,
                            children: [
                              _dashboardArea(),
                              _running ? _runArea() : _buildPage(),
                              _section == _Section.patients
                                  ? _clip(PatientsScreen(
                                      key: ValueKey('patients-$_visit'),
                                      therapistName: widget.therapistName,
                                      view: PatientsView.management,
                                      initialPatientId: PatientStore.instance.activePatient.value?.id,
                                      embedded: true,
                                      onOpenAnalytics: (_) => _go(_Section.reports),
                                    ))
                                  : const SizedBox(),
                              _clip(Navigator(
                                key: _libNav,
                                onGenerateRoute: (_) =>
                                    MaterialPageRoute(builder: (_) => const PlayMotionListScreen()),
                              )),
                              _section == _Section.reports
                                  ? _clip(PatientsScreen(
                                      key: ValueKey('reports-$_visit'),
                                      therapistName: widget.therapistName,
                                      view: PatientsView.analytics,
                                      initialPatientId: PatientStore.instance.activePatient.value?.id,
                                      embedded: true,
                                    ))
                                  : const SizedBox(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _clip(Widget child) => ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        child: child,
      );

  Widget _header() {
    final (title, sub) = switch (_section) {
      _Section.dashboard => ('Dashboard', 'Run a single mode, or reuse a saved session'),
      _Section.sessions => _running
          ? ('Session running', 'Steps run in order. Timed steps start and stop by themselves.')
          : ('Build Session', 'Create a multi-step rehabilitation program with different modes and games'),
      _Section.patients => ('Patients', 'Patient list, profiles and notes'),
      _Section.library => ('Motion Library', 'Record, manage and play saved motions'),
      _Section.reports => ('Reports', 'Progress, assessments and history'),
    };
    final connected = BleLink.instance.isConnected;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.ink, letterSpacing: -0.6)),
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (connected) ...[
          _recalibrateButton(),
          const SizedBox(width: 10),
        ],
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: AppColors.border),
            boxShadow: AppShadows.card,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: connected ? AppColors.success : AppColors.faint,
                ),
              ),
              const SizedBox(width: 9),
              ValueListenableBuilder<RobotCalibrationStatus?>(
                valueListenable: BleLink.instance.calibration,
                builder: (context, cal, _) => Text(
                  !connected ? 'Not connected' : (cal == null ? 'Therabot' : 'Therabot · ${cal.limb.label}'),
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _recalibrateButton() {
    final narrow = MediaQuery.sizeOf(context).width < 1000;
    const style = TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 14);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.pill));
    if (narrow) {
      return Tooltip(
        message: 'Recalibrate patient',
        child: OutlinedButton(
          onPressed: _recalibrate,
          style: OutlinedButton.styleFrom(
            backgroundColor: Colors.white,
            side: const BorderSide(color: AppColors.border),
            shape: shape,
            padding: const EdgeInsets.all(12),
            minimumSize: const Size(46, 46),
          ),
          child: const Icon(Icons.tune_rounded, size: 20),
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: _recalibrate,
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        side: const BorderSide(color: AppColors.border),
        shape: shape,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        textStyle: style,
      ),
      icon: const Icon(Icons.tune_rounded, size: 19),
      label: const Text('Recalibrate'),
    );
  }

  // ---------------------------------------------------------------------
  // Dashboard overview: single modes, saved sessions, recent sessions
  // ---------------------------------------------------------------------

  Widget _dashboardArea() {
    final cards = [
      (_Quick.play, Icons.play_arrow_rounded, 'Quick Play', 'Run saved motions', const Color(0xFF3B9BF5)),
      (_Quick.trajectory, Icons.timeline_rounded, 'Trajectory', 'Build and run paths', const Color(0xFF14B8A6)),
      (_Quick.free, Icons.all_inclusive_rounded, 'Free Mode', 'Force guided movement', const Color(0xFF7C5CDB)),
      (_Quick.strength, Icons.fitness_center_rounded, 'Strength Test', 'Isometric / Isokinetic /\nElastic',
          const Color(0xFF12A06A)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, c) {
          final tiles = [
            _ModeCard(
              icon: Icons.add_rounded,
              title: 'Build Session',
              subtitle: 'Multi-step program\nwith games',
              color: AppColors.primary,
              selected: true,
              filled: true,
              onTap: () => _go(_Section.sessions),
            ),
            for (final (q, icon, title, sub, color) in cards)
              _ModeCard(
                icon: icon,
                title: title,
                subtitle: sub,
                color: color,
                selected: _quick == q,
                filled: false,
                onTap: () => _openQuick(_quick == q ? _Quick.none : q),
              ),
          ];
          final fits = c.maxWidth / tiles.length >= 172 * _grow(context);
          return SizedBox(
            height: 132 * _grow(context),
            child: fits
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < tiles.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(child: tiles[i]),
                      ],
                    ],
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: tiles.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, i) => SizedBox(width: 190 * _grow(context), child: tiles[i]),
                  ),
          );
        }),
        const SizedBox(height: 14),
        Expanded(
          child: _clip(Navigator(
            key: _nav,
            onGenerateRoute: (_) => PageRouteBuilder(
              pageBuilder: (_, __, ___) =>
                  ValueListenableBuilder<int>(valueListenable: _tick, builder: (_, __, ___) => _overview()),
            ),
          )),
        ),
      ],
    );
  }

  Widget _overview() {
    return Material(
      color: Colors.white,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Saved sessions',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 4),
          const Text('Templates saved from Build Session. Load one to run it again.',
              style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 12),
          if (_templates.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text('No templates yet.', style: TextStyle(color: AppColors.faint)),
            ),
          for (final t in _templates)
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.md),
                side: const BorderSide(color: AppColors.border),
              ),
              child: ListTile(
                leading: const Icon(Icons.layers_outlined, color: AppColors.primary),
                title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${t.steps.length} steps  ·  ${t.steps.map((s) => s.kind.short).join(', ')}',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(onPressed: () => _loadTemplate(t), child: const Text('Load')),
                    IconButton(
                      tooltip: 'Delete template',
                      icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                      onPressed: () async {
                        await SessionTemplateStore.instance.delete(t.name);
                        _loadData();
                      },
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 18),
          Text('Recent sessions · ${widget.patientName}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 8),
          if (_history.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Text('No sessions recorded yet for this patient.', style: TextStyle(color: AppColors.faint)),
            ),
          for (final h in _history.take(20))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: AppColors.primarySoft,
                child: Icon(h.completed ? Icons.check_rounded : Icons.stop_rounded, color: AppColors.primary),
              ),
              title: Text(h.mode, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(h.summary, maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Text(
                '${DateFormat('d MMM, HH:mm').format(h.startedAt)}\n${_fmt(h.duration.inSeconds)}',
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Build Session page
  // ---------------------------------------------------------------------

  Widget _buildPage() {
    return LayoutBuilder(builder: (context, c) {
      final g = _grow(context);
      final wide = c.maxWidth >= 980 * g && c.maxHeight >= 560;
      final tiles = _kindTiles(c.maxWidth);
      final bottom = _bottomBar(c.maxWidth >= 880 * g);
      if (wide) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tiles,
            const SizedBox(height: 14),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _sequencePanel()),
                        const SizedBox(height: 12),
                        _statsBar(),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(flex: 11, child: _editorPanel(scroll: true)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            bottom,
          ],
        );
      }
      // Portrait / small screens: one scrolling page, bottom bar pinned.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                tiles,
                const SizedBox(height: 14),
                _sequencePanel(shrink: true),
                const SizedBox(height: 12),
                _statsBar(),
                const SizedBox(height: 12),
                _editorPanel(scroll: false),
                const SizedBox(height: 12),
              ],
            ),
          ),
          const SizedBox(height: 10),
          bottom,
        ],
      );
    });
  }

  Widget _kindTiles(double width) {
    final g = _grow(context);
    final kinds = StepKind.values;
    final selKind = _sel?.kind;
    Widget tile(StepKind k) {
      final on = selKind == k;
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          onTap: () => _addStep(k),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.lg),
              gradient: on ? const LinearGradient(colors: [Color(0xFF3B9BF5), Color(0xFF1E6FD9)]) : null,
              color: on ? null : Colors.white,
              border: Border.all(color: on ? const Color(0xFF9CC8FA) : AppColors.border, width: on ? 2 : 1),
              boxShadow: on ? AppShadows.raised : AppShadows.card,
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: on ? Colors.white.withOpacity(0.2) : k.color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(k.icon, color: on ? Colors.white : k.color, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(k.short,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800, color: on ? Colors.white : AppColors.ink)),
                      Text(k.blurb,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12, height: 1.25, color: on ? Colors.white70 : AppColors.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final fits = width / kinds.length >= 190 * g;
    return SizedBox(
      height: 82 * g,
      child: fits
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < kinds.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: tile(kinds[i])),
                ],
              ],
            )
          : ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kinds.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) => SizedBox(width: 205 * g, child: tile(kinds[i])),
            ),
    );
  }

  BoxDecoration get _panelBox => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: AppColors.divider),
        boxShadow: AppShadows.card,
      );

  Widget _sequencePanel({bool shrink = false}) {
    final list = _steps.isEmpty
        ? _emptySequence()
        : ReorderableListView.builder(
            shrinkWrap: shrink,
            physics: shrink ? const NeverScrollableScrollPhysics() : null,
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
            itemCount: _steps.length,
            onReorder: (a, b) {
              if (_running) return;
              _update(() {
                if (b > a) b -= 1;
                _steps.insert(b, _steps.removeAt(a));
              });
            },
            footer: _addStepButton(),
            itemBuilder: (_, i) => _stepRow(i, _steps[i]),
          );
    return Container(
      decoration: _panelBox,
      child: Column(
        mainAxisSize: shrink ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration:
                      BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.account_tree_outlined, color: AppColors.primary),
                ),
                const SizedBox(width: 12),
                const Text('Session Sequence',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.ink)),
                const SizedBox(width: 6),
                Flexible(
                  child: Text('(${_steps.length} Step${_steps.length == 1 ? '' : 's'})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, color: AppColors.muted)),
                ),
                const Spacer(),
                if (_steps.isNotEmpty)
                  IconButton(
                    tooltip: 'Clear all',
                    onPressed: _clearAll,
                    icon: const Icon(Icons.delete_sweep_outlined, color: AppColors.danger),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.divider),
          const SizedBox(height: 10),
          shrink ? list : Expanded(child: list),
        ],
      ),
    );
  }

  Widget _emptySequence() {
    return ListView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      children: [
        const Icon(Icons.playlist_add_rounded, size: 46, color: AppColors.faint),
        const SizedBox(height: 8),
        const Text('No steps yet',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
        const SizedBox(height: 4),
        const Text('Tap a mode above to add it. Steps run in order, with rest between them.',
            textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 16),
        _addStepButton(),
      ],
    );
  }

  Widget _addStepButton() {
    return Padding(
      key: const ValueKey('add-step'),
      padding: const EdgeInsets.only(top: 4),
      child: PopupMenuButton<StepKind>(
        tooltip: 'Add step',
        useRootNavigator: true,
        onSelected: _addStep,
        itemBuilder: (_) => [
          for (final k in StepKind.values)
            PopupMenuItem(
              value: k,
              child: Row(children: [Icon(k.icon, color: k.color), const SizedBox(width: 10), Text(k.label)]),
            ),
        ],
        child: CustomPaint(
          painter: _DashedBorder(color: AppColors.primary.withOpacity(0.45)),
          child: const SizedBox(
            height: 58,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Text('Add Step',
                    style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary, fontSize: 16)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepRow(int i, SessionStep s) {
    final sel = _selected == s.key;
    final color = s.kind.color;
    final game = s.game == 'none' ? null : gameById(s.game);
    final facts = s.facts.where((f) => game == null || f != game.name).toList();
    return Padding(
      key: s.key,
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: i,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 2, vertical: 8),
              child: Icon(Icons.drag_indicator_rounded, color: AppColors.faint),
            ),
          ),
          Container(
            width: 34,
            height: 34,
            margin: const EdgeInsets.only(left: 4, right: 10),
            alignment: Alignment.center,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.surfaceMuted),
            child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink)),
          ),
          Expanded(
            child: Material(
              color: sel ? const Color(0xFFF2F8FF) : Colors.white,
              borderRadius: BorderRadius.circular(AppRadii.md),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.md),
                onTap: () => _update(() => _selected = s.key),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(color: sel ? AppColors.primary : AppColors.border, width: sel ? 1.6 : 1),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration:
                            BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                        child: Icon(s.kind.icon, color: color, size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink)),
                            const SizedBox(height: 3),
                            Text.rich(
                              TextSpan(children: [
                                TextSpan(text: facts.join('  |  ')),
                                if (game != null) ...[
                                  const TextSpan(text: '  |  '),
                                  const WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Icon(Icons.sports_esports_outlined, size: 14, color: Color(0xFF7C5CDB)),
                                  ),
                                  TextSpan(text: ' ${game.name}'),
                                ],
                              ]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                            ),
                            const SizedBox(height: 2),
                            Row(children: [
                              const Icon(Icons.schedule_rounded, size: 13, color: AppColors.faint),
                              const SizedBox(width: 4),
                              Text('~ ${_fmt(s.estimateSeconds())}',
                                  style: const TextStyle(
                                      fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
                            ]),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _iconBtn(Icons.copy_rounded, 'Duplicate', AppColors.primary, () => _duplicate(s)),
          _iconBtn(Icons.delete_outline_rounded, 'Delete', AppColors.danger, () => _remove(s)),
        ],
      ),
    );
  }

  Widget _iconBtn(IconData icon, String tip, Color color, VoidCallback onTap) => IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 34, minHeight: 40),
        onPressed: onTap,
        icon: Icon(icon, color: color, size: 21),
      );

  Widget _statsBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
      decoration: _panelBox,
      child: Row(
        children: [
          Expanded(
            child: _Stat(icon: Icons.schedule_rounded, label: 'Duration', value: '~ ${_fmt(_totalSeconds)}'),
          ),
          _vDivider(),
          Expanded(child: _Stat(icon: Icons.layers_outlined, label: 'Total Steps', value: '${_steps.length}')),
          _vDivider(),
          const Icon(Icons.repeat_rounded, color: AppColors.primary),
          const SizedBox(width: 6),
          const Flexible(
            child: Text('Auto Repeat',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
          ),
          Switch(value: _autoRepeat, onChanged: (v) => _update(() => _autoRepeat = v)),
        ],
      ),
    );
  }

  Widget _vDivider() => Container(
        width: 1,
        height: 36,
        margin: const EdgeInsets.symmetric(horizontal: 12),
        color: AppColors.divider,
      );

  Widget _bottomBar(bool wide) {
    final nameField = TextField(
      controller: _name,
      onChanged: (_) => _tick.value++,
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Session name',
        suffixIcon: const Icon(Icons.edit_outlined, size: 18),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: const BorderSide(color: AppColors.border),
        ),
      ),
    );
    final templates = PopupMenuButton<Object>(
      tooltip: 'Templates',
      useRootNavigator: true,
      onSelected: (v) {
        if (v is SessionTemplate) _loadTemplate(v);
      },
      itemBuilder: (_) => [
        if (_templates.isEmpty) const PopupMenuItem<Object>(enabled: false, child: Text('No saved templates yet')),
        for (final t in _templates)
          PopupMenuItem<Object>(value: t, child: Text('${t.name}  ·  ${t.steps.length} steps')),
      ],
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(AppRadii.md),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.layers_outlined, size: 20, color: AppColors.primary),
            SizedBox(width: 6),
            Text('Templates', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
            Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
    final save = OutlinedButton.icon(
      onPressed: _saveTemplate,
      icon: const Icon(Icons.save_outlined),
      label: const Text('Save as Template'),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        minimumSize: const Size(0, 52),
        side: const BorderSide(color: AppColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 14.5),
      ),
    );
    final start = FilledButton.icon(
      onPressed: _startSession,
      icon: const Icon(Icons.play_arrow_rounded),
      label: const Text('Start Session'),
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 26),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800, fontSize: 16.5),
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
      decoration: _panelBox,
      child: wide
          ? Row(
              children: [
                const Text('Session Name', style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
                const SizedBox(width: 12),
                Expanded(child: nameField),
                const SizedBox(width: 10),
                templates,
                const SizedBox(width: 10),
                save,
                const SizedBox(width: 10),
                start,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [Expanded(child: nameField), const SizedBox(width: 10), templates]),
                const SizedBox(height: 10),
                Row(children: [Expanded(child: save), const SizedBox(width: 10), Expanded(child: start)]),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------
  // Step editor (right panel)
  // ---------------------------------------------------------------------

  Widget _editorPanel({required bool scroll}) {
    final s = _sel;
    if (s == null) {
      return Container(
        decoration: _panelBox,
        padding: const EdgeInsets.all(28),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.tune_rounded, size: 46, color: AppColors.faint),
              SizedBox(height: 10),
              Text('Select a step to set it up',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
              SizedBox(height: 4),
              Text('Its settings, game and thresholds appear here.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
            ],
          ),
        ),
      );
    }
    final i = _steps.indexOf(s);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 8, 10),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: s.kind.color.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
            child: Icon(s.kind.icon, color: s.kind.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text('Step ${i + 1}: ${s.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.ink)),
          ),
          IconButton(
            tooltip: 'Close',
            onPressed: () => _update(() => _selected = null),
            icon: const Icon(Icons.close_rounded, color: AppColors.inkSoft),
          ),
        ],
      ),
    );
    final body = <Widget>[..._editorFor(s)];
    return Container(
      key: ValueKey('editor-${s.key}'),
      decoration: _panelBox,
      child: Column(
        mainAxisSize: scroll ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const Divider(height: 1, color: AppColors.divider),
          if (scroll)
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 16), children: body),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
            ),
        ],
      ),
    );
  }

  List<Widget> _editorFor(SessionStep s) {
    const gap = SizedBox(height: 12);
    switch (s.kind) {
      case StepKind.trajectory:
      case StepKind.playMotion:
        final st = s.settings;
        return [
          _label('Control Mode'),
          _segmented<PlaybackMode>(
            st.mode,
            {for (final m in PlaybackMode.values) m: (m.label, modeIcon(m))},
            (m) => _update(() => st.setMode(m)),
          ),
          gap,
          _pair(
            _box(
              s.kind == StepKind.trajectory ? 'Trajectory' : 'Motion',
              _refPicker(s, paths: s.kind == StepKind.trajectory),
            ),
            _box('Sets, reps and rest', _counts(st)),
          ),
          gap,
          _box('Speed', _speedSlider(st.speed, 0.5, 2.0, (v) => _update(() => st.speed = v)),
              icon: Icons.speed_rounded),
          gap,
          _box('Game (Visual Feedback)', _gamePicker(s), icon: Icons.sports_esports_outlined),
          if (st.mode.needsThreshold) ...[
            gap,
            _thresholds(s, st.thresholds, 'Force Thresholds (kg) – ${st.mode.label}'),
          ],
          gap,
          _advanced(s, [
            _stepper('Rest after this step', st.restAfterSeconds, 0, 600, 10, 's',
                (v) => _update(() => st.restAfterSeconds = v)),
            if (s.game != 'none') _unityField(s),
          ]),
        ];
      case StepKind.freeMode:
        return [
          _label('Free Mode'),
          _segmented<String>(
            s.variant,
            {
              'free': ('Independent', Icons.all_inclusive_rounded),
              'restricted': ('Restricted', Icons.crop_free_rounded),
              'motion': ('Play in Motion', Icons.route_rounded),
            },
            (v) => _update(() => s.variant = v),
          ),
          gap,
          _pair(
            _box('Run time', _stepper('Minutes', s.plannedMinutes, 1, 60, 1, 'min',
                (v) => _update(() => s.plannedMinutes = v))),
            _box(
              'Speed',
              s.variant == 'motion'
                  ? _speedSlider(s.motionSpeed, 0.5, 20, (v) => _update(() => s.motionSpeed = v))
                  : _speedSlider(s.freeSpeed, 0.5, 2.0, (v) => _update(() => s.freeSpeed = v)),
              icon: Icons.speed_rounded,
            ),
          ),
          if (s.variant == 'motion') ...[gap, _box('Path to follow', _refPicker(s, paths: true))],
          if (s.variant == 'restricted') ...[
            gap,
            _box(
              'Limits (cm)',
              Row(children: [
                for (var k = 0; k < 3; k++) ...[
                  if (k > 0) const SizedBox(width: 10),
                  Expanded(
                    child: _NumField(
                      key: ValueKey('${s.key}-lim$k'),
                      label: ['X', 'Y', 'Z'][k],
                      suffix: 'cm',
                      value: s.limitsCm[k],
                      onChanged: (v) => _update(() => s.limitsCm[k] = v),
                    ),
                  ),
                ],
              ]),
            ),
          ],
          gap,
          _box('Game (Visual Feedback)', _gamePicker(s), icon: Icons.sports_esports_outlined),
          gap,
          _thresholds(s, s.freeThresholds, 'Force Thresholds (kg)'),
          gap,
          _advanced(s, [
            _stepper('Rest after this step', s.restSeconds, 0, 600, 10, 's', (v) => _update(() => s.restSeconds = v)),
            _unityField(s),
          ]),
          gap,
          _note('Free Mode starts by itself with these settings, runs for ${s.plannedMinutes} min, stops, '
              'then the session moves on.'),
        ];
      case StepKind.strength:
        return [
          _label('Test'),
          _segmented<String>(
            s.variant,
            {
              'isometric': ('Isometric', Icons.straighten_rounded),
              'isokinetic': ('Isokinetic', Icons.speed_rounded),
              'elastic': ('Elastic', Icons.show_chart_rounded),
            },
            (v) => _update(() => s.variant = v),
          ),
          gap,
          if (s.variant == 'isokinetic')
            _pair(
              _box('Motion', _refPicker(s, paths: false)),
              _box('Sets, reps and rest', _counts(s.settings)),
            )
          else
            _pair(
              _box('Run time', _stepper('Minutes', s.plannedMinutes, 1, 60, 1, 'min',
                  (v) => _update(() => s.plannedMinutes = v))),
              s.variant == 'elastic'
                  ? _box(
                      'Elastic resistance',
                      Row(children: [
                        Expanded(
                          child: _NumField(
                            key: ValueKey('${s.key}-ei'),
                            label: 'Initial',
                            suffix: 'kg',
                            value: s.elasticInitialKg,
                            onChanged: (v) => _update(() => s.elasticInitialKg = v),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _NumField(
                            key: ValueKey('${s.key}-ec'),
                            label: 'Increment / 100 steps',
                            suffix: 'kg',
                            value: s.elasticIncrementKg,
                            allowZero: true,
                            onChanged: (v) => _update(() => s.elasticIncrementKg = v),
                          ),
                        ),
                      ]),
                    )
                  : _box('Isometric', _note('Motors hold still and force is measured at a fixed position.')),
            ),
          gap,
          _box('Game (Visual Feedback)', _gamePicker(s), icon: Icons.sports_esports_outlined),
          gap,
          _advanced(s, [
            _stepper('Rest after this step', s.restSeconds, 0, 600, 10, 's', (v) => _update(() => s.restSeconds = v)),
            if (s.game != 'none') _unityField(s),
          ]),
          gap,
          _note(s.variant == 'isokinetic'
              ? 'The test starts by itself with this motion and moves on when it completes.'
              : 'The test starts by itself, runs for ${s.plannedMinutes} min, stops and is saved to the patient.'),
        ];
      case StepKind.rest:
        return [
          _box('Rest length', _stepper('Seconds', s.restSeconds, 10, 900, 10, 's',
              (v) => _update(() => s.restSeconds = v))),
          gap,
          _note('A countdown shows between the steps. It can be skipped.'),
        ];
    }
  }

  // Editor building blocks

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 14.5)),
      );

  Widget _note(String t) => Text(t, style: const TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.35));

  Widget _box(String title, Widget child, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            if (icon != null) ...[Icon(icon, size: 20, color: AppColors.primary), const SizedBox(width: 8)],
            Flexible(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 14)),
            ),
          ]),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  /// Two boxes side by side when there is room, else stacked.
  Widget _pair(Widget a, Widget b, {int flexA = 5, int flexB = 5}) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 560 * _grow(context)) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 12), b]);
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [Expanded(flex: flexA, child: a), const SizedBox(width: 12), Expanded(flex: flexB, child: b)],
        ),
      );
    });
  }

  Widget _segmented<T>(T value, Map<T, (String, IconData)> items, ValueChanged<T> onChanged) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          for (final e in items.entries)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(e.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                  decoration: BoxDecoration(
                    color: e.key == value ? AppColors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(e.value.$2, size: 18, color: e.key == value ? Colors.white : AppColors.muted),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(e.value.$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: e.key == value ? Colors.white : AppColors.inkSoft)),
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

  Widget _refPicker(SessionStep s, {required bool paths}) {
    final options = paths
        ? [for (final p in _paths) (p.name, p.name)]
        : [for (final m in _motions) (m.id, m.name)];
    if (options.isEmpty) {
      return _note(paths
          ? 'No saved paths yet. Open Trajectory on the Dashboard, build a path and save it.'
          : 'No recorded motions yet. Record one in the Motion Library.');
    }
    return DropdownButtonFormField<String>(
      value: options.any((o) => o.$1 == s.refId) ? s.refId : null,
      isExpanded: true,
      hint: Text(paths ? 'Choose a path' : 'Choose a motion'),
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: Icon(paths ? Icons.timeline_rounded : Icons.play_circle_outline_rounded,
            color: AppColors.primary),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadii.sm)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.sm),
          borderSide: const BorderSide(color: AppColors.border),
        ),
      ),
      items: [
        for (final o in options) DropdownMenuItem(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (v) => _update(() {
        s.refId = v;
        s.refName = paths ? v : _motions.where((m) => m.id == v).firstOrNull?.name;
      }),
    );
  }

  Widget _stepper(String label, int value, int min, int max, int step, String suffix, ValueChanged<int> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 4),
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.muted)),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: NumberStepper(
            label: label,
            value: value,
            min: min,
            max: max,
            step: step,
            suffix: suffix,
            dense: true,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _counts(MotionSettings st) {
    final items = [
      _stepper('Sets', st.sets, 1, 20, 1, '', (v) => _update(() => st.sets = v)),
      _stepper('Reps per set', st.reps, 1, 50, 1, '', (v) => _update(() => st.reps = v)),
      _stepper('Rest between sets', st.setRestSeconds, 0, 600, 5, 's', (v) => _update(() => st.setRestSeconds = v)),
    ];
    final g = _grow(context);
    return Wrap(
      spacing: 14,
      runSpacing: 10,
      children: [for (final i in items) SizedBox(width: 136 * g, child: i)],
    );
  }

  Widget _speedSlider(double value, double min, double max, ValueChanged<double> onChanged) {
    final divisions = max <= 2 ? 30 : 39;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration:
                BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadii.pill)),
            child: Text('${value.toStringAsFixed(max <= 2 ? 2 : 1)}x',
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary)),
          ),
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: (v) => onChanged(double.parse(v.toStringAsFixed(2))),
        ),
      ],
    );
  }

  Widget _gamePicker(SessionStep s) {
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: games.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final g = games[i];
          final on = s.game == g.id;
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _update(() => s.game = g.id),
            child: Container(
              width: 88,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: on ? AppColors.primary : AppColors.border, width: on ? 2 : 1),
                color: on ? AppColors.primarySoft : Colors.white,
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(9),
                            gradient: LinearGradient(
                                begin: Alignment.topLeft, end: Alignment.bottomRight, colors: g.colors),
                          ),
                          alignment: Alignment.center,
                          child: Icon(g.icon, color: g.id == 'none' ? AppColors.muted : Colors.white, size: 28),
                        ),
                        if (on)
                          const Positioned(
                            right: 2,
                            top: 2,
                            child: CircleAvatar(
                              radius: 9,
                              backgroundColor: AppColors.primary,
                              child: Icon(Icons.check_rounded, size: 13, color: Colors.white),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                          color: on ? AppColors.primary : AppColors.inkSoft)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _thresholds(SessionStep s, List<double> values, String title) {
    final common = s.commonThresholds;
    Widget toggle() => Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, val) in [('Common', true), ('Independent', false)])
                GestureDetector(
                  onTap: () => _update(() {
                    s.commonThresholds = val;
                    if (val) {
                      for (var k = 1; k < values.length; k++) {
                        values[k] = values[0];
                      }
                    }
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: common == val ? AppColors.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: common == val ? Colors.white : AppColors.inkSoft)),
                  ),
                ),
            ],
          ),
        );
    final motors = ['M1 (X)', 'M2 (Z)', 'M3 (Y)'];
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            spacing: 8,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.compress_rounded, size: 20, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 14)),
              ]),
              toggle(),
            ],
          ),
          const SizedBox(height: 12),
          if (common)
            Row(children: [
              Expanded(
                child: _NumField(
                  key: ValueKey('${s.key}-common-$title'),
                  label: 'All motors, both directions',
                  suffix: 'kg',
                  value: values[0],
                  onChanged: (v) => _update(() {
                    for (var k = 0; k < values.length; k++) {
                      values[k] = v;
                    }
                  }),
                ),
              ),
            ])
          else
            LayoutBuilder(builder: (context, c) {
              final cols = c.maxWidth >= 520 ? 3 : 1;
              final w = (c.maxWidth - 14 * (cols - 1)) / cols;
              return Wrap(
                spacing: 14,
                runSpacing: 12,
                children: [
                  for (var m = 0; m < 3; m++)
                    SizedBox(
                      width: w,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(motors[m],
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
                          const SizedBox(height: 6),
                          Row(children: [
                            Expanded(
                              child: _NumField(
                                key: ValueKey('${s.key}-$title-${m * 2}'),
                                label: w >= 300 ? 'Forward (–)' : 'Fwd (–)',
                                suffix: 'kg',
                                value: values[m * 2],
                                onChanged: (v) => _update(() => values[m * 2] = v),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _NumField(
                                key: ValueKey('${s.key}-$title-${m * 2 + 1}'),
                                label: w >= 300 ? 'Backward (+)' : 'Back (+)',
                                suffix: 'kg',
                                value: values[m * 2 + 1],
                                onChanged: (v) => _update(() => values[m * 2 + 1] = v),
                              ),
                            ),
                          ]),
                        ],
                      ),
                    ),
                ],
              );
            }),
        ],
      ),
    );
  }

  Widget _unityField(SessionStep s) {
    return _TextFieldBox(
      key: ValueKey('${s.key}-ip'),
      label: 'Unity computer IP (game stream)',
      value: s.unityIp,
      onChanged: (v) => _update(() => s.unityIp = v.trim()),
    );
  }

  Widget _advanced(SessionStep s, List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: Material(
          type: MaterialType.transparency,
          child: ExpansionTile(
          key: ValueKey('${s.key}-adv'),
          leading: const Icon(Icons.settings_outlined, color: AppColors.primary),
          title: const Text('Advanced Options',
              style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 15)),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          children: [
            for (final c in children) Padding(padding: const EdgeInsets.only(top: 8), child: c),
          ],
        ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Running session
  // ---------------------------------------------------------------------

  Widget _runArea() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _runnerBar(),
        const SizedBox(height: 14),
        Expanded(
          child: _clip(Navigator(
            key: _runNav,
            onGenerateRoute: (_) => PageRouteBuilder(
              pageBuilder: (_, __, ___) => const Material(
                color: Colors.white,
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
          )),
        ),
      ],
    );
  }

  Widget _runnerBar() {
    final s = _runIndex >= 0 && _runIndex < _steps.length ? _steps[_runIndex] : null;
    final game = s == null || s.game == 'none' ? null : gameById(s.game);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF1E6FD9), Color(0xFF3B9BF5)]),
        borderRadius: BorderRadius.circular(AppRadii.xl),
        boxShadow: AppShadows.raised,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_name.text.trim().isEmpty ? 'Session' : _name.text.trim()}'
                      '${_autoRepeat ? '  ·  Round $_round' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17),
                    ),
                    Text(
                      s == null
                          ? 'Starting…'
                          : 'Step ${_runIndex + 1} of ${_steps.length}  ·  ${s.title}'
                              '${s.isTimed ? '  ·  ${s.plannedMinutes} min' : ''}'
                              '${game != null ? '  ·  ${game.name}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _nextStep,
                icon: const Icon(Icons.skip_next_rounded, size: 18),
                label: const Text('Next step'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withOpacity(0.7)),
                  shape: const StadiumBorder(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _stopRequested ? null : _stopSession,
                icon: const Icon(Icons.stop_rounded, size: 18),
                label: const Text('Stop'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.danger,
                  shape: const StadiumBorder(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 30,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _steps.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, i) {
                final done = _doneSteps.contains(i);
                final now = i == _runIndex;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: now ? Colors.white : Colors.white.withOpacity(done ? 0.28 : 0.14),
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(done ? Icons.check_rounded : _steps[i].kind.icon,
                          size: 15, color: now ? AppColors.primary : Colors.white),
                      const SizedBox(width: 5),
                      Text('${i + 1}. ${_steps[i].kind.short}',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600, color: now ? AppColors.primary : Colors.white)),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Number field that keeps its own text while typing and reports valid
/// numbers.
class _NumField extends StatefulWidget {
  final String label;
  final String suffix;
  final double value;
  final bool allowZero;
  final ValueChanged<double> onChanged;

  const _NumField({
    super.key,
    required this.label,
    required this.suffix,
    required this.value,
    required this.onChanged,
    this.allowZero = false,
  });

  @override
  State<_NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<_NumField> {
  late final TextEditingController _c = TextEditingController(text: _fmtNum(widget.value));

  static String _fmtNum(double v) => v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toString();

  @override
  void didUpdateWidget(covariant _NumField old) {
    super.didUpdateWidget(old);
    final typed = double.tryParse(_c.text.trim());
    if (typed != widget.value) _c.text = _fmtNum(widget.value);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = double.tryParse(_c.text.trim());
    final bad = v == null || (widget.allowZero ? v < 0 : v <= 0);
    return TextField(
      controller: _c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        suffixText: widget.suffix,
        errorText: bad ? 'Check value' : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadii.sm)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.sm),
          borderSide: const BorderSide(color: AppColors.border),
        ),
      ),
      onChanged: (t) {
        final n = double.tryParse(t.trim());
        setState(() {});
        if (n != null && (widget.allowZero ? n >= 0 : n > 0)) widget.onChanged(n);
      },
    );
  }
}

class _TextFieldBox extends StatefulWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  const _TextFieldBox({super.key, required this.label, required this.value, required this.onChanged});

  @override
  State<_TextFieldBox> createState() => _TextFieldBoxState();
}

class _TextFieldBoxState extends State<_TextFieldBox> {
  late final TextEditingController _c = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadii.sm)),
      ),
      onChanged: widget.onChanged,
    );
  }
}

/// Grows fixed sizes with the tablet's font size setting.
double _grow(BuildContext context) => MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6).toDouble();

String _fmt(int seconds) {
  if (seconds < 60) return '$seconds s';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return s == 0 ? '$m min' : '$m min $s s';
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _Stat({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: AppColors.muted, size: 24),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool selected;
  final bool filled;
  final VoidCallback onTap;

  const _ModeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.selected,
    required this.filled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final on = filled && selected;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            gradient: on ? const LinearGradient(colors: [Color(0xFF3B9BF5), Color(0xFF1E6FD9)]) : null,
            color: on ? null : Colors.white,
            border: Border.all(
                color: selected && !on ? color : (on ? Colors.transparent : AppColors.border),
                width: selected && !on ? 2 : 1),
            boxShadow: on ? AppShadows.raised : AppShadows.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: on ? Colors.white.withOpacity(0.22) : color.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: on ? Colors.white : color, size: 24),
                  ),
                  const Spacer(),
                  if (filled) Icon(Icons.arrow_forward_rounded, color: on ? Colors.white : color),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 16.5, fontWeight: FontWeight.w800, color: on ? Colors.white : AppColors.ink)),
                  Text(subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          height: 1.25,
                          color: on ? Colors.white.withOpacity(0.9) : AppColors.muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final bool compact;
  final _Section section;
  final String patientName;
  final String therapistName;
  final bool connected;
  final String deviceName;
  final ValueChanged<_Section> onSelect;
  final VoidCallback onSettings;
  final VoidCallback onChangePatient;

  const _Sidebar({
    required this.compact,
    required this.section,
    required this.patientName,
    required this.therapistName,
    required this.connected,
    required this.deviceName,
    required this.onSelect,
    required this.onSettings,
    required this.onChangePatient,
  });

  @override
  Widget build(BuildContext context) {
    final items = [
      (_Section.dashboard, Icons.home_outlined, 'Dashboard'),
      (_Section.sessions, Icons.calendar_month_outlined, 'Sessions'),
      (_Section.patients, Icons.people_outline_rounded, 'Patients'),
      (_Section.library, Icons.layers_outlined, 'Motion Library'),
      (_Section.reports, Icons.bar_chart_rounded, 'Reports'),
    ];
    final initials = patientName.trim().isEmpty
        ? '?'
        : patientName.trim().split(RegExp(r'\s+')).map((p) => p[0]).take(2).join().toUpperCase();
    return Container(
      width: compact ? 96 : 236,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: AppColors.divider)),
      ),
      child: LayoutBuilder(builder: (context, c) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(compact ? 14 : 22, 22, compact ? 14 : 18, 22),
                    child: compact
                        ? Image.asset('assets/anthera_logo.png', height: 34)
                        : Row(
                            children: [
                              Image.asset('assets/anthera_logo.png', height: 46),
                            ],
                          ),
                  ),
                  for (final (s, icon, label) in items) _item(icon, label, section == s, () => onSelect(s)),
                  _item(Icons.settings_outlined, 'Settings', false, onSettings),
                  const Spacer(),
                  _deviceCard(),
                  _patientCard(initials),
                  const SizedBox(height: 14),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _item(IconData icon, String label, bool active, VoidCallback onTap) {
    final color = active ? Colors.white : AppColors.inkSoft;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: 3),
      child: Material(
        color: active ? AppColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.md),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 16, vertical: compact ? 10 : 13),
            child: compact
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: color, size: 24),
                      const SizedBox(height: 4),
                      Text(label == 'Motion Library' ? 'Library' : label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: color)),
                    ],
                  )
                : Row(
                    children: [
                      Icon(icon, color: color, size: 23),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: color)),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _deviceCard() {
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(shape: BoxShape.circle, color: connected ? AppColors.success : AppColors.faint),
    );
    return Container(
      margin: EdgeInsets.fromLTRB(compact ? 10 : 14, 8, compact ? 10 : 14, 8),
      padding: EdgeInsets.all(compact ? 10 : 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.divider),
      ),
      child: compact
          ? Column(children: [
              Icon(Icons.bluetooth_rounded, color: connected ? AppColors.success : AppColors.faint),
              const SizedBox(height: 4),
              dot,
            ])
          : Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: (connected ? AppColors.success : AppColors.faint).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.bluetooth_rounded, color: connected ? AppColors.success : AppColors.faint),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Therabot',
                          style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
                      Row(children: [
                        dot,
                        const SizedBox(width: 6),
                        Text(connected ? 'Connected' : 'Not connected',
                            style: TextStyle(
                                fontSize: 12, color: connected ? AppColors.success : AppColors.muted)),
                      ]),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _patientCard(String initials) {
    final avatar = CircleAvatar(
      radius: 19,
      backgroundColor: AppColors.primarySoft,
      child: Text(initials,
          style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary, fontSize: 13)),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14),
      child: Material(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.md),
          onTap: onChangePatient,
          child: Padding(
            padding: EdgeInsets.all(compact ? 10 : 12),
            child: compact
                ? Column(children: [
                    avatar,
                    const SizedBox(height: 4),
                    const Text('Change', style: TextStyle(fontSize: 10.5, color: AppColors.primary)),
                  ])
                : Row(
                    children: [
                      avatar,
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(patientName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
                            const Text('Patient · tap to change',
                                style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                          ],
                        ),
                      ),
                      const Icon(Icons.swap_horiz_rounded, color: AppColors.muted),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Rest between steps: a countdown that closes itself, or Skip.
class _RestView extends StatefulWidget {
  final int seconds;
  final String? next;
  const _RestView({required this.seconds, this.next});

  @override
  State<_RestView> createState() => _RestViewState();
}

class _RestViewState extends State<_RestView> {
  late int _left = widget.seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) {
        t.cancel();
        Navigator.of(context).maybePop();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.seconds == 0 ? 1.0 : 1 - _left / widget.seconds;
    return Material(
      color: Colors.white,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 180,
                height: 180,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      strokeWidth: 10,
                      backgroundColor: AppColors.primarySoft,
                    ),
                    Center(
                      child: Text(_fmt(_left < 0 ? 0 : _left),
                          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: AppColors.ink)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              const Text('Rest', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.ink)),
              if (widget.next != null) ...[
                const SizedBox(height: 6),
                Text('Next: ${widget.next}', style: const TextStyle(fontSize: 15, color: AppColors.muted)),
              ],
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.skip_next_rounded),
                label: const Text('Skip rest'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dashed rounded outline for the "Add Step" button.
class _DashedBorder extends CustomPainter {
  final Color color;
  _DashedBorder({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(AppRadii.md));
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 7), paint);
        d += 12;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorder old) => old.color != color;
}
