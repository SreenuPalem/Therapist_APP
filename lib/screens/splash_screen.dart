
import 'package:flutter/material.dart';
import 'login_screen.dart';
import '../theme/app_theme.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  static const Color navy = AppColors.navy;
  static const Color blue = AppColors.primary;

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Background gradient
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white,
                    AppColors.background,
                    AppColors.primarySoft,
                  ],
                ),
              ),
            ),
          ),

          // Blue wave footer
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: screenHeight * 0.22,
            child: const IgnorePointer(
              child: CustomPaint(
                painter: _WavePainter(),
                child: SizedBox.expand(),
              ),
            ),
          ),

          // Main content
          SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 35),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),

                  // ANTHERA DYNAMICS LOGO
                  SizedBox(
                    height: 76,
                    width: double.infinity,
                    child: Image.asset(
                      'assets/anthera_logo.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, error, stackTrace) {
                        return const Center(
                          child: Text(
                            'ANTHERA DYNAMICS',
                            style: TextStyle(
                              color: navy,
                              fontSize: 23,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 25),

                  // HEADING
                  const Text(
                    'Robotic Rehabilitation',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: navy,
                      fontSize: 27,
                      height: 1.12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.7,
                    ),
                  ),

                  const SizedBox(height: 2),

                  const Text(
                    'Solutions',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: blue,
                      fontSize: 31,
                      height: 1.12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),

                  Container(
                    margin: const EdgeInsets.only(top: 7),
                    width: 118,
                    height: 4,
                    decoration: BoxDecoration(
                      color: blue,
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),

                  const SizedBox(height: 18),

                  const Text(
                    'Therapy   •   Recovery   •   Independence',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: navy,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),

                  const SizedBox(height: 25),

                  // STANDARD AND PRO PRODUCT IMAGES
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Expanded(
                        child: _SplashProductCard(
                          variant: 'STANDARD',
                          subtitle: 'For Homes & Rehab Centers',
                          imagePath: 'assets/therabot-product.png',
                          isPro: false,
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: _SplashProductCard(
                          variant: 'PRO',
                          subtitle: 'For Hospitals & Clinics',
                          imagePath: 'assets/therabot-pro.png',
                          isPro: true,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 17),

                  // STANDARD INFORMATION CARD
                  const _ProductBenefitsCard(
                    isPro: false,
                    title: 'THERABOT',
                    variant: 'STANDARD',
                    audience: 'For Homes & Rehab Centers',
                    icon: Icons.home_outlined,
                    benefits: [
                      _BenefitData(
                        Icons.eco_outlined,
                        'Compact',
                      ),
                      _BenefitData(
                        Icons.savings_outlined,
                        'Cost-Effective',
                      ),
                      _BenefitData(
                        Icons.verified_user_outlined,
                        'Essential Therapy',
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),

                  // PRO INFORMATION CARD
                  const _ProductBenefitsCard(
                    isPro: true,
                    title: 'THERABOT',
                    variant: 'PRO',
                    audience: 'For Hospitals & Clinics',
                    icon: Icons.local_hospital_outlined,
                    benefits: [
                      _BenefitData(
                        Icons.medical_services_outlined,
                        'Clinical Use',
                      ),
                      _BenefitData(
                        Icons.tune_outlined,
                        'Advanced Setup',
                      ),
                      _BenefitData(
                        Icons.health_and_safety_outlined,
                        'Professional Therapy',
                      ),
                    ],
                  ),

                  const SizedBox(height: 22),

                  // PAGE INDICATORS AND NEXT BUTTON
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 11,
                        height: 11,
                        decoration: const BoxDecoration(
                          color: blue,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Container(
                        width: 11,
                        height: 11,
                        decoration: const BoxDecoration(
                          color: Color(0xFFB9D8F8),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 42),

                      Material(
                        color: blue,
                        shape: const CircleBorder(),
                        elevation: 7,
                        shadowColor: blue.withValues(alpha: 0.28),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const LoginScreen(),
                              ),
                            );
                          },
                          child: const SizedBox(
                            width: 62,
                            height: 62,
                            child: Icon(
                              Icons.arrow_forward_rounded,
                              color: Colors.white,
                              size: 31,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 22),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ======================================================
// PRODUCT IMAGE CARD
// ======================================================

class _SplashProductCard extends StatelessWidget {
  final String variant;
  final String subtitle;
  final String imagePath;
  final bool isPro;

  const _SplashProductCard({
    required this.variant,
    required this.subtitle,
    required this.imagePath,
    required this.isPro,
  });

  @override
  Widget build(BuildContext context) {
    const navy = AppColors.navy;
    const blue = AppColors.primary;

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 10, 9, 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: blue.withValues(alpha: 0.12),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 145,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: Container(
                color: const Color(0xFFF4F9FF),
                padding: const EdgeInsets.all(3),
                child: Image.asset(
                  imagePath,
                  fit: BoxFit.contain,
                  alignment: Alignment.center,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, error, stackTrace) {
                    return const Center(
                      child: Icon(
                        Icons.precision_manufacturing_outlined,
                        size: 48,
                        color: blue,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),

          const SizedBox(height: 10),

          const Text(
            'THERABOT',
            maxLines: 1,
            style: TextStyle(
              color: navy,
              fontSize: 14,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.2,
            ),
          ),

          const SizedBox(height: 6),

          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 11,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isPro
                    ? const [
                        Color(0xFF06458E),
                        AppColors.primary,
                      ]
                    : const [
                        AppColors.primaryBright,
                        AppColors.primary,
                      ],
              ),
              borderRadius: BorderRadius.circular(25),
            ),
            child: Text(
              variant,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.4,
              ),
            ),
          ),

          const SizedBox(height: 7),

          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: navy,
              fontSize: 11,
              height: 1.25,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

// ======================================================
// PRODUCT BENEFITS CARD - STANDARD AND PRO
// ======================================================

class _ProductBenefitsCard extends StatelessWidget {
  final bool isPro;
  final String title;
  final String variant;
  final String audience;
  final IconData icon;
  final List<_BenefitData> benefits;

  const _ProductBenefitsCard({
    required this.isPro,
    required this.title,
    required this.variant,
    required this.audience,
    required this.icon,
    required this.benefits,
  });

  @override
  Widget build(BuildContext context) {
    const navy = AppColors.navy;
    const blue = AppColors.primary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 15, 12, 15),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFFDCEBFA),
        ),
        boxShadow: [
          BoxShadow(
            color: blue.withValues(alpha: 0.12),
            blurRadius: 17,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: isPro
                      ? const Color(0xFFE4EEFF)
                      : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  icon,
                  color: navy,
                  size: 37,
                ),
              ),

              const SizedBox(width: 13),

              Container(
                width: 1.5,
                height: 54,
                color: const Color(0xFFB8D9FA),
              ),

              const SizedBox(width: 13),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: navy,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                        _ProductPill(isPro: isPro),
                      ],
                    ),

                    const SizedBox(height: 5),

                    Text(
                      audience,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: _Benefit(
                  icon: benefits[0].icon,
                  label: benefits[0].label,
                ),
              ),
              const _BenefitDivider(),
              Expanded(
                child: _Benefit(
                  icon: benefits[1].icon,
                  label: benefits[1].label,
                ),
              ),
              const _BenefitDivider(),
              Expanded(
                child: _Benefit(
                  icon: benefits[2].icon,
                  label: benefits[2].label,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ======================================================
// BENEFIT DATA
// ======================================================

class _BenefitData {
  final IconData icon;
  final String label;

  const _BenefitData(this.icon, this.label);
}

// ======================================================
// PRODUCT PILL
// ======================================================

class _ProductPill extends StatelessWidget {
  final bool isPro;

  const _ProductPill({required this.isPro});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 9,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isPro
              ? const [
                  Color(0xFF06458E),
                  AppColors.primary,
                ]
              : const [
                  AppColors.primaryBright,
                  AppColors.primary,
                ],
        ),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        isPro ? 'PRO' : 'STANDARD',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

// ======================================================
// BENEFIT ITEM
// ======================================================

class _Benefit extends StatelessWidget {
  final IconData icon;
  final String label;

  const _Benefit({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          color: const Color(0xFF0782EE),
          size: 27,
        ),
        const SizedBox(height: 5),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 10.5,
            height: 1.15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

// ======================================================
// BENEFIT DIVIDER
// ======================================================

class _BenefitDivider extends StatelessWidget {
  const _BenefitDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 42,
      color: const Color(0xFFD2E5F8),
    );
  }
}

// ======================================================
// WAVE PAINTER
// ======================================================

class _WavePainter extends CustomPainter {
  const _WavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final wave1 = Path()
      ..moveTo(0, size.height * 0.28)
      ..cubicTo(
        size.width * 0.24,
        size.height * 0.08,
        size.width * 0.55,
        size.height * 0.55,
        size.width,
        size.height * 0.20,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final wave2 = Path()
      ..moveTo(0, size.height * 0.53)
      ..cubicTo(
        size.width * 0.28,
        size.height * 0.24,
        size.width * 0.68,
        size.height * 0.83,
        size.width,
        size.height * 0.42,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    final wave3 = Path()
      ..moveTo(0, size.height * 0.76)
      ..cubicTo(
        size.width * 0.34,
        size.height * 0.47,
        size.width * 0.68,
        size.height * 1.02,
        size.width,
        size.height * 0.68,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      wave1,
      Paint()
        ..color = const Color(0xFFB8DFFF).withValues(alpha: 0.72),
    );

    canvas.drawPath(
      wave2,
      Paint()
        ..color = const Color(0xFF69B9F4).withValues(alpha: 0.82),
    );

    canvas.drawPath(
      wave3,
      Paint()..color = AppColors.primary,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
