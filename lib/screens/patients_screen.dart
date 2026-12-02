
import 'package:flutter/material.dart';

import '../services/patient_store.dart';
import 'add_patient_screen.dart';
import 'bluetooth_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class PatientsScreen extends StatefulWidget {
  final String therapistName;
  final String selectedSystem;

  const PatientsScreen({
    super.key,
    this.therapistName = 'Therapist',
    this.selectedSystem = 'Therabot Standard',
  });

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  static const Color primaryBlue = AppColors.primary;
  static const Color darkBlue = AppColors.navy;
  static const Color background = AppColors.background;

  final TextEditingController searchController =
      TextEditingController();

  final GlobalKey patientListKey = GlobalKey();

  String searchQuery = '';
  String? selectedPatientId;

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------
  // PATIENT SEARCH
  // ---------------------------------------------------------

  List<Patient> _filteredPatients(List<Patient> patients) {
    if (searchQuery.trim().isEmpty) return patients;

    final query = searchQuery.trim().toLowerCase();

    return patients.where((patient) {
      return patient.name.toLowerCase().contains(query) ||
          patient.id.toLowerCase().contains(query) ||
          patient.phone.toLowerCase().contains(query);
    }).toList();
  }

  String _getInitials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) return '?';

    if (parts.length == 1) {
      return parts.first[0].toUpperCase();
    }

    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  // ---------------------------------------------------------
  // ADD PATIENT
  // ---------------------------------------------------------

  Future<void> _addPatient() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const AddPatientScreen(),
      ),
    );

    if (mounted) {
      setState(() {});
    }
  }

  // ---------------------------------------------------------
  // DELETE PATIENT
  // ---------------------------------------------------------

  Future<void> _deletePatient(Patient patient) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
        title: const Text(
          'Delete Patient?',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: darkBlue,
          ),
        ),
        content: Text(
          'Are you sure you want to delete ${patient.name}?',
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () =>
                Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (shouldDelete == true) {
      await PatientStore.instance.deletePatient(patient.id);

      if (!mounted) return;

      if (selectedPatientId == patient.id) {
        setState(() {
          selectedPatientId = null;
        });
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${patient.name} deleted'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ---------------------------------------------------------
  // CONTINUE TO BLUETOOTH
  // ---------------------------------------------------------

  void _continueWithPatient(List<Patient> patients) {
    if (selectedPatientId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a patient to continue.'),
        ),
      );
      return;
    }

    final matchingPatients = patients.where(
      (patient) => patient.id == selectedPatientId,
    );

    if (matchingPatients.isEmpty) {
      setState(() {
        selectedPatientId = null;
      });
      return;
    }

    final selectedPatient = matchingPatients.first;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BluetoothScreen(
          therapistName: widget.therapistName,
          selectedSystem: widget.selectedSystem,
          patientName: selectedPatient.name,
          patientId: selectedPatient.id,
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // SCROLL TO PATIENTS
  // ---------------------------------------------------------

  void _scrollToPatients() {
    final targetContext = patientListKey.currentContext;

    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
        alignment: 0.05,
      );
    }
  }

  // ---------------------------------------------------------
  // LOGO
  // ---------------------------------------------------------

  Widget _buildLogo() {
  return Image.asset(
    'assets/anthera_logo.png',
    width: 110,
    height: 30,
    fit: BoxFit.contain,
    alignment: Alignment.centerLeft,
    errorBuilder: (_, __, ___) {
      return const Text(
        'ANTHERA\nDYNAMICS',
        style: TextStyle(
          color: darkBlue,
          fontSize: 22,
          fontWeight: FontWeight.w900,
          height: 1.05,
          letterSpacing: 1.2,
        ),
      );
    },
  );
}

  // ---------------------------------------------------------
  // HEADER
  // ---------------------------------------------------------

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: _buildLogo(),
          ),
          const Spacer(),
          _headerIcon(
            Icons.notifications_none_rounded,
            onTap: () {},
            showDot: true,
          ),
          const SizedBox(width: 10),
          _headerIcon(
            Icons.person_outline_rounded,
            onTap: () {},
          ),
        ],
      ),
    );
  }

  /// Photo hero with the greeting and today's numbers.
  Widget _buildHero(int patientCount, {required bool wide}) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : (hour < 17 ? 'Good afternoon' : 'Good evening');
    final now = DateTime.now();

    Widget stat(IconData icon, String value, String label, Color color) {
      return Expanded(
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 17,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.muted, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget divider() => Container(
          width: 1,
          height: 30,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          color: AppColors.divider,
        );

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            height: wide ? 200 : 168,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: wide ? 0.55 : 0.62,
                    heightFactor: 1,
                    child: Image.asset(
                      'assets/therabot_standard.jpg',
                      fit: BoxFit.cover,
                      alignment: const Alignment(0.55, -0.3),
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: const [
                        Colors.white,
                        Colors.white,
                        Color(0xD9FFFFFF),
                        Color(0x00FFFFFF),
                      ],
                      stops: wide ? const [0, 0.47, 0.62, 0.85] : const [0, 0.33, 0.5, 0.78],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$greeting,',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: wide ? 420 : 190),
                        child: Text(
                          widget.therapistName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.ink,
                            fontSize: wide ? 32 : 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            height: 1.15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.fromLTRB(8, 5, 12, 5),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.precision_manufacturing_outlined, size: 15, color: AppColors.primary),
                            const SizedBox(width: 6),
                            Text(
                              widget.selectedSystem,
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(
              color: Color(0xFFF9FBFE),
              border: Border(top: BorderSide(color: AppColors.divider)),
            ),
            child: Row(
              children: [
                stat(Icons.groups_rounded, '$patientCount', 'Patients', AppColors.primary),
                divider(),
                stat(Icons.check_circle_outline_rounded, selectedPatientId == null ? '0' : '1', 'Selected',
                    AppColors.success),
                divider(),
                stat(Icons.calendar_month_rounded, '${now.day} ${_monthName(now.month)}', 'Today',
                    const Color(0xFF6D5BD0)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerIcon(
    IconData icon, {
    required VoidCallback onTap,
    bool showDot = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: Stack(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: AppColors.border),
              boxShadow: AppShadows.card,
            ),
            child: Icon(icon, color: AppColors.inkSoft, size: 22),
          ),
          if (showDot)
            Positioned(
              right: 10,
              top: 10,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: AppColors.danger,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------
  // SEARCH
  // ---------------------------------------------------------

  Widget _buildSearchField() {
    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: TextField(
        controller: searchController,
        onChanged: (value) {
          setState(() {
            searchQuery = value;
          });
        },
        decoration: InputDecoration(
          hintText: 'Search patient by name or ID',
          hintStyle: const TextStyle(color: AppColors.faint, fontSize: 14.5),
          prefixIcon: const Icon(Icons.search_rounded, size: 24, color: AppColors.primary),
          suffixIcon: searchQuery.isNotEmpty
              ? IconButton(
                  onPressed: () {
                    searchController.clear();
                    setState(() {
                      searchQuery = '';
                    });
                  },
                  icon: const Icon(Icons.close_rounded),
                )
              : const Icon(Icons.tune_rounded, color: AppColors.muted),
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 16),
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // QUICK ACTION CARDS
  // ---------------------------------------------------------

  Widget _buildActionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool highlighted = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: highlighted ? AppColors.buttonGradient : null,
        color: highlighted ? null : Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: highlighted ? Colors.transparent : AppColors.border),
        boxShadow: highlighted ? AppShadows.raised : AppShadows.card,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    color: highlighted ? Colors.white.withOpacity(0.18) : AppColors.primarySoft,
                  ),
                  child: Icon(icon, color: highlighted ? Colors.white : AppColors.primary, size: 23),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: highlighted ? Colors.white : AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.2,
                          color: highlighted ? Colors.white.withOpacity(0.8) : AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _notConnected(String name) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$name is not connected to this screen yet.'),
      ),
    );
  }

  Widget _shortcut({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool highlighted = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                gradient: highlighted ? AppColors.buttonGradient : null,
                color: highlighted ? null : Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: highlighted ? null : Border.all(color: AppColors.border),
                boxShadow: highlighted ? AppShadows.raised : AppShadows.card,
              ),
              child: Icon(icon, color: highlighted ? Colors.white : AppColors.primary, size: 26),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.inkSoft,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActions({bool wide = false}) {
    if (wide) {
      return Row(
        children: [
          Expanded(
            child: _buildActionCard(
              icon: Icons.groups_rounded,
              title: 'Patients',
              subtitle: 'View & manage patients',
              highlighted: true,
              onTap: _scrollToPatients,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildActionCard(
              icon: Icons.person_add_alt_1_rounded,
              title: 'New Patient',
              subtitle: 'Register a patient',
              onTap: _addPatient,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildActionCard(
              icon: Icons.history_rounded,
              title: 'Session History',
              subtitle: 'Past sessions & reports',
              onTap: () => _notConnected('Session History'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildActionCard(
              icon: Icons.bar_chart_rounded,
              title: 'Analytics',
              subtitle: 'Therapy & progress insights',
              onTap: () => _notConnected('Analytics'),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: _shortcut(
            icon: Icons.groups_rounded,
            label: 'Patients',
            highlighted: true,
            onTap: _scrollToPatients,
          ),
        ),
        Expanded(
          child: _shortcut(
            icon: Icons.person_add_alt_1_rounded,
            label: 'New Patient',
            onTap: _addPatient,
          ),
        ),
        Expanded(
          child: _shortcut(
            icon: Icons.history_rounded,
            label: 'History',
            onTap: () => _notConnected('Session History'),
          ),
        ),
        Expanded(
          child: _shortcut(
            icon: Icons.bar_chart_rounded,
            label: 'Analytics',
            onTap: () => _notConnected('Analytics'),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------
  // TODAY'S OVERVIEW
  // ---------------------------------------------------------

  String _monthName(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];

    return months[month - 1];
  }

  // ---------------------------------------------------------
  // PATIENT CARD
  // ---------------------------------------------------------

  Widget _buildPatientCard(Patient patient) {
    final isSelected = selectedPatientId == patient.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GestureDetector(
        onTap: () {
          setState(() {
            selectedPatientId = patient.id;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primarySoft : Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.border,
              width: isSelected ? 1.6 : 1,
            ),
            boxShadow: isSelected ? AppShadows.raised : AppShadows.card,
          ),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: isSelected
                      ? AppColors.buttonGradient
                      : const LinearGradient(colors: [Color(0xFFE6F1FE), Color(0xFFD3E6FC)]),
                ),
                child: Text(
                  _getInitials(patient.name),
                  style: TextStyle(
                    color: isSelected ? Colors.white : AppColors.primary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      patient.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'ID ${patient.id}  •  ${patient.age} yrs  •  ${patient.gender}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  isSelected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  key: ValueKey(isSelected),
                  color: isSelected ? AppColors.primary : AppColors.faint,
                  size: 24,
                ),
              ),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.more_vert, color: AppColors.muted),
                onSelected: (value) {
                  if (value == 'delete') {
                    _deletePatient(patient);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, color: AppColors.danger),
                        SizedBox(width: 8),
                        Text('Delete', style: TextStyle(color: AppColors.danger)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------
  // PATIENT LIST
  // ---------------------------------------------------------

  Widget _buildPatientList(List<Patient> patients) {
    final filtered = _filteredPatients(patients);

    return Column(
      key: patientListKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Your Patients',
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ),

            TextButton.icon(
              onPressed: _addPatient,
              icon: const Icon(
                Icons.add,
                size: 18,
              ),
              label: const Text('Add New'),
              style: TextButton.styleFrom(
                foregroundColor: primaryBlue,
              ),
            ),
          ],
        ),

        Text(
          '${filtered.length} patient${filtered.length == 1 ? '' : 's'} available',
          style: const TextStyle(
            color: Color(0xFF72849A),
            fontSize: 12,
          ),
        ),

        const SizedBox(height: 12),
        _buildSearchField(),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          _buildEmptyState()
        else
          LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth < 700) {
                return Column(children: filtered.map(_buildPatientCard).toList());
              }
              final w = (c.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                children: [
                  for (final p in filtered) SizedBox(width: w, child: _buildPatientCard(p)),
                ],
              );
            },
          ),
      ],
    );
  }

  // ---------------------------------------------------------
  // EMPTY STATE
  // ---------------------------------------------------------

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        vertical: 35,
        horizontal: 20,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.border,
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(22),
            ),
            child: const Icon(
              Icons.people_outline_rounded,
              size: 38,
              color: AppColors.primary,
            ),
          ),

          const SizedBox(height: 12),

          const Text(
            'No Patients Found',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w900,
              color: darkBlue,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            searchQuery.isEmpty
                ? 'Add a patient to start a rehabilitation session.'
                : 'Try another name, ID or phone number.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF72849A),
              fontSize: 12,
            ),
          ),

          if (searchQuery.isEmpty) ...[
            const SizedBox(height: 16),

            ElevatedButton.icon(
              onPressed: _addPatient,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add Patient'),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryBlue,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------
  // BOTTOM ACTION BUTTONS
  // ---------------------------------------------------------

  Widget _buildBottomAction(List<Patient> patients) {
    final hasSelection = selectedPatientId != null;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [
          BoxShadow(
            color: AppColors.navy.withOpacity(0.06),
            blurRadius: 18,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: OutlinedButton.icon(
              onPressed: _addPatient,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
              label: const Text('Add Patient'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.border, width: 1.3),
                minimumSize: const Size(0, 54),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: GradientButton(
              label: 'Continue',
              icon: Icons.arrow_forward_rounded,
              onPressed: hasSelection ? () => _continueWithPatient(patients) : null,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------
  // MAIN SCREEN
  // ---------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,

      body: SafeArea(
        child: ValueListenableBuilder<List<Patient>>(
          valueListenable: PatientStore.instance.patients,

          builder: (context, patients, _) {
            return Column(
              children: [
                _buildHeader(),

                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 900;
                      return SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(20, 8, 20, 18),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1200),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildHero(patients.length, wide: wide),
                                SizedBox(height: wide ? 16 : 14),
                                _buildQuickActions(wide: wide),
                                SizedBox(height: wide ? 24 : 18),
                                _buildPatientList(patients),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

                // Fixed bottom buttons
                _buildBottomAction(patients),
              ],
            );
          },
        ),
      ),
    );
  }
}
