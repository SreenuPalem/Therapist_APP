import 'package:flutter/material.dart';

import '../services/therapist_storage.dart';
import 'register_screen.dart';
import 'patients_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final mobileCtrl = TextEditingController();
  final passwordCtrl = TextEditingController();

  String? selectedSystem;
  bool obscure = true;
  bool loading = false;
  String? error;

  static const Color primaryBlue = Color(0xFF0878E8);
  static const Color deepBlue = Color(0xFF0755A8);
  static const Color darkBlue = Color(0xFF09265B);
  static const Color paleBlue = Color(0xFFF1F7FF);

  @override
  void dispose() {
    mobileCtrl.dispose();
    passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();

    if (selectedSystem == null) {
      setState(() {
        error = 'Please select Therabot Standard or Therabot Pro.';
      });
      return;
    }

    final mobile = mobileCtrl.text.trim();
    final password = passwordCtrl.text;

    if (mobile.isEmpty || password.isEmpty) {
      setState(() {
        error = 'Enter your mobile number and password.';
      });
      return;
    }

    setState(() {
      loading = true;
      error = null;
    });

    try {
      final therapist = await TherapistStorage.login(
        mobile: mobile,
        password: password,
      );

      if (!mounted) return;

      if (therapist == null) {
        setState(() {
          loading = false;
          error = 'Mobile number or password is incorrect.';
        });
        return;
      }

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => PatientsScreen(
            therapistName: therapist.name,
            selectedSystem: selectedSystem!,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        error = 'Login failed. Please try again.';
      });
    }
  }

  InputDecoration _inputDecoration({
    required String label,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: label,
      hintStyle: const TextStyle(
        color: Color(0xFF5B6F8C),
        fontSize: 15,
        fontWeight: FontWeight.w500,
      ),
      prefixIcon: Icon(icon, color: const Color(0xFF526987), size: 23),
      suffixIcon: suffix,
      filled: true,
      fillColor: const Color(0xFFF8FBFF),
      contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(32),
        borderSide: const BorderSide(color: Color(0xFFD4E5F8)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(32),
        borderSide: const BorderSide(color: Color(0xFFD4E5F8)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(32),
        borderSide: const BorderSide(color: primaryBlue, width: 1.5),
      ),
    );
  }

  Widget _productCard({
    required String title,
    required String subtitle,
    required String image,
    required String system,
    required bool pro,
  }) {
    final selected = selectedSystem == system;

    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            selectedSystem = system;
            error = null;
          });
        },
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 210,
          padding: const EdgeInsets.fromLTRB(10, 9, 10, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? primaryBlue : const Color(0xFFD6E8FA),
              width: selected ? 2 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: primaryBlue.withOpacity(selected ? 0.15 : 0.07),
                blurRadius: 13,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: Container(
                    width: double.infinity,
                    color: const Color(0xFFF0F7FF),
                    child: Image.asset(
                      image,
                      fit: BoxFit.contain,
                      alignment: Alignment.center,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.precision_manufacturing_outlined,
                        size: 54,
                        color: primaryBlue,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'THERABOT',
                maxLines: 1,
                style: const TextStyle(
                  color: darkBlue,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: pro ? const Color(0xFF0755A8) : primaryBlue,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  pro ? 'PRO' : 'STANDARD',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: darkBlue,
                  fontSize: 11.5,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (selected)
                const Align(
                  alignment: Alignment.bottomRight,
                  child: Icon(Icons.check_circle, color: primaryBlue, size: 17),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: paleBlue,
      body: Stack(
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFFFFFFF),
                    Color(0xFFF1F7FF),
                    Color(0xFFE4F1FF),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 68,
                        child: Image.asset(
                          'assets/anthera_logo.png',
                          fit: BoxFit.contain,
                        ),
                      ),
                      const SizedBox(height: 22),
                      const Text(
                        'Sign In',
                        style: TextStyle(
                          color: darkBlue,
                          fontSize: 31,
                          height: 1.05,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.8,
                        ),
                      ),
                      const SizedBox(height: 7),
                      const Text(
                        'Access your rehabilitation workspace',
                        style: TextStyle(
                          color: Color(0xFF526987),
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 22),

                      // Existing mobile/password authentication remains unchanged.
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 17, 16, 15),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.94),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFFDDEBFA)),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF367FC1).withOpacity(0.13),
                              blurRadius: 19,
                              offset: const Offset(0, 7),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: mobileCtrl,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              decoration: _inputDecoration(
                                label: 'Mobile number',
                                icon: Icons.phone_iphone_rounded,
                              ),
                            ),
                            const SizedBox(height: 13),
                            TextField(
                              controller: passwordCtrl,
                              obscureText: obscure,
                              onSubmitted: (_) => _login(),
                              decoration: _inputDecoration(
                                label: 'Password',
                                icon: Icons.lock_outline_rounded,
                                suffix: IconButton(
                                  onPressed: () {
                                    setState(() => obscure = !obscure);
                                  },
                                  icon: Icon(
                                    obscure
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    color: const Color(0xFF526987),
                                  ),
                                ),
                              ),
                            ),
                            if (error != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(11),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF1F1),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  error!,
                                  style: const TextStyle(
                                    color: Colors.redAccent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 17),
                            SizedBox(
                              height: 53,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFF079BEF), Color(0xFF0755B7)],
                                  ),
                                  borderRadius: BorderRadius.circular(32),
                                  boxShadow: [
                                    BoxShadow(
                                      color: primaryBlue.withOpacity(0.22),
                                      blurRadius: 12,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: ElevatedButton(
                                  onPressed: loading ? null : _login,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                    shadowColor: Colors.transparent,
                                    disabledBackgroundColor: Colors.transparent,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(32),
                                    ),
                                  ),
                                  child: loading
                                      ? const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.3,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Row(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              'Sign In',
                                              style: TextStyle(
                                                fontSize: 17,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                            SizedBox(width: 12),
                                            Icon(Icons.arrow_forward_rounded, size: 25),
                                          ],
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                const Expanded(child: Divider(color: Color(0xFFD6E5F5))),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  child: Text(
                                    'or',
                                    style: TextStyle(
                                      color: Colors.blueGrey.shade700,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const Expanded(child: Divider(color: Color(0xFFD6E5F5))),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 48,
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => const RegisterScreen(),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.person_add_alt_1_rounded),
                                label: const Text('Create New Account'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: primaryBlue,
                                  side: const BorderSide(color: primaryBlue, width: 1.4),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(30),
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 22),
                      Row(
                        children: [
                          const Text(
                            'Choose your Therabot',
                            style: TextStyle(
                              color: darkBlue,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const Spacer(),
                          if (selectedSystem != null)
                            const Icon(Icons.check_circle, color: primaryBlue, size: 18),
                        ],
                      ),
                      const SizedBox(height: 11),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _productCard(
                            title: 'THERABOT STANDARD',
                            subtitle: 'For Homes & Rehab Centers',
                            image: 'assets/therabot-product.png',
                            system: 'Therabot Standard',
                            pro: false,
                          ),
                          const SizedBox(width: 12),
                          _productCard(
                            title: 'THERABOT PRO',
                            subtitle: 'For Hospitals & Clinics',
                            image: 'assets/therabot-pro.png',
                            system: 'Therabot Pro',
                            pro: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
