import 'package:flutter/material.dart';

import '../services/ble_link.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';
import 'elastic_test_screen.dart';
import 'isokinetic_test_screen.dart';
import 'isometric_test_screen.dart';

enum _StrengthTest { isometric, isokinetic, elastic }

/// Strength Test on one page: pick the test type at the top and the test
/// runs right below it, without opening another page.
///
/// Only the selected test is built, so switching type disposes the previous
/// one, which stops it on the device exactly as leaving its page used to.
class StrengthTestModeScreen extends StatefulWidget {
  /// 'isometric', 'isokinetic' or 'elastic' to open that test directly.
  final String? initialTest;

  const StrengthTestModeScreen({super.key, this.initialTest});

  @override
  State<StrengthTestModeScreen> createState() => _StrengthTestModeScreenState();
}

class _StrengthTestModeScreenState extends State<StrengthTestModeScreen> {
  late _StrengthTest? _selected = switch (widget.initialTest) {
    'isometric' => _StrengthTest.isometric,
    'isokinetic' => _StrengthTest.isokinetic,
    'elastic' => _StrengthTest.elastic,
    _ => null,
  };

  static const _info = {
    _StrengthTest.isometric: (
      'Isometric',
      'Motors stay still, force measured at a fixed position',
      Icons.fitness_center_rounded,
      Color(0xFF7C5CDB),
    ),
    _StrengthTest.isokinetic: (
      'Isokinetic',
      'Constant-speed resistance along recorded motions',
      Icons.speed_rounded,
      AppColors.mint,
    ),
    _StrengthTest.elastic: (
      'Elastic',
      'Motors stay still, force plotted as X / Y / Z',
      Icons.timeline_rounded,
      AppColors.primary,
    ),
  };

  Widget _typeCard(_StrengthTest t, {required bool compact}) {
    final (title, subtitle, icon, color) = _info[t]!;
    final selected = _selected == t;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        onTap: selected ? null : () => setState(() => _selected = t),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.all(compact ? 10 : 14),
          decoration: BoxDecoration(
            color: selected ? color.withOpacity(0.08) : Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(color: selected ? color : AppColors.border, width: selected ? 1.6 : 1),
            boxShadow: selected ? AppShadows.raised : AppShadows.card,
          ),
          child: Row(
            children: [
              Container(
                width: compact ? 36 : 46,
                height: compact ? 36 : 46,
                decoration: BoxDecoration(
                  color: selected ? color : color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: Icon(icon, color: selected ? Colors.white : color, size: compact ? 20 : 24),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.ink)),
                    if (!compact)
                      Text(subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.3)),
                  ],
                ),
              ),
              if (selected) Icon(Icons.check_circle_rounded, color: color, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    switch (_selected) {
      case _StrengthTest.isometric:
        return const IsometricTestScreen(key: ValueKey('iso'), embedded: true);
      case _StrengthTest.isokinetic:
        return const IsokineticTestScreen(key: ValueKey('isok'), embedded: true);
      case _StrengthTest.elastic:
        return const ElasticTestScreen(key: ValueKey('ela'), embedded: true);
      case null:
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconBadge(icon: Icons.fitness_center_rounded, size: 72),
                SizedBox(height: 16),
                Text('Choose a test above to begin',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: AppColors.ink)),
                SizedBox(height: 6),
                Text('The test opens right here. Live force is charted in real time.',
                    textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
              ],
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = BleLink.instance.isConnected;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        flexibleSpace: const AppBarGradient(),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Strength Test', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink)),
            Text('Pick a test and run it on this page',
                style: TextStyle(fontSize: 11.5, color: AppColors.muted, fontWeight: FontWeight.normal)),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: StatusPill(
                label: connected ? 'Connected' : 'Disconnected',
                color: connected ? AppColors.success : AppColors.danger,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          LayoutBuilder(builder: (context, c) {
            final compact = c.maxWidth < 700;
            return Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
              child: Row(
                children: [
                  _typeCard(_StrengthTest.isometric, compact: compact),
                  const SizedBox(width: 10),
                  _typeCard(_StrengthTest.isokinetic, compact: compact),
                  const SizedBox(width: 10),
                  _typeCard(_StrengthTest.elastic, compact: compact),
                ],
              ),
            );
          }),
          Expanded(child: _body()),
        ],
      ),
    );
  }
}
