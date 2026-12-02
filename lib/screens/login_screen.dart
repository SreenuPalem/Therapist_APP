import 'package:flutter/material.dart';

import '../services/therapist_storage.dart';
import 'register_screen.dart';
import 'patients_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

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

  static const Color primaryBlue = AppColors.primary;
  static const Color darkBlue = AppColors.navy;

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
      labelText: label,
      prefixIcon: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Icon(icon, color: AppColors.primary, size: 22),
      ),
      suffixIcon: suffix,
      filled: true,
      fillColor: AppColors.surfaceMuted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        borderSide: const BorderSide(color: primaryBlue, width: 1.6),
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

    return GestureDetector(
        onTap: () {
          setState(() {
            selectedSystem = system;
            error = null;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected ? AppColors.primarySoft : Colors.white,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 1.8 : 1.2,
            ),
            boxShadow: selected ? AppShadows.raised : AppShadows.card,
          ),
          child: Row(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  border: Border.all(color: AppColors.divider),
                ),
                padding: const EdgeInsets.all(3),
                child: Image.asset(
                  image,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.precision_manufacturing_outlined,
                    color: primaryBlue,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pro ? 'Therabot Pro' : 'Therabot Standard',
                      maxLines: 2,
                      style: TextStyle(
                        color: selected ? AppColors.primary : AppColors.ink,
                        fontSize: 13.5,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  key: ValueKey(selected),
                  color: selected ? AppColors.primary : AppColors.faint,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
    );
  }

  Widget _brandPanel({required bool wide}) {
    final image = selectedSystem == 'Therabot Pro'
        ? 'assets/therabot-pro.png'
        : 'assets/therabot-product.png';
    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.heroLight,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: const Color(0xFFD9E8FB)),
      ),
      padding: EdgeInsets.all(wide ? 32 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              boxShadow: AppShadows.card,
            ),
            child: Image.asset('assets/anthera_logo.png', height: 38),
          ),
          const SizedBox(height: 28),
          const Text(
            'Welcome back',
            style: TextStyle(
              color: AppColors.ink,
              fontSize: 34,
              height: 1.05,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.2,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sign in to your rehabilitation workspace and pick up where you left off.',
            style: TextStyle(color: AppColors.muted, fontSize: 15, height: 1.45),
          ),
          const SizedBox(height: 28),
          AspectRatio(
            aspectRatio: 1.5,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withOpacity(0.12),
                    blurRadius: 40,
                    offset: const Offset(0, 18),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(10),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                child: Image.asset(image, key: ValueKey(image), fit: BoxFit.contain),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const Wrap(
            spacing: 16,
            runSpacing: 10,
            children: [
              _TrustBadge(icon: Icons.verified_user_outlined, label: 'Secure local data'),
              _TrustBadge(icon: Icons.bluetooth_connected_rounded, label: 'Bluetooth control'),
              _TrustBadge(icon: Icons.health_and_safety_outlined, label: 'Clinical grade'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _formCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.08),
            blurRadius: 40,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Sign in',
            style: TextStyle(
              color: AppColors.ink,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Choose your Therabot, then enter your details.',
            style: TextStyle(color: AppColors.muted, fontSize: 13.5),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, c) {
              final standard = _productCard(
                title: 'THERABOT STANDARD',
                subtitle: 'For Homes & Rehab Centers',
                image: 'assets/therabot-product.png',
                system: 'Therabot Standard',
                pro: false,
              );
              final pro = _productCard(
                title: 'THERABOT PRO',
                subtitle: 'For Hospitals & Clinics',
                image: 'assets/therabot-pro.png',
                system: 'Therabot Pro',
                pro: true,
              );
              if (c.maxWidth < 440) {
                return Column(
                  children: [standard, const SizedBox(height: 10), pro],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: standard),
                  const SizedBox(width: 10),
                  Expanded(child: pro),
                ],
              );
            },
          ),
          const SizedBox(height: 20),

          // Existing mobile/password authentication remains unchanged.
          TextField(
            controller: mobileCtrl,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(
              label: 'Mobile number',
              icon: Icons.phone_iphone_rounded,
            ),
          ),
          const SizedBox(height: 14),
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
                  obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: AppColors.muted,
                ),
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: error == null
                ? const SizedBox(height: 0)
                : Container(
                    key: ValueKey(error),
                    margin: const EdgeInsets.only(top: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.dangerSoft,
                      borderRadius: BorderRadius.circular(AppRadii.md),
                      border: Border.all(color: AppColors.danger.withOpacity(0.25)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 19),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            error!,
                            style: const TextStyle(
                              color: AppColors.danger,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 20),
          GradientButton(
            label: 'Sign In',
            icon: Icons.arrow_forward_rounded,
            loading: loading,
            onPressed: loading ? null : _login,
            height: 56,
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Expanded(child: Divider(color: AppColors.border)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'New to BloomRehab?',
                  style: TextStyle(
                    color: AppColors.muted,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
              ),
              const Expanded(child: Divider(color: AppColors.border)),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 52,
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
                backgroundColor: Colors.white,
                foregroundColor: primaryBlue,
                side: const BorderSide(color: AppColors.border, width: 1.3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white, AppColors.background, Color(0xFFEAF3FE)],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;
              if (wide) {
                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(28),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1100),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: _brandPanel(wide: true)),
                            const SizedBox(width: 28),
                            Expanded(
                              child: Center(child: _formCard()),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Image.asset('assets/anthera_logo.png', height: 34),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'Welcome back',
                          style: TextStyle(
                            color: AppColors.ink,
                            fontSize: 30,
                            height: 1.05,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Sign in to your rehabilitation workspace',
                          style: TextStyle(color: AppColors.muted, fontSize: 15),
                        ),
                        const SizedBox(height: 22),
                        _formCard(),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TrustBadge extends StatelessWidget {
  final IconData icon;
  final String label;

  const _TrustBadge({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: const BoxDecoration(color: AppColors.mintSoft, shape: BoxShape.circle),
          child: Icon(icon, size: 16, color: AppColors.mint),
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: const TextStyle(color: AppColors.inkSoft, fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
