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
    duration: const Duration(milliseconds: 2200),
  )..forward();

  /// Drives the soft ripples behind the logo.
  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();

  @override
  void dispose() {
    _intro.dispose();
    _ripple.dispose();
    super.dispose();
  }

  Animation<double> _step(double begin, double end, [Curve curve = Curves.easeOutCubic]) =>
      CurvedAnimation(parent: _intro, curve: Interval(begin, end, curve: curve));

  void _openLogin() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 820;
          final logoSize = wide ? 230.0 : 190.0;
          return Stack(
            fit: StackFit.expand,
            children: [
              // Light backdrop with slow ripples centred on the logo.
              AnimatedBuilder(
                animation: _ripple,
                builder: (context, _) => CustomPaint(
                  painter: _RipplePainter(
                    t: _ripple.value,
                    center: Offset(c.maxWidth / 2, c.maxHeight * 0.38),
                    base: logoSize * 0.62,
                    rings: false,
                  ),
                ),
              ),
              SafeArea(
                child: Column(
                  children: [
                    const Spacer(flex: 5),
                    // Logo
                    ScaleTransition(
                      scale: Tween(begin: 0.82, end: 1.0)
                          .animate(_step(0.0, 0.45, Curves.easeOutBack)),
                      child: FadeTransition(
                        opacity: _step(0.0, 0.3),
                        child: CustomPaint(
                          painter: _RipplePainter(
                            t: _ripple.value,
                            center: Offset(logoSize / 2, logoSize / 2),
                            base: logoSize * 0.5,
                            backdrop: false,
                            repaint: _ripple,
                          ),
                          child: Container(
                          width: logoSize,
                          height: logoSize,
                          padding: EdgeInsets.all(logoSize * 0.11),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFE3EEFC), width: 1.5),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withOpacity(0.16),
                                blurRadius: 50,
                                offset: const Offset(0, 20),
                              ),
                            ],
                          ),
                          child: Image.asset('assets/anthera_logo.png', fit: BoxFit.contain),
                        ),
                        ),
                      ),
                    ),
                    SizedBox(height: wide ? 44 : 36),
                    // Wordmark
                    _Reveal(
                      animation: _step(0.3, 0.65),
                      child: ShaderMask(
                        shaderCallback: (r) => const LinearGradient(
                          colors: [AppColors.ink, AppColors.ink, AppColors.primary, AppColors.mint],
                          stops: [0, 0.48, 0.52, 1],
                        ).createShader(r),
                        child: Text(
                          'BloomRehab',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: wide ? 48 : 40,
                            fontWeight: FontWeight.w800,
                            letterSpacing: wide ? -1.6 : -1.3,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _Reveal(
                      animation: _step(0.4, 0.75),
                      child: Text(
                        'Robotic rehabilitation, made simple',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: wide ? 17 : 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    // Thin loading line
                    FadeTransition(
                      opacity: _step(0.45, 0.7),
                      child: SizedBox(
                        width: 120,
                        height: 4,
                        child: AnimatedBuilder(
                          animation: _ripple,
                          builder: (context, _) => CustomPaint(
                            painter: _LinePainter(_ripple.value),
                          ),
                        ),
                      ),
                    ),
                    const Spacer(flex: 4),
                    _Reveal(
                      animation: _step(0.6, 1.0),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: _GetStartedButton(onTap: _openLogin),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    FadeTransition(
                      opacity: _step(0.7, 1.0),
                      child: const Text(
                        'Therabot  •  Anthera Dynamics',
                        style: TextStyle(
                          color: AppColors.faint,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Reveal extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;

  const _Reveal({required this.animation, required this.child});

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(animation),
        child: child,
      ),
    );
  }
}

/// Soft light-blue backdrop with ripples spreading from the logo.
class _RipplePainter extends CustomPainter {
  final double t;
  final Offset center;
  final double base;

  final bool rings;
  final bool backdrop;
  final Animation<double>? anim;

  _RipplePainter({
    required this.t,
    required this.center,
    required this.base,
    this.rings = true,
    this.backdrop = true,
    Animation<double>? repaint,
  })  : anim = repaint,
        super(repaint: repaint);

  double get _t => anim?.value ?? t;

  @override
  void paint(Canvas canvas, Size size) {
    final t = _t;
    if (backdrop) _paintBackdrop(canvas, size, t);
    if (rings) _paintRings(canvas, t);
  }

  void _paintBackdrop(Canvas canvas, Size size, double t) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF4F9FF), Colors.white, Color(0xFFF1F7FF)],
        ).createShader(rect),
    );

    // Corner accents.
    void blob(Offset c, double r, Color color) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [color.withOpacity(0.14), color.withOpacity(0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    final a = t * 2 * math.pi;
    blob(Offset(size.width * (0.92 + 0.03 * math.sin(a)), size.height * 0.06), size.width * 0.55,
        AppColors.primaryBright);
    blob(Offset(size.width * (0.05 + 0.03 * math.cos(a)), size.height * 0.95), size.width * 0.6,
        AppColors.mint);
  }

  void _paintRings(Canvas canvas, double t) {
    // Glow behind the logo.
    canvas.drawCircle(
      center,
      base * 2.6,
      Paint()
        ..shader = RadialGradient(colors: [
          AppColors.sky.withOpacity(0.18),
          AppColors.sky.withOpacity(0),
        ]).createShader(Rect.fromCircle(center: center, radius: base * 2.6)),
    );

    // Three ripples, evenly offset in time.
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      final r = base + base * 1.6 * p;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = AppColors.primary.withOpacity(0.22 * (1 - p)),
      );
    }
    // Static fine rings for depth.
    for (final k in [1.35, 1.9]) {
      canvas.drawCircle(
        center,
        base * k,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFFE3EEFC),
      );
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.t != t || old.center != center || old.base != base;
}

/// Thin track with a gliding gradient segment.
class _LinePainter extends CustomPainter {
  final double t;

  const _LinePainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = const Color(0xFFE3EEFC),
    );
    final w = size.width * 0.4;
    final x = (size.width + w) * ((t * 2) % 1.0) - w;
    final seg = Rect.fromLTWH(x, 0, w, size.height);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, r));
    canvas.drawRRect(
      RRect.fromRectAndRadius(seg, r),
      Paint()..shader = AppColors.buttonGradient.createShader(seg),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.t != t;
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

