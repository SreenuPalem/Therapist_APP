import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../services/ble_link.dart';
import '../services/patient_store.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import 'bluetooth_screen.dart';
import 'clear_data_screen.dart';
import 'login_screen.dart';
import 'patients_screen.dart';

enum _Section { home, patients, analytics }

/// The main screen after sign-in. A side menu (Home, Patients, Analytics,
/// Device, Settings) stays on the left and the content changes in place, so
/// Patient Management and Analytics never open as separate screens.
class HomeScreen extends StatefulWidget {
  final String therapistName;
  final String selectedSystem;

  const HomeScreen({
    super.key,
    this.therapistName = 'Therapist',
    this.selectedSystem = 'Therabot',
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  _Section _section = _Section.home;

  /// The patient shown in Patients and Analytics, kept when switching.
  String? _patientId;

  /// Changes each time a section is opened, so its data is read again.
  int _visit = 0;

  void _go(_Section s, {String? patientId}) {
    setState(() {
      _section = s;
      if (patientId != null) _patientId = patientId;
      _visit++;
    });
  }

  void _openDevice() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          BluetoothScreen(therapistName: widget.therapistName, selectedSystem: widget.selectedSystem),
    ));
  }

  void _openSettings() => showTherabotSettings(context, widget.therapistName, widget.selectedSystem);

  void _signOut() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget content = switch (_section) {
      _Section.home => _HomeContent(
          therapistName: widget.therapistName,
          selectedSystem: widget.selectedSystem,
          onOpen: (view, {patientId}) => _go(
            view == PatientsView.analytics ? _Section.analytics : _Section.patients,
            patientId: patientId,
          ),
          onDevice: _openDevice,
          onSettings: _openSettings,
        ),
      _Section.patients || _Section.analytics => PatientsScreen(
          key: ValueKey('$_section-$_visit'),
          therapistName: widget.therapistName,
          selectedSystem: widget.selectedSystem,
          view: _section == _Section.analytics ? PatientsView.analytics : PatientsView.management,
          initialPatientId: _patientId,
          embedded: true,
          onPatientChanged: (id) => _patientId = id,
          onOpenAnalytics: (id) => _go(_Section.analytics, patientId: id),
        ),
    };
    return PopScope(
      // The Android back button returns to Home first.
      canPop: _section == _Section.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(_Section.home);
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SideMenu(
              section: _section,
              onSelect: (s) => _go(s),
              onDevice: _openDevice,
              onSettings: _openSettings,
              onSignOut: _signOut,
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(key: ValueKey(_section), child: content),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the settings dialog; Clear data opens its own page.
void showTherabotSettings(BuildContext context, String therapistName, String system) {
  showDialog<void>(
    context: context,
    builder: (ctx) => TherabotSettingsDialog(
      therapistName: therapistName,
      system: system,
      onClearData: () {
        Navigator.pop(ctx);
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ClearDataScreen()));
      },
    ),
  );
}

/// Slim side menu that stays on screen while the content changes.
class _SideMenu extends StatelessWidget {
  final _Section section;
  final ValueChanged<_Section> onSelect;
  final VoidCallback onDevice;
  final VoidCallback onSettings;
  final VoidCallback onSignOut;

  const _SideMenu({
    required this.section,
    required this.onSelect,
    required this.onDevice,
    required this.onSettings,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 92,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: Color(0xFFE6EDF5))),
      ),
      child: SafeArea(
        right: false,
        child: LayoutBuilder(builder: (context, c) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 18),
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 22),
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF3B9BF5), Color(0xFF14B8A6)],
                        ),
                      ),
                      child: const Text('T',
                          style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(height: 22),
                    _item(
                        Icons.home_rounded, 'Home', section == _Section.home, () => onSelect(_Section.home)),
                    _item(Icons.groups_rounded, 'Patients', section == _Section.patients,
                        () => onSelect(_Section.patients)),
                    _item(Icons.insights_rounded, 'Analytics', section == _Section.analytics,
                        () => onSelect(_Section.analytics)),
                    _item(Icons.bluetooth_searching_rounded, 'Device', false, onDevice),
                    _item(Icons.settings_outlined, 'Settings', false, onSettings),
                    const Spacer(),
                    _item(Icons.logout_rounded, 'Sign out', false, onSignOut),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _item(IconData icon, String label, bool active, VoidCallback onTap) {
    final color = active ? AppColors.primary : AppColors.muted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Material(
        color: active ? AppColors.primarySoft : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 26),
                const SizedBox(height: 4),
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: color)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

typedef _OpenPatients = void Function(PatientsView view, {String? patientId});

/// Home content: greeting, Start Therapy, shortcuts and recent patients.
class _HomeContent extends StatelessWidget {
  final String therapistName;
  final String selectedSystem;
  final _OpenPatients onOpen;
  final VoidCallback onDevice;
  final VoidCallback onSettings;

  const _HomeContent({
    required this.therapistName,
    required this.selectedSystem,
    required this.onOpen,
    required this.onDevice,
    required this.onSettings,
  });

  void _open(BuildContext context, PatientsView view, {String? patientId}) =>
      onOpen(view, patientId: patientId);

  void _settings(BuildContext context) => onSettings();

  @override
  Widget build(BuildContext context) {
    final h = DateTime.now().hour;
    final hello = h < 12 ? 'Good morning' : (h < 17 ? 'Good afternoon' : 'Good evening');
    final connected = BleLink.instance.isConnected;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 900 * _textGrow(context);
          final pad = wide ? 32.0 : 18.0;
          return ListView(
            padding: EdgeInsets.fromLTRB(pad, 18, pad, 24),
            children: [
              Row(
                children: [
                  const TherabotBrand(),
                  const Spacer(),
                  _Pill(
                    icon: connected ? Icons.bluetooth_connected_rounded : Icons.bluetooth_disabled_rounded,
                    text: connected ? 'Device connected' : 'No device',
                    color: connected ? AppColors.success : AppColors.muted,
                  ),
                  const SizedBox(width: 10),
                  _RoundButton(icon: Icons.settings_outlined, onTap: () => _settings(context)),
                ],
              ),
              SizedBox(height: wide ? 22 : 16),
              _hero(context, hello, wide),
              SizedBox(height: wide ? 24 : 18),
              _cards(context, wide),
              const SizedBox(height: 24),
              _recent(context),
            ],
          );
        }),
      ),
    );
  }

  /// Grows the fixed-height wide layout with the device's font size setting,
  /// so larger system text never overflows the cards.
  static double _textGrow(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0).toDouble();

  Widget _hero(BuildContext context, String hello, bool wide) {
    const bg = Color(0xFFF1F7FE);
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.xl),
      child: Container(
        color: bg,
        height: wide ? 210 * _textGrow(context) : null,
        child: Stack(
          children: [
            if (wide) ...[
              Positioned(
                right: -20,
                top: 0,
                bottom: 0,
                width: 520,
                child: Image.asset('assets/therabot-product.png', fit: BoxFit.cover),
              ),
              const Positioned(
                right: 280,
                top: 0,
                bottom: 0,
                width: 280,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [bg, bg, Color(0x00F1F7FE)], stops: [0, 0.35, 1]),
                  ),
                ),
              ),
            ],
            Padding(
              padding: EdgeInsets.all(wide ? 32 : 20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$hello, $therapistName',
                      style: const TextStyle(
                          fontSize: 15, color: AppColors.inkSoft, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 6),
                  Text('Ready to make\nprogress today?',
                      style: TextStyle(
                          fontSize: wide ? 34 : 26,
                          height: 1.12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                          letterSpacing: -0.8)),
                  const SizedBox(height: 10),
                  Text(DateFormat('EEEE, d MMMM yyyy').format(DateTime.now()),
                      style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cards(BuildContext context, bool wide) {
    final start = _BigCard(
      icon: Icons.play_arrow_rounded,
      title: 'Start Therapy',
      subtitle: 'Select a patient and begin a session',
      filled: true,
      onTap: () => _open(context, PatientsView.management),
    );
    final small = [
      _BigCard(
        icon: Icons.groups_rounded,
        title: 'Patient Management',
        subtitle: 'View, add or edit patients and notes',
        color: AppColors.primary,
        onTap: () => _open(context, PatientsView.management),
      ),
      _BigCard(
        icon: Icons.insights_rounded,
        title: 'Analytics & Reports',
        subtitle: 'Progress, assessments, history and export',
        color: const Color(0xFF7C5CDB),
        onTap: () => _open(context, PatientsView.analytics),
      ),
      _BigCard(
        icon: Icons.bluetooth_searching_rounded,
        title: 'Device Setup',
        subtitle: 'Connect and check the Therabot',
        color: AppColors.mint,
        onTap: onDevice,
      ),
      _BigCard(
        icon: Icons.settings_outlined,
        title: 'Settings',
        subtitle: 'Account, system and data',
        color: const Color(0xFFF08A24),
        onTap: () => _settings(context),
      ),
    ];
    if (!wide) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        start,
        const SizedBox(height: 14),
        for (final c in small) ...[c, const SizedBox(height: 14)],
      ]);
    }
    return SizedBox(
      height: 290 * _textGrow(context),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 4, child: start),
          const SizedBox(width: 18),
          Expanded(
            flex: 7,
            child: Column(
              children: [
                Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: small[0]),
                    const SizedBox(width: 18),
                    Expanded(child: small[1]),
                  ]),
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: small[2]),
                    const SizedBox(width: 18),
                    Expanded(child: small[3]),
                  ]),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _recent(BuildContext context) {
    return ValueListenableBuilder<List<Patient>>(
      valueListenable: PatientStore.instance.patients,
      builder: (context, all, _) {
        if (all.isEmpty) return const SizedBox.shrink();
        final sorted = [...all]..sort((a, b) {
            final x = a.lastSessionAt ?? a.createdAt ?? DateTime(2000);
            final y = b.lastSessionAt ?? b.createdAt ?? DateTime(2000);
            return y.compareTo(x);
          });
        final list = sorted.take(4).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('Recent patients',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink)),
                const Spacer(),
                TextButton(
                  onPressed: () => _open(context, PatientsView.management),
                  child: Text('View all ${all.length}'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(builder: (context, c) {
              final cols = c.maxWidth >= 900 ? 4 : 2;
              const gap = 14.0;
              final w = (c.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final p in list)
                    SizedBox(
                      width: w,
                      child: _RecentPatient(
                        patient: p,
                        onTap: () => _open(context, PatientsView.management, patientId: p.id),
                      ),
                    ),
                ],
              );
            }),
          ],
        );
      },
    );
  }
}

class _BigCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool filled;
  final VoidCallback onTap;

  const _BigCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.color = AppColors.primary,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadii.xl);
    final fg = filled ? Colors.white : AppColors.ink;
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: filled ? null : Colors.white,
        gradient: filled
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF3B9BF5), Color(0xFF1E6FD9)],
              )
            : null,
        boxShadow: filled ? AppShadows.raised : AppShadows.card,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Stack(
              children: [
                Positioned(
                  right: -40,
                  bottom: -50,
                  child: Container(
                    width: filled ? 220 : 130,
                    height: filled ? 220 : 130,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (filled ? Colors.white : color).withOpacity(filled ? 0.10 : 0.07),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(filled ? 26 : 20),
                  child: filled
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.2),
                                borderRadius: BorderRadius.circular(AppRadii.lg),
                              ),
                              child: Icon(icon, color: Colors.white, size: 38),
                            ),
                            const SizedBox(height: 22),
                            Text(title,
                                style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    color: fg,
                                    letterSpacing: -0.5)),
                            const SizedBox(height: 6),
                            Text(subtitle,
                                style: TextStyle(fontSize: 14.5, color: Colors.white.withOpacity(0.88))),
                            const SizedBox(height: 18),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(AppRadii.pill),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Choose patient',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.primary,
                                          fontSize: 14)),
                                  SizedBox(width: 6),
                                  Icon(Icons.arrow_forward_rounded, size: 18, color: AppColors.primary),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(AppRadii.md),
                              ),
                              child: Icon(icon, color: color, size: 28),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(title,
                                      style: const TextStyle(
                                          fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink)),
                                  const SizedBox(height: 4),
                                  Text(subtitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontSize: 13, color: AppColors.muted, height: 1.35)),
                                ],
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded, color: color),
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
}

class _RecentPatient extends StatelessWidget {
  final Patient patient;
  final VoidCallback onTap;
  const _RecentPatient({required this.patient, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final parts = patient.name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final initials = parts.isEmpty
        ? '?'
        : (parts.length == 1 ? parts.first[0] : '${parts.first[0]}${parts.last[0]}').toUpperCase();
    final last = patient.lastSessionAt;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        child: Ink(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            boxShadow: AppShadows.card,
          ),
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.primarySoft),
                child: Text(initials,
                    style:
                        const TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary, fontSize: 14)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(patient.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 14.5, color: AppColors.ink)),
                    Text(
                      [
                        patient.code,
                        if (last != null) DateFormat('d MMM').format(last),
                      ].join('  ·  '),
                      style: const TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              if (patient.favourite) const Icon(Icons.star_rounded, color: Color(0xFFF5A524), size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color color;
  const _Pill({required this.icon, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _RoundButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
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
    );
  }
}
