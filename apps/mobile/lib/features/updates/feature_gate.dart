import 'package:material_ui/material_ui.dart';

import '../../app.dart';

/// Shows [child] only while the remote flag is on (rebuilds when flags change).
class FeatureGate extends StatelessWidget {
  const FeatureGate(this.flag, {super.key, required this.child, this.otherwise});

  final String flag;
  final Widget child;
  final Widget? otherwise;

  @override
  Widget build(BuildContext context) {
    final cfg = AppScope.of(context).config;
    return ListenableBuilder(listenable: cfg, builder: (context, _) => cfg.on(flag) ? child : (otherwise ?? const SizedBox.shrink()));
  }
}

/// Placeholder for a whole screen whose feature is switched off remotely.
class FeatureUnavailable extends StatelessWidget {
  const FeatureUnavailable({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text('$name is temporarily unavailable. Please check back soon.', textAlign: TextAlign.center),
        ),
      );
}
