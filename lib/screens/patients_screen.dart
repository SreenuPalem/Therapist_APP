
import 'package:flutter/material.dart';

import '../services/patient_store.dart';
import 'add_patient_screen.dart';
import 'bluetooth_screen.dart';
import 'patient_history_screen.dart';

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
  static const Color primaryBlue = Color(0xFF0878D9);
  static const Color darkBlue = Color(0xFF092653);
  static const Color lightBlue = Color(0xFFEAF5FF);
  static const Color background = Color(0xFFF5F9FF);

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
              backgroundColor: Colors.red,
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

    PatientStore.instance.setActivePatient(selectedPatient);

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
    width: 230,
    height: 75,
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
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Row(
        children: [
          Expanded(child: _buildLogo()),
          const SizedBox(width: 10),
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

  Widget _headerIcon(
    IconData icon, {
    required VoidCallback onTap,
    bool showDot = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(30),
      child: Stack(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: const BoxDecoration(
              color: Color(0xFFE5F2FF),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              color: darkBlue,
              size: 25,
            ),
          ),
          if (showDot)
            Positioned(
              right: 2,
              top: 2,
              child: Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------
  // WELCOME SECTION
  // ---------------------------------------------------------

  Widget _buildWelcomeSection() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Welcome,',
            style: TextStyle(
              color: darkBlue,
              fontSize: 20,
              fontWeight: FontWeight.w500,
            ),
          ),

          const SizedBox(height: 3),

          Text(
            widget.therapistName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: darkBlue,
              fontSize: 29,
              fontWeight: FontWeight.w900,
              height: 1.2,
            ),
          ),

          const SizedBox(height: 5),

          const Text(
            'Manage patients and therapy sessions',
            style: TextStyle(
              color: Color(0xFF435B7A),
              fontSize: 16,
              height: 1.4,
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
    return Row(
      children: [
        Expanded(
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(
                color: const Color(0xFFDDEBFA),
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x180878D9),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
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
                hintStyle: const TextStyle(
                  color: Color(0xFF63748B),
                  fontSize: 14,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 28,
                  color: Color(0xFF526780),
                ),
                suffixIcon: searchQuery.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          searchController.clear();
                          setState(() {
                            searchQuery = '';
                          });
                        },
                        icon: const Icon(Icons.close),
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 17,
                ),
              ),
            ),
          ),
        ),

        const SizedBox(width: 12),

        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: const Color(0xFFDDEBFA),
            ),
          ),
          child: const Icon(
            Icons.tune_rounded,
            color: darkBlue,
            size: 26,
          ),
        ),
      ],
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: 91,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: highlighted
                ? const LinearGradient(
                    colors: [
                      Color(0xFF087BDD),
                      Color(0xFF064A9C),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: highlighted ? null : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: highlighted
                  ? Colors.transparent
                  : const Color(0xFFE0ECF9),
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x140878D9),
                blurRadius: 12,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 51,
                height: 51,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: highlighted
                      ? const Color(0xFF268CE6)
                      : lightBlue,
                ),
                child: Icon(
                  icon,
                  color: highlighted
                      ? Colors.white
                      : primaryBlue,
                  size: 27,
                ),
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
                        fontWeight: FontWeight.w900,
                        color: highlighted
                            ? Colors.white
                            : darkBlue,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        height: 1.2,
                        color: highlighted
                            ? const Color(0xFFE0EEFF)
                            : const Color(0xFF526780),
                      ),
                    ),
                  ],
                ),
              ),

              Icon(
                Icons.chevron_right_rounded,
                color: highlighted ? Colors.white : darkBlue,
                size: 23,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActions() {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 2.05,
      children: [
        _buildActionCard(
          icon: Icons.groups_rounded,
          title: 'Patients',
          subtitle: 'View & manage patients',
          highlighted: true,
          onTap: _scrollToPatients,
        ),

        _buildActionCard(
          icon: Icons.person_add_alt_1_rounded,
          title: 'New Patient',
          subtitle: 'Register a patient',
          onTap: _addPatient,
        ),

        _buildActionCard(
          icon: Icons.history_rounded,
          title: 'Session History',
          subtitle: 'Past sessions & reports',
          onTap: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Session History is not connected to this screen yet.',
                ),
              ),
            );
          },
        ),

        _buildActionCard(
          icon: Icons.bar_chart_rounded,
          title: 'Analytics',
          subtitle: 'Therapy & progress insights',
          onTap: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Analytics is not connected to this screen yet.',
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------
  // TODAY'S OVERVIEW
  // ---------------------------------------------------------

  Widget _buildOverview(int patientCount) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                "Today's Overview",
                style: TextStyle(
                  color: darkBlue,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),

            const Icon(
              Icons.calendar_month_rounded,
              color: Color(0xFF16A66A),
              size: 20,
            ),

            const SizedBox(width: 5),

            Text(
              '${DateTime.now().day} ${_monthName(DateTime.now().month)} ${DateTime.now().year}',
              style: const TextStyle(
                fontSize: 11,
                color: darkBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),

        const SizedBox(height: 13),

        Row(
          children: [
            Expanded(
              child: _buildOverviewCard(
                icon: Icons.groups_rounded,
                value: '$patientCount',
                label: 'Patients',
                color: const Color(0xFFE1F4FF),
                iconColor: const Color(0xFF0786D7),
              ),
            ),

            const SizedBox(width: 9),

            Expanded(
              child: _buildOverviewCard(
                icon: Icons.bluetooth_rounded,
                value: '1',
                label: 'Device type',
                color: const Color(0xFFEDE7FF),
                iconColor: const Color(0xFF7951D5),
                smallValue: true,
              ),
            ),

            const SizedBox(width: 9),

            Expanded(
              child: _buildOverviewCard(
                icon: Icons.check_circle_outline_rounded,
                value: selectedPatientId == null ? '0' : '1',
                label: 'Selected',
                color: const Color(0xFFE2F9EA),
                iconColor: const Color(0xFF13A65D),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _monthName(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];

    return months[month - 1];
  }

  Widget _buildOverviewCard({
    required IconData icon,
    required String value,
    required String label,
    required Color color,
    required Color iconColor,
    bool smallValue = false,
  }) {
    return Container(
      height: 105,
      padding: const EdgeInsets.symmetric(
        horizontal: 7,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: iconColor.withValues(alpha: 0.16),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x100878D9),
            blurRadius: 9,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            color: iconColor,
            size: 25,
          ),

          const SizedBox(height: 5),

          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: darkBlue,
              fontSize: smallValue ? 13 : 22,
              fontWeight: FontWeight.w900,
            ),
          ),

          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: darkBlue,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------
  // PATIENT CARD
  // ---------------------------------------------------------

  Widget _buildPatientCard(Patient patient) {
    final isSelected = selectedPatientId == patient.id;

    return InkWell(
      onTap: () {
        setState(() {
          selectedPatientId = patient.id;
        });
      },
      borderRadius: BorderRadius.circular(19),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(
            color: isSelected
                ? primaryBlue
                : const Color(0xFFDCE9F7),
            width: isSelected ? 1.8 : 1,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x120878D9),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 53,
              height: 53,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected
                    ? const Color(0xFFD9EDFF)
                    : const Color(0xFFEAF3FF),
              ),
              child: Text(
                _getInitials(patient.name),
                style: const TextStyle(
                  color: primaryBlue,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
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
                      color: darkBlue,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),

                  const SizedBox(height: 5),

                  Text(
                    'ID: ${patient.id}',
                    style: const TextStyle(
                      color: Color(0xFF63748B),
                      fontSize: 11,
                    ),
                  ),

                  const SizedBox(height: 3),

                  Text(
                    '${patient.age} years  •  ${patient.gender}',
                    style: const TextStyle(
                      color: Color(0xFF63748B),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),

            Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: isSelected
                  ? primaryBlue
                  : const Color(0xFFA8B9CC),
              size: 25,
            ),

            PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.more_vert,
                color: Color(0xFF8495AA),
              ),
              onSelected: (value) {
                if (value == 'delete') {
                  _deletePatient(patient);
                } else if (value == 'history') {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PatientHistoryScreen(patient: patient),
                    ),
                  );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'history',
                  child: Row(
                    children: [
                      Icon(
                        Icons.history_rounded,
                        color: Color(0xFF0878D9),
                      ),
                      SizedBox(width: 8),
                      Text('History'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete_outline,
                        color: Colors.red,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Delete',
                        style: TextStyle(color: Colors.red),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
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
                  color: darkBlue,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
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

        const SizedBox(height: 13),

        if (filtered.isEmpty)
          _buildEmptyState()
        else
          ...filtered.map(_buildPatientCard),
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
          color: const Color(0xFFDCE9F7),
        ),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.people_outline_rounded,
            size: 55,
            color: Color(0xFF9BBBE5),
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
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(
            color: Color(0xFFE5EDF7),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x100878D9),
            blurRadius: 12,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _addPatient,
              icon: const Icon(Icons.add),
              label: const Text('Add Patient'),
              style: OutlinedButton.styleFrom(
                foregroundColor: primaryBlue,
                side: const BorderSide(
                  color: primaryBlue,
                ),
                minimumSize: const Size(0, 53),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: ElevatedButton(
              onPressed: hasSelection
                  ? () => _continueWithPatient(patients)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryBlue,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFD5DFEA),
                disabledForegroundColor: Colors.white,
                minimumSize: const Size(0, 53),
                elevation: 3,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Continue',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(Icons.arrow_forward_rounded),
                ],
              ),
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
                // Header
                _buildHeader(),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Welcome and therapist name
                        _buildWelcomeSection(),

                        // Search
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          child: _buildSearchField(),
                        ),

                        const SizedBox(height: 20),

                        // Quick actions
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          child: _buildQuickActions(),
                        ),

                        const SizedBox(height: 23),

                        // Today's overview
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          child: _buildOverview(patients.length),
                        ),

                        const SizedBox(height: 25),

                        // Patient list
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                          ),
                          child: _buildPatientList(patients),
                        ),
                      ],
                    ),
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
