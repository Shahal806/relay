import 'package:flutter_test/flutter_test.dart';
import 'package:relay/main.dart';

void main() {
  testWidgets('Relay offers both paths without signing in', (tester) async {
    await tester.pumpWidget(const RelayApp(offline: true));
    await tester.pump();
    expect(find.text('Relay'), findsWidgets);
    expect(find.text('Connect'), findsWidgets);
  });
}
