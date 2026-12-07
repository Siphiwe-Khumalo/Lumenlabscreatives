import 'package:material_ui/material_ui.dart';

import '../../design_system/brand.dart';
import '../../design_system/glass.dart';
import '../../design_system/layout.dart';
import '../../design_system/tokens.dart';
import 'auth_screens.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  static const _features = [
    (Icons.alternate_email_rounded, 'Find people by username', 'No follower counts, no feeds — just the people you talk to.'),
    (Icons.forum_rounded, 'Chats and groups that feel alive', 'Replies, reactions, read receipts, photos, documents and voice notes.'),
    (Icons.shield_outlined, 'Built for privacy', 'End-to-end encryption is in development. This build is not encrypted yet.'),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final actions = _Actions(compact: !wide);
    if (!wide) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(Space.xxl),
                child: Column(children: [
                  const Spacer(flex: 2),
                  const PingoMark(size: 88),
                  const SizedBox(height: Space.xxl),
                  Text('Pingo', style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.8)),
                  const SizedBox(height: Space.s),
                  Text('Stay close. Stay connected.', style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: context.colors.textSecondary)),
                  const Spacer(flex: 3),
                  actions,
                ]),
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(Space.xxl),
        child: Row(children: [
          Expanded(flex: 11, child: _BrandPanel(features: _features)),
          Expanded(
            flex: 9,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: GlassSurface(
                  borderRadius: BorderRadius.circular(Radii.sheet),
                  border: Border.all(color: context.colors.glassStroke),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.xxxl),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Welcome', style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: Space.xs),
                      Text('Create an account or sign in to continue.',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: context.colors.textSecondary)),
                      const SizedBox(height: Space.xxl),
                      actions,
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        FilledButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RegisterScreen())),
          child: const Text('Create account'),
        ),
        const SizedBox(height: Space.m),
        OutlinedButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LoginScreen())),
          child: const Text('I already have an account'),
        ),
        const SizedBox(height: Space.l),
        Text('People find you by your username.', style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
      ]);
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel({required this.features});

  final List<(IconData, String, String)> features;

  @override
  Widget build(BuildContext context) {
    const onBrand = Colors.white;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0E8A82), Color(0xFF0B6470), Color(0xFF123F63)],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        // Soft light shapes for depth (static, low contrast).
        Positioned(right: -120, top: -100, child: _Glow(size: 420, opacity: 0.16)),
        Positioned(left: -80, bottom: -140, child: _Glow(size: 360, opacity: 0.10)),
        Padding(
          padding: const EdgeInsets.all(56),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              PingoMark(size: 44, onDark: true),
              SizedBox(width: Space.m),
              Text('Pingo', style: TextStyle(color: onBrand, fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
            ]),
            const Spacer(),
            const Text('Stay close.\nStay connected.',
                style: TextStyle(color: onBrand, fontSize: 52, height: 1.08, fontWeight: FontWeight.w700, letterSpacing: -1.5)),
            const SizedBox(height: Space.l),
            Text('Messaging for the people you actually talk to.',
                style: TextStyle(color: onBrand.withValues(alpha: 0.82), fontSize: 18)),
            const SizedBox(height: 44),
            for (final (icon, title, body) in features)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.xl),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: onBrand.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, color: onBrand, size: 22),
                  ),
                  const SizedBox(width: Space.l),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: const TextStyle(color: onBrand, fontSize: 16, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(body, style: TextStyle(color: onBrand.withValues(alpha: 0.75), fontSize: 14, height: 1.4)),
                    ]),
                  ),
                ]),
              ),
            const Spacer(),
          ]),
        ),
      ]),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.opacity});

  final double size, opacity;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [Colors.white.withValues(alpha: opacity), Colors.white.withValues(alpha: 0)]),
        ),
      );
}
