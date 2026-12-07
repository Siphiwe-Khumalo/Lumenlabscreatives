import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'tokens.dart';

/// Width at which the app switches to two panes (UI_DESIGN_SYSTEM §9: expanded ≥ 840 dp).
const double wideBreakpoint = 900;

bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= wideBreakpoint;

/// Opens a secondary screen: full-screen on phones, a centred floating sheet on wide screens
/// (so a profile or "new chat" doesn't stretch across a desktop monitor).
Future<T?> openPage<T>(BuildContext context, WidgetBuilder builder) {
  if (!isWide(context)) return Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: builder));
  return showDialog<T>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (ctx) {
      final size = MediaQuery.sizeOf(ctx);
      return Dialog(
        clipBehavior: Clip.antiAlias,
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(Space.xxl),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sheet)),
        child: SizedBox(
          width: 520,
          height: (size.height - 64).clamp(420, 780).toDouble(),
          child: AmbientBackground(child: Builder(builder: builder)),
        ),
      );
    },
  );
}
