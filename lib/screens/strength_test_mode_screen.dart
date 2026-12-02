import 'package:flutter/material.dart';

import '../widgets/app_ui.dart';
import '../widgets/menu_card.dart';
import 'isometric_test_screen.dart';
import 'isokinetic_test_screen.dart';
import 'elastic_test_screen.dart';

class StrengthTestModeScreen extends StatelessWidget {
  const StrengthTestModeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(flexibleSpace: const AppBarGradient(), title: const Text('Strength Test')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const BrandHero(
            eyebrow: 'Strength Test',
            title: 'Measure patient strength',
            subtitle: 'Choose a test mode to begin. Live force is charted in real time.',
            icon: Icons.fitness_center_rounded,
          ),
          const SizedBox(height: 26),
          const SectionLabel('Choose a test mode'),
          MenuCard(
            icon: Icons.fitness_center,
            title: 'Isometric',
            subtitle: 'Motors stay static — measure force at a fixed position',
            color: Colors.deepPurple,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const IsometricTestScreen()),
            ),
          ),
          const SizedBox(height: 14),
          MenuCard(
            icon: Icons.speed,
            title: 'Isokinetic',
            subtitle: 'Constant-speed resistance testing',
            color: Colors.teal,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const IsokineticTestScreen()),
            ),
          ),
          const SizedBox(height: 14),
          MenuCard(
            icon: Icons.timeline,
            title: 'Elastic',
            subtitle: 'Motors stay static — force plotted as X / Y / Z',
            color: Colors.indigo,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ElasticTestScreen()),
            ),
          ),
        ],
      ),
    );
  }
}