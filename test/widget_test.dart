import 'package:flutter_test/flutter_test.dart';
import 'package:transfer/main.dart';

void main() {
  testWidgets('home shows PENGUIN', (tester) async {
    await tester.pumpWidget(const PenguinApp());
    expect(find.text('PENGUIN'), findsOneWidget);
    expect(find.text('TUMA (Send)'), findsOneWidget);
  });
}
