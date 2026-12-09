import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/widgets/message_request_view.dart';

void main() {
  for (final size in [const Size(320, 560), const Size(1024, 600)]) {
    for (final brightness in Brightness.values) {
      testWidgets('Message request controls work at $size / $brightness', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final actions = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              appBar: AppBar(),
              body: MessageRequestView(
                name: 'Alex',
                busy: false,
                failed: false,
                onAction: actions.add,
              ),
            ),
          ),
        );

        expect(find.textContaining('Alex'), findsOneWidget);
        for (final (label, action) in [
          ('Open', 'open'),
          ('Ignore', 'ignore'),
          ('Block and delete', 'block'),
        ]) {
          final control = find.text(label);
          await tester.ensureVisible(control);
          await tester.tap(control);
          expect(actions.last, action);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
