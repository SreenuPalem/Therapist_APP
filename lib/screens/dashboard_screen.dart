import 'package:flutter/material.dart';

import '../services/ble_link.dart';
import '../services/patient_store.dart';
import '../widgets/menu_card.dart';
import '../widgets/device_status_bar.dart';

import 'free_mode_screen.dart';
import 'play_motion_list_screen.dart';
import 'record_screen.dart';
import 'clear_data_screen.dart';
import 'strength_test_mode_screen.dart';
import 'trajectory_mode_screen.dart';
import 'ankle_moment_screen.dart';
import 'patients_screen.dart';
import 'patient_history_screen.dart';

class DashboardScreen extends StatelessWidget {
  final String patientName;

  const DashboardScreen({
    super.key,
    required this.patientName,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FC),

      appBar: AppBar(
        automaticallyImplyLeading: false,
        elevation: 0,
        backgroundColor: const Color(0xFFF7F8FC),
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'BloomRehab',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 21,
            color: Color(0xFF1E293B),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.notifications_none_rounded,
              color: Color(0xFF334155),
            ),
            onPressed: () {},
          ),
          const SizedBox(width: 8),
        ],
      ),

      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              children: [
                const Text(
                  'Rehabilitation Dashboard',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E293B),
                  ),
                ),

                const SizedBox(height: 6),

                Text(
                  'Select a rehabilitation mode for the patient',
                  style: TextStyle(
                    color: Colors.grey.shade600,
                    fontSize: 14,
                  ),
                ),

                const SizedBox(height: 22),

                // =========================================================
                // SELECTED PATIENT CARD
                // =========================================================

                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFFE2E8F0),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.04),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8EEFF),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.person_rounded,
                          color: Color(0xFF3D5CFF),
                          size: 30,
                        ),
                      ),

                      const SizedBox(width: 14),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'CURRENT PATIENT',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1,
                                color: Colors.grey.shade600,
                              ),
                            ),

                            const SizedBox(height: 5),

                            Text(
                              patientName,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1E293B),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),

                      IconButton(
                        tooltip: 'Change Patient',
                        icon: const Icon(
                          Icons.swap_horiz_rounded,
                          color: Color(0xFF3D5CFF),
                        ),
                        onPressed: () {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => const PatientsScreen(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                const Text(
                  'REHABILITATION MODES',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.1,
                    color: Color(0xFF64748B),
                  ),
                ),

                const SizedBox(height: 14),

                // =========================================================
                // PLAY MOTION
                // =========================================================

                MenuCard(
                  icon: Icons.play_arrow_rounded,
                  title: 'Play Motion',
                  subtitle: 'Play saved rehabilitation motions',
                  color: Colors.blue,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PlayMotionListScreen(),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 14),

                // =========================================================
                // RECORD MOTION
                // =========================================================

                MenuCard(
                  icon: Icons.fiber_manual_record_rounded,
                  title: 'Record Motion',
                  subtitle: 'Record a new rehabilitation motion',
                  color: Colors.green,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const RecordScreen(),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 14),

                // =========================================================
                // FREE MODE
                // =========================================================

                MenuCard(
                  icon: Icons.accessibility_new_rounded,
                  title: 'Free Mode',
                  subtitle: 'Move freely using applied force',
                  color: Colors.orange,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                       builder: (_) => FreeModeScreen(
  patientName: patientName,
), 
                      ),
                    );
                  },
                ),

                const SizedBox(height: 14),

                // =========================================================
                // TRAJECTORY MODE
                // =========================================================

                MenuCard(
                  icon: Icons.route_rounded,
                  title: 'Trajectory Mode',
                  subtitle: 'Move through programmed XYZ points',
                  color: Colors.teal,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const TrajectoryModeScreen(),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 14),

                // =========================================================
                // ANKLE MOMENT
                // =========================================================

                MenuCard(
                  icon: Icons.rotate_90_degrees_ccw_rounded,
                  title: 'Ankle Moment',
                  subtitle: 'Perform controlled ankle moment motion',
                  color: Colors.indigo,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const AnkleMomentScreen(),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 14),

                // =========================================================
                // STRENGTH TEST
                // =========================================================

                MenuCard(
                  icon: Icons.fitness_center_rounded,
                  title: 'Strength Test',
                  subtitle: 'Perform isometric and motion testing',
                  color: Colors.deepPurple,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const StrengthTestModeScreen(),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 28),

                const Text(
                  'DATA MANAGEMENT',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.1,
                    color: Color(0xFF64748B),
                  ),
                ),

                const SizedBox(height: 14),

                // =========================================================
                // PATIENT HISTORY
                // =========================================================

                MenuCard(
                  icon: Icons.history_rounded,
                  title: 'Patient History',
                  subtitle: 'Motions and strength tests for this patient',
                  color: Colors.teal,
                  onTap: () {
                    final patient = PatientStore.instance.activePatient.value;
                    if (patient == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Select a patient first.'),
                        ),
                      );
                      return;
                    }
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PatientHistoryScreen(patient: patient),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 14),

                // =========================================================
                // CLEAR DATA
                // =========================================================

                MenuCard(
                  icon: Icons.delete_outline_rounded,
                  title: 'Clear Data',
                  subtitle: 'Clear saved rehabilitation data',
                  color: Colors.red,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const ClearDataScreen(),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 28),

                // =========================================================
                // DEVICE STATUS
                // =========================================================

                const Text(
                  'DEVICE STATUS',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.1,
                    color: Color(0xFF64748B),
                  ),
                ),

                const SizedBox(height: 14),

                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: BleLink.instance.isConnected
                          ? Colors.green.withOpacity(0.25)
                          : Colors.red.withOpacity(0.20),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.035),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: BleLink.instance.isConnected
                              ? Colors.green.withOpacity(0.10)
                              : Colors.red.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Icon(
                          BleLink.instance.isConnected
                              ? Icons.bluetooth_connected_rounded
                              : Icons.bluetooth_disabled_rounded,
                          color: BleLink.instance.isConnected
                              ? Colors.green
                              : Colors.redAccent,
                          size: 28,
                        ),
                      ),

                      const SizedBox(width: 14),

                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              BleLink.instance.isConnected
                                  ? BleLink.instance.deviceName
                                  : 'No Device Connected',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: Color(0xFF1E293B),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),

                            const SizedBox(height: 5),

                            Row(
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: BleLink.instance.isConnected
                                        ? Colors.green
                                        : Colors.redAccent,
                                    shape: BoxShape.circle,
                                  ),
                                ),

                                const SizedBox(width: 6),

                                Text(
                                  BleLink.instance.isConnected
                                      ? 'Device connected and ready'
                                      : 'Device disconnected',
                                  style: TextStyle(
                                    color: Colors.grey.shade600,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),
              ],
            ),
          ),

          const DeviceStatusBar(),
        ],
      ),
    );
  }
}