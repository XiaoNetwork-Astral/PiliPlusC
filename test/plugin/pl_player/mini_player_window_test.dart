import 'package:PiliPlus/plugin/pl_player/widgets/mini_player_window.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('mini player survives navigation and yields to dialogs', (
    tester,
  ) async {
    final session = ValueNotifier<String?>(null);
    final navigator = GlobalKey<NavigatorState>();
    final observer = MiniPlayerOverlay<String>(
      session: session,
      builder: (value) => MiniPlayerWindow(
        onRestore: () {},
        onClose: () => session.value = null,
        child: Text(value),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        navigatorObservers: [observer],
        home: const Scaffold(body: Text('list')),
      ),
    );
    session.value = 'playing';
    await tester.pumpAndSettle();
    expect(find.text('playing'), findsOneWidget);
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('next'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('playing'), findsOneWidget);
    final context = tester.element(find.text('next'));
    showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(title: Text('modal')),
    );
    await tester.pumpAndSettle();
    expect(find.text('modal'), findsOneWidget);
    expect(find.text('playing'), findsNothing);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('playing'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(MiniPlayerWindow), findsNothing);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('list'), findsOneWidget);
    expect(find.byType(MiniPlayerWindow), findsNothing);
    session.dispose();
  });

  testWidgets('the mini player can move while the page remains interactive', (
    tester,
  ) async {
    var pageTaps = 0;
    var restoreTaps = 0;
    var closeTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => pageTaps++,
              ),
              MiniPlayerWindow(
                onRestore: () => restoreTaps++,
                onClose: () => closeTaps++,
                child: const SizedBox(width: 16, height: 9),
              ),
            ],
          ),
        ),
      ),
    );

    const pagePoint = Offset(40, 40);
    await tester.tapAt(pagePoint);
    expect(pageTaps, 1);

    final video = find.byType(InkWell).first;
    final originalCenter = tester.getCenter(video);
    await tester.dragFrom(originalCenter, const Offset(-120, -80));
    await tester.pumpAndSettle();
    final newCenter = tester.getCenter(video);
    expect(newCenter.dx, lessThan(originalCenter.dx));
    expect(newCenter.dy, lessThan(originalCenter.dy));
    expect(restoreTaps, 0);

    await tester.tapAt(newCenter);
    await tester.tap(find.byIcon(Icons.close));
    expect(restoreTaps, 1);
    expect(closeTaps, 1);
    expect(pageTaps, 1);
  });
}
