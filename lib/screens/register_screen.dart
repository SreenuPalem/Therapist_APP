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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(flexibleSpace: const AppBarGradient(), 
        leading: const BackButton(),
        title: const Text('Create Account'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const BrandHero(
            eyebrow: 'Anthera Dynamics',
            title: 'Register as a Therapist',
            subtitle: 'Create your account to manage patients and Therabot sessions.',
            icon: Icons.medical_services_outlined,
          ),

          const SizedBox(height: 24),

          _field(
            nameCtrl,
            'Full Name',
            Icons.person_outline,
          ),

          _field(
            mobileCtrl,
            'Mobile Number',
            Icons.phone_iphone,
            type: TextInputType.phone,
          ),

          _field(
            emailCtrl,
            'Email (Optional)',
            Icons.email_outlined,
            type: TextInputType.emailAddress,
          ),

          _field(
            passwordCtrl,
            'Password',
            Icons.lock_outline,
            obscure: obscure1,
            toggle: () {
              setState(() {
                obscure1 = !obscure1;
              });
            },
          ),

          _field(
            confirmCtrl,
            'Confirm Password',
            Icons.lock_outline,
            obscure: obscure2,
            toggle: () {
              setState(() {
                obscure2 = !obscure2;
              });
            },
          ),

          _field(
            clinicCtrl,
            'Clinic / Hospital Name',
            Icons.local_hospital_outlined,
          ),

          _field(
            licenseCtrl,
            'License / Registration No.',
            Icons.badge_outlined,
          ),

          DropdownButtonFormField<String>(
            value: specialization,
            decoration: const InputDecoration(
              labelText: 'Specialization',
              prefixIcon: Icon(
                Icons.medical_information_outlined,
              ),
            ),
            items: const [
              DropdownMenuItem(
                value: 'Physiotherapy',
                child: Text('Physiotherapy'),
              ),
              DropdownMenuItem(
                value: 'Occupational Therapy',
                child: Text('Occupational Therapy'),
              ),
              DropdownMenuItem(
                value: 'Neuro Rehab',
                child: Text('Neuro Rehab'),
              ),
            ],
            onChanged: loading
                ? null
                : (value) {
                    if (value == null) return;

                    setState(() {
                      specialization = value;
                    });
                  },
          ),

          const SizedBox(height: 24),

          SizedBox(
            height: 54,
            child: ElevatedButton(
              onPressed: loading ? null : _register,
              child: loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Register'),
            ),
          ),

          const SizedBox(height: 16),

          Row(
            mainAxisAlignment:
                MainAxisAlignment.center,
            children: [
              const Text(
                'Already have an account? ',
              ),
              GestureDetector(
                onTap: () =>
                    Navigator.of(context).pop(),
                child: const Text(
                  'Login',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}