import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pingo/design_system/theme.dart';
import 'package:pingo/design_system/appearance.dart';
import 'package:pingo/features/chat/swipe_actions.dart';

void main() {
  testWidgets('swipe right replies, left forwards, short drags do nothing', (tester) async {
    var replies = 0, forwards = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light, accent: accentOptions.first, bubble: accentOptions.first),
      home: Scaffold(
        body: Center(
          child: SwipeActions(
            onReply: () => replies++,
            onForward: () => forwards++,
            child: const SizedBox(width: 200, height: 60, child: Text('hello')),
          ),
        ),
      ),
    ));
    await tester.drag(find.text('hello'), const Offset(30, 0));
    await tester.pumpAndSettle();
    expect((replies, forwards), (0, 0));
    await tester.drag(find.text('hello'), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect((replies, forwards), (1, 0));
    await tester.drag(find.text('hello'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect((replies, forwards), (1, 1));
  });

  testWidgets('no forward action: left swipe is ignored', (tester) async {
    var forwards = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light, accent: accentOptions.first, bubble: accentOptions.first),
      home: Scaffold(body: Center(child: SwipeActions(onReply: () {}, child: const SizedBox(width: 200, height: 60, child: Text('x'))))),
    ));
    await tester.drag(find.text('x'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(forwards, 0);
  });
}
