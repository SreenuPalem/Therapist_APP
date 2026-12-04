import 'package:flutter/material.dart';

import '../services/therapist_storage.dart';
import '../theme/app_theme.dart';
import '../widgets/app_ui.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() =>
      _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final nameCtrl = TextEditingController();
  final mobileCtrl = TextEditingController();
  final emailCtrl = TextEditingController();
  final passwordCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();
  final clinicCtrl = TextEditingController();
  final licenseCtrl = TextEditingController();

  String specialization = 'Physiotherapy';

  bool obscure1 = true;
  bool obscure2 = true;
  bool loading = false;

  @override
  void dispose() {
    nameCtrl.dispose();
    mobileCtrl.dispose();
    emailCtrl.dispose();
    passwordCtrl.dispose();
    confirmCtrl.dispose();
    clinicCtrl.dispose();
    licenseCtrl.dispose();

    super.dispose();
  }

  Future<void> _register() async {
    FocusScope.of(context).unfocus();

    if (nameCtrl.text.trim().isEmpty ||
        mobileCtrl.text.trim().isEmpty ||
        passwordCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please fill in the required fields.',
          ),
        ),
      );
      return;
    }

    if (passwordCtrl.text != confirmCtrl.text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Passwords do not match.',
          ),
        ),
      );
      return;
    }

    setState(() {
      loading = true;
    });

    try {
      final account = TherapistAccount(
        name: nameCtrl.text.trim(),
        mobile: mobileCtrl.text.trim(),
        email: emailCtrl.text.trim(),
        password: passwordCtrl.text,
        clinic: clinicCtrl.text.trim(),
        license: licenseCtrl.text.trim(),
        specialization: specialization,
      );

      final registered =
          await TherapistStorage.register(account);

      if (!mounted) return;

      if (!registered) {
        setState(() {
          loading = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'An account already exists with this mobile number.',
            ),
          ),
        );

        return;
      }

      setState(() {
        loading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Registration successful. Please login.',
          ),
        ),
      );

      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not register: $e',
          ),
        ),
      );
    }
  }

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    bool obscure = false,
    VoidCallback? toggle,
    TextInputType? type,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: type,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
          suffixIcon: toggle == null
              ? null
              : IconButton(
                  icon: Icon(
                    obscure
                        ? Icons.visibility_off
                        : Icons.visibility,
                  ),
                  onPressed: toggle,
                ),
        ),
      ),
    );
  }

  Widget _specialization() {
    return DropdownButtonFormField<String>(
      value: specialization,
      decoration: const InputDecoration(
        labelText: 'Specialization',
        prefixIcon: Icon(Icons.medical_information_outlined),
      ),
      items: const [
        DropdownMenuItem(value: 'Physiotherapy', child: Text('Physiotherapy')),
        DropdownMenuItem(value: 'Occupational Therapy', child: Text('Occupational Therapy')),
        DropdownMenuItem(value: 'Neuro Rehab', child: Text('Neuro Rehab')),
      ],
      onChanged: loading
          ? null
          : (value) {
              if (value == null) return;
              setState(() => specialization = value);
            },
    );
  }

  Widget _pair(Widget a, Widget b, bool wide) {
    if (!wide) return Column(children: [a, b]);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(child: a), const SizedBox(width: 14), Expanded(child: b)],
    );
  }

  Widget _form(bool wide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Create your account',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: AppColors.ink, letterSpacing: -0.6)),
        const SizedBox(height: 6),
        const Text('Register as a therapist to manage patients and Therabot sessions.',
            style: TextStyle(fontSize: 14.5, color: AppColors.muted)),
        const SizedBox(height: 26),
        const _GroupLabel('About you'),
        _field(nameCtrl, 'Full Name', Icons.person_outline),
        _pair(
          _field(mobileCtrl, 'Mobile Number', Icons.phone_iphone, type: TextInputType.phone),
          _field(emailCtrl, 'Email (Optional)', Icons.email_outlined, type: TextInputType.emailAddress),
          wide,
        ),
        _pair(
          _field(passwordCtrl, 'Password', Icons.lock_outline,
              obscure: obscure1, toggle: () => setState(() => obscure1 = !obscure1)),
          _field(confirmCtrl, 'Confirm Password', Icons.lock_outline,
              obscure: obscure2, toggle: () => setState(() => obscure2 = !obscure2)),
          wide,
        ),
        const SizedBox(height: 8),
        const _GroupLabel('Practice'),
        _pair(
          _field(clinicCtrl, 'Clinic / Hospital Name', Icons.local_hospital_outlined),
          _field(licenseCtrl, 'License / Registration No.', Icons.badge_outlined),
          wide,
        ),
        _specialization(),
        const SizedBox(height: 26),
        SizedBox(
          height: 54,
          child: ElevatedButton(
            onPressed: loading ? null : _register,
            child: loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Text('Create Account'),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Already have an account? ', style: TextStyle(color: AppColors.muted)),
            GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: const Text('Sign in',
                  style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _brandPanel() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.xl),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset('assets/therabot-pro.png', fit: BoxFit.cover, alignment: const Alignment(0.2, -0.2)),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0xF2FFFFFF)],
                stops: [0, 0.5, 1],
              ),
            ),
          ),
          const Positioned(left: 24, top: 24, child: TherabotBrand(logoHeight: 26, onImage: true)),
          const Positioned(
            left: 28,
            right: 28,
            bottom: 28,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Join the Therabot care team',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.ink, letterSpacing: -0.5)),
                SizedBox(height: 6),
                Text('Robotic rehabilitation by Anthera Dynamics. Guide, record and measure every session.',
                    style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.inkSoft)),
              ],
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
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 900;
          final back = Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              style: IconButton.styleFrom(backgroundColor: Colors.white),
              icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
            ),
          );
          if (!wide) {
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Row(children: [back, const Spacer(), const TherabotBrand(logoHeight: 24)]),
                const SizedBox(height: 20),
                _form(false),
              ],
            );
          }
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Expanded(flex: 5, child: _brandPanel()),
                const SizedBox(width: 36),
                Expanded(
                  flex: 6,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(0, 4, 20, 20),
                    children: [
                      back,
                      const SizedBox(height: 18),
                      _form(true),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(text.toUpperCase(),
          style: const TextStyle(
              fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.primary, letterSpacing: 1.2)),
    );
  }
}
