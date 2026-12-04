import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/motion.dart';
import '../models/strength_test_result.dart';
import '../services/ble_link.dart';
import '../services/motion_storage.dart';
import '../services/strength_session_recorder.dart';
import '../widgets/device_status_bar.dart';
import '../widgets/live_line_chart.dart';
import '../widgets/app_ui.dart';
import '../widgets/motion_session_ui.dart';
import '../theme/app_theme.dart';

class _IsoEntry {
  final Key key = UniqueKey();
  final SavedMotion motion;
  final MotionSettings settings;
  _IsoEntry(this.motion, this.settings);
}

class IsokineticTestScreen extends StatefulWidget {
  /// True when shown inside the Strength Test page (no own app bar; Stop
  /// and Done return to the setup instead of closing the page).
  final bool embedded;

  /// Session cart: one motion with its sets, reps and rest; starts by itself
  /// and closes the page (returning true) when the test completes.
  final SavedMotion? presetMotion;
  final MotionSettings? presetSettings;
  final bool autoStart;

  const IsokineticTestScreen({
    super.key,
    this.embedded = false,
    this.presetMotion,
    this.presetSettings,
    this.autoStart = false,
  });

  @override
  State<IsokineticTestScreen> createState() =>
      _IsokineticTestScreenState();
}

class _IsokineticTestScreenState
    extends State<IsokineticTestScreen> {
  // ============================================================
  // SCREEN
  // ============================================================

  int page = 0;

  // 0 = select motions
  // 1 = configure motions
  // 2 = review sequence
  // 3 = playing

  // ============================================================
  // MOTIONS
  // ============================================================

  List<SavedMotion> motions = [];
  final Set<String> selectedIds = {};

  String search = '';
  bool loading = true;

  // ============================================================
  // CONFIGURATION
  // ============================================================

  List<SavedMotion> selectedMotions = [];
  int configureIndex = 0;

  final Map<String, IsokineticMotionConfig> configs = {};

  final setsCtrl = TextEditingController(text: '1');
  final repsCtrl = TextEditingController(text: '1');
  final restCtrl = TextEditingController(text: '0');
  final motionRestCtrl =
      TextEditingController(text: '30');

  // ============================================================
  // ORDER
  // ============================================================

  List<IsokineticMotionConfig> orderedConfigs = [];

  // One-page setup.
  final List<_IsoEntry> _setup = [];
  Key? _setupExpanded;

  // ============================================================
  // PLAYBACK
  // ============================================================

  int currentMotionIndex = 0;
  int currentSet = 1;
  int currentRep = 0;

  bool playing = false;
  bool resting = false;
  bool betweenMotionRest = false;
  bool completed = false;
  bool stopping = false;
  bool loadingMotion = false;

  int motionRestRemaining = 0;

  Timer? restTimer;

  StreamSubscription<String>? lineSub;
  StreamSubscription<List<double>>? strengthSub;

  String status = '';

  final _recorder = StrengthSessionRecorder(type: StrengthTestType.isokinetic);

  // ============================================================
  // FORCE DATA
  // ============================================================

  static const int maxSamples = 200;

  final List<double> lc1 = [];
  final List<double> lc2 = [];
  final List<double> lc3 = [];

  // ============================================================
  // INIT
  // ============================================================

  @override
  void initState() {
    super.initState();

    _loadMotions();

    lineSub =
        BleLink.instance.lines.listen(_onLine);

    strengthSub =
        BleLink.instance.strengthSamples.listen(
      _onStrengthSample,
    );

    final m = widget.presetMotion;
    if (m != null) {
      final s = (widget.presetSettings ?? MotionSettings()).copy()..restAfterSeconds = 0;
      _setup.add(_IsoEntry(m, s));
      if (widget.autoStart) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _startFromSetup();
        });
      }
    }
  }

  void _closeIfDone() {
    if (!widget.autoStart) return;
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && completed) Navigator.of(context).pop(true);
    });
  }

  @override
  void dispose() {
    restTimer?.cancel();

    lineSub?.cancel();
    strengthSub?.cancel();

    unawaited(_saveResult(completed: false));

    setsCtrl.dispose();
    repsCtrl.dispose();
    restCtrl.dispose();
    motionRestCtrl.dispose();

    // Best effort cleanup.
    unawaited(
      BleLink.instance.stopStrengthTest().catchError((_) {}),
    );

    super.dispose();
  }

  // ============================================================
  // LOAD MOTIONS
  // ============================================================

  Future<void> _loadMotions() async {
    setState(() {
      loading = true;
    });

    try {
      final all =
          await MotionStorage.instance.listAll();

      if (!mounted) return;

      setState(() {
        motions = all;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
      });

      _showError(
        'Could not load motions: $e',
      );
    }
  }

  // ============================================================
  // START TEST
  // ============================================================

  Future<void> _startTest() async {
    if (!BleLink.instance.isConnected) {
      _showError(
        'Please connect the device first.',
      );
      return;
    }

    if (orderedConfigs.isEmpty) {
      return;
    }

    _recorder.start();

    setState(() {
      page = 3;
      currentMotionIndex = 0;
      currentSet = 1;
      currentRep = 0;
      completed = false;
      stopping = false;
      playing = false;
      resting = false;
      betweenMotionRest = false;
      loadingMotion = true;
      status = 'Preparing...';
    });

    await _startCurrentMotion();
  }

  // ============================================================
  // START CURRENT MOTION
  // ============================================================

  Future<void> _startCurrentMotion() async {
    if (!mounted) return;

    final config =
        orderedConfigs[currentMotionIndex];

    setState(() {
      loadingMotion = true;
      playing = false;
      resting = false;
      betweenMotionRest = false;

      currentSet = 1;
      currentRep = 0;

      clearGraph();

      status =
          'Uploading ${config.motion.name}...';
    });

    try {
      // ----------------------------------------------------------
      // UPLOAD MOTION
      // ----------------------------------------------------------

      await BleLink.instance.uploadMotion(
        config.motion.samples,
        onProgress:
            (sent, total) {
          if (!mounted) return;

          setState(() {
            status =
                'Uploading '
                '${config.motion.name} '
                '$sent / $total';
          });
        },
      );

      if (!mounted) return;

      // ----------------------------------------------------------
      // PLAY IN PASSIVE MODE
      // ----------------------------------------------------------

      setState(() {
        status =
            'Starting ${config.motion.name}...';
      });

      await BleLink.instance.playUploaded(
        mode: PlaybackMode.passive,
        thresholdKg: 0,
        sets: config.sets,
        reps: config.reps,
        restSeconds:
            config.restSeconds,
      );

      if (!mounted) return;

      // ----------------------------------------------------------
      // START LOAD CELL STREAM
      //
      // IMPORTANT:
      // Playback is already running here.
      // ESP modification below allows STRENGTH_START
      // while playback is active.
      // ----------------------------------------------------------

      await BleLink.instance
          .startStrengthTest();

      if (!mounted) return;

      setState(() {
        loadingMotion = false;
        playing = true;
        status = 'Isokinetic test running';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loadingMotion = false;
        status = 'Failed: $e';
      });

      _showError(
        'Isokinetic test failed: $e',
      );
    }
  }

  // ============================================================
  // BLE PLAYBACK EVENTS
  // ============================================================

  void _onLine(String line) {
    if (!mounted || page != 3) return;

    // ----------------------------------------------------------
    // REP DONE
    // ----------------------------------------------------------

    if (line.startsWith('REP_DONE,')) {
      final parts = line.split(',');

      final rep =
          parts.length > 1
              ? int.tryParse(parts[1])
              : null;

      final set =
          parts.length > 3
              ? int.tryParse(parts[3])
              : null;

      setState(() {
        if (rep != null) {
          currentRep = rep;
        }

        if (set != null) {
          currentSet = set;
        }

        playing = true;
        resting = false;
        status = 'Isokinetic test running';
      });

      return;
    }

    // ----------------------------------------------------------
    // REST BETWEEN SETS
    // ----------------------------------------------------------

    if (line.startsWith('RESTING,')) {
      final parts = line.split(',');

      final set =
          parts.length > 1
              ? int.tryParse(parts[1])
              : null;

      setState(() {
        if (set != null) {
          currentSet = set;
        }

        resting = true;
        playing = false;
        status = 'Rest between sets';
      });

      return;
    }

    // ----------------------------------------------------------
    // SET STARTED
    // ----------------------------------------------------------

    if (line.startsWith('SET_STARTED,')) {
      final parts = line.split(',');

      final set =
          parts.length > 1
              ? int.tryParse(parts[1])
              : null;

      setState(() {
        if (set != null) {
          currentSet = set;
        }

        currentRep = 0;
        resting = false;
        playing = true;
        status = 'Isokinetic test running';
      });

      return;
    }

    // ----------------------------------------------------------
    // MOTION COMPLETE
    // ----------------------------------------------------------

    if (line == 'ALL_COMPLETE') {
      _handleMotionComplete();
      return;
    }

    if (line.startsWith('ERR:')) {
      setState(() {
        status = line;
      });
    }
  }

  // ============================================================
  // MOTION COMPLETE
  // ============================================================

  Future<void> _handleMotionComplete() async {
    if (!mounted) return;

    // Stop the strength stream for this motion.
    try {
      await BleLink.instance
          .stopStrengthTest();
    } catch (_) {}

    final isLast =
        currentMotionIndex ==
            orderedConfigs.length - 1;

    if (isLast) {
      unawaited(_saveResult(completed: true));
      setState(() {
        playing = false;
        resting = false;
        betweenMotionRest = false;
        loadingMotion = false;
        completed = true;
        status = 'Test completed';
      });
      _closeIfDone();

      return;
    }

    final rest =
        orderedConfigs[currentMotionIndex].restAfterMotionSeconds ??
            int.tryParse(
              motionRestCtrl.text.trim(),
            ) ??
            0;

    if (rest <= 0) {
      await _startNextMotion();
      return;
    }

    // ----------------------------------------------------------
    // REST BETWEEN MOTIONS
    // ----------------------------------------------------------

    setState(() {
      currentMotionIndex++;

      currentSet = 1;
      currentRep = 0;

      playing = false;
      resting = false;
      betweenMotionRest = true;
      loadingMotion = false;

      motionRestRemaining = rest;

      status =
          'Rest before '
          '${orderedConfigs[currentMotionIndex].motion.name}';
    });

    restTimer?.cancel();

    restTimer = Timer.periodic(
      const Duration(seconds: 1),
      (timer) async {
        if (!mounted) {
          timer.cancel();
          return;
        }

        if (motionRestRemaining <= 1) {
          timer.cancel();

          setState(() {
            motionRestRemaining = 0;
            betweenMotionRest = false;
          });

          await _startCurrentMotion();

          return;
        }

        setState(() {
          motionRestRemaining--;
        });
      },
    );
  }

  // ============================================================
  // NEXT MOTION WITHOUT REST
  // ============================================================

  Future<void> _startNextMotion() async {
    if (!mounted) return;

    currentMotionIndex++;

    if (currentMotionIndex >=
        orderedConfigs.length) {
      unawaited(_saveResult(completed: true));
      setState(() {
        completed = true;
        playing = false;
      });
      _closeIfDone();
      return;
    }

    await _startCurrentMotion();
  }

  // ============================================================
  // FORCE SAMPLE
  // ============================================================

  void _onStrengthSample(
    List<double> sample,
  ) {
    if (!mounted ||
        page != 3 ||
        sample.length != 3) {
      return;
    }

    _recorder.add(sample);

    setState(() {
      _pushCapped(lc1, sample[0]);
      _pushCapped(lc2, sample[1]);
      _pushCapped(lc3, sample[2]);
    });
  }

  void _pushCapped(
    List<double> list,
    double value,
  ) {
    list.add(value);

    if (list.length > maxSamples) {
      list.removeAt(0);
    }
  }

  void clearGraph() {
    lc1.clear();
    lc2.clear();
    lc3.clear();
  }

  double latest(
    List<double> values,
  ) {
    return values.isEmpty
        ? 0
        : values.last;
  }

  // ============================================================
  // STOP
  // ============================================================

  /// Saves the run to the active patient's history. Safe to call more
  /// than once: the recorder only saves the first time.
  Future<void> _saveResult({required bool completed}) async {
    if (!_recorder.isRecording) return;
    await _recorder.finish(
      completed: completed,
      parameters: {
        'motions': [
          for (final c in orderedConfigs)
            {
              'name': c.motion.name,
              'motionId': c.motion.id,
              'sets': c.sets,
              'reps': c.reps,
              'restSeconds': c.restSeconds,
            },
        ],
      },
    );
  }

  Future<void> _stop() async {
    if (stopping) return;

    setState(() {
      stopping = true;
      status = 'Stopping...';
    });

    restTimer?.cancel();

    try {
      await BleLink.instance
          .stopStrengthTest();
    } catch (_) {}

    try {
      await BleLink.instance
          .stopPlayback();
    } catch (_) {}

    await _saveResult(completed: false);

    if (!mounted) return;

    _leavePlaying();
  }

  // ============================================================
  // ERROR
  // ============================================================

  void _showError(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return page == 3 ? _buildPlaying() : _buildSetup();
  }

  // ============================================================
  // ONE-PAGE SETUP: library on the left, session on the right
  // ============================================================

  int _countInSession(SavedMotion m) =>
      _setup.where((e) => e.motion.id == m.id).length;

  void _addToSetup(SavedMotion m) {
    setState(() {
      final settings = _setup.isEmpty ? MotionSettings(restAfterSeconds: 30) : _setup.last.settings.copy();
      final e = _IsoEntry(m, settings);
      _setup.add(e);
      _setupExpanded = e.key;
    });
  }

  Future<void> _startFromSetup() async {
    if (_setup.isEmpty) return;
    orderedConfigs = [
      for (var i = 0; i < _setup.length; i++)
        IsokineticMotionConfig(
          motion: _setup[i].motion,
          sets: _setup[i].settings.sets,
          reps: _setup[i].settings.reps,
          restSeconds: _setup[i].settings.setRestSeconds,
          restAfterMotionSeconds:
              i < _setup.length - 1 ? _setup[i].settings.restAfterSeconds : 0,
        ),
    ];
    await _startTest();
  }

  /// Leaves the playing view. Inside the Strength Test page it returns to
  /// the setup (keeping the session); opened on its own it closes the page.
  void _leavePlaying() {
    restTimer?.cancel();
    if (widget.embedded) {
      setState(() {
        page = 0;
        playing = false;
        resting = false;
        betweenMotionRest = false;
        completed = false;
        stopping = false;
        loadingMotion = false;
        status = '';
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  Widget _buildSetup() {
    final q = search.trim().toLowerCase();
    final filtered = q.isEmpty
        ? motions
        : motions.where((m) => m.name.toLowerCase().contains(q)).toList();

    Widget library({required bool scrollable}) {
      final list = loading
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          : filtered.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No recorded motions found.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
                )
              : ListView.separated(
                  shrinkWrap: !scrollable,
                  physics: scrollable ? null : const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 4),
                  itemBuilder: (_, i) {
                    final m = filtered[i];
                    final count = _countInSession(m);
                    return Material(
                      color: count > 0 ? AppColors.primarySoft.withOpacity(0.45) : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadii.md),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadii.md),
                        onTap: () => _addToSetup(m),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: const BoxDecoration(
                                  color: AppColors.primarySoft,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.speed_rounded, color: AppColors.primary, size: 20),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(m.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
                                    Text(
                                      '${m.sampleCount} samples • ${DateFormat('d MMM, h:mm a').format(m.createdAt)}',
                                      style: const TextStyle(fontSize: 11, color: AppColors.muted),
                                    ),
                                  ],
                                ),
                              ),
                              if (count > 0)
                                Text(count == 1 ? '✓ Added' : '✓ ×$count', style: const TextStyle(color: AppColors.primary, fontSize: 12, fontWeight: FontWeight.w600)),
                              IconButton(
                                tooltip: 'Add to test',
                                onPressed: () => _addToSetup(m),
                                icon: const Icon(Icons.add_rounded, color: AppColors.primary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );

      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          boxShadow: AppShadows.card,
        ),
        child: Column(
          mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  IconBadge(icon: Icons.video_library_outlined, size: 40),
                  SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Motion Library',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: AppColors.ink)),
                        Text('Tap a motion to add it to the test',
                            style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: TextField(
                onChanged: (v) => setState(() => search = v),
                decoration: InputDecoration(
                  hintText: 'Search motions',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  filled: true,
                  fillColor: AppColors.surfaceMuted,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            if (scrollable) Expanded(child: list) else list,
          ],
        ),
      );
    }

    List<Widget> session() => [
          const Text('Test plan',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.ink, letterSpacing: -0.4)),
          const SizedBox(height: 2),
          const Text('Motions run from top to bottom. Tap a motion to set sets, reps and rest; drag to reorder.',
              style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
          const SizedBox(height: 14),
          if (_setup.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadii.lg),
                border: Border.all(color: AppColors.border),
              ),
              child: const Column(
                children: [
                  IconBadge(icon: Icons.playlist_add_rounded, size: 60),
                  SizedBox(height: 12),
                  Text('No motions in this test yet',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: AppColors.ink)),
                  SizedBox(height: 6),
                  Text('Tap motions in the library to add them as Motion 1, Motion 2 and so on.',
                      textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
                ],
              ),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: _setup.length,
              onReorder: (o, n) => setState(() {
                if (n > o) n--;
                _setup.insert(n, _setup.removeAt(o));
              }),
              itemBuilder: (context, i) {
                final e = _setup[i];
                return Column(
                  key: e.key,
                  children: [
                    SessionMotionTile(
                      index: i,
                      name: e.motion.name,
                      detail: '${e.motion.sampleCount} samples',
                      icon: Icons.speed_rounded,
                      settings: e.settings,
                      countsOnly: true,
                      expanded: _setupExpanded == e.key,
                      onToggle: () => setState(() => _setupExpanded = _setupExpanded == e.key ? null : e.key),
                      onRemove: () => setState(() => _setup.remove(e)),
                      onChanged: () => setState(() {}),
                      onApplyToAll: _setup.length > 1
                          ? () => setState(() {
                                for (final o in _setup) {
                                  if (!identical(o, e)) o.settings.applyFrom(e.settings);
                                }
                              })
                          : null,
                      dragHandle: ReorderableDragStartListener(
                        index: i,
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_indicator_rounded, color: AppColors.faint),
                        ),
                      ),
                    ),
                    if (i < _setup.length - 1)
                      RestBetweenConnector(
                        seconds: e.settings.restAfterSeconds,
                        onChanged: (v) => setState(() => e.settings.restAfterSeconds = v),
                      )
                    else
                      const SizedBox(height: 8),
                  ],
                );
              },
            ),
        ];

    int totalReps = 0, totalRest = 0;
    for (var i = 0; i < _setup.length; i++) {
      final st = _setup[i].settings;
      totalReps += st.sets * st.reps;
      totalRest += st.setRestTotal + (i < _setup.length - 1 ? st.restAfterSeconds : 0);
    }

    final body = Column(
      children: [
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            if (c.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: c.maxWidth >= 1200 ? 380 : 330,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 18, 0, 18),
                      child: library(scrollable: true),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
                      children: session(),
                    ),
                  ),
                ],
              );
            }
            return ListView(
              padding: const EdgeInsets.all(14),
              children: [library(scrollable: false), const SizedBox(height: 18), ...session()],
            );
          }),
        ),
        SessionActionBar(
          motionCount: _setup.length,
          totalReps: totalReps,
          totalRestSeconds: totalRest,
          startLabel: 'Start Isokinetic Test',
          onStart: _setup.isEmpty ? null : _startFromSetup,
        ),
        if (!widget.embedded) const DeviceStatusBar(),
      ],
    );

    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: widget.embedded ? null : AppBar(flexibleSpace: const AppBarGradient(), title: const Text('Isokinetic Test')),
      body: body,
    );
  }

  // ============================================================
  // PLAYING SCREEN
  // ============================================================

  Widget _buildPlaying() {
    final config =
        orderedConfigs[currentMotionIndex];

    return Scaffold(
      appBar: widget.embedded ? null : AppBar(flexibleSpace: const AppBarGradient(), 
        automaticallyImplyLeading:
            false,
        title:
            const Text('Isokinetic Test'),
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: ListView(
                  padding:
                      const EdgeInsets.all(
                    16,
                  ),
                  children: [
                    Text(
                      'Motion '
                      '${currentMotionIndex + 1}'
                      ' / '
                      '${orderedConfigs.length}',
                      textAlign:
                          TextAlign.center,
                      style: TextStyle(
                        color:
                            Colors.grey.shade600,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      config.motion.name,
                      textAlign:
                          TextAlign.center,
                      style:
                          const TextStyle(
                        fontSize: 20,
                        fontWeight:
                            FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 12),

                    Row(
                      mainAxisAlignment:
                          MainAxisAlignment
                              .spaceEvenly,
                      children: [
                        _stat(
                          'Set',
                          '$currentSet / ${config.sets}',
                        ),
                        _stat(
                          'Rep',
                          '$currentRep / ${config.reps}',
                        ),
                        _stat(
                          'Mode',
                          'Passive',
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    _forceCards(),

                    const SizedBox(height: 20),

                    _chartTitle(
                      'Load Cell 1',
                    ),
                    LiveLineChart(
                      series: [
                        ChartSeries(
                          label: 'LC1',
                          color:
                              Colors.redAccent,
                          values: lc1,
                        ),
                      ],
                      showLegend: false,
                    ),

                    const SizedBox(height: 18),

                    _chartTitle(
                      'Load Cell 2',
                    ),
                    LiveLineChart(
                      series: [
                        ChartSeries(
                          label: 'LC2',
                          color:
                              Colors.blueAccent,
                          values: lc2,
                        ),
                      ],
                      showLegend: false,
                    ),

                    const SizedBox(height: 18),

                    _chartTitle(
                      'Load Cell 3',
                    ),
                    LiveLineChart(
                      series: [
                        ChartSeries(
                          label: 'LC3',
                          color: Colors.green,
                          values: lc3,
                        ),
                      ],
                      showLegend: false,
                    ),

                    const SizedBox(height: 18),

                    _chartTitle(
                      'Combined Force',
                    ),
                    LiveLineChart(
                      series: [
                        ChartSeries(
                          label: 'LC1',
                          color:
                              Colors.redAccent,
                          values: lc1,
                        ),
                        ChartSeries(
                          label: 'LC2',
                          color:
                              Colors.blueAccent,
                          values: lc2,
                        ),
                        ChartSeries(
                          label: 'LC3',
                          color: Colors.green,
                          values: lc3,
                        ),
                      ],
                      height: 220,
                    ),

                    const SizedBox(height: 24),

                    Text(
                      status,
                      textAlign:
                          TextAlign.center,
                      style: TextStyle(
                        color:
                            Colors.grey.shade700,
                      ),
                    ),

                    const SizedBox(height: 12),

                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child:
                          ElevatedButton(
                        onPressed:
                            stopping ||
                                    completed
                                ? null
                                : _stop,
                        style:
                            ElevatedButton
                                .styleFrom(
                          backgroundColor:
                              Colors
                                  .redAccent,
                          foregroundColor:
                              Colors.white,
                        ),
                        child: Text(
                          stopping
                              ? 'Stopping...'
                              : 'Stop Test',
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const DeviceStatusBar(),
            ],
          ),

          // --------------------------------------------------------
          // BETWEEN MOTION REST
          // --------------------------------------------------------

          if (betweenMotionRest &&
              !completed)
            Container(
              color: Colors.black
                  .withOpacity(0.35),
              child: Center(
                child: Card(
                  margin:
                      const EdgeInsets.all(
                    32,
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.all(
                      28,
                    ),
                    child: Column(
                      mainAxisSize:
                          MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons
                              .hourglass_bottom,
                          size: 48,
                          color:
                              Colors.teal,
                        ),

                        const SizedBox(
                          height: 16,
                        ),

                        const Text(
                          'Rest',
                          style:
                              TextStyle(
                            fontSize: 22,
                            fontWeight:
                                FontWeight.bold,
                          ),
                        ),

                        const SizedBox(
                          height: 8,
                        ),

                        Text(
                          '$motionRestRemaining s',
                          style:
                              const TextStyle(
                            fontSize: 36,
                            fontWeight:
                                FontWeight.bold,
                          ),
                        ),

                        const SizedBox(
                          height: 8,
                        ),

                        Text(
                          'Next: '
                          '${orderedConfigs[currentMotionIndex].motion.name}',
                          textAlign:
                              TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // --------------------------------------------------------
          // UPLOADING / STARTING
          // --------------------------------------------------------

          if (loadingMotion &&
              !betweenMotionRest &&
              !completed)
            Container(
              color: Colors.black
                  .withOpacity(0.20),
              child: Center(
                child: Card(
                  child: Padding(
                    padding:
                        const EdgeInsets.all(
                      24,
                    ),
                    child: Column(
                      mainAxisSize:
                          MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),

                        const SizedBox(
                          height: 16,
                        ),

                        Text(
                          status,
                          textAlign:
                              TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // --------------------------------------------------------
          // COMPLETED
          // --------------------------------------------------------

          if (completed)
            Container(
              color: Colors.black
                  .withOpacity(0.5),
              child: Center(
                child: Card(
                  margin:
                      const EdgeInsets.all(
                    32,
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.all(
                      24,
                    ),
                    child: Column(
                      mainAxisSize:
                          MainAxisSize.min,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration:
                              BoxDecoration(
                            color: Colors
                                .green
                                .shade50,
                            shape:
                                BoxShape.circle,
                          ),
                          child:
                              const Icon(
                            Icons.check,
                            color:
                                Colors.green,
                            size: 38,
                          ),
                        ),

                        const SizedBox(
                          height: 16,
                        ),

                        const Text(
                          'Isokinetic Test Completed!',
                          textAlign:
                              TextAlign.center,
                          style:
                              TextStyle(
                            fontSize: 18,
                            fontWeight:
                                FontWeight.bold,
                          ),
                        ),

                        const SizedBox(
                          height: 20,
                        ),

                        SizedBox(
                          width:
                              double.infinity,
                          height: 44,
                          child:
                              ElevatedButton(
                            onPressed: _leavePlaying,
                            child:
                                const Text(
                              'OK',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ============================================================
  // FORCE CARDS
  // ============================================================

  Widget _forceCards() {
    return Row(
      children: [
        Expanded(
          child: _forceCard(
            'LC1',
            latest(lc1),
            Colors.redAccent,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _forceCard(
            'LC2',
            latest(lc2),
            Colors.blueAccent,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _forceCard(
            'LC3',
            latest(lc3),
            Colors.green,
          ),
        ),
      ],
    );
  }

  Widget _forceCard(
    String label,
    double value,
    Color color,
  ) {
    return MetricTile(label: label, value: '${value.toStringAsFixed(2)} kg', color: color);
  }

  Widget _chartTitle(String title) {
    return SectionLabel(title);
  }

  Widget _stat(
    String label,
    String value,
  ) {
    return Column(
      children: [
        Text(
          value,
          style:
              const TextStyle(
            fontWeight:
                FontWeight.bold,
            fontSize: 16,
          ),
        ),
        Text(
          label,
          style:
              TextStyle(
            color:
                Colors.grey.shade600,
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

// ============================================================
// ISOKINETIC CONFIG
// ============================================================

class IsokineticMotionConfig {
  final SavedMotion motion;
  final int sets;
  final int reps;
  final int restSeconds;

  /// Rest after this motion before the next one. Null uses the old
  /// session-wide value.
  final int? restAfterMotionSeconds;

  const IsokineticMotionConfig({
    required this.motion,
    required this.sets,
    required this.reps,
    required this.restSeconds,
    this.restAfterMotionSeconds,
  });
}