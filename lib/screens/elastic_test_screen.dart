import 'dart:async';

import 'package:flutter/material.dart';

import '../services/ble_link.dart';
import '../widgets/live_line_chart.dart';
import '../models/strength_test_result.dart';
import '../services/strength_session_recorder.dart';

/// Elastic strength mode.
///
/// The user enters:
///   1. Initial threshold (kg)
///   2. Incremental threshold (kg) for every 100 motor steps
///
/// When the test starts, the Mega captures the current motor position as
/// the Elastic reference. Each motor then uses a threshold that grows with
/// its distance from that reference and falls again while returning.
///
/// Load-cell mapping for the Elastic display:
///   LC1 -> X
///   LC2 -> Z
///   LC3 -> Y
class ElasticTestScreen extends StatefulWidget {
  const ElasticTestScreen({super.key});

  @override
  State<ElasticTestScreen> createState() => _ElasticTestScreenState();
}

class _ElasticTestScreenState extends State<ElasticTestScreen> {
  static const int _maxSamples = 200;

  final _initialCtrl = TextEditingController(text: '1.0');
  final _incrementCtrl = TextEditingController(text: '1.0');

  final List<double> _x = [];
  final List<double> _y = [];
  final List<double> _z = [];

  StreamSubscription<List<double>>? _sampleSub;
  StreamSubscription<String>? _lineSub;

  final _recorder = StrengthSessionRecorder(
    type: StrengthTestType.elastic,
    // Samples arrive as LC1, LC2, LC3, which this screen shows as X, Z, Y.
    channelLabels: const ['X', 'Z', 'Y'],
  );
  Map<String, dynamic> _parameters = const {};

  bool _running = false;
  bool _starting = false;
  bool _stopping = false;
  String? _error;

  int _p1 = 0;
  int _p2 = 0;
  int _p3 = 0;

  double _t1 = 1.0;
  double _t2 = 1.0;
  double _t3 = 1.0;

  @override
  void initState() {
    super.initState();

    // SD,w1,w2,w3 is already routed by BleLink to strengthSamples.
    _sampleSub = BleLink.instance.strengthSamples.listen((sample) {
      if (!mounted || sample.length != 3) return;

      _recorder.add(sample);

      setState(() {
        // LC1 = X, LC2 = Z, LC3 = Y
        _push(_x, sample[0]);
        _push(_z, sample[1]);
        _push(_y, sample[2]);
      });
    });

    // ELASTIC_STATUS,p1,p2,p3,t1,t2,t3 is forwarded by the ESP.
    _lineSub = BleLink.instance.lines.listen(_onLine);
  }

  void _onLine(String line) {
    if (!mounted || !line.startsWith('ELASTIC_STATUS,')) return;

    final t = line.split(',');
    if (t.length != 7) return;

    final p1 = int.tryParse(t[1]);
    final p2 = int.tryParse(t[2]);
    final p3 = int.tryParse(t[3]);
    final t1 = double.tryParse(t[4]);
    final t2 = double.tryParse(t[5]);
    final t3 = double.tryParse(t[6]);

    if (p1 == null ||
        p2 == null ||
        p3 == null ||
        t1 == null ||
        t2 == null ||
        t3 == null) {
      return;
    }

    setState(() {
      _p1 = p1;
      _p2 = p2;
      _p3 = p3;
      _t1 = t1;
      _t2 = t2;
      _t3 = t3;
    });
  }

  void _push(List<double> list, double value) {
    list.add(value);
    if (list.length > _maxSamples) {
      list.removeAt(0);
    }
  }

  Future<void> _start() async {
    final initial = double.tryParse(_initialCtrl.text.trim());
    final increment = double.tryParse(_incrementCtrl.text.trim());

    if (initial == null || initial <= 0) {
      setState(() => _error = 'Enter an initial threshold greater than 0 kg.');
      return;
    }

    if (increment == null || increment < 0) {
      setState(() => _error = 'Enter an increment of 0 kg or greater.');
      return;
    }

    if (!BleLink.instance.isConnected) {
      setState(() => _error = 'Device is not connected.');
      return;
    }

    setState(() {
      _starting = true;
      _error = null;
      _x.clear();
      _y.clear();
      _z.clear();
      _p1 = 0;
      _p2 = 0;
      _p3 = 0;
      _t1 = initial;
      _t2 = initial;
      _t3 = initial;
    });

    try {
      await BleLink.instance.sendAndWait(
        'ELASTIC,${initial.toStringAsFixed(3)},${increment.toStringAsFixed(3)}',
        (line) =>
            line == 'ELASTIC_STARTED' || line.startsWith('ERR:'),
        timeout: const Duration(seconds: 8),
      ).then((line) {
        if (line.startsWith('ERR:')) {
          throw Exception('ESP rejected Elastic Mode: $line');
        }
      });

      _parameters = {
        'initialThresholdKg': initial,
        'incrementKgPer100Steps': increment,
      };
      _recorder.start();

      if (!mounted) return;
      setState(() {
        _running = true;
        _starting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _running = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _stop() async {
    if (_stopping) return;

    setState(() => _stopping = true);

    try {
      await BleLink.instance.sendAndWait(
        'ELASTIC_STOP',
        (line) =>
            line == 'ELASTIC_STOPPED' ||
            line == 'STOPPED' ||
            line.startsWith('ERR:'),
        timeout: const Duration(seconds: 8),
      );
    } catch (_) {}

    final saved = await _recorder.finish(parameters: _parameters);

    if (!mounted) return;
    setState(() {
      _running = false;
      _stopping = false;
    });
    if (saved != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Elastic test saved to patient history.')),
      );
    }
  }

  @override
  void dispose() {
    _sampleSub?.cancel();
    _lineSub?.cancel();

    if (_running) {
      unawaited(BleLink.instance.send('ELASTIC_STOP'));
    }
    if (_recorder.isRecording) {
      unawaited(_recorder.finish(completed: false, parameters: _parameters));
    }

    _initialCtrl.dispose();
    _incrementCtrl.dispose();
    super.dispose();
  }

  double _latest(List<double> list) => list.isEmpty ? 0 : list.last;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Elastic Test'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _configurationCard(),
          const SizedBox(height: 16),

          if (_error != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, color: Colors.redAccent),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!)),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          if (_running) ...[
            _liveThresholdCards(),
            const SizedBox(height: 16),
            _livePositionCard(),
            const SizedBox(height: 20),

            _sectionTitle('X — Load Cell 1'),
            LiveLineChart(
              series: [
                ChartSeries(
                  label: 'X / LC1',
                  color: Colors.redAccent,
                  values: _x,
                ),
              ],
              showLegend: false,
            ),

            const SizedBox(height: 20),
            _sectionTitle('Y — Load Cell 3'),
            LiveLineChart(
              series: [
                ChartSeries(
                  label: 'Y / LC3',
                  color: Colors.green,
                  values: _y,
                ),
              ],
              showLegend: false,
            ),

            const SizedBox(height: 20),
            _sectionTitle('Z — Load Cell 2'),
            LiveLineChart(
              series: [
                ChartSeries(
                  label: 'Z / LC2',
                  color: Colors.blueAccent,
                  values: _z,
                ),
              ],
              showLegend: false,
            ),

            const SizedBox(height: 20),
            _sectionTitle('Combined X / Y / Z'),
            LiveLineChart(
              series: [
                ChartSeries(
                  label: 'X / LC1',
                  color: Colors.redAccent,
                  values: _x,
                ),
                ChartSeries(
                  label: 'Y / LC3',
                  color: Colors.green,
                  values: _y,
                ),
                ChartSeries(
                  label: 'Z / LC2',
                  color: Colors.blueAccent,
                  values: _z,
                ),
              ],
              height: 220,
            ),

            const SizedBox(height: 24),
            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _stopping ? null : _stop,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                  foregroundColor: Colors.white,
                ),
                child: Text(_stopping ? 'Stopping...' : 'Stop Elastic Mode'),
              ),
            ),
          ] else ...[
            _informationCard(),
            const SizedBox(height: 20),
            SizedBox(
              height: 48,
              child: ElevatedButton(
                onPressed: _starting ? null : _start,
                child: _starting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Start Elastic Mode'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _configurationCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Elastic Settings',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'The current motor position becomes the elastic reference when you start.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _initialCtrl,
                    enabled: !_running && !_starting,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Initial Threshold',
                      suffixText: 'kg',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _incrementCtrl,
                    enabled: !_running && !_starting,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Increment / 100 Steps',
                      suffixText: 'kg',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _informationCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.indigo.shade50,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.timeline, color: Colors.indigo),
              SizedBox(width: 10),
              Text(
                'Rubber-band behavior',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          SizedBox(height: 10),
          Text(
            'Every 100 steps away from the starting position adds the '
            'incremental threshold for that motor. Returning toward the '
            'starting position automatically reduces the threshold.',
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _liveThresholdCards() {
    return Row(
      children: [
        Expanded(
          child: _valueCard('X', _t1, Colors.redAccent),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _valueCard('Y', _t3, Colors.green),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _valueCard('Z', _t2, Colors.blueAccent),
        ),
      ],
    );
  }

  Widget _valueCard(String label, double value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Column(
        children: [
          Text(
            '$label Threshold',
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${value.toStringAsFixed(2)} kg',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _livePositionCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _positionValue('M1 / X', _p1),
          _positionValue('M2 / Z', _p2),
          _positionValue('M3 / Y', _p3),
        ],
      ),
    );
  }

  Widget _positionValue(String label, int value) {
    return Column(
      children: [
        Text(
          '$value steps',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
    );
  }
}
