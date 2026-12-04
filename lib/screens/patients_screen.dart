import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/motion.dart';
import '../models/strength_test_result.dart';
import '../services/motion_storage.dart';
import '../services/patient_store.dart';
import '../services/session_log.dart';
import '../services/test_result_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import 'bluetooth_screen.dart';
import 'clear_data_screen.dart';

/// Patient hub on one page: the patient list on the left (Recent, All,
/// Favourites, search, add) and the selected patient's profile on the right
/// (overview, history, assessments, notes, start session, export).
class PatientsScreen extends StatefulWidget {
  final String therapistName;
  final String selectedSystem;
  final PatientsView view;
  final String? initialPatientId;

  /// True when shown inside the main screen next to its side menu: no back
  /// button or logo in the header.
  final bool embedded;

  /// Called when the selected patient changes, so the main screen can keep
  /// the same patient when switching between Patients and Analytics.
  final ValueChanged<String?>? onPatientChanged;

  /// Opens Analytics for a patient in place instead of a new screen.
  final ValueChanged<String>? onOpenAnalytics;

  /// Shows a close button in the header (used by the side panel).
  final VoidCallback? onClose;

  /// Shows a Patients / Analytics switch in the header.
  final ValueChanged<PatientsView>? onSwitchView;

  const PatientsScreen({
    super.key,
    this.therapistName = 'Therapist',
    this.selectedSystem = 'Therabot',
    this.view = PatientsView.management,
    this.initialPatientId,
    this.embedded = false,
    this.onPatientChanged,
    this.onOpenAnalytics,
    this.onClose,
    this.onSwitchView,
  });

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

enum _ListTab { recent, all, favourites }

/// Patient Management (list, add, edit, notes, start session) or
/// Analytics & Reports (progress, assessments, history, export).
enum PatientsView { management, analytics }

enum _ProfileTab { overview, history, assessments }

class _PatientsScreenState extends State<PatientsScreen> {
  static final DateFormat _day = DateFormat('d MMM yyyy');
  static final DateFormat _short = DateFormat('d MMM');
  static final DateFormat _dateTime = DateFormat('d MMM yyyy, HH:mm');

  final TextEditingController _search = TextEditingController();
  final TextEditingController _notes = TextEditingController();

  String _query = '';
  _ListTab _listTab = _ListTab.all;
  _ProfileTab _profileTab = _ProfileTab.overview;
  String? _selectedId;
  bool _showProfileOnNarrow = false;

  /// True when the patient list is a narrow side column (tablet portrait).
  bool _slim = false;

  List<SavedMotion> _motions = [];
  List<StrengthTestResult> _results = [];
  List<TherapySession> _sessions = [];
  bool _loadingData = true;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialPatientId;
    if (_selectedId != null) {
      for (final p in PatientStore.instance.patients.value) {
        if (p.id == _selectedId) _notes.text = p.notes;
      }
      _showProfileOnNarrow = true;
    }
    _loadActivity();
  }

  @override
  void dispose() {
    _search.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _loadActivity() async {
    List<SavedMotion> motions = [];
    List<StrengthTestResult> results = [];
    try {
      motions = await MotionStorage.instance.listAll();
    } catch (_) {}
    try {
      results = await TestResultStorage.instance.listAll();
    } catch (_) {}
    List<TherapySession> sessions = [];
    try {
      sessions = await SessionLogStorage.instance.listAll();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _motions = motions;
      _results = results;
      _sessions = sessions;
      _loadingData = false;
    });
  }

  // ---------------------------------------------------------------------
  // Data helpers
  // ---------------------------------------------------------------------

  List<SavedMotion> _motionsFor(Patient p) =>
      _motions.where((m) => m.patientId == p.id).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<TherapySession> get _selSessions => _sessions.where((s) => s.patientId == _selectedId).toList();

  static IconData _modeIcon(String mode) => switch (mode) {
        'Play Motion' => Icons.play_circle_outline_rounded,
        'Trajectory' => Icons.route_rounded,
        'Play in Motion' => Icons.alt_route_rounded,
        _ => Icons.accessibility_new_rounded,
      };

  static Color _modeColor(String mode) => switch (mode) {
        'Play Motion' => AppColors.primary,
        'Trajectory' => const Color(0xFF2CA4C9),
        'Play in Motion' => const Color(0xFF14B8A6),
        _ => const Color(0xFFF08A24),
      };

  List<StrengthTestResult> _resultsFor(Patient p) =>
      _results.where((r) => r.patientId == p.id).toList()..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  DateTime? _lastActivity(Patient p) {
    DateTime? last = p.lastSessionAt;
    for (final m in _motions) {
      if (m.patientId == p.id && (last == null || m.createdAt.isAfter(last))) last = m.createdAt;
    }
    for (final s in _sessions) {
      if (s.patientId == p.id && (last == null || s.startedAt.isAfter(last))) last = s.startedAt;
    }
    for (final r in _results) {
      if (r.patientId == p.id && (last == null || r.startedAt.isAfter(last))) last = r.startedAt;
    }
    return last;
  }

  List<Patient> _visible(List<Patient> all) {
    final q = _query.trim().toLowerCase();
    var list = all.where((p) {
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.code.toLowerCase().contains(q) ||
          p.phone.toLowerCase().contains(q) ||
          p.condition.toLowerCase().contains(q);
    }).toList();
    switch (_listTab) {
      case _ListTab.recent:
        list = list.where((p) => _lastActivity(p) != null).toList()
          ..sort((a, b) => _lastActivity(b)!.compareTo(_lastActivity(a)!));
        break;
      case _ListTab.all:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case _ListTab.favourites:
        list = list.where((p) => p.favourite).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
    }
    return list;
  }

  Patient? _selected(List<Patient> all) {
    for (final p in all) {
      if (p.id == _selectedId) return p;
    }
    return null;
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  static const _avatarColors = [
    AppColors.primary,
    Color(0xFF14B8A6),
    Color(0xFF7C5CDB),
    Color(0xFFF08A24),
    Color(0xFFE0477F),
    Color(0xFF2CA4C9),
  ];

  static Color _avatarColor(String id) => _avatarColors[id.hashCode.abs() % _avatarColors.length];

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  // ---------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------

  void _select(Patient p) {
    setState(() {
      _selectedId = p.id;
      _profileTab = _ProfileTab.overview;
      _notes.text = p.notes;
      _showProfileOnNarrow = true;
    });
    widget.onPatientChanged?.call(p.id);
  }

  Future<void> _toggleFavourite(Patient p) async {
    await PatientStore.instance.updatePatient(p.copyWith(favourite: !p.favourite));
  }

  Future<void> _startSession(Patient p) async {
    final updated = p.copyWith(lastSessionAt: DateTime.now());
    await PatientStore.instance.updatePatient(updated);
    PatientStore.instance.setActivePatient(updated);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BluetoothScreen(
          therapistName: widget.therapistName,
          selectedSystem: widget.selectedSystem,
          patientName: updated.name,
          patientId: updated.id,
        ),
      ),
    );
    if (mounted) _loadActivity();
  }

  Future<void> _delete(Patient p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete patient?'),
        content: Text('${p.name} and their strength test results will be removed. '
            'Recorded motions are kept but no longer linked to this patient.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await PatientStore.instance.deletePatient(p.id);
    if (!mounted) return;
    setState(() {
      _selectedId = null;
      _showProfileOnNarrow = false;
    });
    widget.onPatientChanged?.call(null);
    _loadActivity();
    _snack('${p.name} deleted');
  }

  Future<void> _saveNotes(Patient p) async {
    await PatientStore.instance.updatePatient(p.copyWith(notes: _notes.text.trim()));
    if (mounted) _snack('Notes saved');
  }

  Future<void> _openEditor({Patient? existing}) async {
    final saved = await showDialog<Patient>(
      context: context,
      builder: (_) => _PatientEditorDialog(existing: existing),
    );
    if (saved == null) return;
    if (existing == null) {
      await PatientStore.instance.addPatient(saved);
      if (!mounted) return;
      setState(() => _listTab = _ListTab.all);
      _select(saved);
      _snack('${saved.name} added');
    } else {
      await PatientStore.instance.updatePatient(saved);
      if (mounted) _snack('Profile updated');
    }
  }

  Future<void> _exportReport(Patient p) async {
    final motions = _motionsFor(p);
    final results = _resultsFor(p);
    final b = StringBuffer()
      ..writeln('Therabot patient report')
      ..writeln('Anthera Dynamics')
      ..writeln()
      ..writeln('Patient,${_csv(p.name)}')
      ..writeln('Patient ID,${p.code}')
      ..writeln('Age,${_csv(p.age)}')
      ..writeln('Gender,${_csv(p.gender)}')
      ..writeln('Condition,${_csv(p.condition)}')
      ..writeln('Affected side,${_csv(p.affectedSide)}')
      ..writeln('Phase,${_csv(p.phase)}')
      ..writeln('Goals,${_csv(p.goals)}')
      ..writeln('Therapist,${_csv(widget.therapistName)}')
      ..writeln('Generated,${_dateTime.format(DateTime.now())}')
      ..writeln()
      ..writeln('Strength tests')
      ..writeln('Date,Type,Duration (s),Peak (kg),Mean (kg),Completed');
    for (final r in results) {
      final mean = r.channels.isEmpty
          ? 0
          : r.channels.map((c) => c.meanKg).reduce((a, c) => a + c) / r.channels.length;
      b.writeln('${_dateTime.format(r.startedAt)},${r.type.label},${r.duration.inSeconds},'
          '${r.peakKg.toStringAsFixed(2)},${mean.toStringAsFixed(2)},${r.completed ? 'yes' : 'no'}');
    }
    b
      ..writeln()
      ..writeln('Therapy sessions')
      ..writeln('Date,Mode,Duration (s),Completed,Summary');
    for (final x in _sessions.where((x) => x.patientId == p.id)) {
      b.writeln('${_dateTime.format(x.startedAt)},${_csv(x.mode)},${x.duration.inSeconds},'
          '${x.completed ? 'yes' : 'no'},${_csv(x.summary)}');
    }
    b
      ..writeln()
      ..writeln('Recorded motions')
      ..writeln('Date,Name,Samples');
    for (final m in motions) {
      b.writeln('${_dateTime.format(m.createdAt)},${_csv(m.name)},${m.sampleCount}');
    }
    if (p.notes.isNotEmpty) {
      b
        ..writeln()
        ..writeln('Notes,${_csv(p.notes)}');
    }
    try {
      final dir = await getTemporaryDirectory();
      final safe = p.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      final file =
          File('${dir.path}/Therabot_report_${safe}_${DateFormat('yyyyMMdd').format(DateTime.now())}.csv');
      await file.writeAsString(b.toString());
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path)],
        subject: 'Therabot report - ${p.name}',
        text: 'Therabot patient report for ${p.name}',
      ));
    } catch (e) {
      if (mounted) _snack('Could not export report: $e');
    }
  }

  static String _csv(String v) => v.contains(RegExp(r'[,"\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

  void _openSettings() {
    showDialog<void>(
      context: context,
      builder: (ctx) => TherabotSettingsDialog(
        therapistName: widget.therapistName,
        system: widget.selectedSystem,
        onClearData: () {
          Navigator.pop(ctx);
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const ClearDataScreen()))
              .then((_) => _loadActivity());
        },
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ValueListenableBuilder<List<Patient>>(
          valueListenable: PatientStore.instance.patients,
          builder: (context, all, _) {
            final selected = _selected(all);
            return LayoutBuilder(builder: (context, c) {
              final wide = c.maxWidth >= 980;
              // Keep the patient list beside the details whenever there is
              // room (also in tablet portrait), like the Play Motion library.
              final split = c.maxWidth >= 600;
              final listW = c.maxWidth >= 1200 ? 400.0 : (wide ? 330.0 : 250.0);
              _slim = listW < 300;
              return Column(
                children: [
                  _header(all.length, wide),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(wide ? 24 : 14, 4, wide ? 24 : 14, wide ? 20 : 12),
                      child: split
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(width: listW, child: _listPane(all)),
                                SizedBox(width: wide ? 20 : 12),
                                Expanded(
                                    child:
                                        selected == null ? _emptyProfile(all.isEmpty) : _profile(selected)),
                              ],
                            )
                          : (selected != null && _showProfileOnNarrow)
                              ? _profile(selected, onBack: () => setState(() => _showProfileOnNarrow = false))
                              : _listPane(all),
                    ),
                  ),
                ],
              );
            });
          },
        ),
      ),
    );
  }

  Widget _header(int count, bool wide) {
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 24 : 14, 14, wide ? 24 : 14, 14),
      child: Row(
        children: [
          if (!widget.embedded && Navigator.of(context).canPop()) ...[
            _roundIcon(Icons.arrow_back_rounded, 'Back', () => Navigator.of(context).maybePop()),
            const SizedBox(width: 14),
          ],
          if (!widget.embedded) const TherabotBrand(logoHeight: 24),
          if (widget.onClose != null) ...[
            _roundIcon(Icons.close_rounded, 'Close', widget.onClose!),
            const SizedBox(width: 14),
          ],
          if (wide || widget.embedded) ...[
            if (!widget.embedded) const SizedBox(width: 22),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_analytics ? 'Analytics & Reports' : 'Patient Management',
                      style:
                          const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink)),
                  Text(
                      '${widget.therapistName}  ·  ${DateFormat('EEEE, d MMMM').format(DateTime.now())}  ·  $count patient${count == 1 ? '' : 's'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                ],
              ),
            ),
          ],
          if (!(wide || widget.embedded)) const Spacer(),
          if (widget.onSwitchView != null) ...[
            SizedBox(
              width: 250,
              child: _Segmented<PatientsView>(
                value: widget.view,
                items: const {
                  PatientsView.management: 'Patients',
                  PatientsView.analytics: 'Analytics',
                },
                onChanged: (v) {
                  if (v != widget.view) widget.onSwitchView!(v);
                },
              ),
            ),
          ] else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.precision_manufacturing_outlined, size: 16, color: AppColors.primary),
                const SizedBox(width: 6),
                Text(widget.selectedSystem,
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.primary)),
              ],
            ),
          ),
          if (!widget.embedded) ...[
            const SizedBox(width: 10),
            _roundIcon(Icons.settings_outlined, 'Settings', _openSettings),
          ],
        ],
      ),
    );
  }

  Widget _roundIcon(IconData icon, String tip, VoidCallback onTap) {
    return Tooltip(
      message: tip,
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 0,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: AppShadows.card),
            child: Icon(icon, color: AppColors.inkSoft, size: 21),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Left: patient list
  // ---------------------------------------------------------------------

  Widget _listPane(List<Patient> all) {
    final visible = _visible(all);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(_slim ? 16 : 20, _slim ? 14 : 18, _slim ? 10 : 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: Row(children: [
                const Flexible(
                  child: Text('Patients',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                          letterSpacing: -0.3)),
                ),
                const SizedBox(width: 8),
                _countBadge(all.length),
                  ]),
                ),
                if (!_analytics && _slim)
                  IconButton.filled(
                    tooltip: 'Add patient',
                    onPressed: () => _openEditor(),
                    style: IconButton.styleFrom(backgroundColor: AppColors.primary),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
                  )
                else if (!_analytics)
                  FilledButton.icon(
                    onPressed: () => _openEditor(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Patient'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                      textStyle:
                          const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(_slim ? 12 : 16, 14, _slim ? 12 : 16, 10),
            child: TextField(
              controller: _search,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: _slim ? 'Search patients' : 'Search name, ID, phone or condition',
                prefixIcon: const Icon(Icons.search_rounded, color: AppColors.muted),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => setState(() {
                          _search.clear();
                          _query = '';
                        }),
                      ),
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceMuted,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: _slim ? 12 : 16),
            child: _Segmented<_ListTab>(
              value: _listTab,
              items: {
                _ListTab.recent: 'Recent',
                _ListTab.all: 'All',
                _ListTab.favourites: _slim ? 'Starred' : 'Favourites',
              },
              onChanged: (t) => setState(() => _listTab = t),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: visible.isEmpty
                ? _listEmpty(all.isEmpty)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 14),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 4),
                    itemBuilder: (_, i) => _patientRow(visible[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _countBadge(int n) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration:
            BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadii.pill)),
        child: Text('$n',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
      );

  Widget _listEmpty(bool noPatients) {
    final (icon, title, sub) = noPatients
        ? (Icons.person_add_alt_1_rounded, 'No patients yet', 'Add your first patient to get started.')
        : switch (_listTab) {
            _ListTab.recent => (
                Icons.history_rounded,
                'No recent sessions',
                'Patients you treat will appear here.'
              ),
            _ListTab.favourites => (
                Icons.star_outline_rounded,
                'No favourites',
                'Tap the star on a patient to pin them here.'
              ),
            _ListTab.all => (Icons.search_off_rounded, 'No matches', 'Try a different name or ID.'),
          };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                  color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadii.lg)),
              child: Icon(icon, color: AppColors.primary, size: 28),
            ),
            const SizedBox(height: 12),
            Text(title,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink)),
            const SizedBox(height: 4),
            Text(sub,
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
            if (noPatients) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () => _openEditor(),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Patient'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _patientRow(Patient p) {
    final selected = p.id == _selectedId;
    final last = _lastActivity(p);
    final color = _avatarColor(p.id);
    final sub = [p.code, if (p.condition.isNotEmpty) p.condition].join('  ·  ');
    return Material(
      color: selected ? AppColors.primarySoft : Colors.transparent,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: () => _select(p),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
            children: [
              _Avatar(initials: _initials(p.name), color: color, size: _slim ? 38 : 44),
              SizedBox(width: _slim ? 10 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.ink)),
                    const SizedBox(height: 2),
                    Text(sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ),
              if (!_slim) Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('Last session', style: TextStyle(fontSize: 10.5, color: AppColors.faint)),
                  Text(last == null ? 'None yet' : _short.format(last),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft)),
                ],
              ),
              IconButton(
                tooltip: p.favourite ? 'Remove from favourites' : 'Add to favourites',
                visualDensity: VisualDensity.compact,
                onPressed: () => _toggleFavourite(p),
                icon: Icon(p.favourite ? Icons.star_rounded : Icons.star_outline_rounded,
                    color: p.favourite ? const Color(0xFFF5A524) : AppColors.faint, size: 22),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Right: profile
  // ---------------------------------------------------------------------

  Widget _emptyProfile(bool noPatients) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        boxShadow: AppShadows.card,
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/therabot-product.png', height: 190),
            const SizedBox(height: 10),
            Text(
                noPatients
                    ? 'Welcome to Therabot'
                    : (_analytics ? 'Select a patient to see analytics' : 'Select a patient'),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.ink)),
            const SizedBox(height: 6),
            Text(
              noPatients
                  ? 'Add a patient to see their profile, history and progress.'
                  : 'Pick a patient from the list to see their profile and start a session.',
              style: const TextStyle(fontSize: 14, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  bool get _analytics => widget.view == PatientsView.analytics;

  /// True when the profile pane is narrow (small tablets, portrait).
  bool _compact = false;

  Widget _profile(Patient p, {VoidCallback? onBack}) {
    return LayoutBuilder(builder: (context, c) {
      _compact = c.maxWidth < 780;
      return _profileBody(p, onBack: onBack, width: c.maxWidth);
    });
  }

  Widget _profileBody(Patient p, {VoidCallback? onBack, required double width}) {
    final motions = _motionsFor(p);
    final results = _resultsFor(p);
    if (!_analytics) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _profileHeader(p, onBack: onBack),
          const SizedBox(height: 14),
          Expanded(
              child: _loadingData
                  ? const Center(child: CircularProgressIndicator())
                  : _manage(p, motions, results)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _profileHeader(p, onBack: onBack),
        const SizedBox(height: 14),
        Row(
          children: [
            SizedBox(
              width: math.min(420, width),
              child: _Segmented<_ProfileTab>(
                value: _profileTab,
                items: const {
                  _ProfileTab.overview: 'Overview',
                  _ProfileTab.assessments: 'Progress',
                  _ProfileTab.history: 'History',
                },
                onChanged: (t) => setState(() => _profileTab = t),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _loadingData
              ? const Center(child: CircularProgressIndicator())
              : switch (_profileTab) {
                  _ProfileTab.overview => _overview(p, motions, results),
                  _ProfileTab.history => _history(motions, results),
                  _ProfileTab.assessments => _assessments(results),
                },
        ),
      ],
    );
  }

  void _openAnalytics(Patient p) {
    if (widget.onOpenAnalytics != null) {
      widget.onOpenAnalytics!(p.id);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PatientsScreen(
        therapistName: widget.therapistName,
        selectedSystem: widget.selectedSystem,
        view: PatientsView.analytics,
        initialPatientId: p.id,
      ),
    ));
  }

  /// Patient Management detail: profile, notes and a short activity summary.
  Widget _manage(Patient p, List<SavedMotion> motions, List<StrengthTestResult> results) {
    final last = _lastActivity(p);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Pair(
          compact: _compact,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 5,
                child: _Panel(
                  title: 'Clinical profile',
                  action: TextButton(onPressed: () => _openEditor(existing: p), child: const Text('Edit')),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Primary goals',
                          style:
                              TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(p.goals.isEmpty ? 'No goals set yet. Tap Edit to add them.' : p.goals,
                          style: TextStyle(
                              fontSize: 14,
                              height: 1.45,
                              color: p.goals.isEmpty ? AppColors.faint : AppColors.ink)),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(child: _kv('Affected side', p.affectedSide)),
                          Expanded(child: _kv('Phase', p.phase)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                              child:
                                  _kv('Patient since', p.createdAt == null ? '' : _day.format(p.createdAt!))),
                          Expanded(child: _kv('Last session', last == null ? '' : _day.format(last))),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(flex: 6, child: _notesPanel(p)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        InkWell(
          onTap: () => _openAnalytics(p),
          borderRadius: BorderRadius.circular(AppRadii.lg),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.lg),
              gradient: const LinearGradient(colors: [Color(0xFF1E6FD9), Color(0xFF3B9BF5)]),
              boxShadow: AppShadows.raised,
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(AppRadii.md),
                  ),
                  child: const Icon(Icons.insights_rounded, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Analytics & Reports',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
                      const SizedBox(height: 3),
                      Text(
                        '${_selSessions.length} sessions  ·  ${results.length} strength tests  ·  ${motions.length} motions recorded',
                        style: TextStyle(fontSize: 13, color: Colors.white.withOpacity(0.85)),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_rounded, color: Colors.white),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _notesPanel(Patient p) {
    return _Panel(
      title: 'Therapist notes',
      action: TextButton(onPressed: () => _saveNotes(p), child: const Text('Save')),
      child: TextField(
        controller: _notes,
        minLines: 7,
        maxLines: 10,
        decoration: InputDecoration(
          hintText: 'Observations, pain levels, plan for next session...',
          filled: true,
          fillColor: AppColors.surfaceMuted,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadii.md),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadii.md),
            borderSide: const BorderSide(color: AppColors.border),
          ),
        ),
      ),
    );
  }

  Widget _profileHeader(Patient p, {VoidCallback? onBack}) {
    final chips = <(IconData, String)>[
      (Icons.badge_outlined, p.code),
      if (p.age.isNotEmpty) (Icons.cake_outlined, '${p.age} years'),
      if (p.gender.isNotEmpty) (Icons.person_outline_rounded, p.gender),
      if (p.phone.isNotEmpty) (Icons.phone_outlined, p.phone),
    ];
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        gradient: const LinearGradient(colors: [Colors.white, Color(0xFFF1F7FE)]),
        boxShadow: AppShadows.card,
      ),
      child: Builder(builder: (_) {
        final lead = <Widget>[
          if (onBack != null) ...[
            IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
            const SizedBox(width: 4),
          ],
          _Avatar(initials: _initials(p.name), color: _avatarColor(p.id), size: 72),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                              letterSpacing: -0.5)),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Favourite',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _toggleFavourite(p),
                      icon: Icon(p.favourite ? Icons.star_rounded : Icons.star_outline_rounded,
                          color: p.favourite ? const Color(0xFFF5A524) : AppColors.faint),
                    ),
                  ],
                ),
                if (p.condition.isNotEmpty || p.affectedSide.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      [
                        if (p.condition.isNotEmpty) p.condition,
                        if (p.affectedSide.isNotEmpty) '${p.affectedSide} side',
                      ].join('  ·  '),
                      style: const TextStyle(
                          fontSize: 14, color: AppColors.inkSoft, fontWeight: FontWeight.w500),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [for (final (icon, text) in chips) _InfoChip(icon: icon, text: text)],
                ),
              ],
            ),
          ),
        ];
        final actions = Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_analytics) ...[
                  OutlinedButton.icon(
                    onPressed: () => _openEditor(existing: p),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Edit'),
                    style: _outlined,
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _openAnalytics(p),
                    icon: const Icon(Icons.insights_rounded, size: 17),
                    label: const Text('Analytics'),
                    style: _outlined,
                  ),
                ] else
                  OutlinedButton.icon(
                    onPressed: () => _exportReport(p),
                    icon: const Icon(Icons.ios_share_rounded, size: 17),
                    label: const Text('Export report'),
                    style: _outlined,
                  ),
                PopupMenuButton<String>(
                  tooltip: 'More',
                  icon: const Icon(Icons.more_vert_rounded, color: AppColors.muted),
                  onSelected: (v) {
                    if (v == 'delete') _delete(p);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(children: [
                        Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                        SizedBox(width: 8),
                        Text('Delete patient'),
                      ]),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => _startSession(p),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start New Session'),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
                textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 15),
              ),
            ),
          ],
        );
        if (_compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: lead),
              const SizedBox(height: 14),
              Align(alignment: Alignment.centerRight, child: actions),
            ],
          );
        }
        return Row(children: [...lead, const SizedBox(width: 12), actions]);
      }),
    );
  }

  static final ButtonStyle _outlined = OutlinedButton.styleFrom(
    foregroundColor: AppColors.primary,
    side: const BorderSide(color: AppColors.border),
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.md)),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13.5),
  );

  // ----- Overview -----

  Widget _overview(Patient p, List<SavedMotion> motions, List<StrengthTestResult> results) {
    final last = _lastActivity(p);
    final best = results.isEmpty ? null : results.map((r) => r.peakKg).reduce(math.max);
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Pair(
          compact: _compact,
          grid: true,
          child: Row(
            children: [
              Expanded(
                  child: _StatTile(
                      icon: Icons.event_note_rounded,
                      color: AppColors.primary,
                      value: '${_selSessions.length}',
                      label: 'Therapy sessions')),
              const SizedBox(width: 14),
              Expanded(
                  child: _StatTile(
                      icon: Icons.fitness_center_rounded,
                      color: const Color(0xFF7C5CDB),
                      value: '${results.length}',
                      label: 'Strength tests')),
              const SizedBox(width: 14),
              Expanded(
                  child: _StatTile(
                      icon: Icons.trending_up_rounded,
                      color: AppColors.mint,
                      value: best == null ? '–' : '${best.toStringAsFixed(1)} kg',
                      label: 'Best peak force')),
              const SizedBox(width: 14),
              Expanded(
                  child: _StatTile(
                      icon: Icons.event_available_rounded,
                      color: const Color(0xFFF08A24),
                      value: last == null ? '–' : _short.format(last),
                      label: 'Last session')),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _Pair(
          compact: _compact,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 5, child: _latestTest(results)),
              const SizedBox(width: 14),
              Expanded(
                flex: 6,
                child: _Panel(
                  title: 'Peak force progress',
                  action: TextButton(
                    onPressed: () => setState(() => _profileTab = _ProfileTab.assessments),
                    child: const Text('View progress'),
                  ),
                  child: SizedBox(height: 210, child: _ProgressChart(results: results.reversed.toList())),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _Panel(
          title: 'Recent activity',
          action: TextButton(
            onPressed: () => setState(() => _profileTab = _ProfileTab.history),
            child: const Text('See all'),
          ),
          child: _activityList(motions, results, limit: 3),
        ),
      ],
    );
  }

  Widget _latestTest(List<StrengthTestResult> results) {
    if (results.isEmpty) {
      return const _Panel(
        title: 'Latest strength test',
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('No strength tests yet.', style: TextStyle(color: AppColors.muted)),
        ),
      );
    }
    final r = results.first;
    final maxV =
        r.channels.isEmpty ? 1.0 : r.channels.map((c) => c.peakKg).reduce(math.max).clamp(1, 1e9).toDouble();
    final prev = results.length > 1 ? results[1].peakKg : null;
    final change = prev == null || prev == 0 ? null : (r.peakKg - prev) / prev * 100;
    return _Panel(
      title: 'Latest strength test',
      action: _Tag(text: r.type.label, color: _typeColor(r.type)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(r.peakKg.toStringAsFixed(1),
                  style: const TextStyle(
                      fontSize: 34, fontWeight: FontWeight.w800, color: AppColors.ink, height: 1)),
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 3),
                child: Text('kg peak', style: TextStyle(fontSize: 13, color: AppColors.muted)),
              ),
              const Spacer(),
              if (change != null)
                _Tag(
                  text: '${change >= 0 ? '▲' : '▼'} ${change.abs().toStringAsFixed(0)}% vs last',
                  color: change >= 0 ? AppColors.success : AppColors.danger,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text('${_dateTime.format(r.startedAt)}  ·  ${_dur(r.duration)}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
          const SizedBox(height: 16),
          for (final c in r.channels) ...[
            Row(
              children: [
                SizedBox(
                    width: 28,
                    child: Text(c.label,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, color: AppColors.inkSoft, fontSize: 13))),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                    child: Stack(
                      children: [
                        Container(height: 10, color: AppColors.primarySoft),
                        FractionallySizedBox(
                          widthFactor: (c.peakKg / maxV).clamp(0.0, 1.0),
                          child: Container(height: 10, color: _typeColor(r.type)),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  width: 70,
                  child: Text('${c.peakKg.toStringAsFixed(1)} kg',
                      textAlign: TextAlign.right,
                      style:
                          const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink)),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: const TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 3),
          Text(v.isEmpty ? '–' : v,
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.ink)),
        ],
      );

  // ----- History -----

  Widget _history(List<SavedMotion> motions, List<StrengthTestResult> results) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Panel(
          title: 'Session history',
          child: _activityList(motions, results),
        ),
      ],
    );
  }

  Widget _activityList(List<SavedMotion> motions, List<StrengthTestResult> results, {int? limit}) {
    final items = <(DateTime, IconData, Color, String, String)>[
      for (final m in motions)
        (
          m.createdAt,
          Icons.gesture_rounded,
          AppColors.primary,
          'Recorded motion · ${m.name}',
          '${m.sampleCount} samples'
        ),
      for (final s in _selSessions)
        (
          s.startedAt,
          _modeIcon(s.mode),
          _modeColor(s.mode),
          '${s.mode} session',
          '${s.summary.isEmpty ? '' : '${s.summary} · '}${_dur(s.duration)}${s.completed ? '' : ' · stopped early'}',
        ),
      for (final r in results)
        (
          r.startedAt,
          Icons.fitness_center_rounded,
          _typeColor(r.type),
          '${r.type.label} strength test',
          'Peak ${r.peakKg.toStringAsFixed(1)} kg · ${_dur(r.duration)}${r.completed ? '' : ' · stopped early'}',
        ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final shown = limit == null ? items : items.take(limit).toList();
    if (shown.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Text('No sessions yet. Motions and strength tests recorded for this patient will appear here.',
            style: TextStyle(color: AppColors.muted, fontSize: 13.5)),
      );
    }
    return Column(
      children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.divider),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: shown[i].$3.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                  ),
                  child: Icon(shown[i].$2, color: shown[i].$3, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(shown[i].$4,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink)),
                      Text(shown[i].$5, style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    ],
                  ),
                ),
                Text(_dateTime.format(shown[i].$1),
                    style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  static Color _typeColor(StrengthTestType t) => switch (t) {
        StrengthTestType.isometric => const Color(0xFF7C5CDB),
        StrengthTestType.isokinetic => AppColors.mint,
        StrengthTestType.elastic => AppColors.primary,
      };

  static String _dur(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')} min';

  // ----- Assessments -----

  Widget _assessments(List<StrengthTestResult> results) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Panel(
          title: 'Peak force over time',
          child: SizedBox(height: 220, child: _ProgressChart(results: results.reversed.toList())),
        ),
        const SizedBox(height: 14),
        _Panel(
          title: 'Strength test results',
          child: results.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Text('No strength tests yet. Run one from Strength Test on the dashboard.',
                      style: TextStyle(color: AppColors.muted, fontSize: 13.5)),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          const Expanded(flex: 3, child: _Th('Date')),
                          const Expanded(flex: 2, child: _Th('Test')),
                          const Expanded(flex: 2, child: _Th('Duration')),
                          const Expanded(flex: 2, child: _Th('Peak')),
                          if (!_compact) const Expanded(flex: 4, child: _Th('Per channel (peak)')),
                          const Expanded(flex: 2, child: _Th('Status')),
                        ],
                      ),
                    ),
                    for (final r in results) ...[
                      const Divider(height: 1, color: AppColors.divider),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        child: Row(
                          children: [
                            Expanded(flex: 3, child: Text(_dateTime.format(r.startedAt), style: _td)),
                            Expanded(
                              flex: 2,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: _Tag(text: r.type.label, color: _typeColor(r.type)),
                              ),
                            ),
                            Expanded(flex: 2, child: Text(_dur(r.duration), style: _td)),
                            Expanded(
                                flex: 2,
                                child: Text('${r.peakKg.toStringAsFixed(1)} kg',
                                    style: _td.copyWith(fontWeight: FontWeight.w700))),
                            if (!_compact)
                              Expanded(
                                flex: 4,
                                child: Text(
                                  r.channels
                                      .map((c) => '${c.label} ${c.peakKg.toStringAsFixed(1)}')
                                      .join('  ·  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _td.copyWith(color: AppColors.muted),
                                ),
                              ),
                            Expanded(
                              flex: 2,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: r.completed
                                    ? const _Tag(text: 'Completed', color: AppColors.success)
                                    : const _Tag(text: 'Stopped', color: AppColors.warning),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  static const TextStyle _td = TextStyle(fontSize: 13.5, color: AppColors.ink);

  // ----- Notes -----
}

// =========================================================================
// Small building blocks
// =========================================================================

/// Lays a Row out as is on wide panes. On compact panes the Row's children
/// are stacked (or put in a 2-column grid with [grid]) so nothing overflows.
class _Pair extends StatelessWidget {
  final bool compact;
  final bool grid;
  final Row child;
  const _Pair({required this.compact, required this.child, this.grid = false});

  @override
  Widget build(BuildContext context) {
    if (!compact) return grid ? child : IntrinsicHeight(child: child);
    final items = [
      for (final w in child.children)
        if (w is! SizedBox) (w is Expanded ? w.child : w),
    ];
    if (grid) {
      final rows = <Widget>[];
      for (var i = 0; i < items.length; i += 2) {
        if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
        rows.add(Row(children: [
          Expanded(child: items[i]),
          const SizedBox(width: 12),
          Expanded(child: i + 1 < items.length ? items[i + 1] : const SizedBox()),
        ]));
      }
      return Column(children: rows);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          items[i],
        ],
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  final String initials;
  final Color color;
  final double size;
  const _Avatar({required this.initials, required this.color, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color.withOpacity(0.13)),
      child:
          Text(initials, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: size * 0.34)),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoChip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.muted),
          const SizedBox(width: 5),
          Text(text,
              style: const TextStyle(fontSize: 12.5, color: AppColors.inkSoft, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _Segmented<T> extends StatelessWidget {
  final T value;
  final Map<T, String> items;
  final ValueChanged<T> onChanged;
  const _Segmented({required this.value, required this.items, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFEDF2F9),
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Row(
        children: [
          for (final e in items.entries)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(e.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: e.key == value ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                    boxShadow: e.key == value ? AppShadows.card : null,
                  ),
                  child: Text(
                    e.value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: e.key == value ? FontWeight.w700 : FontWeight.w500,
                      color: e.key == value ? AppColors.primary : AppColors.muted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  final String label;
  const _StatTile({required this.icon, required this.color, required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
                color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(AppRadii.md)),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.ink)),
                Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final String title;
  final Widget? action;
  final Widget child;
  const _Panel({required this.title, this.action, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        boxShadow: AppShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.ink)),
                ),
                if (action != null) action!,
              ],
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _Th extends StatelessWidget {
  final String text;
  const _Th(this.text);

  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(),
      style: const TextStyle(
          fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.faint, letterSpacing: 0.8));
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  const _Tag({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration:
          BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(AppRadii.pill)),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
    );
  }
}

/// Line chart of peak force per strength test, oldest to newest.
class _ProgressChart extends StatelessWidget {
  final List<StrengthTestResult> results;
  const _ProgressChart({required this.results});

  @override
  Widget build(BuildContext context) {
    if (results.length < 2) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.show_chart_rounded, color: AppColors.faint, size: 34),
            const SizedBox(height: 8),
            Text(
              results.isEmpty
                  ? 'Run strength tests to see progress here.'
                  : 'One test so far. Progress appears after the second test.',
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ],
        ),
      );
    }
    return CustomPaint(
      painter: _ChartPainter(
        values: results.map((r) => r.peakKg).toList(),
        labels: results.map((r) => DateFormat('d MMM').format(r.startedAt)).toList(),
      ),
      size: Size.infinite,
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<double> values;
  final List<String> labels;
  _ChartPainter({required this.values, required this.labels});

  @override
  void paint(Canvas canvas, Size size) {
    const left = 40.0, bottom = 24.0, top = 8.0, right = 30.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    var maxV = values.reduce(math.max);
    maxV = maxV <= 0 ? 1 : (maxV * 1.2);
    final grid = Paint()
      ..color = AppColors.divider
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = top + h * i / 3;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), grid);
      _text(canvas, (maxV * (3 - i) / 3).toStringAsFixed(0), Offset(0, y - 7), 30, TextAlign.right);
    }
    Offset pt(int i) => Offset(
        left + (values.length == 1 ? w / 2 : w * i / (values.length - 1)), top + h * (1 - values[i] / maxV));
    final line = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < values.length; i++) {
      final a = pt(i - 1), b = pt(i);
      final mx = (a.dx + b.dx) / 2;
      line.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    final area = Path.from(line)
      ..lineTo(pt(values.length - 1).dx, top + h)
      ..lineTo(pt(0).dx, top + h)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.primary.withOpacity(0.18), AppColors.primary.withOpacity(0)],
        ).createShader(Rect.fromLTWH(left, top, w, h)),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    final step = math.max(1, (values.length / 6).ceil());
    for (var i = 0; i < values.length; i++) {
      final p = pt(i);
      canvas.drawCircle(p, 4.5, Paint()..color = Colors.white);
      canvas.drawCircle(
          p,
          4.5,
          Paint()
            ..color = AppColors.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      if (i % step == 0 || i == values.length - 1) {
        _text(canvas, labels[i], Offset(p.dx - 30, top + h + 6), 60, TextAlign.center);
      }
    }
  }

  void _text(Canvas c, String s, Offset at, double width, TextAlign align) {
    final tp = TextPainter(
      text: TextSpan(
          text: s, style: const TextStyle(fontSize: 10.5, color: AppColors.muted, fontFamily: 'Inter')),
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: width, maxWidth: width);
    tp.paint(c, at);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => old.values != values;
}

// =========================================================================
// Add / edit patient dialog
// =========================================================================

class _PatientEditorDialog extends StatefulWidget {
  final Patient? existing;
  const _PatientEditorDialog({this.existing});

  @override
  State<_PatientEditorDialog> createState() => _PatientEditorDialogState();
}

class _PatientEditorDialogState extends State<_PatientEditorDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _age = TextEditingController(text: widget.existing?.age ?? '');
  late final _phone = TextEditingController(text: widget.existing?.phone ?? '');
  late final _condition = TextEditingController(text: widget.existing?.condition ?? '');
  late final _goals = TextEditingController(text: widget.existing?.goals ?? '');
  late String _gender = _orDefault(widget.existing?.gender, const ['Male', 'Female', 'Other'], 'Male');
  late String _side = widget.existing?.affectedSide ?? '';
  late String _phase = widget.existing?.phase ?? '';

  static String _orDefault(String? v, List<String> options, String d) => options.contains(v) ? v! : d;

  @override
  void dispose() {
    for (final c in [_name, _age, _phone, _condition, _goals]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final e = widget.existing;
    final patient = e == null
        ? Patient(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            name: _name.text.trim(),
            age: _age.text.trim(),
            gender: _gender,
            phone: _phone.text.trim(),
            condition: _condition.text.trim(),
            affectedSide: _side,
            phase: _phase,
            goals: _goals.text.trim(),
            createdAt: DateTime.now(),
          )
        : e.copyWith(
            name: _name.text.trim(),
            age: _age.text.trim(),
            gender: _gender,
            phone: _phone.text.trim(),
            condition: _condition.text.trim(),
            affectedSide: _side,
            phase: _phase,
            goals: _goals.text.trim(),
          );
    Navigator.pop(context, patient);
  }

  InputDecoration _dec(String label, IconData icon) => InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20),
        isDense: true,
      );

  Widget _choice(String label, List<String> options, String value, ValueChanged<String> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final o in options)
              ChoiceChip(
                label: Text(o),
                selected: value == o,
                onSelected: (_) => onChanged(value == o ? '' : o),
                selectedColor: AppColors.primarySoft,
                labelStyle: TextStyle(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w600,
                  color: value == o ? AppColors.primary : AppColors.inkSoft,
                ),
                side: BorderSide(color: value == o ? AppColors.primary : AppColors.border),
                showCheckmark: false,
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.xl)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(editing ? 'Edit patient' : 'Add patient',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.ink)),
                const SizedBox(height: 4),
                const Text('Basic details and clinical profile.',
                    style: TextStyle(fontSize: 13.5, color: AppColors.muted)),
                const SizedBox(height: 20),
                TextFormField(
                  controller: _name,
                  decoration: _dec('Full name', Icons.person_outline),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter the patient name' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _age,
                        keyboardType: TextInputType.number,
                        decoration: _dec('Age', Icons.cake_outlined),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _gender,
                        decoration: _dec('Gender', Icons.wc_rounded),
                        items: const [
                          DropdownMenuItem(value: 'Male', child: Text('Male')),
                          DropdownMenuItem(value: 'Female', child: Text('Female')),
                          DropdownMenuItem(value: 'Other', child: Text('Other')),
                        ],
                        onChanged: (v) => setState(() => _gender = v ?? _gender),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        decoration: _dec('Phone', Icons.phone_outlined),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _condition,
                  decoration: _dec('Condition / diagnosis', Icons.medical_information_outlined),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                        child: _choice('Affected side', const ['Left', 'Right', 'Both'], _side,
                            (v) => setState(() => _side = v))),
                    Expanded(
                        child: _choice('Phase', const ['Acute', 'Subacute', 'Chronic'], _phase,
                            (v) => setState(() => _phase = v))),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _goals,
                  minLines: 2,
                  maxLines: 4,
                  decoration: _dec('Primary goals', Icons.flag_outlined),
                ),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                        textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
                      ),
                      child: Text(editing ? 'Save changes' : 'Add patient'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =========================================================================
// Settings
// =========================================================================

class TherabotSettingsDialog extends StatelessWidget {
  final String therapistName;
  final String system;
  final VoidCallback onClearData;
  const TherabotSettingsDialog(
      {required this.therapistName, required this.system, required this.onClearData});

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String title, String sub,
        {Color color = AppColors.primary, VoidCallback? onTap}) {
      return ListTile(
        onTap: onTap,
        contentPadding: EdgeInsets.zero,
        leading: Container(
          width: 40,
          height: 40,
          decoration:
              BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(AppRadii.sm)),
          child: Icon(icon, color: color, size: 20),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.ink)),
        subtitle: Text(sub, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded, color: AppColors.faint),
      );
    }

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.xl)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Settings',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.ink)),
              const SizedBox(height: 12),
              row(Icons.person_outline_rounded, therapistName, 'Signed-in therapist'),
              row(Icons.precision_manufacturing_outlined, system, 'Selected Therabot system'),
              row(Icons.info_outline_rounded, 'Therabot by Anthera Dynamics', 'Robotic rehabilitation'),
              const Divider(height: 24),
              row(Icons.delete_outline_rounded, 'Clear data', 'Remove saved motions, tests and patients',
                  color: AppColors.danger, onTap: onClearData),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
