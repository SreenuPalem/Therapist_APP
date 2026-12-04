import 'dart:async';

import 'package:flutter/material.dart';

import '../services/session_log.dart';

import '../models/motion.dart';
import '../services/ble_link.dart';
import '../widgets/device_status_bar.dart';
import 'play_motion_configure_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class PlayingMotionScreen
    extends StatefulWidget {
  final List<MotionPlaybackConfig>
      configurations;

  /// Common rest time between motions.
  ///
  /// This is different from the per-motion
  /// restSeconds, which is the rest between sets.
  final int restBetweenMotions;

  /// When true (session cart), the page closes by itself shortly after the
  /// last motion completes and returns true.
  final bool closeWhenDone;

  const PlayingMotionScreen({
    super.key,
    required this.configurations,
    required this.restBetweenMotions,
    this.closeWhenDone = false,
  });

  @override
  State<PlayingMotionScreen> createState() =>
      _PlayingMotionScreenState();
}

class _PlayingMotionScreenState
    extends State<PlayingMotionScreen> {
  StreamSubscription<String>? _sub;
  final SessionLogger _log = SessionLogger('Play Motion');

  // ------------------------------------------------------------
  // CURRENT MOTION
  // ------------------------------------------------------------

  int currentMotionIndex = 0;

  // ------------------------------------------------------------
  // CURRENT SET / REP
  // ------------------------------------------------------------

  int currentSet = 1;
  int currentRep = 0;

  // ------------------------------------------------------------
  // STATES
  // ------------------------------------------------------------

  bool resting = false;

  bool restingBetweenMotions =
      false;

  bool completed = false;

  bool stopping = false;

  bool startingNextMotion =
      false;

  String? status;
  bool deviceFault = false;
  String? deviceFaultMessage;

  // ------------------------------------------------------------
  // BETWEEN-MOTION REST
  // ------------------------------------------------------------

  Timer? _motionRestTimer;

  int motionRestRemaining = 0;

  MotionPlaybackConfig
      get currentConfig =>
          widget.configurations[
              currentMotionIndex];

  @override
  void initState() {
    super.initState();

    _sub = BleLink.instance.lines.listen(
      _onLine,
    );

    _log.begin({
      'motions': [
        for (final c in widget.configurations)
          {
            'name': c.motion.name,
            'mode': c.mode.label,
            'sets': c.sets,
            'reps': c.reps,
            'speed': c.speedFactor,
            'thresholdsKg': c.directionalThresholds,
          }
      ],
    });

    // Start first motion after the screen
    // has been displayed.
    WidgetsBinding.instance
        .addPostFrameCallback((_) {
      _startCurrentMotion();
    });
  }

  @override
  void dispose() {
    if (_log.active) _finishLog();
    _sub?.cancel();
    _motionRestTimer?.cancel();

    super.dispose();
  }

  void _closeIfDone() {
    if (!widget.closeWhenDone) return;
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted && completed) Navigator.of(context).pop(true);
    });
  }

  /// Saves this session to the active patient's history.
  void _finishLog() {
    if (!_log.active) return;
    final total = widget.configurations.length;
    final done = completed ? total : currentMotionIndex;
    final modes = widget.configurations.map((c) => c.mode.label).toSet().join(', ');
    final first = widget.configurations.first;
    final volume = widget.configurations.every((c) => c.sets == first.sets && c.reps == first.reps)
        ? '${first.sets} × ${first.reps}'
        : 'mixed sets';
    _log.end(
      completed: completed,
      summary: '$done of $total motion${total == 1 ? '' : 's'}  ·  $modes  ·  $volume',
      details: {'motionsCompleted': done},
    );
  }

  // ==========================================================
  // BLE MESSAGE HANDLER
  // ==========================================================

  void _onLine(String line) {
    if (!mounted) return;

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

        resting = false;
        startingNextMotion = false;

        status = 'Playing';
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
        restingBetweenMotions = false;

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
        restingBetweenMotions = false;

        status = 'Playing';
      });

      return;
    }

    // ----------------------------------------------------------
    // MOTION COMPLETED
    // ----------------------------------------------------------

    if (line == 'ALL_COMPLETE') {
      _handleMotionComplete();
      return;
    }

    // ----------------------------------------------------------
    // DEVICE ERROR
    // ----------------------------------------------------------

    if (line.startsWith('ERR:')) {
      final raw = line.substring(4);
      final parts = raw.split(',');
      final code = parts.isNotEmpty ? parts[0] : raw;
      final detail = parts.length > 1 ? parts.sublist(1).join(', ') : '';

      setState(() {
        startingNextMotion = false;
        resting = false;
        restingBetweenMotions = false;
        deviceFault = true;
        deviceFaultMessage = _formatDeviceFault(code, detail);
        status = deviceFaultMessage;
      });

      return;
    }
  }

  String _formatDeviceFault(String code, String detail) {
    switch (code) {
      case 'M1_LIMIT':
        return detail.isEmpty
            ? 'Motion stopped: Motor 1 reached its travel limit.'
            : 'Motion stopped: Motor 1 reached its travel limit ($detail steps).';
      case 'M2_LIMIT':
        return detail.isEmpty
            ? 'Motion stopped: Motor 2 (Z axis) reached its travel limit.'
            : 'Motion stopped: Motor 2 (Z axis) reached its travel limit ($detail steps).';
      case 'M1_TARGET_OUT_OF_RANGE':
        return detail.isEmpty
            ? 'Motion stopped: Motor 1 target is outside the allowed range.'
            : 'Motion stopped: Motor 1 target is outside the allowed range ($detail steps).';
      case 'Z_TARGET_OUT_OF_RANGE':
        return detail.isEmpty
            ? 'Motion stopped: Z-axis target is outside the allowed range.'
            : 'Motion stopped: Z-axis target is outside the allowed range ($detail steps).';
      case 'BAD_SAMPLE':
        return detail.isEmpty
            ? 'Motion upload failed: an invalid sample was received.'
            : 'Motion upload failed: invalid sample at index $detail.';
      case 'TRANSFER_TIMEOUT':
        return 'Motion data transfer timed out.';
      default:
        return detail.isEmpty
            ? 'Device error: $code'
            : 'Device error: $code ($detail)';
    }
  }

  // ==========================================================
  // START CURRENT MOTION
  // ==========================================================

  Future<void>
      _startCurrentMotion() async {
    if (!mounted) return;

    final config =
        currentConfig;

    setState(() {
      startingNextMotion = true;
      deviceFault = false;
      deviceFaultMessage = null;

      resting = false;

      restingBetweenMotions = false;

      currentSet = 1;
      currentRep = 0;

      status =
          'Uploading ${config.motion.name}...';
    });

    try {
      // --------------------------------------------------------
      // UPLOAD CURRENT MOTION
      // --------------------------------------------------------

      await BleLink.instance.uploadMotion(
        config.motion.samples,
        onProgress:
            (sent, total) {
          if (!mounted) return;

          setState(() {
            status =
                'Uploading '
                '${config.motion.name}... '
                '$sent / $total samples';
          });
        },
      );

      if (!mounted) return;

      // --------------------------------------------------------
      // START CURRENT MOTION
      // --------------------------------------------------------

      setState(() {
        status =
            'Starting ${config.motion.name}...';
      });

      await BleLink.instance.playUploaded(
        mode: config.mode,
        thresholdKg:
            config.thresholdKg,
        directionalThresholds: config.directionalThresholds,
        speedFactor: config.speedFactor,
        sets: config.sets,
        reps: config.reps,
        restSeconds:
            config.restSeconds,
      );

      if (!mounted) return;

      setState(() {
        startingNextMotion = false;

        resting = false;

        restingBetweenMotions = false;

        currentSet = 1;
        currentRep = 0;

        status = 'Playing';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        startingNextMotion = false;
        if (!deviceFault) {
          status = 'Failed: $e';
        }
      });
    }
  }

  // ==========================================================
  // MOTION COMPLETED
  // ==========================================================

  Future<void>
      _handleMotionComplete() async {
    if (!mounted) return;

    final isLastMotion =
        currentMotionIndex ==
            widget.configurations.length -
                1;

    // ----------------------------------------------------------
    // FINAL MOTION
    //
    // No rest after final motion.
    // ----------------------------------------------------------

    if (isLastMotion) {
      setState(() {
        completed = true;
        _finishLog();

        resting = false;

        restingBetweenMotions =
            false;

        startingNextMotion =
            false;

        status =
            'All motions completed';
      });
      _closeIfDone();

      return;
    }

    // ----------------------------------------------------------
    // THERE IS ANOTHER MOTION
    // ----------------------------------------------------------

    final restSeconds =
        currentConfig.restAfterMotionSeconds ??
            widget.restBetweenMotions;

    // ----------------------------------------------------------
    // NO BETWEEN-MOTION REST
    // ----------------------------------------------------------

    if (restSeconds <= 0) {
      await _startNextMotion();
      return;
    }

    // ----------------------------------------------------------
    // START BETWEEN-MOTION REST
    // ----------------------------------------------------------

    final nextMotion =
        widget.configurations[
            currentMotionIndex + 1];

    setState(() {
      // Move the displayed index to the
      // upcoming motion.
      currentMotionIndex++;

      currentSet = 1;
      currentRep = 0;

      resting = false;

      restingBetweenMotions =
          true;

      startingNextMotion = true;

      motionRestRemaining =
          restSeconds;

      status =
          'Rest before '
          '${nextMotion.motion.name}';
    });

    _motionRestTimer?.cancel();

    _motionRestTimer = Timer.periodic(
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

            restingBetweenMotions =
                false;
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

  // ==========================================================
  // START NEXT MOTION WITHOUT REST
  // ==========================================================

  Future<void>
      _startNextMotion() async {
    if (!mounted) return;

    final nextIndex =
        currentMotionIndex + 1;

    if (nextIndex >=
        widget.configurations.length) {
      setState(() {
        completed = true;
        _finishLog();
      });
      _closeIfDone();

      return;
    }

    setState(() {
      currentMotionIndex =
          nextIndex;

      currentSet = 1;
      currentRep = 0;

      resting = false;

      restingBetweenMotions =
          false;

      startingNextMotion = true;

      status =
          'Preparing '
          '${currentConfig.motion.name}...';
    });

    await Future.delayed(
      const Duration(
        milliseconds: 300,
      ),
    );

    if (!mounted) return;

    await _startCurrentMotion();
  }

  // ==========================================================
  // STOP
  // ==========================================================

  Future<void> _stop() async {
    if (stopping) return;

    _motionRestTimer?.cancel();

    setState(() {
      stopping = true;

      status =
          'Stopping playback...';
    });

    try {
      await BleLink.instance.stopPlayback();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        stopping = false;
        deviceFault = true;
        deviceFaultMessage = 'Could not confirm device stop: $e';
        status = deviceFaultMessage;
      });
      return;
    }

    if (!mounted) return;

    Navigator.of(context).pop();
  }

  // ==========================================================
  // PROGRESS
  // ==========================================================

  double get _repProgress {
    final reps =
        currentConfig.reps;

    if (reps <= 0) {
      return 0;
    }

    return (
      currentRep / reps
    ).clamp(0.0, 1.0);
  }

  // ==========================================================
  // BUILD
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    final config =
        currentConfig;

    return Scaffold(
      appBar: AppBar(flexibleSpace: const AppBarGradient(), 
        automaticallyImplyLeading:
            false,
        title: const Text(
          'Playing Motion',
        ),
        leading: completed
            ? const SizedBox.shrink()
            : const BackButton(),
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: Center(
                  child: Padding(
                    padding:
                        const EdgeInsets.all(
                      24,
                    ),
                    child: Column(
                      mainAxisSize:
                          MainAxisSize.min,
                      children: [
                        // ------------------------------------------------
                        // MOTION NUMBER
                        // ------------------------------------------------

                        Text(
                          'Motion '
                          '${currentMotionIndex + 1}'
                          ' of '
                          '${widget.configurations.length}',
                          style: TextStyle(
                            color: Colors
                                .grey
                                .shade600,
                            fontWeight:
                                FontWeight.w500,
                          ),
                        ),

                        const SizedBox(
                          height: 6,
                        ),

                        // ------------------------------------------------
                        // MOTION NAME
                        // ------------------------------------------------

                        Text(
                          config.motion.name,
                          textAlign:
                              TextAlign.center,
                          style:
                              const TextStyle(
                            fontSize: 18,
                            fontWeight:
                                FontWeight.bold,
                          ),
                        ),

                        const SizedBox(
                          height: 24,
                        ),

                        // ------------------------------------------------
                        // REP CIRCLE
                        // ------------------------------------------------

                        Container(
                          width: 236,
                          height: 236,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                            boxShadow: [
                              BoxShadow(
                                color: (resting ? AppColors.warning : AppColors.primary).withOpacity(0.18),
                                blurRadius: 40,
                                offset: const Offset(0, 16),
                              ),
                            ],
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox.expand(
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0, end: _repProgress.clamp(0.0, 1.0).toDouble()),
                                  duration: const Duration(milliseconds: 400),
                                  builder: (context, v, _) => CircularProgressIndicator(
                                    value: v,
                                    strokeWidth: 14,
                                    strokeCap: StrokeCap.round,
                                    backgroundColor: resting ? AppColors.warningSoft : AppColors.primarySoft,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      resting ? AppColors.warning : AppColors.primary,
                                    ),
                                  ),
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    resting ? Icons.hourglass_bottom_rounded : Icons.directions_walk_rounded,
                                    size: 34,
                                    color: resting ? AppColors.warning : AppColors.primary,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '$currentRep / '
                                    '${config.reps}',
                                    style: const TextStyle(
                                      fontSize: 34,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1,
                                      color: AppColors.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    resting ? 'RESTING' : 'REPETITIONS',
                                    style: const TextStyle(
                                      color: AppColors.muted,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(
                          height: 28,
                        ),

                        // ------------------------------------------------
                        // STATS
                        // ------------------------------------------------

                        Row(
                          mainAxisAlignment:
                              MainAxisAlignment
                                  .spaceEvenly,
                          children: [
                            _statTile(
                              'Mode',
                              config.mode.label,
                            ),
                            _statTile(
                              'Set',
                              '$currentSet / '
                                  '${config.sets}',
                            ),
                            _statTile(
                              'Set Rest',
                              '${config.restSeconds}s',
                            ),
                          ],
                        ),

                        const SizedBox(
                          height: 24,
                        ),

                        // ------------------------------------------------
                        // STATUS
                        // ------------------------------------------------

                        if (status != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: deviceFault
                                ? Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Colors.red.shade300),
                                      borderRadius: BorderRadius.circular(10),
                                      color: Colors.red.shade50,
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            status!,
                                            textAlign: TextAlign.left,
                                            style: TextStyle(
                                              color: Colors.red.shade800,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : Text(
                                    status!,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Colors.grey.shade700),
                                  ),
                          ),

                        // ------------------------------------------------
                        // STOP BUTTON
                        // ------------------------------------------------

                        SizedBox(
                          width:
                              double.infinity,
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
                                  : 'Stop',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const DeviceStatusBar(),
            ],
          ),

          // ==========================================================
          // BETWEEN-MOTION REST OVERLAY
          // ==========================================================

          if (restingBetweenMotions &&
              !completed)
            Container(
              color:
                  Colors.black.withOpacity(
                0.35,
              ),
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
                        Container(
                          width: 72,
                          height: 72,
                          decoration:
                              BoxDecoration(
                            color: Colors
                                .blue
                                .shade50,
                            shape:
                                BoxShape.circle,
                          ),
                          child:
                              const Icon(
                            Icons
                                .hourglass_bottom,
                            size: 38,
                            color:
                                Colors.blue,
                          ),
                        ),

                        const SizedBox(
                          height: 18,
                        ),

                        const Text(
                          'Rest',
                          style:
                              TextStyle(
                            fontSize: 22,
                            fontWeight:
                                FontWeight
                                    .bold,
                          ),
                        ),

                        const SizedBox(
                          height: 8,
                        ),

                        Text(
                          '$motionRestRemaining',
                          style:
                              const TextStyle(
                            fontSize: 42,
                            fontWeight:
                                FontWeight
                                    .bold,
                          ),
                        ),

                        const SizedBox(
                          height: 4,
                        ),

                        const Text(
                          'seconds',
                          style:
                              TextStyle(
                            color:
                                Colors.grey,
                          ),
                        ),

                        const SizedBox(
                          height: 18,
                        ),

                        Text(
                          'Next motion:',
                          style:
                              TextStyle(
                            color: Colors
                                .grey
                                .shade600,
                          ),
                        ),

                        const SizedBox(
                          height: 4,
                        ),

                        Text(
                          config.motion.name,
                          textAlign:
                              TextAlign.center,
                          style:
                              const TextStyle(
                            fontSize: 17,
                            fontWeight:
                                FontWeight
                                    .bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // ==========================================================
          // UPLOADING NEXT MOTION OVERLAY
          // ==========================================================

          if (startingNextMotion &&
              !restingBetweenMotions &&
              !completed)
            Container(
              color:
                  Colors.black.withOpacity(
                0.25,
              ),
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
                          status ??
                              'Preparing motion...',
                          textAlign:
                              TextAlign.center,
                          style:
                              const TextStyle(
                            fontWeight:
                                FontWeight
                                    .w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // ==========================================================
          // FINAL COMPLETION
          // ==========================================================

          if (completed)
            Container(
              color:
                  Colors.black.withOpacity(
                0.5,
              ),
              child: Center(
                child: Container(
                  margin:
                      const EdgeInsets.all(
                    32,
                  ),
                  padding:
                      const EdgeInsets.all(
                    24,
                  ),
                  decoration:
                      BoxDecoration(
                    color: Colors.white,
                    borderRadius:
                        BorderRadius.circular(
                      20,
                    ),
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
                          size: 36,
                          color:
                              Colors.green,
                        ),
                      ),

                      const SizedBox(
                        height: 16,
                      ),

                      const Text(
                        'Motion Sequence Completed!',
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
                        height: 8,
                      ),

                      Text(
                        '${widget.configurations.length} '
                        'motion'
                        '${widget.configurations.length == 1 ? '' : 's'} '
                        'completed successfully.',
                        textAlign:
                            TextAlign.center,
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
        ],
      ),
    );
  }

  Widget _statTile(
    String label,
    String value,
  ) {
    return Container(
      width: 96,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}
