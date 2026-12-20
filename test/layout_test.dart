import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relay/home.dart';

void main() {
  for (final width in [360.0, 780.0, 920.0, 1280.0]) {
    testWidgets('Transfer screen at double text size, width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 920);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 920),
              textScaler: const TextScaler.linear(2),
            ),
            child: const Home(offline: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Connect'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
