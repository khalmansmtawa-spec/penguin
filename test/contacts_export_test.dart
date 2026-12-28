import 'package:flutter_test/flutter_test.dart';
import 'package:transfer/core/contacts_export.dart';

void main() {
  const list = [PgContact('John; Jr', ['+255712345678', '0713000000'])];

  test('contacts documents keep names and all numbers', () {
    for (final doc in [contactsTxt(list), contactsCsv(list), contactsVcf(list)]) {
      expect(doc, contains('John'));
      expect(doc, contains('+255712345678'));
      expect(doc, contains('0713000000'));
    }
    expect(contactsVcf(list), contains(r'FN:John\; Jr'));
  });
}
