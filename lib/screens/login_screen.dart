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
  static const Color deepBlue = AppColors.primary;
  static const Color darkBlue = AppColors.navy;
  static const Color paleBlue = AppColors.background;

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

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            selectedSystem = system;
            error = null;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            gradient: selected ? AppColors.heroGradient : null,
            color: selected ? null : AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(
              color: selected ? Colors.transparent : AppColors.border,
              width: 1.2,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.35),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                  ]
                : AppShadows.card,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 1.25,
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(AppRadii.md),
                      ),
                      padding: const EdgeInsets.all(4),
                      child: Image.asset(
                        image,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.precision_manufacturing_outlined,
                          size: 54,
                          color: primaryBlue,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: AnimatedScale(
                      scale: selected ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Container(
                        decoration: const BoxDecoration(
                          color: AppColors.success,
                          shape: BoxShape.circle,
                        ),
                        padding: const EdgeInsets.all(3),
                        child: const Icon(Icons.check_rounded,
                            color: Colors.white, size: 15),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'THERABOT',
                            maxLines: 1,
                            overflow: TextOverflow.fade,
                            softWrap: false,
                            style: TextStyle(
                              color: selected ? Colors.white : darkBlue,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: selected
                                ? Colors.white.withOpacity(0.18)
                                : (pro
                                    ? AppColors.navy
                                    : AppColors.primarySoft),
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                          child: Text(
                            pro ? 'PRO' : 'STD',
                            style: TextStyle(
                              color: selected || pro
                                  ? Colors.white
                                  : AppColors.primary,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected
                            ? Colors.white.withOpacity(0.78)
                            : AppColors.muted,
                        fontSize: 11.5,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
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
      backgroundColor: AppColors.background,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          children: [
            // ---------------- HERO HEADER ----------------
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius:
                    BorderRadius.vertical(bottom: Radius.circular(36)),
              ),
              child: Stack(
                children: [
                  Positioned(
                    right: -70,
                    top: -50,
                    child: Container(
                      width: 240,
                      height: 240,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(colors: [
                          AppColors.sky.withOpacity(0.35),
                          AppColors.sky.withOpacity(0),
                        ]),
                      ),
                    ),
                  ),
                  SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 70),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: SizedBox(
                            width: double.infinity,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius:
                                        BorderRadius.circular(AppRadii.pill),
                                  ),
                                  child: Image.asset('assets/anthera_logo.png',
                                      height: 32),
                                ),
                                const SizedBox(height: 28),
                                const Text(
                                  'Welcome back',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 32,
                                    height: 1.05,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -1,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Sign in to your rehabilitation workspace',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.75),
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ---------------- FORM CARD ----------------
            Transform.translate(
              offset: const Offset(0, -46),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(AppRadii.xl),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.navy.withOpacity(0.12),
                                blurRadius: 40,
                                offset: const Offset(0, 18),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Text(
                                    'Choose your Therabot',
                                    style: TextStyle(
                                      color: darkBlue,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (selectedSystem != null)
                                    StatusPill(
                                      label: selectedSystem == 'Therabot Pro'
                                          ? 'Pro'
                                          : 'Standard',
                                      color: AppColors.success,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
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
                              const SizedBox(height: 22),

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
                                      obscure
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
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
                                          borderRadius: BorderRadius.circular(
                                              AppRadii.md),
                                          border: Border.all(
                                              color: AppColors.danger
                                                  .withOpacity(0.25)),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                                Icons.error_outline_rounded,
                                                color: AppColors.danger,
                                                size: 19),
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
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            const Expanded(
                                child: Divider(color: AppColors.border)),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              child: Text(
                                'New to BloomRehab?',
                                style: TextStyle(
                                  color: AppColors.muted,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const Expanded(
                                child: Divider(color: AppColors.border)),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 54,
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
                              side: const BorderSide(
                                  color: AppColors.border, width: 1.3),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppRadii.md),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
