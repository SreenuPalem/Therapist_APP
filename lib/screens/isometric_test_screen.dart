import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

import '../services/ble_link.dart';
import '../widgets/live_line_chart.dart';
import '../models/strength_test_result.dart';
import '../services/strength_session_recorder.dart';

/// Isometric strength test: the motors are never commanded, they just
/// stay wherever they already are. This screen starts the ESP's raw
/// load-cell stream (STRENGTH_START), plots LC1/LC2/LC3 individually
/// plus one combined graph, and stops the stream (STRENGTH_STOP) when
/// the user leaves.
class IsometricTestScreen extends StatefulWidget {
  /// True when shown inside the Strength Test page (no own app bar).
  final bool embedded;

  /// Session cart: close the page (returning true) after this many seconds.
  final int? runSeconds;

  const IsometricTestScreen({super.key, this.embedded = false, this.runSeconds});

  @override
  State<IsometricTestScreen> createState() => _IsometricTestScreenState();
}

class _IsometricTestScreenState extends State<IsometricTestScreen> {
  // Keep roughly the last 10 seconds at the firmware's ~20Hz sample rate.
  static const int _maxSamples = 200;

  final List<double> _lc1 = [];
  final List<double> _lc2 = [];
  final List<double> _lc3 = [];

  StreamSubscription<List<double>>? _sub;
  final _recorder = StrengthSessionRecorder(type: StrengthTestType.isometric);
  bool _starting = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    await _sub?.cancel();
    _sub = BleLink.instance.strengthSamples.listen(_onSample);

    try {
      await BleLink.instance.startStrengthTest();
      _recorder.start();
      _startAutoClose();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Timer? _autoTimer;
  int? _autoLeft;

  void _startAutoClose() {
    final seconds = widget.runSeconds ?? 0;
    if (seconds <= 0) return;
    _autoTimer?.cancel();
    _autoLeft = seconds;
    _autoTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _autoLeft = (_autoLeft ?? 0) - 1);
      if ((_autoLeft ?? 0) <= 0) {
        t.cancel();
        Navigator.of(context).pop(true);
      }
    });
  }

  void _onSample(List<double> sample) {
    if (sample.length != 3) return;
    _recorder.add(sample);
    setState(() {
      _pushCapped(_lc1, sample[0]);
      _pushCapped(_lc2, sample[1]);
      _pushCapped(_lc3, sample[2]);
    });
  }

  void _pushCapped(List<double> list, double value) {
    list.add(value);
    if (list.length > _maxSamples) list.removeAt(0);
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _sub?.cancel();
    // The isometric test has no explicit end, so leaving the screen ends it.
    unawaited(_recorder.finish());
    // Best-effort stop; the screen is closing either way.
    unawaited(BleLink.instance.stopStrengthTest().catchError((_) {}));
    super.dispose();
  }

  double _latest(List<double> list) => list.isEmpty ? 0 : list.last;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(flexibleSpace: const AppBarGradient(), 
        title: const Text('Isometric Test'),
      ),
      body: _starting
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _ErrorView(message: _error!, onRetry: () {
                  setState(() {
                    _error = null;
                    _starting = true;
                  });
                  _start();
                })
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.deepPurple.shade50,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: const [
                          Icon(Icons.info_outline, color: Colors.deepPurple, size: 20),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Motors are static. Apply force and hold — readings are live from all three load cells.',
                              style: TextStyle(fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    _liveValuesRow(),
                    const SizedBox(height: 20),
                    _sectionTitle('Load Cell 1'),
                    LiveLineChart(
                      series: [ChartSeries(label: 'LC1', color: Colors.redAccent, values: _lc1)],
                      showLegend: false,
                    ),
                    const SizedBox(height: 20),
                    _sectionTitle('Load Cell 2'),
                    LiveLineChart(
                      series: [ChartSeries(label: 'LC2', color: Colors.blueAccent, values: _lc2)],
                      showLegend: false,
                    ),
                    const SizedBox(height: 20),
                    _sectionTitle('Load Cell 3'),
                    LiveLineChart(
                      series: [ChartSeries(label: 'LC3', color: Colors.green, values: _lc3)],
                      showLegend: false,
                    ),
                    const SizedBox(height: 20),
                    _sectionTitle('Combined'),
                    LiveLineChart(
                      series: [
                        ChartSeries(label: 'LC1', color: Colors.redAccent, values: _lc1),
                        ChartSeries(label: 'LC2', color: Colors.blueAccent, values: _lc2),
                        ChartSeries(label: 'LC3', color: Colors.green, values: _lc3),
                      ],
                      height: 200,
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
    );
  }

  Widget _sectionTitle(String text) => SectionLabel(text);

  Widget _liveValuesRow() {
    return Row(
      children: [
        Expanded(child: _liveValueCard('LC1', _latest(_lc1), Colors.redAccent)),
        const SizedBox(width: 10),
        Expanded(child: _liveValueCard('LC2', _latest(_lc2), Colors.blueAccent)),
        const SizedBox(width: 10),
        Expanded(child: _liveValueCard('LC3', _latest(_lc3), Colors.green)),
      ],
    );
  }

  Widget _liveValueCard(String label, double value, Color color) {
    return MetricTile(label: label, value: '${value.toStringAsFixed(2)} kg', color: color);
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: AppColors.dangerSoft, borderRadius: BorderRadius.circular(22)),
              child: const Icon(Icons.link_off_rounded, color: AppColors.danger, size: 36),
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.inkSoft, fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}