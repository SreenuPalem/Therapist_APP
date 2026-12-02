import 'package:flutter/material.dart';

import '../services/ble_link.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import '../widgets/device_status_bar.dart';
import '../widgets/menu_card.dart';

import 'free_mode_screen.dart';
import 'play_motion_list_screen.dart';
import 'record_screen.dart';
import 'clear_data_screen.dart';
import 'strength_test_mode_screen.dart';
import 'trajectory_mode_screen.dart';
import 'ankle_moment_screen.dart';
import 'patients_screen.dart';

class DashboardScreen extends StatelessWidget {
  final String patientName;

  const DashboardScreen({
    super.key,
    required this.patientName,
  });

  String get _initials {
    final parts = patientName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  @override
  Widget build(BuildContext context) {
    final connected = BleLink.instance.isConnected;

    final modes = <_Mode>[
      _Mode(
        icon: Icons.play_arrow_rounded,
        title: 'Play Motion',
        subtitle: 'Play saved rehabilitation motions',
        colors: const [Color(0xFF2B86E8), Color(0xFF1F5FB8)],
        onTap: () => _push(context, const PlayMotionListScreen()),
      ),
      _Mode(
        icon: Icons.fiber_manual_record_rounded,
        title: 'Record Motion',
        subtitle: 'Record a new rehabilitation motion',
        colors: const [Color(0xFF34C38F), Color(0xFF12A06A)],
        onTap: () => _push(context, const RecordScreen()),
      ),
      _Mode(
        icon: Icons.accessibility_new_rounded,
        title: 'Free Mode',
        subtitle: 'Move freely using applied force',
        colors: const [Color(0xFFFFB648), Color(0xFFF08A24)],
        onTap: () => _push(context, FreeModeScreen(patientName: patientName)),
      ),
      _Mode(
        icon: Icons.route_rounded,
        title: 'Trajectory Mode',
        subtitle: 'Move through programmed XYZ points',
        colors: const [Color(0xFF2CC5D2), Color(0xFF138A9E)],
        onTap: () => _push(context, const TrajectoryModeScreen()),
      ),
      _Mode(
        icon: Icons.rotate_90_degrees_ccw_rounded,
        title: 'Ankle Moment',
        subtitle: 'Perform controlled ankle moment motion',
        colors: const [Color(0xFF7C8CF8), Color(0xFF4F5BD5)],
        onTap: () => _push(context, const AnkleMomentScreen()),
      ),
      _Mode(
        icon: Icons.fitness_center_rounded,
        title: 'Strength Test',
        subtitle: 'Perform isometric and motion testing',
        colors: const [Color(0xFFA47CF3), Color(0xFF7448D8)],
        onTap: () => _push(context, const StrengthTestModeScreen()),
      ),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                // =========================================================
                // HERO HEADER WITH CURRENT PATIENT
                // =========================================================
                Container(
                  decoration: const BoxDecoration(
                    gradient: AppColors.heroLight,
                    borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(32),
                    ),
                    border: Border(
                      bottom: BorderSide(color: AppColors.border),
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        right: -80,
                        top: -40,
                        child: Container(
                          width: 260,
                          height: 260,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(colors: [
                              AppColors.sky.withOpacity(0.22),
                              AppColors.sky.withOpacity(0),
                            ]),
                          ),
                        ),
                      ),
                      SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 16, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius:
                                          BorderRadius.circular(AppRadii.pill),
                                      border:
                                          Border.all(color: AppColors.border),
                                      boxShadow: AppShadows.card,
                                    ),
                                    child: Image.asset(
                                      'assets/anthera_logo.png',
                                      height: 28,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  const Text(
                                    'BloomRehab',
                                    style: TextStyle(
                                      color: AppColors.ink,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    onPressed: () {},
                                    style: IconButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      side: const BorderSide(
                                          color: AppColors.border),
                                    ),
                                    icon: const Icon(
                                      Icons.notifications_none_rounded,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 24),
                              Row(
                                children: [
                                  Container(
                                    width: 58,
                                    height: 58,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: const LinearGradient(
                                        colors: [
                                          AppColors.sky,
                                          AppColors.primaryBright,
                                        ],
                                      ),
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 3,
                                      ),
                                      boxShadow: AppShadows.raised,
                                    ),
                                    child: Text(
                                      _initials,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'CURRENT PATIENT',
                                          style: TextStyle(
                                            color: AppColors.primary,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.5,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          patientName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: AppColors.ink,
                                            fontSize: 25,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.6,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: () {
                                      Navigator.of(context).pushReplacement(
                                        MaterialPageRoute(
                                          builder: (_) =>
                                              const PatientsScreen(),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.swap_horiz_rounded,
                                        size: 18),
                                    label: const Text('Change'),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.primary,
                                      backgroundColor: AppColors.primarySoft,
                                      shape: const StadiumBorder(),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 10),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius:
                                      BorderRadius.circular(AppRadii.md),
                                  border: Border.all(color: AppColors.border),
                                  boxShadow: AppShadows.card,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      connected
                                          ? Icons.bluetooth_connected_rounded
                                          : Icons.bluetooth_disabled_rounded,
                                      color: connected
                                          ? AppColors.success
                                          : AppColors.danger,
                                      size: 22,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        connected
                                            ? BleLink.instance.deviceName
                                            : 'No Device Connected',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.ink,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                    StatusPill(
                                      label: connected ? 'Ready' : 'Offline',
                                      color: connected
                                          ? AppColors.success
                                          : AppColors.danger,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SectionLabel('Rehabilitation Modes'),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth > 720
                              ? 3
                              : 2;
                          const gap = 12.0;
                          final width = (constraints.maxWidth -
                                  gap * (columns - 1)) /
                              columns;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: [
                              for (final mode in modes)
                                SizedBox(
                                  width: width,
                                  child: _ModeTile(mode: mode),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 26),
                      const SectionLabel('Data Management'),
                      MenuCard(
                        icon: Icons.delete_outline_rounded,
                        title: 'Clear Data',
                        subtitle: 'Clear saved rehabilitation data',
                        color: AppColors.danger,
                        onTap: () => _push(context, const ClearDataScreen()),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const DeviceStatusBar(),
        ],
      ),
    );
  }
}

class _Mode {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> colors;
  final VoidCallback onTap;

  const _Mode({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.onTap,
  });
}

class _ModeTile extends StatelessWidget {
  final _Mode mode;

  const _ModeTile({required this.mode});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: mode.onTap,
      padding: const EdgeInsets.all(14),
      child: SizedBox(
        height: 132,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: mode.colors,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: mode.colors.last.withOpacity(0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Icon(mode.icon, color: Colors.white, size: 26),
                ),
                const Spacer(),
                Icon(
                  Icons.arrow_outward_rounded,
                  size: 20,
                  color: mode.colors.last,
                ),
              ],
            ),
            const Spacer(),
            Text(
              mode.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              mode.subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                height: 1.3,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
