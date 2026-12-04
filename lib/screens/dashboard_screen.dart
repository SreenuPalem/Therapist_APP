import 'package:flutter/material.dart';

import '../services/ble_link.dart';
import '../theme/app_theme.dart';

import 'free_mode_screen.dart';
import 'play_motion_list_screen.dart';
import 'clear_data_screen.dart';
import 'strength_test_mode_screen.dart';
import 'trajectory_mode_screen.dart';
import 'patients_screen.dart';

class DashboardScreen extends StatelessWidget {
  final String patientName;

  const DashboardScreen({
    super.key,
    required this.patientName,
  });

  String get _initials {
    final parts = patientName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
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
        subtitle: 'Record, plan and play saved motions in one session',
        color: AppColors.primary,
        onTap: () => _push(context, const PlayMotionListScreen()),
      ),
      _Mode(
        icon: Icons.accessibility_new_rounded,
        title: 'Free Mode',
        subtitle: 'Patient moves freely, guided by applied force',
        color: const Color(0xFFFFB648),
        onTap: () => _push(context, FreeModeScreen(patientName: patientName)),
      ),
      _Mode(
        icon: Icons.route_rounded,
        title: 'Trajectory',
        subtitle: 'Build paths from points and run them as motions',
        color: const Color(0xFF2CC5D2),
        onTap: () => _push(context, const TrajectoryModeScreen()),
      ),
      _Mode(
        icon: Icons.fitness_center_rounded,
        title: 'Strength Test',
        subtitle: 'Isometric, isokinetic and elastic tests',
        color: const Color(0xFFA47CF3),
        onTap: () => _push(context, const StrengthTestModeScreen()),
      ),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 900;
          final hPad = wide ? 32.0 : 18.0;
          return ListView(
            padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 24),
            children: [
              _TopBar(connected: connected),
              SizedBox(height: wide ? 22 : 16),
              _Hero(wide: wide, patientCard: _patientCard(context)),
              SizedBox(height: wide ? 30 : 22),
              Row(
                children: [
                  const Text(
                    'Rehabilitation modes',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Text('${modes.length}',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
                  ),
                  const Spacer(),
                  _ClearDataLink(onTap: () => _push(context, const ClearDataScreen())),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(builder: (context, g) {
                final columns = g.maxWidth >= 900 ? 4 : 2;
                const gap = 18.0;
                final width = (g.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final mode in modes)
                      SizedBox(width: width, child: _ModeTile(mode: mode, tall: wide)),
                  ],
                );
              }),
            ],
          );
        }),
      ),
    );
  }

  Widget _patientCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.primarySoft),
            child: Text(
              _initials,
              style: const TextStyle(color: AppColors.primary, fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Current patient',
                    style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(
                  patientName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const PatientsScreen()),
              );
            },
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Text('Change'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primary,
              side: const BorderSide(color: AppColors.border),
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final bool connected;
  const _TopBar({required this.connected});

  @override
  Widget build(BuildContext context) {
    final tone = connected ? AppColors.success : AppColors.danger;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.md),
            boxShadow: AppShadows.card,
          ),
          child: Image.asset('assets/anthera_logo.png', height: 26),
        ),
        const SizedBox(width: 12),
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('BloomRehab',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink)),
            Text('Therabot control', style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ],
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            boxShadow: AppShadows.card,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                connected ? Icons.bluetooth_connected_rounded : Icons.bluetooth_disabled_rounded,
                size: 18,
                color: connected ? AppColors.primary : AppColors.faint,
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Text(
                  connected ? BleLink.instance.deviceName : 'No device connected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
              ),
              const SizedBox(width: 10),
              Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: tone)),
              const SizedBox(width: 5),
              Text(
                connected ? 'Ready' : 'Offline',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tone),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  final bool wide;
  final Widget patientCard;
  const _Hero({required this.wide, required this.patientCard});

  @override
  Widget build(BuildContext context) {
    final h = DateTime.now().hour;
    final hello = h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
    const bg = Color(0xFFF1F7FE);
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.85),
            borderRadius: BorderRadius.circular(AppRadii.pill),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_rounded, size: 14, color: AppColors.primary),
              SizedBox(width: 6),
              Text('THERABOT REHAB SESSION',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                      letterSpacing: 1.1)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(hello,
            style: const TextStyle(fontSize: 15, color: AppColors.inkSoft, fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Text(
          'What would you like\nto do today?',
          style: TextStyle(
              fontSize: wide ? 32 : 24,
              height: 1.15,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              letterSpacing: -0.8),
        ),
        const SizedBox(height: 18),
        ConstrainedBox(constraints: const BoxConstraints(maxWidth: 430), child: patientCard),
      ],
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.xl),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [bg, bg],
          ),
        ),
        child: Stack(
          children: [
            if (wide) ...[
              Positioned(
                right: -20,
                top: 0,
                bottom: 0,
                width: 560,
                child: Image.asset('assets/therabot-product.png',
                    fit: BoxFit.cover, alignment: Alignment.center),
              ),
              Positioned(
                right: 300,
                top: 0,
                bottom: 0,
                width: 300,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [bg, bg, Color(0x00F1F7FE)], stops: [0, 0.35, 1]),
                  ),
                ),
              ),
            ],
            Positioned(
              left: -60,
              bottom: -90,
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.primary.withOpacity(0.05),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(wide ? 32 : 20),
              child: Row(children: [Expanded(child: text), if (wide) const SizedBox(width: 520)]),
            ),
          ],
        ),
      ),
    );
  }
}

class _Mode {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _Mode({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });
}

class _ModeTile extends StatelessWidget {
  final _Mode mode;
  final bool tall;

  const _ModeTile({required this.mode, required this.tall});

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadii.lg);
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: radius, boxShadow: AppShadows.card),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: mode.onTap,
            child: SizedBox(
              height: tall ? 204 : 210,
              child: Stack(
                children: [
                  Positioned(
                    right: -40,
                    bottom: -50,
                    child: Container(
                      width: 150,
                      height: 150,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: mode.color.withOpacity(0.07)),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: Container(height: 4, color: mode.color),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: mode.color.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(AppRadii.md),
                          ),
                          child: Icon(mode.icon, color: mode.color, size: 28),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          mode.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                              letterSpacing: -0.3),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          mode.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.muted),
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Text('Open',
                                style: TextStyle(
                                    fontSize: 13.5, fontWeight: FontWeight.w600, color: mode.color)),
                            const SizedBox(width: 4),
                            Icon(Icons.arrow_forward_rounded, size: 17, color: mode.color),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClearDataLink extends StatelessWidget {
  final VoidCallback onTap;
  const _ClearDataLink({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppRadii.sm),
                ),
                child: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.danger),
              ),
              const SizedBox(width: 10),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Clear data',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink)),
                  Text('Remove saved rehabilitation data',
                      style: TextStyle(fontSize: 12, color: AppColors.muted)),
                ],
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, size: 20, color: AppColors.faint),
            ],
          ),
        ),
      ),
    );
  }
}
