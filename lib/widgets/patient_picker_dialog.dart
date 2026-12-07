import 'package:flutter/material.dart';

import '../screens/add_patient_screen.dart';
import '../services/patient_store.dart';
import '../theme/app_theme.dart';

/// Lets the therapist pick the next patient without leaving the therapy
/// screen (and without dropping the Bluetooth connection).
Future<Patient?> showPatientPicker(BuildContext context, {String? currentPatientId}) {
  return showDialog<Patient>(
    context: context,
    builder: (_) => _PatientPickerDialog(currentPatientId: currentPatientId),
  );
}

class _PatientPickerDialog extends StatefulWidget {
  const _PatientPickerDialog({this.currentPatientId});

  final String? currentPatientId;

  @override
  State<_PatientPickerDialog> createState() => _PatientPickerDialogState();
}

class _PatientPickerDialogState extends State<_PatientPickerDialog> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    PatientStore.instance.initialize();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Patient> _filter(List<Patient> all) {
    final q = _query.trim().toLowerCase();
    final list = all
        .where((p) => q.isEmpty || p.name.toLowerCase().contains(q) || p.code.toLowerCase().contains(q))
        .toList();
    // Most recently treated first; the current patient last (nothing to switch to).
    list.sort((a, b) {
      if (a.id == widget.currentPatientId) return 1;
      if (b.id == widget.currentPatientId) return -1;
      final at = a.lastSessionAt ?? a.createdAt ?? DateTime(2000);
      final bt = b.lastSessionAt ?? b.createdAt ?? DateTime(2000);
      return bt.compareTo(at);
    });
    return list;
  }

  Future<void> _addPatient() async {
    final before = PatientStore.instance.patients.value.map((p) => p.id).toSet();
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AddPatientScreen()));
    if (!mounted) return;
    final added = PatientStore.instance.patients.value.where((p) => !before.contains(p.id)).firstOrNull;
    if (added != null) Navigator.of(context).pop(added);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.xl)),
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(22, 16, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Change patient',
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.ink)),
                            Text('Therabot stays connected',
                                style: TextStyle(fontSize: 13, color: AppColors.muted)),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _search,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Search name or ID',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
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
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.divider),
            Flexible(
              child: ValueListenableBuilder<List<Patient>>(
                valueListenable: PatientStore.instance.patients,
                builder: (context, all, _) {
                  final list = _filter(all);
                  if (list.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        all.isEmpty ? 'No patients yet. Add one below.' : 'No patient matches "$_query".',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => _tile(list[i]),
                  );
                },
              ),
            ),
            const Divider(height: 1, color: AppColors.divider),
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _addPatient,
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: const Text('Add new patient'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(Patient p) {
    final current = p.id == widget.currentPatientId;
    final initials = p.name.trim().isEmpty
        ? '?'
        : p.name.trim().split(RegExp(r'\s+')).map((s) => s[0]).take(2).join().toUpperCase();
    final details = [p.code, if (p.condition.isNotEmpty) p.condition, if (p.affectedSide.isNotEmpty) p.affectedSide];
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.md),
        onTap: current ? null : () => Navigator.of(context).pop(p),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: AppColors.primarySoft,
                child: Text(initials,
                    style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w800, fontSize: 13)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.ink, fontSize: 15)),
                    Text(details.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, color: AppColors.muted)),
                  ],
                ),
              ),
              if (current)
                const Text('Current', style: TextStyle(color: AppColors.muted, fontWeight: FontWeight.w700))
              else
                const Icon(Icons.chevron_right_rounded, color: AppColors.faint),
            ],
          ),
        ),
      ),
    );
  }
}
