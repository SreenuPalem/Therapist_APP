import 'dart:async';
import 'package:flutter/material.dart';
import '../services/ble_link.dart';

class AnkleMomentScreen extends StatefulWidget {
  const AnkleMomentScreen({super.key});
  @override
  State<AnkleMomentScreen> createState() => _AnkleMomentScreenState();
}

class _AnkleMomentScreenState extends State<AnkleMomentScreen> {
  final _front = TextEditingController(text: '45');
  final _back = TextEditingController(text: '30');
  final _threshold = TextEditingController(text: '1.0');
  final _sets = TextEditingController(text: '1');
  final _reps = TextEditingController(text: '1');
  final _rest = TextEditingController(text: '0');

  StreamSubscription<String>? _lineSub;
  StreamSubscription<double>? _forceSub;
  String _mode = 'PASSIVE';
  bool _running = false, _busy = false;
  String _status = 'Ready', _progress = '';
  double _lc4 = 0;

  bool get _isFree => _mode == 'FREE';
  bool get _needsForce => _mode != 'PASSIVE';

  @override
  void initState() {
    super.initState();
    _lineSub = BleLink.instance.lines.listen(_handleLine);
    _forceSub = BleLink.instance.ankleForce.listen((v) {
      if (mounted) setState(() => _lc4 = v);
    });
  }

  void _handleLine(String line) {
    if (!mounted) return;
    if (line == 'ANKLE_STARTED') {
      setState(() { _running = true; _busy = false; _status = _isFree ? 'Free Mode running' : 'Running'; });
      return;
    }
    if (line.startsWith('ANKLE_REP_DONE,')) {
      final p = line.split(',');
      if (p.length >= 5) setState(() { _status = 'Repetition completed'; _progress = 'Set ${p[3]}/${p[4]} • Rep ${p[1]}/${p[2]} completed'; });
      return;
    }
    if (line.startsWith('ANKLE_RESTING,')) {
      final p = line.split(',');
      if (p.length >= 4) setState(() { _status = 'Resting'; _progress = 'Next set ${p[1]}/${p[2]} starts after ${p[3]} s'; });
      return;
    }
    if (line.startsWith('ANKLE_SET_STARTED,')) {
      final p = line.split(',');
      if (p.length >= 3) setState(() { _status = 'Running'; _progress = 'Set ${p[1]}/${p[2]} started'; });
      return;
    }
    if (line == 'ANKLE_COMPLETE') {
      setState(() { _running = false; _busy = false; _status = 'All sets completed'; _progress = ''; });
      return;
    }
    if (line == 'ANKLE_STOPPED') {
      setState(() { _running = false; _busy = false; _status = 'Stopped'; _progress = ''; });
    }
  }

  Future<void> _start() async {
    final threshold = double.tryParse(_threshold.text.trim());
    if (threshold == null || threshold <= 0) {
      _show('Enter a valid LC4 threshold greater than 0 kg.'); return;
    }

    if (_isFree) {
      setState(() { _busy = true; _status = 'Starting Free Mode...'; });
      try {
        await BleLink.instance.startAnkleFreeMode(thresholdKg: threshold);
        if (!mounted) return;
        setState(() { _running = true; _busy = false; _status = 'Free Mode running'; });
      } catch (e) { if (mounted) { setState(() { _busy = false; _status = 'Ready'; }); _show(e.toString()); } }
      return;
    }

    final front = double.tryParse(_front.text.trim());
    final back = double.tryParse(_back.text.trim());
    final sets = int.tryParse(_sets.text.trim());
    final reps = int.tryParse(_reps.text.trim());
    final rest = int.tryParse(_rest.text.trim());

    if (front == null || front <= 0 || front > 90 || back == null || back <= 0 || back > 90 ||
        sets == null || sets <= 0 || reps == null || reps <= 0 || rest == null || rest < 0) {
      _show('Front and back degrees must be 0–90°. Sets/reps must be positive.'); return;
    }

    setState(() { _busy = true; _status = 'Starting...'; _progress = ''; });
    try {
      await BleLink.instance.startAnkleMoment(
        frontDegrees: front, backDegrees: back, mode: _mode,
        thresholdKg: threshold, sets: sets, reps: reps, restSeconds: rest,
      );
      if (!mounted) return;
      setState(() { _running = true; _busy = false; _status = 'Running'; _progress = 'Set 1/$sets • Rep 1/$reps'; });
    } catch (e) { if (mounted) { setState(() { _busy = false; _status = 'Ready'; }); _show(e.toString()); } }
  }

  Future<void> _stop() async {
    setState(() { _busy = true; _status = 'Stopping...'; });
    try { await BleLink.instance.stopAnkleMoment(); }
    catch (e) { if (mounted) { setState(() => _busy = false); _show(e.toString()); } }
  }

  void _show(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  @override
  void dispose() {
    _lineSub?.cancel(); _forceSub?.cancel();
    _front.dispose(); _back.dispose(); _threshold.dispose(); _sets.dispose(); _reps.dispose(); _rest.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_running && !_busy;
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),
      appBar: AppBar(backgroundColor: const Color(0xFFF7F8FC), surfaceTintColor: Colors.transparent, elevation: 0,
        title: const Text('Ankle Moment', style: TextStyle(color: Color(0xFF1E293B), fontWeight: FontWeight.bold))),
      body: SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Ankle Moment Motion', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Color(0xFF1E293B))),
        const SizedBox(height: 6),
        Text(_isFree ? 'LC4 force controls Ankle Motor 4 in either direction.' : 'One repetition: Home → +Front → Home → −Back → Home', style: TextStyle(color: Colors.grey.shade600, fontSize: 14)),
        const SizedBox(height: 22),
        _card(Column(children: [
          DropdownButtonFormField<String>(value: _mode, decoration: _dec('Mode'), items: const [
            DropdownMenuItem(value: 'PASSIVE', child: Text('Passive')),
            DropdownMenuItem(value: 'ASSISTIVE', child: Text('Assistive')),
            DropdownMenuItem(value: 'RESISTIVE', child: Text('Resistive')),
            DropdownMenuItem(value: 'TRIGGERED', child: Text('Triggered')),
            DropdownMenuItem(value: 'FREE', child: Text('Free')),
          ], onChanged: enabled ? (v) => setState(() => _mode = v!) : null),
          const SizedBox(height: 16),
          if (!_isFree) Row(children: [
            Expanded(child: _field(_front, 'Front degree', '°', enabled)), const SizedBox(width: 14),
            Expanded(child: _field(_back, 'Back degree', '°', enabled)),
          ]),
          if (!_isFree) const SizedBox(height: 16),
          if (_needsForce) _field(_threshold, 'LC4 force threshold', 'kg', enabled),
          if (_needsForce) const SizedBox(height: 16),
          if (!_isFree) Row(children: [
            Expanded(child: _field(_sets, 'Sets', null, enabled)), const SizedBox(width: 14),
            Expanded(child: _field(_reps, 'Repetitions', null, enabled)),
          ]),
          if (!_isFree) const SizedBox(height: 16),
          if (!_isFree) _field(_rest, 'Rest time between sets', 'seconds', enabled),
        ])),
        const SizedBox(height: 18),
        _card(Column(children: [
          Row(children: [Icon(_running ? Icons.play_circle_fill_rounded : Icons.info_outline_rounded, color: _running ? Colors.green : const Color(0xFF3D5CFF)), const SizedBox(width: 12), Expanded(child: Text(_status, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E293B))))]),
          if (_progress.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Align(alignment: Alignment.centerLeft, child: Text(_progress, style: TextStyle(color: Colors.grey.shade600, fontSize: 13)))),
          if (_needsForce) ...[const SizedBox(height: 14), Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('LC4 force', style: TextStyle(fontWeight: FontWeight.w600)), Text('${_lc4.toStringAsFixed(3)} kg', style: const TextStyle(fontWeight: FontWeight.bold))])],
        ])),
        const SizedBox(height: 24),
        SizedBox(width: double.infinity, height: 54, child: ElevatedButton.icon(onPressed: (_running || _busy) ? null : _start, icon: _busy && !_running ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.play_arrow_rounded), label: Text(_isFree ? 'Start Free Mode' : 'Start Motion'))),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, height: 54, child: OutlinedButton.icon(onPressed: (!_running || _busy) ? null : _stop, icon: const Icon(Icons.stop_rounded), label: const Text('Stop Motion'))),
        const SizedBox(height: 10),
        Center(child: Text('LC4 is used only by the Ankle Moment modes. Existing 3-load-cell modes are unchanged.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600, fontSize: 12))),
      ]))),
    );
  }

  InputDecoration _dec(String label) => InputDecoration(labelText: label, filled: true, fillColor: const Color(0xFFF8FAFC), border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))));
  Widget _field(TextEditingController c, String label, String? suffix, bool enabled) => TextField(controller: c, enabled: enabled, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: _dec(label).copyWith(suffixText: suffix));
  Widget _card(Widget child) => Container(width: double.infinity, padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: const Color(0xFFE2E8F0)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 16, offset: const Offset(0, 6))]), child: child);
}
