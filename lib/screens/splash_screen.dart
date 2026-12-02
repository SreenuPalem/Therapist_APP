import 'dart:async';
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
    duration: const Duration(milliseconds: 1300),
  )..forward();

  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..repeat();

  Timer? _cycle;
  int _product = 0;

  static const _products = [
    _Product(
      name: 'Therabot Standard',
      tag: 'STANDARD',
      audience: 'For Homes & Rehab Centers',
      image: 'assets/therabot-product.png',
      perks: ['Compact', 'Cost-effective', 'Essential therapy'],
    ),
    _Product(
      name: 'Therabot Pro',
      tag: 'PRO',
      audience: 'For Hospitals & Clinics',
      image: 'assets/therabot-pro.png',
      perks: ['Clinical use', 'Advanced setup', 'Professional therapy'],
    ),
  ];

  @override
  void initState() {
    super.initState();
    _cycle = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) setState(() => _product = (_product + 1) % _products.length);
    });
  }

  @override
  void dispose() {
    _cycle?.cancel();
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
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _float,
              builder: (context, _) => CustomPaint(
                painter: _LightBackdropPainter(_float.value),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 820;
                final intro = _IntroText(
                  step: _step,
                  onStart: _openLogin,
                  centered: !wide,
                );
                final showcase = _Reveal(
                  animation: _step(0.2, 0.8),
                  offset: 40,
                  child: _ProductShowcase(
                    products: _products,
                    index: _product,
                    float: _float,
                    onSelect: (i) => setState(() => _product = i),
                  ),
                );

                return SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: wide ? 1100 : 560),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(22, 16, 22, wide ? 24 : 28),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _Reveal(
                                animation: _step(0.0, 0.4),
                                child: Align(
                                  alignment: wide ? Alignment.centerLeft : Alignment.center,
                                  child: Container(
                                   padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                   decoration: BoxDecoration(
                                     color: Colors.white,
                                     borderRadius: BorderRadius.circular(18),
                                     border: Border.all(color: AppColors.border),
                                     boxShadow: AppShadows.card,
                                   ),
                                   child: Image.asset(
                                    'assets/anthera_logo.png',
                                    height: wide ? 52 : 46,
                                    errorBuilder: (_, __, ___) => const Text(
                                      'ANTHERA DYNAMICS',
                                      style: TextStyle(
                                        color: AppColors.navy,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1,
                                      ),
                                    ),
                                  ),
                                  ),
                                ),
                              ),
                              SizedBox(height: wide ? 30 : 18),
                              if (wide)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(flex: 5, child: intro),
                                    const SizedBox(width: 40),
                                    Expanded(flex: 6, child: showcase),
                                  ],
                                )
                              else ...[
                                showcase,
                                const SizedBox(height: 26),
                                intro,
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ======================================================
// DATA
// ======================================================

class _Product {
  final String name;
  final String tag;
  final String audience;
  final String image;
  final List<String> perks;

  const _Product({
    required this.name,
    required this.tag,
    required this.audience,
    required this.image,
    required this.perks,
  });
}

// ======================================================
// PIECES
// ======================================================

class _Reveal extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  final double offset;

  const _Reveal({required this.animation, required this.child, this.offset = 24});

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

class _IntroText extends StatelessWidget {
  final Animation<double> Function(double, double) step;
  final VoidCallback onStart;
  final bool centered;

  const _IntroText({
    required this.step,
    required this.onStart,
    required this.centered,
  });

  @override
  Widget build(BuildContext context) {
    final align = centered ? TextAlign.center : TextAlign.left;
    final cross = centered ? CrossAxisAlignment.center : CrossAxisAlignment.start;

    return Column(
      crossAxisAlignment: cross,
      children: [
        _Reveal(
          animation: step(0.1, 0.55),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.mintSoft,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(color: AppColors.mint.withOpacity(0.25)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.favorite_rounded, size: 14, color: AppColors.mint),
                SizedBox(width: 6),
                Text(
                  'BloomRehab therapist app',
                  style: TextStyle(
                    color: Color(0xFF0F7F74),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _Reveal(
          animation: step(0.15, 0.6),
          child: Column(
            crossAxisAlignment: cross,
            children: [
              Text(
                'Robotic Rehabilitation',
                textAlign: align,
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: 32,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              ShaderMask(
                shaderCallback: (rect) => const LinearGradient(
                  colors: [AppColors.primary, AppColors.mint],
                ).createShader(rect),
                child: Text(
                  'for every clinic & home',
                  textAlign: align,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Record, replay and measure patient motion with your Therabot, all in one calm, simple workspace.',
                textAlign: align,
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 15.5,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _Reveal(
          animation: step(0.35, 0.8),
          child: Wrap(
            alignment: centered ? WrapAlignment.center : WrapAlignment.start,
            spacing: 8,
            runSpacing: 8,
            children: const [
              _FeatureChip(icon: Icons.bluetooth_connected_rounded, label: 'Wireless control'),
              _FeatureChip(icon: Icons.fiber_manual_record_rounded, label: 'Record & replay'),
              _FeatureChip(icon: Icons.query_stats_rounded, label: 'Strength tests'),
              _FeatureChip(icon: Icons.route_rounded, label: 'Trajectories'),
            ],
          ),
        ),
        const SizedBox(height: 28),
        _Reveal(
          animation: step(0.5, 1.0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _GetStartedButton(onTap: onStart),
          ),
        ),
        const SizedBox(height: 14),
        _Reveal(
          animation: step(0.6, 1.0),
          child: const Text(
            'Therapy  •  Recovery  •  Independence',
            style: TextStyle(
              color: AppColors.faint,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
            ),
          ),
        ),
      ],
    );
  }
}

class _FeatureChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _FeatureChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 7, 12, 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(color: AppColors.border),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: const BoxDecoration(
              color: AppColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 14, color: AppColors.primary),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.inkSoft,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductShowcase extends StatelessWidget {
  final List<_Product> products;
  final int index;
  final Animation<double> float;
  final ValueChanged<int> onSelect;

  const _ProductShowcase({
    required this.products,
    required this.index,
    required this.float,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final p = products[index];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.12),
            blurRadius: 50,
            offset: const Offset(0, 24),
          ),
        ],
      ),
      child: Column(
        children: [
          // Segmented product toggle
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
            child: Row(
              children: [
                for (var i = 0; i < products.length; i++)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => onSelect(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: i == index ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                          boxShadow: i == index ? AppShadows.card : null,
                        ),
                        child: Text(
                          products[i].name,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: i == index ? AppColors.primary : AppColors.muted,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Product image
          AspectRatio(
            aspectRatio: 1.45,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const RadialGradient(
                  center: Alignment(0, 0.2),
                  radius: 0.9,
                  colors: [Colors.white, Color(0xFFEAF3FE)],
                ),
              ),
              child: AnimatedBuilder(
                animation: float,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, math.sin(float.value * 2 * math.pi) * 6),
                  child: child,
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 600),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.94, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                  child: Padding(
                    key: ValueKey(p.image),
                    padding: const EdgeInsets.all(8),
                    child: Image.asset(
                      p.image,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.precision_manufacturing_outlined,
                        size: 64,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Caption
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            layoutBuilder: (current, previous) => current ?? const SizedBox(),
            child: Padding(
              key: ValueKey(p.name),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              style: const TextStyle(
                                color: AppColors.ink,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              p.audience,
                              style: const TextStyle(color: AppColors.muted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          gradient: AppColors.buttonGradient,
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                        ),
                        child: Text(
                          p.tag,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (final perk in p.perks)
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(Icons.check_circle_rounded, size: 16, color: AppColors.mint),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  perk,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.inkSoft,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Dots
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < products.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == index ? 22 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: i == index ? AppColors.primary : AppColors.border,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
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
        gradient: AppColors.buttonGradient,
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.32),
            blurRadius: 26,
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

class _LightBackdropPainter extends CustomPainter {
  final double t;

  const _LightBackdropPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF7FBFF), Colors.white, Color(0xFFEFF6FF)],
        ).createShader(rect),
    );

    final a = t * 2 * math.pi;
    void blob(Offset c, double r, Color color, double opacity) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withOpacity(opacity), color.withOpacity(0)],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    blob(Offset(size.width * (0.9 + 0.04 * math.sin(a)), size.height * 0.08),
        size.width * 0.55, AppColors.sky, 0.22);
    blob(Offset(size.width * (0.05 + 0.04 * math.cos(a)), size.height * 0.5),
        size.width * 0.5, AppColors.mint, 0.10);
    blob(Offset(size.width * 0.7, size.height * (1.02 + 0.02 * math.sin(a))),
        size.width * 0.6, AppColors.primaryBright, 0.14);

    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = AppColors.primary.withOpacity(0.06);
    for (var i = 0; i < 4; i++) {
      final path = Path()
        ..moveTo(-40, size.height * (0.86 + i * 0.035))
        ..quadraticBezierTo(
          size.width * 0.5,
          size.height * (0.68 + i * 0.035 + 0.015 * math.sin(a + i)),
          size.width + 40,
          size.height * (0.8 + i * 0.035),
        );
      canvas.drawPath(path, arc);
    }
  }

  @override
  bool shouldRepaint(covariant _LightBackdropPainter oldDelegate) => oldDelegate.t != t;
}
