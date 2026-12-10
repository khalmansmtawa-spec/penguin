import 'dart:io';
import 'i18n.dart';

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
      {bool autoReconnect = true, Duration timeout = const Duration(seconds: 20)}) async {
    if (!Platform.isWindows) return tr('Inapatikana Windows pekee.');
    final open = password.isEmpty;
    final auth = open
        ? '<authEncryption><authentication>open</authentication><encryption>none</encryption><useOneX>false</useOneX></authEncryption>'
        : '<authEncryption><authentication>WPA2PSK</authentication><encryption>AES</encryption><useOneX>false</useOneX></authEncryption>'
            '<sharedKey><keyType>passphrase</keyType><protected>false</protected><keyMaterial>${_xml(password)}</keyMaterial></sharedKey>';
    final xml = '<?xml version="1.0"?>'
        '<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">'
        '<name>${_xml(ssid)}</name>'
        '<SSIDConfig><SSID><name>${_xml(ssid)}</name></SSID><nonBroadcast>true</nonBroadcast></SSIDConfig>'
        '<connectionType>ESS</connectionType><connectionMode>${autoReconnect ? 'auto' : 'manual'}</connectionMode>'
        '<MSM><security>$auth</security></MSM>'
        '</WLANProfile>';

    final dir = await Directory.systemTemp.createTemp('penguin_wifi');
    final file = File('${dir.path}${Platform.pathSeparator}profile.xml');
    try {
      await file.writeAsString(xml);
      var add = await Process.run(
          'netsh', ['wlan', 'add', 'profile', 'filename=${file.path}', 'user=current']);
      if (add.exitCode != 0) {
        // Baadhi ya Windows hazikubali user=current: jaribu kwa watumiaji wote.
        add = await Process.run('netsh', ['wlan', 'add', 'profile', 'filename=${file.path}']);
      }
      if (add.exitCode != 0) {
        return tr('Imeshindwa kuhifadhi profile ya Wi-Fi: {0}', ['${add.stdout}${add.stderr}']).trim();
      }
    } finally {
      try {
        await dir.delete(recursive: true); // futa faili lenye password
      } catch (_) {}
    }

    // Jaribu kuunganika mara kadhaa: mtandao mpya (hotspot ya simu) huchelewa kuonekana kwenye
    // orodha ya Windows. Profile ni ya "hidden" kwa hiyo Windows inautafuta moja kwa moja.
    final end = DateTime.now().add(timeout);
    String lastErr = '';
    while (DateTime.now().isBefore(end)) {
      final con = await Process.run('netsh', ['wlan', 'connect', 'name=$ssid', 'ssid=$ssid']);
      if (con.exitCode != 0) lastErr = '${con.stdout}${con.stderr}'.trim();
      for (var i = 0; i < 12; i++) {
        if (await _connectedTo(ssid)) return null;
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      // Lazimisha Windows isasishe orodha ya mitandao kabla ya jaribio linalofuata.
      try {
        await Process.run('netsh', ['wlan', 'show', 'networks', 'mode=bssid']);
      } catch (_) {}
    }
    return tr('Imeshindwa kuunganika: {0}', [lastErr]).trim();
  }

  /// Kweli kama kadi ya Wi-Fi sasa imeunganika kwenye [ssid].
  static Future<bool> _connectedTo(String ssid) async {
    try {
      final r = await Process.run('netsh', ['wlan', 'show', 'interfaces']);
      final out = '${r.stdout}';
      for (final line in out.split(RegExp(r'\r?\n'))) {
        final m = RegExp(r'^\s*SSID\s*:\s*(.*?)\s*$').firstMatch(line);
        if (m != null && m.group(1) == ssid) return true;
      }
    } catch (_) {}
    return false;
  }

  static const String _radioScript = r'''
$ErrorActionPreference = 'Stop'
try {
  Add-Type -AssemblyName System.Runtime.WindowsRuntime
  $asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
  function Await($op, $type) { $t = $asTask.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(-1) | Out-Null; $t.Result }
  [Windows.Devices.Radios.Radio,Windows.System.Devices,ContentType=WindowsRuntime] | Out-Null
  [Windows.Devices.Radios.RadioAccessStatus,Windows.System.Devices,ContentType=WindowsRuntime] | Out-Null
  [Windows.Devices.Radios.RadioState,Windows.System.Devices,ContentType=WindowsRuntime] | Out-Null
  Await ([Windows.Devices.Radios.Radio]::RequestAccessAsync()) ([Windows.Devices.Radios.RadioAccessStatus]) | Out-Null
  $radios = Await ([Windows.Devices.Radios.Radio]::GetRadiosAsync()) ([System.Collections.Generic.IReadOnlyList[Windows.Devices.Radios.Radio]])
  $wifi = $radios | Where-Object { $_.Kind -eq 'WiFi' } | Select-Object -First 1
  if (-not $wifi) { 'NONE'; exit 0 }
  if ($wifi.State -eq 'On') { 'ON'; exit 0 }
  $r = Await ($wifi.SetStateAsync([Windows.Devices.Radios.RadioState]::On)) ([Windows.Devices.Radios.RadioAccessStatus])
  if ("$r" -eq 'Allowed') { 'TURNED_ON' } else { "DENIED:$r" }
} catch { "ERROR:$($_.Exception.Message)" }
''';

  /// Washa redio ya Wi-Fi ya Windows (kama imezimwa kwa swichi ya programu / Airplane mode).
  /// Inarudisha null ikifanikiwa, 'no_wifi' kama hakuna kadi ya Wi-Fi, au 'wifi_off' ikishindikana
  /// (mf. swichi ya vifaa/kibodi imezima Wi-Fi, ambayo programu haiwezi kuiwasha).
  static Future<String?> ensureRadioOn() async {
    if (!Platform.isWindows) return null;
    try {
      final r = await Process.run('powershell',
              ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', _radioScript])
          .timeout(const Duration(seconds: 25));
      final out = '${r.stdout}'.trim();
      if (out == 'ON') return null;
      if (out == 'TURNED_ON') {
        await Future<void>.delayed(const Duration(seconds: 4)); // subiri kadi ianze
        return null;
      }
      if (out == 'NONE') return 'no_wifi';
      return 'wifi_off';
    } catch (_) {
      return 'wifi_off';
    }
  }
}
