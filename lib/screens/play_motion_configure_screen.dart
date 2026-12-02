import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/motion.dart';
import '../services/ble_link.dart';
import '../widgets/device_status_bar.dart';
import 'playing_motion_screen.dart';

/// Configuration for one motion inside the playback sequence.
class MotionPlaybackConfig {
  final SavedMotion motion;
  final PlaybackMode mode;
  final double thresholdKg; // legacy compatibility: first directional threshold
  final List<double> directionalThresholds;
  final double speedFactor;
  final int sets;
  final int reps;
  final int restSeconds;

  const MotionPlaybackConfig({
    required this.motion,
    required this.mode,
    required this.thresholdKg,
    this.directionalThresholds = const [1, 1, 1, 1, 1, 1],
    this.speedFactor = 1.0,
    required this.sets,
    required this.reps,
    required this.restSeconds,
  });
}

class PlayMotionConfigureScreen extends StatefulWidget {
  final List<SavedMotion> motions;

  const PlayMotionConfigureScreen({
    super.key,
    required this.motions,
  });

  @override
  State<PlayMotionConfigureScreen> createState() =>
      _PlayMotionConfigureScreenState();
}

class _PlayMotionConfigureScreenState
    extends State<PlayMotionConfigureScreen> {
  late final List<SavedMotion> motions;

  int currentIndex = 0;

  PlaybackMode mode = PlaybackMode.passive;

  late final List<TextEditingController> thresholdCtrls;
  late final TextEditingController speedCtrl;
  late final TextEditingController setsCtrl;
  late final TextEditingController repsCtrl;
  late final TextEditingController restCtrl;

  late final List<MotionPlaybackConfig?>
      configurations;

  @override
  void initState() {
    super.initState();

    motions = List<SavedMotion>.from(
      widget.motions,
    );

    configurations =
        List<MotionPlaybackConfig?>.filled(
      motions.length,
      null,
    );

    thresholdCtrls = List.generate(6, (_) => TextEditingController());
    speedCtrl = TextEditingController(text: '1.00');

    setsCtrl =
        TextEditingController(text: '1');

    repsCtrl =
        TextEditingController(text: '1');

    restCtrl =
        TextEditingController(text: '0');

    _loadCurrentDefaults();
  }

  @override
  void dispose() {
    for (final c in thresholdCtrls) { c.dispose(); }
    speedCtrl.dispose();
    setsCtrl.dispose();
    repsCtrl.dispose();
    restCtrl.dispose();

    super.dispose();
  }

  SavedMotion get currentMotion =>
      motions[currentIndex];

  void _loadCurrentDefaults() {
    final existing =
        configurations[currentIndex];

    if (existing != null) {
      mode = existing.mode;

      for (int i = 0; i < 6; i++) {
        thresholdCtrls[i].text = existing.directionalThresholds[i].toString();
      }
      speedCtrl.text = existing.speedFactor.toString();

      setsCtrl.text =
          existing.sets.toString();

      repsCtrl.text =
          existing.reps.toString();

      restCtrl.text =
          existing.restSeconds.toString();
    } else {
      mode = PlaybackMode.passive;

      for (final c in thresholdCtrls) { c.text = mode.defaultThresholdKg.toString(); }
      speedCtrl.text = '1.00';

      setsCtrl.text = '1';
      repsCtrl.text = '1';
      restCtrl.text = '0';
    }
  }

  void _changeMode(
    PlaybackMode newMode,
  ) {
    setState(() {
      mode = newMode;

      for (final c in thresholdCtrls) { c.text = newMode.defaultThresholdKg.toString(); }
    });
  }

  MotionPlaybackConfig
      _readConfiguration() {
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

    final thresholds = thresholdCtrls
        .map((c) => double.tryParse(c.text.trim()) ?? (mode.needsThreshold ? mode.defaultThresholdKg : 1.0))
        .toList();
    final speed = double.tryParse(speedCtrl.text.trim()) ?? 1.0;

    if (sets < 1) sets = 1;
    if (reps < 1) reps = 1;
    if (rest < 0) rest = 0;
    if (mode.needsThreshold && thresholds.any((v) => !v.isFinite || v <= 0)) {
      throw Exception('All six directional thresholds must be positive.');
    }
    if (!speed.isFinite || speed < 0.5 || speed > 2.0) {
      throw Exception('Speed factor must be between 0.5 and 2.0.');
    }

    return MotionPlaybackConfig(
      motion: currentMotion,
      mode: mode,
      thresholdKg: mode.needsThreshold ? thresholds.first : 0,
      directionalThresholds: thresholds,
      speedFactor: speed,
      sets: sets,
      reps: reps,
      restSeconds: rest,
    );
  }

  void _saveCurrentConfiguration() {
    configurations[currentIndex] =
        _readConfiguration();
  }

  void _next() {
    _saveCurrentConfiguration();

    if (currentIndex <
        motions.length - 1) {
      setState(() {
        currentIndex++;
        _loadCurrentDefaults();
      });
    } else {
      _showSummary();
    }
  }

  void _back() {
    _saveCurrentConfiguration();

    if (currentIndex > 0) {
      setState(() {
        currentIndex--;
        _loadCurrentDefaults();
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  void _showSummary() {
    final configs = configurations
        .whereType<MotionPlaybackConfig>()
        .toList();

    if (configs.length != motions.length) {
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PlaybackSummaryScreen(
          configurations: configs,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress =
        (currentIndex + 1) /
            motions.length;

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text(
          'Configure Motions',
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
                  'Motion ${currentIndex + 1} '
                  'of ${motions.length}',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontWeight:
                        FontWeight.w500,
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
                        Icons.accessibility_new,
                      ),
                    ),
                    title: Text(
                      currentMotion.name,
                      style:
                          const TextStyle(
                        fontWeight:
                            FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      '${DateFormat('d MMM yyyy • h:mm a').format(currentMotion.createdAt)}'
                      '  •  ${currentMotion.sampleCount} samples',
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                const Text(
                  'Mode',
                  style: TextStyle(
                    fontWeight:
                        FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children:
                      PlaybackMode.values
                          .map(
                    (playbackMode) {
                      final selected =
                          mode ==
                              playbackMode;

                      return ChoiceChip(
                        label: Text(
                          playbackMode.label,
                        ),
                        selected:
                            selected,
                        onSelected: (_) {
                          _changeMode(
                            playbackMode,
                          );
                        },
                      );
                    },
                  ).toList(),
                ),

                if (mode.needsThreshold) ...[
                  const SizedBox(height: 16),
                  const Text('Directional force thresholds (kg)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8, runSpacing: 8,
                    children: List.generate(6, (i) {
                      const labels = ['M1 Forward', 'M1 Backward', 'M2 Forward',
                        'M2 Backward', 'M3 Forward', 'M3 Backward'];
                      return SizedBox(
                        width: 145,
                        child: TextField(
                          controller: thresholdCtrls[i],
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: labels[i],
                            border: const OutlineInputBorder(), isDense: true),
                        ),
                      );
                    }),
                  ),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: speedCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Global speed factor (0.5–2.0; 1.0 = normal)',
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 20),

                const Text(
                  'Sets / Reps / Rest',
                  style: TextStyle(
                    fontWeight:
                        FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller:
                            setsCtrl,
                        keyboardType:
                            TextInputType.number,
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
                            TextInputType.number,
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
                            TextInputType.number,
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
                  'Rest here is applied after each set of this motion.',
                  style: TextStyle(
                    fontSize: 12,
                    color:
                        Colors.grey.shade600,
                  ),
                ),

                const SizedBox(height: 28),

                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _back,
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
                        onPressed: _next,
                        child: Text(
                          currentIndex ==
                                  motions.length -
                                      1
                              ? 'Review Sequence'
                              : 'Next Motion',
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
}

// ============================================================
// REVIEW SEQUENCE SCREEN
// ============================================================

class PlaybackSummaryScreen
    extends StatefulWidget {
  final List<MotionPlaybackConfig>
      configurations;

  const PlaybackSummaryScreen({
    super.key,
    required this.configurations,
  });

  @override
  State<PlaybackSummaryScreen>
      createState() =>
          _PlaybackSummaryScreenState();
}

class _PlaybackSummaryScreenState
    extends State<PlaybackSummaryScreen> {
  late List<MotionPlaybackConfig>
      orderedConfigurations;

  final TextEditingController
      motionRestCtrl =
      TextEditingController(
    text: '30',
  );

  bool starting = false;

  @override
  void initState() {
    super.initState();

    orderedConfigurations =
        List<MotionPlaybackConfig>.from(
      widget.configurations,
    );
  }

  @override
  void dispose() {
    motionRestCtrl.dispose();
    super.dispose();
  }

  int get motionRestSeconds {
    final value =
        int.tryParse(
              motionRestCtrl.text.trim(),
            ) ??
            0;

    return value < 0 ? 0 : value;
  }

  void _reorderMotions(
    int oldIndex,
    int newIndex,
  ) {
    setState(() {
      if (newIndex > oldIndex) {
        newIndex--;
      }

      final item =
          orderedConfigurations
              .removeAt(oldIndex);

      orderedConfigurations.insert(
        newIndex,
        item,
      );
    });
  }

  Future<void> _startSequence() async {
    if (starting) return;

    if (!BleLink.instance.isConnected) {
      ScaffoldMessenger.of(context)
          .showSnackBar(
        const SnackBar(
          content: Text(
            'Please connect to the device first.',
          ),
        ),
      );

      return;
    }

    final rest =
        motionRestSeconds;

    setState(() {
      starting = true;
    });

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) =>
            PlayingMotionScreen(
          configurations:
              orderedConfigurations,
          restBetweenMotions: rest,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: const Text(
          'Review Sequence',
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding:
                const EdgeInsets.fromLTRB(
              16,
              16,
              16,
              8,
            ),
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  '${orderedConfigurations.length} motions selected',
                  style: TextStyle(
                    color:
                        Colors.grey.shade600,
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  'Drag the motions to change their playback order.',
                  style: TextStyle(
                    color:
                        Colors.grey.shade600,
                    fontSize: 12,
                  ),
                ),

                const SizedBox(height: 14),

                // ----------------------------------------------
                // REST BETWEEN MOTIONS
                // ----------------------------------------------

                Card(
                  child: Padding(
                    padding:
                        const EdgeInsets.all(
                      14,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration:
                              BoxDecoration(
                            color: Colors
                                .blue
                                .shade50,
                            shape:
                                BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons
                                .hourglass_bottom,
                            color:
                                Colors.blue,
                          ),
                        ),

                        const SizedBox(
                          width: 12,
                        ),

                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment
                                    .start,
                            children: [
                              const Text(
                                'Rest Between Motions',
                                style:
                                    TextStyle(
                                  fontWeight:
                                      FontWeight
                                          .bold,
                                ),
                              ),

                              const SizedBox(
                                height: 3,
                              ),

                              Text(
                                'Applied once before each next motion.',
                                style:
                                    TextStyle(
                                  fontSize: 12,
                                  color: Colors
                                      .grey
                                      .shade600,
                                ),
                              ),
                            ],
                          ),
                        ),

                        SizedBox(
                          width: 75,
                          child: TextField(
                            controller:
                                motionRestCtrl,
                            keyboardType:
                                TextInputType
                                    .number,
                            textAlign:
                                TextAlign.center,
                            decoration:
                                const InputDecoration(
                              suffixText: 's',
                              border:
                                  OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                const Text(
                  'Playback Order',
                  style: TextStyle(
                    fontWeight:
                        FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),

          // ----------------------------------------------------
          // DRAGGABLE ORDERED LIST
          // ----------------------------------------------------

          Expanded(
            child:
                ReorderableListView.builder(
              padding:
                  const EdgeInsets.fromLTRB(
                16,
                8,
                16,
                8,
              ),
              itemCount:
                  orderedConfigurations
                      .length,
              onReorder:
                  _reorderMotions,
              itemBuilder:
                  (context, index) {
                final config =
                    orderedConfigurations[
                        index];

                return Card(
                  key: ValueKey(
                    config.motion.id,
                  ),
                  margin:
                      const EdgeInsets.only(
                    bottom: 10,
                  ),
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets
                            .symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),

                    leading: CircleAvatar(
                      child: Text(
                        '${index + 1}',
                        style:
                            const TextStyle(
                          fontWeight:
                              FontWeight.bold,
                        ),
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

                    subtitle:
                        Padding(
                      padding:
                          const EdgeInsets.only(
                        top: 5,
                      ),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _infoChip(
                            config.mode.label,
                          ),
                          _infoChip(
                            '${config.sets} sets',
                          ),
                          _infoChip(
                            '${config.reps} reps',
                          ),
                          _infoChip(
                            '${config.restSeconds}s set rest',
                          ),
                          if (config.mode.needsThreshold)
                            _infoChip('6 thresholds configured'),
                          _infoChip('Speed ${config.speedFactor.toStringAsFixed(2)}x'),
                        ],
                      ),
                    ),

                    trailing:
                        ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding:
                            EdgeInsets.all(8),
                        child: Icon(
                          Icons
                              .drag_handle,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          Padding(
            padding:
                const EdgeInsets.fromLTRB(
              16,
              8,
              16,
              8,
            ),
            child: SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed:
                    starting
                        ? null
                        : _startSequence,
                icon: const Icon(
                  Icons.play_arrow,
                ),
                label: Text(
                  starting
                      ? 'Starting...'
                      : 'Start Sequence',
                ),
              ),
            ),
          ),

          const DeviceStatusBar(),
        ],
      ),
    );
  }

  Widget _infoChip(String text) {
    return Container(
      padding:
          const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius:
            BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
        ),
      ),
    );
  }
}