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

class IsokineticTestScreen extends StatefulWidget {
  const IsokineticTestScreen({super.key});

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
      BleLink.instance.stopStrengthTest(),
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
  // SELECTION
  // ============================================================

  void _toggleMotion(
    SavedMotion motion,
  ) {
    setState(() {
      if (selectedIds.contains(motion.id)) {
        selectedIds.remove(motion.id);
      } else {
        selectedIds.add(motion.id);
      }
    });
  }

  // ============================================================
  // START CONFIGURATION
  // ============================================================

  void _startConfiguration() {
    selectedMotions = motions
        .where(
          (m) => selectedIds.contains(m.id),
        )
        .toList();

    if (selectedMotions.isEmpty) {
      _showError(
        'Please select at least one motion.',
      );
      return;
    }

    configs.clear();

    configureIndex = 0;

    _loadConfigDefaults();

    setState(() {
      page = 1;
    });
  }

  // ============================================================
  // CONFIG DEFAULTS
  // ============================================================

  void _loadConfigDefaults() {
    final motion =
        selectedMotions[configureIndex];

    final existing =
        configs[motion.id];

    if (existing != null) {
      setsCtrl.text =
          existing.sets.toString();

      repsCtrl.text =
          existing.reps.toString();

      restCtrl.text =
          existing.restSeconds.toString();
    } else {
      setsCtrl.text = '1';
      repsCtrl.text = '1';
      restCtrl.text = '0';
    }
  }

  // ============================================================
  // SAVE CURRENT CONFIG
  // ============================================================

  void _saveCurrentConfig() {
    final motion =
        selectedMotions[configureIndex];

    int sets =
        int.tryParse(
              setsCtrl.text.trim(),
            ) ??
            1;

    int reps =
        int.tryParse(
              repsCtrl.text.trim(),
            ) ??
            1;

    int rest =
        int.tryParse(
              restCtrl.text.trim(),
            ) ??
            0;

    if (sets < 1) sets = 1;
    if (reps < 1) reps = 1;
    if (rest < 0) rest = 0;

    configs[motion.id] =
        IsokineticMotionConfig(
      motion: motion,
      sets: sets,
      reps: reps,
      restSeconds: rest,
    );
  }

  // ============================================================
  // NEXT CONFIG
  // ============================================================

  void _nextConfig() {
    _saveCurrentConfig();

    if (configureIndex <
        selectedMotions.length - 1) {
      setState(() {
        configureIndex++;
        _loadConfigDefaults();
      });
    } else {
      orderedConfigs =
          selectedMotions
              .map((m) => configs[m.id]!)
              .toList();

      setState(() {
        page = 2;
      });
    }
  }

  // ============================================================
  // BACK CONFIG
  // ============================================================

  void _backConfig() {
    _saveCurrentConfig();

    if (configureIndex > 0) {
      setState(() {
        configureIndex--;
        _loadConfigDefaults();
      });
    } else {
      setState(() {
        page = 0;
      });
    }
  }

  // ============================================================
  // REORDER
  // ============================================================

  void _reorder(
    int oldIndex,
    int newIndex,
  ) {
    setState(() {
      if (newIndex > oldIndex) {
        newIndex--;
      }

      final item =
          orderedConfigs.removeAt(
        oldIndex,
      );

      orderedConfigs.insert(
        newIndex,
        item,
      );
    });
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

      return;
    }

    final rest =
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

    Navigator.of(context).pop();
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
    switch (page) {
      case 0:
        return _buildSelection();

      case 1:
        return _buildConfiguration();

      case 2:
        return _buildReview();

      case 3:
        return _buildPlaying();

      default:
        return _buildSelection();
    }
  }

  // ============================================================
  // SELECTION SCREEN
  // ============================================================

  Widget _buildSelection() {
    final filtered =
        motions.where((m) {
      return m.name
          .toLowerCase()
          .contains(
            search.toLowerCase().trim(),
          );
    }).toList();

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title:
            const Text('Isokinetic Test'),
      ),
      body: Column(
        children: [
          Padding(
            padding:
                const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  'Select one or more motions',
                  style: TextStyle(
                    color:
                        Colors.grey.shade600,
                  ),
                ),

                const SizedBox(height: 10),

                TextField(
                  decoration:
                      const InputDecoration(
                    hintText:
                        'Search motions',
                    prefixIcon:
                        Icon(Icons.search),
                    border:
                        OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (value) {
                    setState(() {
                      search = value;
                    });
                  },
                ),

                const SizedBox(height: 8),

                Text(
                  '${selectedIds.length} selected',
                  style: TextStyle(
                    color:
                        Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: loading
                ? const Center(
                    child:
                        CircularProgressIndicator(),
                  )
                : filtered.isEmpty
                    ? const Center(
                        child: Text(
                          'No saved motions yet.',
                        ),
                      )
                    : ListView.builder(
                        padding:
                            const EdgeInsets
                                .symmetric(
                          horizontal: 12,
                        ),
                        itemCount:
                            filtered.length,
                        itemBuilder:
                            (context, index) {
                          final motion =
                              filtered[index];

                          final selected =
                              selectedIds
                                  .contains(
                            motion.id,
                          );

                          return Card(
                            margin:
                                const EdgeInsets
                                    .symmetric(
                              vertical: 6,
                            ),
                            child:
                                CheckboxListTile(
                              value: selected,
                              onChanged:
                                  (_) {
                                _toggleMotion(
                                  motion,
                                );
                              },
                              title: Text(
                                motion.name,
                                style:
                                    const TextStyle(
                                  fontWeight:
                                      FontWeight
                                          .w600,
                                ),
                              ),
                              subtitle:
                                  Text(
                                '${DateFormat('d MMM yyyy • h:mm a').format(motion.createdAt)}'
                                ' • ${motion.sampleCount} samples',
                              ),
                              secondary:
                                  const Icon(
                                Icons
                                    .speed,
                                color:
                                    Colors.teal,
                              ),
                            ),
                          );
                        },
                      ),
          ),

          Padding(
            padding:
                const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                onPressed:
                    selectedIds.isEmpty
                        ? null
                        : _startConfiguration,
                icon: const Icon(
                  Icons.tune,
                ),
                label: Text(
                  selectedIds.isEmpty
                      ? 'Configure Selected'
                      : 'Configure '
                          '${selectedIds.length} Motion'
                          '${selectedIds.length == 1 ? '' : 's'}',
                ),
              ),
            ),
          ),

          const DeviceStatusBar(),
        ],
      ),
    );
  }

  // ============================================================
  // CONFIGURATION SCREEN
  // ============================================================

  Widget _buildConfiguration() {
    final motion =
        selectedMotions[configureIndex];

    final progress =
        (configureIndex + 1) /
            selectedMotions.length;

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text(
          'Configure Isokinetic',
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding:
                  const EdgeInsets.all(16),
              children: [
                Text(
                  'Motion ${configureIndex + 1} '
                  'of ${selectedMotions.length}',
                  style: TextStyle(
                    color:
                        Colors.grey.shade600,
                  ),
                ),

                const SizedBox(height: 8),

                LinearProgressIndicator(
                  value: progress,
                ),

                const SizedBox(height: 20),

                Card(
                  child: ListTile(
                    leading:
                        const CircleAvatar(
                      child: Icon(
                        Icons
                            .accessibility_new,
                      ),
                    ),
                    title: Text(
                      motion.name,
                      style:
                          const TextStyle(
                        fontWeight:
                            FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      '${motion.sampleCount} samples',
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                Container(
                  padding:
                      const EdgeInsets.all(
                    12,
                  ),
                  decoration:
                      BoxDecoration(
                    color: Colors
                        .teal
                        .shade50,
                    borderRadius:
                        BorderRadius.circular(
                      12,
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.speed,
                        color: Colors.teal,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Playback mode: Passive',
                          style:
                              TextStyle(
                            fontWeight:
                                FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                const Text(
                  'Sets / Reps / Rest',
                  style: TextStyle(
                    fontWeight:
                        FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller:
                            setsCtrl,
                        keyboardType:
                            TextInputType
                                .number,
                        decoration:
                            const InputDecoration(
                          labelText: 'Sets',
                          border:
                              OutlineInputBorder(),
                        ),
                      ),
                    ),

                    const SizedBox(
                      width: 12,
                    ),

                    Expanded(
                      child: TextField(
                        controller:
                            repsCtrl,
                        keyboardType:
                            TextInputType
                                .number,
                        decoration:
                            const InputDecoration(
                          labelText:
                              'Reps/Set',
                          border:
                              OutlineInputBorder(),
                        ),
                      ),
                    ),

                    const SizedBox(
                      width: 12,
                    ),

                    Expanded(
                      child: TextField(
                        controller:
                            restCtrl,
                        keyboardType:
                            TextInputType
                                .number,
                        decoration:
                            const InputDecoration(
                          labelText:
                              'Rest (s)',
                          border:
                              OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                Text(
                  'Rest is applied after each set.',
                  style: TextStyle(
                    fontSize: 12,
                    color:
                        Colors.grey.shade600,
                  ),
                ),

                const SizedBox(height: 30),

                Row(
                  children: [
                    Expanded(
                      child:
                          OutlinedButton(
                        onPressed:
                            _backConfig,
                        child:
                            const Text(
                          'Back',
                        ),
                      ),
                    ),

                    const SizedBox(
                      width: 12,
                    ),

                    Expanded(
                      child:
                          ElevatedButton(
                        onPressed:
                            _nextConfig,
                        child: Text(
                          configureIndex ==
                                  selectedMotions
                                          .length -
                                      1
                              ? 'Review'
                              : 'Next',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const DeviceStatusBar(),
        ],
      ),
    );
  }

  // ============================================================
  // REVIEW SCREEN
  // ============================================================

  Widget _buildReview() {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title:
            const Text('Review Sequence'),
      ),
      body: Column(
        children: [
          Padding(
            padding:
                const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                const Text(
                  'Playback Order',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight:
                        FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  'Drag to change the order.',
                  style: TextStyle(
                    color:
                        Colors.grey.shade600,
                    fontSize: 12,
                  ),
                ),

                const SizedBox(height: 14),

                TextField(
                  controller:
                      motionRestCtrl,
                  keyboardType:
                      TextInputType.number,
                  decoration:
                      const InputDecoration(
                    labelText:
                        'Rest Between Motions (s)',
                    helperText:
                        'Applied once before the next motion.',
                    border:
                        OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child:
                ReorderableListView.builder(
              padding:
                  const EdgeInsets.symmetric(
                horizontal: 16,
              ),
              itemCount:
                  orderedConfigs.length,
              onReorder: _reorder,
              itemBuilder:
                  (context, index) {
                final config =
                    orderedConfigs[index];

                return Card(
                  key: ValueKey(
                    config.motion.id,
                  ),
                  margin:
                      const EdgeInsets.only(
                    bottom: 10,
                  ),
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Text(
                        '${index + 1}',
                      ),
                    ),
                    title: Text(
                      config.motion.name,
                      style:
                          const TextStyle(
                        fontWeight:
                            FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      'Passive • '
                      '${config.sets} sets • '
                      '${config.reps} reps • '
                      '${config.restSeconds}s set rest',
                    ),
                    trailing:
                        ReorderableDragStartListener(
                      index: index,
                      child:
                          const Icon(
                        Icons
                            .drag_handle,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          Padding(
            padding:
                const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed:
                    _startTest,
                icon: const Icon(
                  Icons.play_arrow,
                ),
                label:
                    const Text(
                  'Start Isokinetic Test',
                ),
              ),
            ),
          ),

          const DeviceStatusBar(),
        ],
      ),
    );
  }

  // ============================================================
  // PLAYING SCREEN
  // ============================================================

  Widget _buildPlaying() {
    final config =
        orderedConfigs[currentMotionIndex];

    return Scaffold(
      appBar: AppBar(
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
                            onPressed: () {
                              Navigator.of(
                                context,
                              ).pop();
                            },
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
    return Container(
      padding:
          const EdgeInsets.symmetric(
        vertical: 12,
      ),
      decoration:
          BoxDecoration(
        color:
            color.withOpacity(0.08),
        borderRadius:
            BorderRadius.circular(12),
        border: Border.all(
          color:
              color.withOpacity(0.25),
        ),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight:
                  FontWeight.bold,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${value.toStringAsFixed(2)} kg',
            style:
                const TextStyle(
              fontWeight:
                  FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chartTitle(String title) {
    return Padding(
      padding:
          const EdgeInsets.only(
        bottom: 8,
      ),
      child: Text(
        title,
        style:
            const TextStyle(
          fontWeight:
              FontWeight.bold,
          fontSize: 14,
        ),
      ),
    );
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

  const IsokineticMotionConfig({
    required this.motion,
    required this.sets,
    required this.reps,
    required this.restSeconds,
  });
}