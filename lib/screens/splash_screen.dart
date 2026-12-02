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

class _Slide {
  final String image;
  final Alignment focus;
  final String title;
  final String caption;
  final IconData icon;

  const _Slide(this.image, this.focus, this.title, this.caption, this.icon);
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..forward();

  /// Slow zoom on the photo, restarted for every slide.
  late final AnimationController _zoom = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..forward();

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  Timer? _cycle;
  int _index = 0;

  static const _slides = [
    _Slide('assets/therabot-pro.png', Alignment(-0.35, 0), 'Therabot Pro',
        'For hospitals & clinics', Icons.local_hospital_outlined),
    _Slide('assets/therabot_standard.jpg', Alignment(0.45, 0), 'Guided therapy',
        'Patient-friendly upper-limb rehab', Icons.accessibility_new_rounded),
    _Slide('assets/therabot-product.png', Alignment(0, 0), 'Therabot Standard',
        'For homes & rehab centers', Icons.home_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _cycle = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      setState(() => _index = (_index + 1) % _slides.length);
      _zoom.forward(from: 0);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final s in _slides) {
      precacheImage(AssetImage(s.image), context);
    }
  }

  @override
  void dispose() {
    _cycle?.cancel();
    _intro.dispose();
    _zoom.dispose();
    _pulse.dispose();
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

  // ---------------------------------------------------------------------------
  // Photo slideshow
  // ---------------------------------------------------------------------------

  Widget _photo() {
    final slide = _slides[_index];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 900),
      child: AnimatedBuilder(
        key: ValueKey(_index),
        animation: _zoom,
        builder: (context, child) => Transform.scale(
          scale: 1.0 + 0.07 * Curves.easeOut.transform(_zoom.value),
          alignment: slide.focus,
          child: child,
        ),
        child: Image.asset(
          slide.image,
          fit: BoxFit.cover,
          alignment: slide.focus,
          width: double.infinity,
          height: double.infinity,
        ),
      ),
    );
  }

  Widget _logoPill() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(18),
        boxShadow: AppShadows.card,
      ),
      child: Image.asset('assets/anthera_logo.png', height: 30),
    );
  }

  Widget _liveChip() {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.92),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, _) => CustomPaint(painter: _PulsePainter(_pulse.value)),
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'Bluetooth robot control',
            style: TextStyle(
              color: AppColors.ink,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  /// White glass caption describing the current photo.
  Widget _caption() {
    final slide = _slides[_index];
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 16, 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.94),
        borderRadius: BorderRadius.circular(AppRadii.lg),
        boxShadow: AppShadows.raised,
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 400),
        child: Row(
          key: ValueKey(_index),
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: AppColors.buttonGradient,
                borderRadius: BorderRadius.circular(AppRadii.sm + 2),
              ),
              child: Icon(slide.icon, color: Colors.white, size: 21),
            ),
            const SizedBox(width: 11),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  slide.title,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  slide.caption,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dots() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < _slides.length; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            margin: const EdgeInsets.only(right: 6),
            width: i == _index ? 26 : 8,
            height: 8,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              gradient: i == _index ? AppColors.buttonGradient : null,
              color: i == _index ? null : AppColors.border,
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Text block
  // ---------------------------------------------------------------------------

  Widget _content({required bool wide}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Reveal(
          animation: _step(0.25, 0.6),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.mintSoft,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.favorite_rounded, size: 13, color: AppColors.mint),
                    SizedBox(width: 6),
                    Text(
                      'BloomRehab therapist app',
                      style: TextStyle(
                        color: Color(0xFF0F766E),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              _dots(),
            ],
          ),
        ),
        SizedBox(height: wide ? 22 : 16),
        _Reveal(
          animation: _step(0.35, 0.75),
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Robotic rehab,\n'),
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                      colors: [AppColors.primary, AppColors.sky, AppColors.mint],
                    ).createShader(r),
                    child: Text(
                      'made simple.',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: wide ? 48 : 34,
                        height: 1.08,
                        fontWeight: FontWeight.w800,
                        letterSpacing: wide ? -1.6 : -1.1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            style: TextStyle(
              color: AppColors.ink,
              fontSize: wide ? 48 : 34,
              height: 1.08,
              fontWeight: FontWeight.w800,
              letterSpacing: wide ? -1.6 : -1.1,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _Reveal(
          animation: _step(0.45, 0.85),
          child: Text(
            'Record, replay and measure patient motion with your Therabot. '
            'One calm workspace for every session.',
            style: TextStyle(
              color: AppColors.muted,
              fontSize: wide ? 16.5 : 14.5,
              height: 1.5,
            ),
          ),
        ),
        SizedBox(height: wide ? 26 : 20),
        _Reveal(
          animation: _step(0.55, 0.95),
          child: const Row(
            children: [
              Expanded(child: _Stat(icon: Icons.radio_button_checked_rounded, label: 'Record\n& replay')),
              SizedBox(width: 10),
              Expanded(child: _Stat(icon: Icons.timeline_rounded, label: '3D\ntrajectories')),
              SizedBox(width: 10),
              Expanded(child: _Stat(icon: Icons.fitness_center_rounded, label: 'Strength\ntests')),
            ],
          ),
        ),
        SizedBox(height: wide ? 30 : 22),
        _Reveal(
          animation: _step(0.65, 1.0),
          child: _GetStartedButton(onTap: _openLogin),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 820;
          if (wide) return _buildWide();
          return _buildPhone(constraints);
        },
      ),
    );
  }

  Widget _buildPhone(BoxConstraints c) {
    final photoH = math.max(300.0, c.maxHeight * 0.5);
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: c.maxHeight),
        child: Column(
          children: [
            SizedBox(
              height: photoH,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRect(child: _photo()),
                  // Soft light veil so the photo blends into the white sheet.
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x66FFFFFF), Color(0x00FFFFFF), Color(0x14000000)],
                        stops: [0, 0.35, 1],
                      ),
                    ),
                  ),
                  SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                      child: FadeTransition(
                        opacity: _step(0, 0.4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [_logoPill(), const Spacer(), _liveChip()],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 18,
                    bottom: 50,
                    child: FadeTransition(opacity: _step(0.2, 0.6), child: _caption()),
                  ),
                ],
              ),
            ),
            Transform.translate(
              offset: const Offset(0, -30),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(22, 26, 22, 12),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
                ),
                child: SafeArea(
                  top: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: _content(wide: false),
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

  Widget _buildWide() {
    return Container(
      color: const Color(0xFFF7FBFF),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 11,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.xl + 4),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _photo(),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x55FFFFFF), Color(0x00FFFFFF), Color(0x1A000000)],
                            stops: [0, 0.3, 1],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 22,
                        top: 22,
                        right: 22,
                        child: Row(
                          children: [_logoPill(), const Spacer(), _liveChip()],
                        ),
                      ),
                      Positioned(left: 22, bottom: 22, child: _caption()),
                    ],
                  ),
                ),
              ),
              Expanded(
                flex: 9,
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 44, vertical: 24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: _content(wide: true),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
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
        position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(animation),
        child: child,
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String label;

  const _Stat({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F9FE),
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: AppColors.primary),
          const SizedBox(height: 8),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.inkSoft,
              fontSize: 12,
              height: 1.25,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _PulsePainter extends CustomPainter {
  final double t;

  const _PulsePainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(
      c,
      3 + 4 * t,
      Paint()..color = AppColors.success.withOpacity(0.35 * (1 - t)),
    );
    canvas.drawCircle(c, 3.5, Paint()..color = AppColors.success);
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.t != t;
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

