/// Kutengeneza hati za contacts (TXT, CSV, VCF). Dart safi ili ijaribiwe kirahisi.
class PgContact {
  const PgContact(this.name, this.phones);
  final String name;
  final List<String> phones;
}

String _oneLine(String s) => s.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();

String contactsTxt(List<PgContact> list) {
  final b = StringBuffer('MY CONTACTS\r\n\r\n');
  for (var i = 0; i < list.length; i++) {
    b.write('${i + 1}. ${_oneLine(list[i].name)}\r\n');
    for (final p in list[i].phones) {
      b.write('   ${_oneLine(p)}\r\n');
    }
    b.write('\r\n');
  }
  return b.toString();
}

/// Mstari mmoja kwa kila namba. BOM inaifanya Excel isome herufi vizuri.
String contactsCsv(List<PgContact> list) {
  String cell(String s) => '"${_oneLine(s).replaceAll('"', '""')}"';
  // Jina linaloanza na = + - @ lisitekelezwe kama fomula.
  String name(String s) => RegExp(r'^[=+\-@]').hasMatch(s) ? "'$s" : s;
  final b = StringBuffer('\uFEFFName,Phone\r\n');
  for (final c in list) {
    for (final p in c.phones) {
      b.write('${cell(name(c.name))},${cell(p)}\r\n');
    }
  }
  return b.toString();
}

/// vCard 3.0.
String contactsVcf(List<PgContact> list) {
  String esc(String s) => _oneLine(s)
      .replaceAll(r'\', r'\\')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,');
  final b = StringBuffer();
  for (final c in list) {
    b.write('BEGIN:VCARD\r\nVERSION:3.0\r\nN:;${esc(c.name)};;;\r\nFN:${esc(c.name)}\r\n');
    for (final p in c.phones) {
      b.write('TEL;TYPE=CELL:${_oneLine(p)}\r\n');
    }
    b.write('END:VCARD\r\n');
  }
  return b.toString();
}
