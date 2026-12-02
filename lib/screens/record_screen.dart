import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/motion.dart';
import '../services/ble_link.dart';
import '../widgets/device_status_bar.dart';
import 'motion_recorded_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key});

  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  bool recording = false;
  bool busy = false;

  String status = 'Tap to start recording';

  Timer? _ticker;
  Duration elapsed = Duration.zero;

  final List<double> _wave = List.filled(40, 0.0);
  final _rand = Random();
  final List<TextEditingController> _recordThresholdControllers =
      List.generate(6, (_) => TextEditingController(text: '1.50'));
  final TextEditingController _recordSpeedController =
      TextEditingController(text: '1.00');

  @override
  void dispose() {
    _ticker?.cancel();
    for (final c in _recordThresholdControllers) { c.dispose(); }
    _recordSpeedController.dispose();
    super.dispose();
  }

  // ============================================================
  // UI TIMER
  // ============================================================

  void _tick() {
    if (!mounted) return;

    setState(() {
      elapsed += const Duration(milliseconds: 100);

      _wave.removeAt(0);

      _wave.add(
        recording
            ? (_rand.nextDouble() * 2 - 1)
            : 0.0,
      );
    });
  }

  // ============================================================
  // FORMAT TIME
  // ============================================================

  String _fmt(Duration d) {
    final h =
        d.inHours.toString().padLeft(2, '0');

    final m =
        (d.inMinutes % 60)
            .toString()
            .padLeft(2, '0');

    final s =
        (d.inSeconds % 60)
            .toString()
            .padLeft(2, '0');

    return '$h:$m:$s';
  }

  // ============================================================
  // EXPORT RAW + CLEANED CSV
  // ============================================================

  Future<void> _exportRawAndCleaned(
    List<MotionSample> rawSamples,
    List<MotionSample> cleanedSamples,
  ) async {
    try {
      final directory =
          await getTemporaryDirectory();

      // ========================================================
      // RAW CSV
      // ========================================================

      final rawBuffer = StringBuffer();

      rawBuffer.writeln(
        'Index,Time_ms,W1,W2,W3,P1,P2,P3',
      );

      for (int i = 0;
          i < rawSamples.length;
          i++) {
        final s = rawSamples[i];

        rawBuffer.writeln(
          '$i,'
          '${i * 50},'
          '${s.w1.toStringAsFixed(3)},'
          '${s.w2.toStringAsFixed(3)},'
          '${s.w3.toStringAsFixed(3)},'
          '${s.p1},'
          '${s.p2},'
          '${s.p3}',
        );
      }

      final rawFile = File(
        '${directory.path}/motion_raw.csv',
      );

      await rawFile.writeAsString(
        rawBuffer.toString(),
      );

      // ========================================================
      // CLEANED CSV
      // ========================================================

      final cleanedBuffer =
          StringBuffer();

      cleanedBuffer.writeln(
        'Index,Time_ms,W1,W2,W3,P1,P2,P3',
      );

      for (int i = 0;
          i < cleanedSamples.length;
          i++) {
        final s = cleanedSamples[i];

        cleanedBuffer.writeln(
          '$i,'
          '${i * 100},'
          '${s.w1.toStringAsFixed(3)},'
          '${s.w2.toStringAsFixed(3)},'
          '${s.w3.toStringAsFixed(3)},'
          '${s.p1},'
          '${s.p2},'
          '${s.p3}',
        );
      }

      final cleanedFile = File(
        '${directory.path}/motion_cleaned.csv',
      );

      await cleanedFile.writeAsString(
        cleanedBuffer.toString(),
      );

      // ========================================================
      // DEBUG INFORMATION
      // ========================================================

      debugPrint(
        '========================================',
      );

      debugPrint(
        'RAW samples     : ${rawSamples.length}',
      );

      debugPrint(
        'CLEANED samples : ${cleanedSamples.length}',
      );

      debugPrint(
        'REMOVED         : '
        '${rawSamples.length - cleanedSamples.length}',
      );

      debugPrint(
        'RAW file        : ${rawFile.path}',
      );

      debugPrint(
        'CLEANED file    : ${cleanedFile.path}',
      );

      debugPrint(
        '========================================',
      );

      // ========================================================
      // SHARE BOTH FILES
      // ========================================================

      await SharePlus.instance.share(
        ShareParams(
          text:
              'Motion recording data\n\n'
              'Raw samples: ${rawSamples.length}\n'
              'Cleaned samples: ${cleanedSamples.length}\n'
              'Removed samples: '
              '${rawSamples.length - cleanedSamples.length}',
          files: [
            XFile(rawFile.path),
            XFile(cleanedFile.path),
          ],
        ),
      );
    } catch (e) {
      debugPrint(
        'Export failed: $e',
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(
        SnackBar(
          content: Text(
            'Export failed: $e',
          ),
        ),
      );
    }
  }

  // ============================================================
  // START RECORDING
  // ============================================================

  Future<void> _start() async {
    setState(() {
      busy = true;
      status = 'Starting recording...';
    });

    try {
      final thresholds = _recordThresholdControllers
          .map((c) => double.tryParse(c.text.trim()) ?? 0.0).toList();
      final speed = double.tryParse(_recordSpeedController.text.trim()) ?? 0.0;
      if (thresholds.any((v) => !v.isFinite || v <= 0)) {
        throw Exception('Enter six positive recording thresholds.');
      }
      if (!speed.isFinite || speed < 0.5 || speed > 2.0) {
        throw Exception('Recording speed must be between 0.5 and 2.0.');
      }
      await BleLink.instance.startRecording(
        directionalThresholds: thresholds,
        speedFactor: speed,
      );

      elapsed = Duration.zero;

      _ticker?.cancel();

      _ticker = Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => _tick(),
      );

      if (!mounted) return;

      setState(() {
        recording = true;

        status =
            'Recording... move through the motion, '
            'then tap Stop.';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        status =
            'Failed to start recording. $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  // ============================================================
  // STOP RECORDING
  // ============================================================

  Future<void> _stop() async {
    _ticker?.cancel();

    if (!mounted) return;

    setState(() {
      busy = true;
      status = 'Stopping...';
    });

    try {
      // --------------------------------------------------------
      // Tell ESP to stop
      // --------------------------------------------------------

      final count =
          await BleLink.instance.stopRecording();

      if (count == 0) {
        if (!mounted) return;

        setState(() {
          recording = false;

          status =
              'Nothing was recorded. '
              'Tap to try again.';
        });

        return;
      }

      // --------------------------------------------------------
      // Download RAW recording from ESP
      // --------------------------------------------------------

      if (!mounted) return;

      setState(() {
        status =
            'Fetching $count samples from device...';
      });

      final rawSamples =
          await BleLink.instance.fetchRecordedData(
        onProgress:
            (received, total) {
          if (!mounted) return;

          setState(() {
            status =
                'Fetching data... '
                '$received'
                '${total != null ? '/$total' : ''}';
          });
        },
      );

      // --------------------------------------------------------
      // Clear ESP only after complete recording arrived
      // --------------------------------------------------------

      await BleLink.instance
          .clearRecordedOnEsp();

      if (!mounted) return;

      // --------------------------------------------------------
      // KEEP RAW RECORDING
      // --------------------------------------------------------
      //
      // The complete recording has now arrived from the ESP.
      // Do NOT smooth it here.
      //
      // MotionRecordedScreen asks the user:
      //   "Smooth this motion?"
      //
      // YES -> end-to-end interpolation
      // NO  -> raw recording unchanged
      // --------------------------------------------------------

      final samples = List<MotionSample>.from(rawSamples);

      debugPrint('========================================');
      debugPrint('RAW samples received: ${rawSamples.length}');
      debugPrint('Waiting for Smooth YES/NO selection');
      debugPrint('========================================');

      if (!mounted) return;

      setState(() {
        status =
            'Recording received. Choose whether to smooth it...';
      });

      // --------------------------------------------------------
      // SHOW RECORDED MOTION SCREEN WITH RAW DATA
      // --------------------------------------------------------

      final saved =
          await Navigator.of(context)
              .push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              MotionRecordedScreen(
            samples: samples,
          ),
        ),
      );

      if (!mounted) return;

      if (saved == true) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          recording = false;
          status =
              'Tap to start recording';
          elapsed = Duration.zero;
        });
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        status =
            'Something went wrong: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(flexibleSpace: const AppBarGradient(), 
        title: const Text(
          'Record Motion',
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding:
                    const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize:
                      MainAxisSize.min,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.tune_rounded, size: 18, color: AppColors.primary),
                                SizedBox(width: 8),
                                Text('Recording force thresholds (kg)',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        color: AppColors.ink)),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8, runSpacing: 8,
                              children: List.generate(6, (i) {
                                const labels = ['M1 Forward', 'M1 Backward', 'M2 Forward',
                                  'M2 Backward', 'M3 Forward', 'M3 Backward'];
                                return SizedBox(
                                  width: 135,
                                  child: TextField(
                                    controller: _recordThresholdControllers[i],
                                    enabled: !recording && !busy,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: InputDecoration(labelText: labels[i],
                                      isDense: true),
                                  ),
                                );
                              }),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: 135,
                              child: TextField(
                                controller: _recordSpeedController,
                                enabled: !recording && !busy,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                decoration: const InputDecoration(
                                  labelText: 'Speed factor (0.5–2.0)',
                                  isDense: true),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // ------------------------------------------------
                    // DURATION
                    // ------------------------------------------------

                    Text(
                      _fmt(elapsed),
                      style:
                          const TextStyle(
                        fontSize: 48,
                        fontWeight:
                            FontWeight.w800,
                        letterSpacing: -1,
                        color: AppColors.navy,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),

                    const Text(
                      'DURATION',
                      style: TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.6,
                      ),
                    ),

                    const SizedBox(
                      height: 40,
                    ),

                    // ------------------------------------------------
                    // WAVE
                    // ------------------------------------------------

                    SizedBox(
                      height: 80,
                      child: CustomPaint(
                        size: const Size(
                          double.infinity,
                          80,
                        ),
                        painter:
                            _WavePainter(
                          _wave,
                        ),
                      ),
                    ),

                    const SizedBox(
                      height: 40,
                    ),

                    // ------------------------------------------------
                    // STATUS
                    // ------------------------------------------------

                    Text(
                      status,
                      textAlign:
                          TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.inkSoft,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(
                      height: 32,
                    ),

                    // ------------------------------------------------
                    // RECORD / STOP BUTTON
                    // ------------------------------------------------

                    GestureDetector(
                      onTap: busy
                          ? null
                          : (recording
                              ? _stop
                              : _start),
                      child: Container(
                        width: 92,
                        height: 92,
                        decoration:
                            BoxDecoration(
                          shape:
                              BoxShape.circle,
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: recording
                                ? const [Color(0xFFFF6B6B), AppColors.danger]
                                : const [AppColors.primaryBright, AppColors.navy],
                          ),
                          border: Border.all(color: Colors.white, width: 5),
                          boxShadow: [
                            BoxShadow(
                              color: (recording ? AppColors.danger : AppColors.primary)
                                  .withOpacity(0.35),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Center(
                          child: busy
                              ? const CircularProgressIndicator(
                                  color:
                                      Colors.white,
                                )
                              : Icon(
                                  recording
                                      ? Icons.stop
                                      : Icons
                                          .fiber_manual_record,
                                  color:
                                      Colors.white,
                                  size: 36,
                                ),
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
    );
  }
}

// ================================================================
// WAVE PAINTER
// ================================================================

class _WavePainter
    extends CustomPainter {
  final List<double> values;

  _WavePainter(this.values);

  @override
  void paint(
    Canvas canvas,
    Size size,
  ) {
    final paint = Paint()
      ..color =
          AppColors.primary
      ..strokeWidth = 3
      ..strokeCap =
          StrokeCap.round;

    final mid =
        size.height / 2;

    final step =
        size.width / values.length;

    for (int i = 0;
        i < values.length;
        i++) {
      final x =
          i * step + step / 2;

      final h =
          values[i] * mid;

      canvas.drawLine(
        Offset(
          x,
          mid - h,
        ),
        Offset(
          x,
          mid + h,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(
    covariant _WavePainter
        oldDelegate,
  ) {
    return true;
  }
}