import 'package:flutter_test/flutter_test.dart';
import 'package:transfer/core/i18n.dart';
import 'package:transfer/main.dart';

void main() {
  testWidgets('home shows PENGUIN (English by default)', (tester) async {
    I18n.lang.value = AppLang.en;
    await tester.pumpWidget(const PenguinApp());
    expect(find.text('PENGUIN'), findsOneWidget);
    expect(find.text('SEND'), findsOneWidget);
  });

  test('tr switches between English and Swahili', () {
    I18n.lang.value = AppLang.en;
    expect(tr('SASISHA'), 'UPDATE');
    expect(tr('Jina: {0}', ['x']), 'Name: x');
    I18n.lang.value = AppLang.sw;
    expect(tr('SASISHA'), 'SASISHA');
    expect(tr('Jina: {0}', ['x']), 'Jina: x');
    I18n.lang.value = AppLang.en;
  });
}
