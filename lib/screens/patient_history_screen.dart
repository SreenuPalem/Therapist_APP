import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/motion.dart';
import '../models/strength_test_result.dart';
import '../services/motion_storage.dart';
import '../services/patient_store.dart';
import '../services/test_result_storage.dart';

/// Shows one patient's recorded motions and strength test results.
class PatientHistoryScreen extends StatefulWidget {
  final Patient patient;

  const PatientHistoryScreen({super.key, required this.patient});

  @override
  State<PatientHistoryScreen> createState() => _PatientHistoryScreenState();
}

class _PatientHistoryScreenState extends State<PatientHistoryScreen> {
  static final DateFormat _dateFormat = DateFormat('d MMM yyyy, HH:mm');

  bool _loading = true;
  String? _error;
  List<SavedMotion> _motions = [];
  List<StrengthTestResult> _results = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final motions = await MotionStorage.instance.listForPatient(widget.patient.id);
      final results = await TestResultStorage.instance.listForPatient(widget.patient.id);
      if (!mounted) return;
      setState(() {
        _motions = motions;
        _results = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _deleteResult(StrengthTestResult result) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete test result?'),
        content: Text(
          'Delete the ${result.type.label.toLowerCase()} test from '
          '${_dateFormat.format(result.startedAt)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await TestResultStorage.instance.delete(result.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: const Color(0xFFF7F8FC),
        appBar: AppBar(
          title: Text('${widget.patient.name} · History'),
          bottom: TabBar(
            tabs: [
              Tab(text: 'Motions (${_motions.length})'),
              Tab(text: 'Strength tests (${_results.length})'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text('Could not load history: $_error'))
                : TabBarView(
                    children: [
                      _buildMotions(),
                      _buildResults(),
                    ],
                  ),
      ),
    );
  }

  Widget _empty(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600),
          ),
        ),
      );

  Widget _buildMotions() {
    if (_motions.isEmpty) {
      return _empty('No motions recorded for this patient yet.');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _motions.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final m = _motions[i];
          return Card(
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFEAF5FF),
                child: Icon(Icons.gesture_rounded, color: Color(0xFF0878D9)),
              ),
              title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                '${_dateFormat.format(m.createdAt)}  •  ${m.sampleCount} samples',
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildResults() {
    if (_results.isEmpty) {
      return _empty('No strength tests saved for this patient yet.');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _results.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) => _resultCard(_results[i]),
      ),
    );
  }

  Widget _resultCard(StrengthTestResult r) {
    final color = switch (r.type) {
      StrengthTestType.isometric => Colors.deepPurple,
      StrengthTestType.isokinetic => Colors.teal,
      StrengthTestType.elastic => Colors.indigo,
    };

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.fitness_center_rounded, color: color, size: 20),
                const SizedBox(width: 8),
                Text(
                  r.type.label,
                  style: TextStyle(fontWeight: FontWeight.bold, color: color),
                ),
                if (!r.completed) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Stopped early',
                      style: TextStyle(fontSize: 11, color: Colors.orange.shade800),
                    ),
                  ),
                ],
                const Spacer(),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  onPressed: () => _deleteResult(r),
                ),
              ],
            ),
            Text(
              '${_dateFormat.format(r.startedAt)}  •  ${_formatDuration(r.duration)}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                for (final c in r.channels)
                  Expanded(
                    child: Column(
                      children: [
                        Text(c.label,
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                        const SizedBox(height: 2),
                        Text('${c.peakKg.toStringAsFixed(2)} kg',
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text('avg ${c.meanKg.toStringAsFixed(2)}',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                      ],
                    ),
                  ),
              ],
            ),
            if (_parameterSummary(r) case final summary?) ...[
              const SizedBox(height: 10),
              Text(summary, style: TextStyle(fontSize: 12, color: Colors.grey.shade800)),
            ],
          ],
        ),
      ),
    );
  }

  String? _parameterSummary(StrengthTestResult r) {
    final p = r.parameters;
    switch (r.type) {
      case StrengthTestType.elastic:
        final initial = (p['initialThresholdKg'] as num?)?.toDouble();
        final inc = (p['incrementKgPer100Steps'] as num?)?.toDouble();
        if (initial == null || inc == null) return null;
        return 'Threshold ${initial.toStringAsFixed(1)} kg, '
            '+${inc.toStringAsFixed(1)} kg per 100 steps';
      case StrengthTestType.isokinetic:
        final motions = (p['motions'] as List?) ?? const [];
        if (motions.isEmpty) return null;
        return motions.map((m) {
          final map = Map<String, dynamic>.from(m as Map);
          return '${map['name']} (${map['sets']}×${map['reps']})';
        }).join(', ');
      case StrengthTestType.isometric:
        return null;
    }
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return m > 0 ? '${m}m ${s}s' : '${s}s';
  }
}
