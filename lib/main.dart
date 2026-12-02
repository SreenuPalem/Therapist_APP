import 'package:flutter/material.dart';

import 'navigation/app_navigator.dart';
import 'screens/splash_screen.dart';
import 'services/patient_store.dart';
import 'services/voice_assistant_service.dart';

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
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF0878E8),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF1F7FF),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 0,
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0878E8),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      home: const SplashScreen(),
    );
  }
}
