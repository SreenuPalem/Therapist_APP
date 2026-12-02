import 'package:flutter/material.dart';

import 'navigation/app_navigator.dart';
import 'screens/splash_screen.dart';
import 'services/patient_store.dart';
import 'services/voice_assistant_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load locally saved patients before starting the app.
  await PatientStore.instance.initialize();

  // Initialize the app-scoped voice controller once. Microphone permission is
  // requested only when the user turns Voice Control ON.
  await VoiceAssistantService.instance.initialize();

  runApp(const BloomRehabApp());
}

class BloomRehabApp extends StatelessWidget {
  const BloomRehabApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      title: 'Anthera Dynamics',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const SplashScreen(),
    );
  }
}
