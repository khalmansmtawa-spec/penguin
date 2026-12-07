import 'dart:io';

/// Kuunganisha kompyuta ya Windows kwenye Wi-Fi/hotspot kwa SSID na password (netsh).
class WifiWindows {
  static String _xml(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  /// Inarudisha null ikifanikiwa, au maelezo ya kosa.
  static Future<String?> connect(String ssid, String password,
      {bool autoReconnect = true}) async {
    if (!Platform.isWindows) return 'Inapatikana Windows pekee.';
    final open = password.isEmpty;
    final auth = open
        ? '<authEncryption><authentication>open</authentication><encryption>none</encryption><useOneX>false</useOneX></authEncryption>'
        : '<authEncryption><authentication>WPA2PSK</authentication><encryption>AES</encryption><useOneX>false</useOneX></authEncryption>'
            '<sharedKey><keyType>passphrase</keyType><protected>false</protected><keyMaterial>${_xml(password)}</keyMaterial></sharedKey>';
    final xml = '<?xml version="1.0"?>'
        '<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">'
        '<name>${_xml(ssid)}</name>'
        '<SSIDConfig><SSID><name>${_xml(ssid)}</name></SSID></SSIDConfig>'
        '<connectionType>ESS</connectionType><connectionMode>${autoReconnect ? 'auto' : 'manual'}</connectionMode>'
        '<MSM><security>$auth</security></MSM>'
        '</WLANProfile>';

    final dir = await Directory.systemTemp.createTemp('penguin_wifi');
    final file = File('${dir.path}${Platform.pathSeparator}profile.xml');
    try {
      await file.writeAsString(xml);
      final add = await Process.run(
          'netsh', ['wlan', 'add', 'profile', 'filename=${file.path}', 'user=current']);
      if (add.exitCode != 0) {
        return 'Imeshindwa kuhifadhi profile ya Wi-Fi: ${add.stdout}${add.stderr}'.trim();
      }
    } finally {
      try {
        await dir.delete(recursive: true); // futa faili lenye password
      } catch (_) {}
    }

    final con = await Process.run('netsh', ['wlan', 'connect', 'name=$ssid']);
    if (con.exitCode != 0) {
      return 'Imeshindwa kuunganika: ${con.stdout}${con.stderr}'.trim();
    }
    return null;
  }
}
