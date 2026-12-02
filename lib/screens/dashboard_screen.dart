import 'package:flutter/material.dart';

import '../services/ble_link.dart';
import '../widgets/menu_card.dart';
import '../widgets/device_status_bar.dart';
import '../widgets/app_ui.dart';

import 'free_mode_screen.dart';
import 'play_motion_list_screen.dart';
import 'record_screen.dart';
import 'clear_data_screen.dart';
import 'strength_test_mode_screen.dart';
import 'trajectory_mode_screen.dart';
import 'ankle_moment_screen.dart';
import 'patients_screen.dart';
import '../theme/app_theme.dart';

class DashboardScreen extends StatelessWidget {
  final String patientName;

  const DashboardScreen({
    super.key,
    required this.patientName,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,

      appBar: AppBar(
        automaticallyImplyLeading: false,
        elevation: 0,
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 20,
        title: Row(
          children: [
            Image.asset('assets/anthera_logo.png', height: 30),
            const SizedBox(width: 10),
            Container(width: 1, height: 22, color: AppColors.border),
            const SizedBox(width: 10),
            const Text(
              'BloomRehab',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                letterSpacing: -0.3,
                color: AppColors.navy,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.notifications_none_rounded,
              color: AppColors.inkSoft,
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
                BrandHero(
                  eyebrow: 'Rehabilitation Dashboard',
                  title: patientName,
                  subtitle: 'Select a rehabilitation mode for the patient',
                  trailing: Material(
                    color: Colors.white.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    child: IconButton(
                      tooltip: 'Change Patient',
                      icon: const Icon(
                        Icons.swap_horiz_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => const PatientsScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                  bottom: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      const StatusPill(
                        label: 'Current patient',
                        color: AppColors.sky,
                        onDark: true,
                      ),
                      StatusPill(
                        label: BleLink.instance.isConnected
                            ? 'Therabot connected'
                            : 'Therabot offline',
                        color: BleLink.instance.isConnected
                            ? const Color(0xFF4ADE80)
                            : const Color(0xFFFCA5A5),
                        onDark: true,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                const SectionLabel('Rehabilitation Modes'),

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
                  color: AppColors.success,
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

                const SectionLabel('Data Management'),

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

                const SectionLabel('Device Status'),

                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: BleLink.instance.isConnected
                          ? AppColors.success.withOpacity(0.25)
                          : AppColors.danger.withOpacity(0.20),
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
                              ? AppColors.success.withOpacity(0.10)
                              : AppColors.danger.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Icon(
                          BleLink.instance.isConnected
                              ? Icons.bluetooth_connected_rounded
                              : Icons.bluetooth_disabled_rounded,
                          color: BleLink.instance.isConnected
                              ? AppColors.success
                              : AppColors.danger,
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
                                color: AppColors.ink,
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
                                        ? AppColors.success
                                        : AppColors.danger,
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