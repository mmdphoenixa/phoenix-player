import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phoenix_player/state/phoenix_controller.dart';
import 'package:phoenix_player/theme/phoenix_theme.dart';
import 'package:phoenix_player/widgets/dialogs.dart';

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  final PhoenixController _controller = PhoenixController(
    scanFn: (_) async => [],
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => showFirstRunFolderDialog(context, _controller),
          child: const Text('open'),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('first-run dialog asks for a music folder and can be skipped', (
    tester,
  ) async {
    final palette = PhoenixPalette.resolve(
      PhoenixAccent.green,
      Brightness.dark,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPhoenixTheme(palette, PhoenixAccent.green),
        home: const _Host(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Where is your music?'), findsOneWidget);
    expect(find.text('Browse'), findsOneWidget);
    expect(find.text('Add this folder'), findsOneWidget);
    expect(find.text('Skip for now'), findsOneWidget);

    await tester.tap(find.text('Skip for now'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Where is your music?'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
