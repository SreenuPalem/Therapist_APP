import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'login_screen.dart';

/// Welcome screen. Navigation is unchanged: "Get Started" pushes
/// [LoginScreen].
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat();

  @override
  void dispose() {
    _intro.dispose();
    _float.dispose();
    super.dispose();
  }

  Animation<double> _step(double begin, double end) => CurvedAnimation(
        parent: _intro,
        curve: Interval(begin, end, curve: Curves.easeOutCubic),
      );

  void _openLogin() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navyDeep,
      body: Stack(
        children: [
          // Deep navy backdrop with animated glows.
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _float,
              builder: (context, _) => CustomPaint(
                painter: _BackdropPainter(_float.value),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _Reveal(
                              animation: _step(0.0, 0.45),
                              child: const _LogoPill(),
                            ),
                            const SizedBox(height: 30),
                            _Reveal(
                              animation: _step(0.1, 0.55),
                              child: const _Headline(),
                            ),
                            const SizedBox(height: 26),
                            _Reveal(
                              animation: _step(0.25, 0.75),
                              offset: 40,
                              child: AnimatedBuilder(
                                animation: _float,
                                builder: (context, child) {
                                  final t = _float.value * 2 * math.pi;
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Transform.translate(
                                          offset: Offset(0, math.sin(t) * 5),
                                          child: const _ProductCard(
                                            variant: 'STANDARD',
                                            subtitle:
                                                'For Homes & Rehab Centers',
                                            imagePath:
                                                'assets/therabot-product.png',
                                            icon: Icons.home_outlined,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Transform.translate(
                                          offset:
                                              Offset(0, 14 + math.cos(t) * 5),
                                          child: const _ProductCard(
                                            variant: 'PRO',
                                            subtitle: 'For Hospitals & Clinics',
                                            imagePath:
                                                'assets/therabot-pro.png',
                                            icon: Icons.local_hospital_outlined,
                                            pro: true,
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 34),
                            _Reveal(
                              animation: _step(0.4, 0.85),
                              child: const _FeatureStrip(),
                            ),
                            const SizedBox(height: 28),
                            _Reveal(
                              animation: _step(0.55, 1.0),
                              child: _GetStartedButton(onTap: _openLogin),
                            ),
                            const SizedBox(height: 14),
                            _Reveal(
                              animation: _step(0.65, 1.0),
                              child: Text(
                                'Therapy  •  Recovery  •  Independence',
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.55),
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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

// ======================================================
// PIECES
// ======================================================

class _Reveal extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  final double offset;

  const _Reveal(
      {required this.animation, required this.child, this.offset = 24});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) => Opacity(
        opacity: animation.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - animation.value) * offset),
          child: child,
        ),
      ),
    );
  }
}

class _LogoPill extends StatelessWidget {
  const _LogoPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        boxShadow: [
          BoxShadow(
            color: AppColors.sky.withOpacity(0.25),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Image.asset(
        'assets/anthera_logo.png',
        height: 44,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Padding(
          padding: EdgeInsets.all(10),
          child: Text(
            'ANTHERA DYNAMICS',
            style: TextStyle(
              color: AppColors.navy,
              fontSize: 18,
              fontWeight: FontWeight.w900,
              letterSpacing: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(color: Colors.white.withOpacity(0.16)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome_rounded, size: 14, color: AppColors.sky),
              SizedBox(width: 6),
              Text(
                'BloomRehab for Therabot',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Robotic Rehabilitation',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 32,
            height: 1.1,
            fontWeight: FontWeight.w800,
            letterSpacing: -1,
          ),
        ),
        ShaderMask(
          shaderCallback: (rect) => const LinearGradient(
            colors: [AppColors.sky, Color(0xFF8FD3FF)],
          ).createShader(rect),
          child: const Text(
            'for every clinic & home',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 32,
              height: 1.15,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Record, replay and measure patient motion with your Therabot, all from one app.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white.withOpacity(0.72),
            fontSize: 15,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

class _ProductCard extends StatelessWidget {
  final String variant;
  final String subtitle;
  final String imagePath;
  final IconData icon;
  final bool pro;

  const _ProductCard({
    required this.variant,
    required this.subtitle,
    required this.imagePath,
    required this.icon,
    this.pro = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.xl),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withOpacity(0.16),
            Colors.white.withOpacity(0.05),
          ],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.18)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.25),
            blurRadius: 30,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppRadii.lg),
              ),
              padding: const EdgeInsets.all(6),
              child: Image.asset(
                imagePath,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, __, ___) => const Center(
                  child: Icon(Icons.precision_manufacturing_outlined,
                      size: 48, color: AppColors.primary),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Flexible(
                      child: Text(
                        'THERABOT',
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        gradient: pro
                            ? const LinearGradient(
                                colors: [Color(0xFFFFC857), Color(0xFFFF9F43)])
                            : const LinearGradient(colors: [
                                AppColors.sky,
                                AppColors.primaryBright
                              ]),
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                      child: Text(
                        variant,
                        style: TextStyle(
                          color: pro ? AppColors.navyDeep : Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(icon, size: 14, color: Colors.white.withOpacity(0.6)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.7),
                          fontSize: 11.5,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureStrip extends StatelessWidget {
  const _FeatureStrip();

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.bluetooth_connected_rounded, 'Wireless\ncontrol'),
      (Icons.fiber_manual_record_rounded, 'Record &\nreplay'),
      (Icons.query_stats_rounded, 'Strength\ntesting'),
      (Icons.route_rounded, 'Guided\ntrajectories'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.sky.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(item.$1, color: AppColors.sky, size: 21),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.$2,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.78),
                      fontSize: 11,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _GetStartedButton extends StatelessWidget {
  final VoidCallback onTap;

  const _GetStartedButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.pill),
        gradient: const LinearGradient(
          colors: [AppColors.sky, AppColors.primaryBright, AppColors.primary],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryBright.withOpacity(0.45),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(left: 26, right: 7),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Get Started',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                Container(
                  width: 46,
                  height: 46,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.arrow_forward_rounded,
                      color: AppColors.primary, size: 24),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  final double t;

  const _BackdropPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppColors.navyDeep, AppColors.navy, Color(0xFF0D3B80)],
        ).createShader(rect),
    );

    final a = t * 2 * math.pi;
    void glow(Offset c, double r, Color color, double opacity) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withOpacity(opacity), color.withOpacity(0)],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    glow(Offset(size.width * (0.85 + 0.05 * math.sin(a)), size.height * 0.12),
        size.width * 0.7, AppColors.primaryBright, 0.35);
    glow(Offset(size.width * (0.1 + 0.05 * math.cos(a)), size.height * 0.55),
        size.width * 0.6, AppColors.sky, 0.18);
    glow(Offset(size.width * 0.6, size.height * (1.0 + 0.02 * math.sin(a))),
        size.width * 0.8, AppColors.primary, 0.4);

    // Sweeping arcs echoing the logo mark.
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withOpacity(0.07);
    for (var i = 0; i < 4; i++) {
      final path = Path()
        ..moveTo(-40, size.height * (0.78 + i * 0.05))
        ..quadraticBezierTo(
          size.width * 0.5,
          size.height * (0.52 + i * 0.05 + 0.02 * math.sin(a + i)),
          size.width + 40,
          size.height * (0.70 + i * 0.05),
        );
      canvas.drawPath(path, arc);
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) =>
      oldDelegate.t != t;
}
