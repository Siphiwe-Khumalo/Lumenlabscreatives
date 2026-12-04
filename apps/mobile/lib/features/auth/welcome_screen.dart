import 'package:material_ui/material_ui.dart';

import '../../design_system/tokens.dart';
import 'auth_screens.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(Space.xxl),
              child: Column(
                children: [
                  const Spacer(flex: 2),
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: c.accent,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Icon(Icons.chat_bubble_rounded, color: c.onAccent, size: 42),
                  ),
                  const SizedBox(height: Space.xxl),
                  Text('Pingo', style: tt.displaySmall),
                  const SizedBox(height: Space.s),
                  Text('Stay close. Stay connected.', style: tt.bodyLarge?.copyWith(color: c.textSecondary)),
                  const Spacer(flex: 3),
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
                  Text('No phone number needed — just a username.',
                      style: tt.bodySmall, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
