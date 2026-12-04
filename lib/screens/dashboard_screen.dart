import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../models/motion.dart';
import '../models/session_plan.dart';
import '../services/ble_link.dart';
import '../services/motion_storage.dart';
import '../services/patient_store.dart';
import '../services/session_log.dart';
import '../theme/app_theme.dart';
import '../widgets/motion_session_ui.dart';
import 'free_mode_screen.dart';
import 'home_screen.dart';
import 'play_motion_configure_screen.dart';
import 'play_motion_list_screen.dart';
import 'playing_motion_screen.dart';
import 'patients_screen.dart';
import 'strength_test_mode_screen.dart';
import 'trajectory_mode_screen.dart';

enum _Section { dashboard, sessions, patients, library, reports }

/// Quick modes in the card row. Each opens inside the dashboard, below the
/// cards, so the page never changes.
enum _Quick { build, play, trajectory, free, strength }

/// Therapy dashboard: build a session cart from the app's modes and run it
/// step by step, or open one mode on its own. Everything opens inside this
/// page; the side menu and the mode cards stay in place.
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
  final GlobalKey<NavigatorState> _libNav = GlobalKey<NavigatorState>();

  /// Bumped on every change so the cart (inside the nested navigator) redraws.
  final ValueNotifier<int> _tick = ValueNotifier(0);

  _Section _section = _Section.dashboard;
  _Quick _quick = _Quick.build;
  int _visit = 0;

  // Cart
  final List<SessionStep> _steps = [];
  final TextEditingController _name = TextEditingController();
  Key? _expanded;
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
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg),
        action: action,
        persist: false,
        duration: const Duration(seconds: 4),
      ));
  }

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

  Future<T?> _openInPlace<T>(Widget page) {
    final nav = _nav.currentState!;
    nav.popUntil((r) => r.isFirst);
    return nav.push<T>(PageRouteBuilder<T>(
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
    ));
  }

  Future<void> _openQuick(_Quick q) async {
    if (_running) {
      _snack('A session is running. Stop it first.');
      return;
    }
    if (q == _Quick.build) {
      _nav.currentState?.popUntil((r) => r.isFirst);
      _update(() => _quick = _Quick.build);
      return;
    }
    _update(() => _quick = q);
    final page = switch (q) {
      _Quick.play => const PlayMotionListScreen(),
      _Quick.trajectory => const TrajectoryModeScreen(),
      _Quick.free => FreeModeScreen(patientName: widget.patientName, popOnDone: true),
      _Quick.strength => const StrengthTestModeScreen(),
      _Quick.build => const SizedBox(),
    };
    await _openInPlace<void>(page);
    if (!mounted) return;
    if (_quick == q) _update(() => _quick = _Quick.build);
    _loadData();
  }

  Future<void> _handleBack() async {
    if (_section == _Section.library && (await _libNav.currentState?.maybePop() ?? false)) return;
    if (_section != _Section.dashboard) {
      _go(_Section.dashboard);
      return;
    }
    await _nav.currentState?.maybePop();
  }

  void _changePatient() {
    if (_running) {
      _snack('Stop the session before changing patient.');
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => HomeScreen(therapistName: widget.therapistName)),
      (_) => false,
    );
  }

  // ---------------------------------------------------------------------
  // Cart actions
  // ---------------------------------------------------------------------

  void _addStep(StepKind kind) {
    final step = SessionStep(kind: kind);
    if (kind == StepKind.trajectory && _paths.isNotEmpty) {
      step.refId = _paths.first.name;
      step.refName = _paths.first.name;
    }
    if (kind == StepKind.playMotion && _motions.isNotEmpty) {
      step.refId = _motions.first.id;
      step.refName = _motions.first.name;
    }
    if (kind == StepKind.game) step.variant = 'free';
    _update(() {
      _steps.add(step);
      _expanded = step.key;
    });
  }

  void _duplicate(SessionStep s) {
    final i = _steps.indexOf(s);
    final c = s.copy();
    _update(() {
      _steps.insert(i + 1, c);
      _expanded = c.key;
    });
  }

  void _remove(SessionStep s) {
    final i = _steps.indexOf(s);
    _update(() => _steps.removeAt(i));
    _snack('${s.title} removed',
        action: SnackBarAction(label: 'Undo', onPressed: () => _update(() => _steps.insert(i, s))));
  }

  void _clearAll() {
    if (_steps.isEmpty) return;
    final old = List.of(_steps);
    _update(() {
      _steps.clear();
      _expanded = null;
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
      _expanded = null;
      _section = _Section.dashboard;
    });
    _snack('Loaded "${t.name}" • ${t.steps.length} steps');
  }

  // ---------------------------------------------------------------------
  // Runner: runs each step with the existing mode pages, in order.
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
        _update(() => _expanded = _steps[i].key);
        _snack('Step ${i + 1} (${_steps[i].title}): $err');
        return;
      }
    }
    final needsRobot = _steps.any((s) => s.kind != StepKind.rest);
    if (needsRobot && !BleLink.instance.isConnected) {
      _snack('Connect the Therabot first (Device in the side menu).');
      return;
    }

    _update(() {
      _running = true;
      _stopRequested = false;
      _round = 1;
      _expanded = null;
      _quick = _Quick.build;
      _doneSteps.clear();
    });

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
            await _openInPlace<void>(_RestView(seconds: rest, next: _steps[i + 1].title));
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
        _nav.currentState?.popUntil((r) => r.isFirst);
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

  Future<void> _runStep(SessionStep s) async {
    switch (s.kind) {
      case StepKind.trajectory:
        final path = _paths.where((p) => p.name == s.refId).firstOrNull;
        if (path == null) {
          _snack('Saved path "${s.refName}" was not found. Skipping.');
          return;
        }
        await _openInPlace<bool>(TrajectoryModeScreen(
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
        await _openInPlace<bool>(PlayingMotionScreen(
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
      case StepKind.game:
        await _openInPlace<bool>(FreeModeScreen(
          patientName: widget.patientName,
          initialMode: s.variant,
          popOnDone: true,
        ));
      case StepKind.strength:
        await _openInPlace<void>(StrengthTestModeScreen(initialTest: s.variant));
      case StepKind.rest:
        await _openInPlace<void>(_RestView(seconds: s.restSeconds, next: _nextTitleAfter(s)));
    }
  }

  String? _nextTitleAfter(SessionStep s) {
    final i = _steps.indexOf(s);
    return i >= 0 && i < _steps.length - 1 ? _steps[i + 1].title : null;
  }

  /// Leaves the current step the same way its own back button does, so a
  /// page that is still moving the robot can ask to stop first.
  Future<void> _nextStep() async {
    await _nav.currentState?.maybePop();
  }

  Future<void> _stopSession() async {
    _stopRequested = true;
    await _nav.currentState?.maybePop();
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
            final compactMenu = c.maxWidth < 1100;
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
                              _sessionsView(),
                              _section == _Section.patients
                                  ? _card(PatientsScreen(
                                      key: ValueKey('patients-$_visit'),
                                      therapistName: widget.therapistName,
                                      view: PatientsView.management,
                                      initialPatientId: PatientStore.instance.activePatient.value?.id,
                                      embedded: true,
                                      onOpenAnalytics: (_) => _go(_Section.reports),
                                    ))
                                  : const SizedBox(),
                              _card(Navigator(
                                key: _libNav,
                                onGenerateRoute: (_) =>
                                    MaterialPageRoute(builder: (_) => const PlayMotionListScreen()),
                              )),
                              _section == _Section.reports
                                  ? _card(PatientsScreen(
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

  Widget _card(Widget child) => ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        child: child,
      );

  Widget _header() {
    final (title, sub) = switch (_section) {
      _Section.dashboard => ('Dashboard', 'Plan, build and run personalized rehabilitation sessions'),
      _Section.sessions => ('Sessions', 'Saved session templates and this patient\'s recent sessions'),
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
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: connected ? AppColors.success : AppColors.faint,
                ),
              ),
              const SizedBox(width: 8),
              Text(connected ? 'Therabot' : 'Not connected',
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 14)),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Dashboard area: mode cards (or the running session bar) above, and the
  // cart or the open mode below.
  // ---------------------------------------------------------------------

  Widget _dashboardArea() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _running ? _runnerBar() : _modeCards(),
        const SizedBox(height: 14),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadii.xl),
            child: Navigator(
              key: _nav,
              onGenerateRoute: (_) => PageRouteBuilder(
                pageBuilder: (_, __, ___) =>
                    ValueListenableBuilder<int>(valueListenable: _tick, builder: (_, __, ___) => _cartView()),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _modeCards() {
    final cards = [
      (_Quick.build, Icons.add_rounded, 'Build Session', 'Create a multi-step\nrehabilitation program',
          AppColors.primary),
      (_Quick.play, Icons.play_arrow_rounded, 'Quick Play', 'Run saved motions', const Color(0xFF3B9BF5)),
      (_Quick.trajectory, Icons.timeline_rounded, 'Trajectory', 'Build and run paths', const Color(0xFF14B8A6)),
      (_Quick.free, Icons.sports_esports_outlined, 'Free Mode', 'Guided movement\nwith games',
          const Color(0xFF12A06A)),
      (_Quick.strength, Icons.fitness_center_rounded, 'Strength Test', 'Isometric / Isokinetic /\nElastic',
          const Color(0xFF7C5CDB)),
    ];
    return LayoutBuilder(builder: (context, c) {
      final fits = c.maxWidth / cards.length >= 172 * _grow(context);
      final tiles = [
        for (final (q, icon, title, sub, color) in cards)
          _ModeCard(
            icon: icon,
            title: title,
            subtitle: sub,
            color: color,
            selected: _quick == q,
            filled: q == _Quick.build,
            onTap: () => _openQuick(q),
          ),
      ];
      if (fits) {
        return SizedBox(
          height: 132 * _grow(context),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(flex: i == 0 ? 6 : 5, child: tiles[i]),
              ],
            ],
          ),
        );
      }
      return SizedBox(
        height: 132 * _grow(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: tiles.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) => SizedBox(width: (i == 0 ? 210 : 180) * _grow(context), child: tiles[i]),
        ),
      );
    });
  }

  Widget _runnerBar() {
    final s = _runIndex >= 0 && _runIndex < _steps.length ? _steps[_runIndex] : null;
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
                      s == null ? 'Starting…' : 'Step ${_runIndex + 1} of ${_steps.length}  ·  ${s.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white.withOpacity(0.88), fontSize: 13),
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
                      Text('${i + 1}. ${_steps[i].kind.label}',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: now ? AppColors.primary : Colors.white)),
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

  // ---------------------------------------------------------------------
  // Cart (Build Session)
  // ---------------------------------------------------------------------

  Widget _cartView() {
    return Material(
      color: Colors.white,
      child: LayoutBuilder(builder: (context, c) {
        // Short screens (small tablets in landscape): the whole cart scrolls
        // as one page instead of squeezing the step list.
        if (c.maxHeight < 520) {
          return ListView(
            children: [
              _cartHeader(c.maxWidth >= 860),
              _addModuleStrip(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: _sequencePanel(shrink: true),
              ),
              _bottomBar(c.maxWidth >= 930 * _grow(context)),
            ],
          );
        }
        final wide = c.maxWidth >= 860 * _grow(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _cartHeader(wide),
            if (!wide) _addModuleStrip(),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(wide ? 20 : 14, 4, wide ? 20 : 14, 0),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _sequencePanel()),
                          const SizedBox(width: 16),
                          SizedBox(width: c.maxWidth >= 1100 ? 330 : 290, child: _addModulePanel()),
                        ],
                      )
                    : _sequencePanel(),
              ),
            ),
            _bottomBar(c.maxWidth >= 930 * _grow(context)),
          ],
        );
      }),
    );
  }

  Widget _cartHeader(bool wide) {
    final title = Row(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(16)),
          child: const Icon(Icons.shopping_cart_outlined, color: AppColors.primary, size: 28),
        ),
        const SizedBox(width: 14),
        const Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Build Session',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: AppColors.ink)),
              Text('Create a custom rehabilitation session with multiple steps (cart)',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: AppColors.muted)),
            ],
          ),
        ),
      ],
    );
    final nameField = TextField(
      controller: _name,
      enabled: !_running,
      onChanged: (_) => _tick.value++,
      decoration: InputDecoration(
        isDense: true,
        labelText: 'Session name',
        suffixIcon: const Icon(Icons.edit_outlined, size: 18),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: const BorderSide(color: AppColors.border),
        ),
      ),
    );
    final templates = PopupMenuButton<Object>(
      enabled: !_running,
      useRootNavigator: true,
      tooltip: 'Templates',
      onSelected: (v) {
        if (v is SessionTemplate) _loadTemplate(v);
        if (v == 'manage') _go(_Section.sessions);
      },
      itemBuilder: (_) => [
        if (_templates.isEmpty)
          const PopupMenuItem<Object>(enabled: false, child: Text('No saved templates yet')),
        for (final t in _templates)
          PopupMenuItem<Object>(
            value: t,
            child: Text('${t.name}  ·  ${t.steps.length} steps'),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem<Object>(value: 'manage', child: Text('Manage templates')),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(AppRadii.md),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.layers_outlined, size: 20, color: AppColors.primary),
            SizedBox(width: 8),
            Text('Templates', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
            SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.muted),
          ],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 20 : 14, 16, wide ? 20 : 14, 12),
      child: wide
          ? Row(
              children: [
                Expanded(flex: 5, child: title),
                const SizedBox(width: 16),
                Expanded(flex: 3, child: nameField),
                const SizedBox(width: 12),
                templates,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                const SizedBox(height: 12),
                Row(children: [Expanded(child: nameField), const SizedBox(width: 10), templates]),
              ],
            ),
    );
  }

  Widget _sequencePanel({bool shrink = false}) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.open_with_rounded, color: AppColors.primary, size: 22),
                const SizedBox(width: 10),
                const Text('Session Sequence',
                    style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
                const SizedBox(width: 6),
                Text('(${_steps.length} step${_steps.length == 1 ? '' : 's'})',
                    style: const TextStyle(fontSize: 14, color: AppColors.muted)),
                const Spacer(),
                Flexible(
                  child: Text('Total: ~ ${_fmt(_totalSeconds)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.inkSoft)),
                ),
                const SizedBox(width: 10),
                TextButton.icon(
                  onPressed: _running || _steps.isEmpty ? null : _clearAll,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Clear all'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    backgroundColor: AppColors.dangerSoft,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.sm)),
                  ),
                ),
              ],
            ),
          ),
          _maybeExpanded(
            shrink,
            _steps.isEmpty
                ? _emptySequence(shrink: shrink)
                : ReorderableListView.builder(
                    shrinkWrap: shrink,
                    physics: shrink ? const NeverScrollableScrollPhysics() : null,
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
                    itemCount: _steps.length,
                    onReorder: (a, b) {
                      if (_running) return;
                      _update(() {
                        if (b > a) b -= 1;
                        _steps.insert(b, _steps.removeAt(a));
                      });
                    },
                    footer: _running ? null : _addStepButton(),
                    itemBuilder: (_, i) => _stepRow(i, _steps[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _maybeExpanded(bool shrink, Widget child) => shrink ? child : Expanded(child: child);

  Widget _emptySequence({bool shrink = false}) {
    return ListView(
      shrinkWrap: shrink,
      physics: shrink ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.all(18),
      children: [
        const SizedBox(height: 18),
        const Icon(Icons.shopping_cart_outlined, size: 44, color: AppColors.faint),
        const SizedBox(height: 10),
        const Text('Your session is empty',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
        const SizedBox(height: 4),
        const Text('Add modules to build the session. They run in order, with rest between them.',
            textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 16),
        _addStepButton(),
      ],
    );
  }

  Widget _addStepButton() {
    return Padding(
      key: const ValueKey('add-step'),
      padding: const EdgeInsets.only(top: 6),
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
            height: 54,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Text('Add Step',
                    style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.primary, fontSize: 15.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _stepRow(int i, SessionStep s) {
    final expanded = _expanded == s.key;
    final now = _running && i == _runIndex;
    final done = _running && _doneSteps.contains(i);
    final color = s.kind.color;
    return Padding(
      key: s.key,
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(color: now ? AppColors.primary : AppColors.border, width: now ? 1.6 : 1),
          boxShadow: AppShadows.card,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(AppRadii.md),
              onTap: _running ? null : () => _update(() => _expanded = expanded ? null : s.key),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 6, 10),
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: i,
                      enabled: !_running,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        child: Icon(Icons.drag_indicator_rounded, color: AppColors.faint),
                      ),
                    ),
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: done ? AppColors.success : (now ? AppColors.primary : AppColors.surfaceMuted),
                      ),
                      child: done
                          ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
                          : Text('${i + 1}',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, color: now ? Colors.white : AppColors.ink)),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 46,
                      height: 46,
                      decoration:
                          BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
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
                                  fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.ink)),
                          const SizedBox(height: 3),
                          Text(s.facts.join('  |  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        border: Border.all(color: AppColors.divider),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.schedule_rounded, size: 15, color: AppColors.muted),
                          const SizedBox(width: 5),
                          Text('~ ${_fmt(s.estimateSeconds())}',
                              style: const TextStyle(
                                  fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
                        ],
                      ),
                    ),
                    if (!_running) ...[
                      Icon(expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                          color: AppColors.muted),
                      _iconBtn(Icons.edit_outlined, 'Edit', AppColors.primary,
                          () => _update(() => _expanded = expanded ? null : s.key)),
                      _iconBtn(Icons.copy_rounded, 'Duplicate', AppColors.primary, () => _duplicate(s)),
                      _iconBtn(Icons.delete_outline_rounded, 'Delete', AppColors.danger, () => _remove(s)),
                    ],
                  ],
                ),
              ),
            ),
            if (expanded && !_running) ...[
              const Divider(height: 1, color: AppColors.divider),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: _stepEditor(s),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _iconBtn(IconData icon, String tip, Color color, VoidCallback onTap) => IconButton(
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        icon: Icon(icon, color: color, size: 21),
      );

  /// Inline settings for a step: the same options its mode page uses.
  Widget _stepEditor(SessionStep s) {
    switch (s.kind) {
      case StepKind.trajectory:
      case StepKind.playMotion:
        final isPath = s.kind == StepKind.trajectory;
        final options = isPath
            ? [for (final p in _paths) (p.name, '${p.name}  ·  ${p.points.length} points')]
            : [for (final m in _motions) (m.id, m.name)];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (options.isEmpty)
              Text(
                isPath
                    ? 'No saved paths yet. Open Trajectory above, build a path and save it.'
                    : 'No recorded motions yet. Open Quick Play or the Motion Library to record one.',
                style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w600),
              )
            else
              DropdownButtonFormField<String>(
                value: options.any((o) => o.$1 == s.refId) ? s.refId : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: isPath ? 'Saved path' : 'Recorded motion',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                ),
                items: [
                  for (final o in options)
                    DropdownMenuItem(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => _update(() {
                  s.refId = v;
                  s.refName = isPath ? v : _motions.where((m) => m.id == v).firstOrNull?.name;
                }),
              ),
            const SizedBox(height: 12),
            MotionConfigEditor(settings: s.settings, onChanged: () => _update(() {})),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 260,
                child: NumberStepper(
                  label: 'Rest after this step',
                  value: s.settings.restAfterSeconds,
                  min: 0,
                  max: 600,
                  step: 10,
                  suffix: 's',
                  onChanged: (v) => _update(() => s.settings.restAfterSeconds = v),
                ),
              ),
            ),
          ],
        );
      case StepKind.freeMode:
      case StepKind.game:
      case StepKind.strength:
        final kinds = s.kind == StepKind.strength ? strengthKinds : freeModeKinds;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in kinds.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: s.variant == e.key,
                    onSelected: (_) => _update(() => s.variant = e.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 14,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: 230,
                  child: NumberStepper(
                    label: 'Planned time',
                    value: s.plannedMinutes,
                    min: 1,
                    max: 60,
                    suffix: 'min',
                    onChanged: (v) => _update(() => s.plannedMinutes = v),
                  ),
                ),
                SizedBox(
                  width: 230,
                  child: NumberStepper(
                    label: 'Rest after',
                    value: s.restSeconds,
                    min: 0,
                    max: 600,
                    step: 10,
                    suffix: 's',
                    onChanged: (v) => _update(() => s.restSeconds = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              s.kind == StepKind.strength
                  ? 'The test opens with its usual setup. Run it, then tap Next step to continue.'
                  : 'Free Mode opens with this mode chosen. Set forces, start and stop as usual, then tap Next step.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
            ),
          ],
        );
      case StepKind.rest:
        return SizedBox(
          width: 260,
          child: NumberStepper(
            label: 'Rest length',
            value: s.restSeconds,
            min: 10,
            max: 900,
            step: 10,
            suffix: 's',
            onChanged: (v) => _update(() => s.restSeconds = v),
          ),
        );
    }
  }

  Widget _addModulePanel() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.divider),
      ),
      child: ListView(
        key: const ValueKey('add-module-list'),
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 6, bottom: 10),
            child: Text('Add Module',
                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
          ),
          for (final k in StepKind.values) ...[
            _moduleTile(k),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  Widget _addModuleStrip() {
    return SizedBox(
      height: 64,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        scrollDirection: Axis.horizontal,
        itemCount: StepKind.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final k = StepKind.values[i];
          return ActionChip(
            onPressed: _running ? null : () => _addStep(k),
            avatar: Icon(k.icon, color: k.color, size: 20),
            label: Text(k.label, style: const TextStyle(fontWeight: FontWeight.w600)),
            backgroundColor: Colors.white,
            side: const BorderSide(color: AppColors.border),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          );
        },
      ),
    );
  }

  Widget _moduleTile(StepKind k) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: _running ? null : () => _addStep(k),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: k.color.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
                child: Icon(k.icon, color: k.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(k.label,
                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink, fontSize: 14.5)),
                    Text(k.blurb,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.3)),
                  ],
                ),
              ),
              const Icon(Icons.add_rounded, color: AppColors.primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar(bool wide) {
    final stats = [
      _Stat(icon: Icons.schedule_rounded, label: 'Estimated Duration', value: '~ ${_fmt(_totalSeconds)}'),
      _Stat(icon: Icons.layers_outlined, label: 'Total Steps', value: '${_steps.length}'),
    ];
    final repeat = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.repeat_rounded, color: AppColors.primary),
        const SizedBox(width: 8),
        const Text('Auto Repeat', style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
        const SizedBox(width: 6),
        Switch(value: _autoRepeat, onChanged: (v) => _update(() => _autoRepeat = v)),
      ],
    );
    final save = OutlinedButton.icon(
      onPressed: _running ? null : _saveTemplate,
      icon: const Icon(Icons.save_outlined),
      label: const Text('Save as Template'),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.primary,
        side: const BorderSide(color: AppColors.border),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 14),
      ),
    );
    final start = FilledButton.icon(
      onPressed: _running ? _stopSession : _startSession,
      icon: Icon(_running ? Icons.stop_rounded : Icons.play_arrow_rounded),
      label: Text(_running ? 'Stop Session' : 'Start Session'),
      style: FilledButton.styleFrom(
        backgroundColor: _running ? AppColors.danger : AppColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w800, fontSize: 16),
      ),
    );
    return Container(
      margin: EdgeInsets.fromLTRB(wide ? 20 : 14, 12, wide ? 20 : 14, wide ? 16 : 12),
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppColors.divider),
        boxShadow: AppShadows.card,
      ),
      child: wide
          ? Row(
              children: [
                stats[0],
                _vDivider(),
                stats[1],
                _vDivider(),
                repeat,
                const Spacer(),
                save,
                const SizedBox(width: 12),
                start,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: stats[0]),
                  Expanded(child: stats[1]),
                  repeat,
                ]),
                const SizedBox(height: 10),
                Row(children: [Expanded(child: save), const SizedBox(width: 10), Expanded(child: start)]),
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

  // ---------------------------------------------------------------------
  // Sessions: templates and recent sessions for this patient
  // ---------------------------------------------------------------------

  Widget _sessionsView() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        boxShadow: AppShadows.card,
      ),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Session templates',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
          const SizedBox(height: 4),
          const Text('Saved from Build Session with "Save as Template". Load one into the cart to run it again.',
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
                subtitle: Text(
                    '${t.steps.length} steps  ·  ${t.steps.map((s) => s.kind.label).join(', ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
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
}

/// "8 min 30 s" style.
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
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AppColors.ink)),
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
                      Text(label,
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
