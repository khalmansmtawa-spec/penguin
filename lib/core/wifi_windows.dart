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
      {bool autoReconnect = true}) async {
    if (!Platform.isWindows) return tr('Inapatikana Windows pekee.');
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
        return tr('Imeshindwa kuhifadhi profile ya Wi-Fi: {0}', ['${add.stdout}${add.stderr}']).trim();
      }
    } finally {
      try {
        await dir.delete(recursive: true); // futa faili lenye password
      } catch (_) {}
    }

    final con = await Process.run('netsh', ['wlan', 'connect', 'name=$ssid']);
    if (con.exitCode != 0) {
      return tr('Imeshindwa kuunganika: {0}', ['${con.stdout}${con.stderr}']).trim();
    }
    // netsh hurudisha 0 hata kabla ya kuunganika: thibitisha SSID kweli.
    final line = RegExp('^\\s*SSID\\s*:\\s*${RegExp.escape(ssid)}\\s*\$', multiLine: true);
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      final st = await Process.run('netsh', ['wlan', 'show', 'interfaces']);
      if (line.hasMatch('${st.stdout}'.replaceAll('\r', ''))) return null;
    }
    return tr('Imeshindwa kuunganika: {0}', [ssid]);
  }

  /// Majina ya Wi-Fi yanayoonekana sasa (netsh). Orodha tupu kama imeshindikana.
  static Future<List<String>> visibleSsids() async {
    if (!Platform.isWindows) return <String>[];
    try {
      final r = await Process.run('netsh', ['wlan', 'show', 'networks'])
          .timeout(const Duration(seconds: 8));
      final out = '${r.stdout}'.replaceAll('\r', '');
      final re = RegExp(r'^\s*SSID\s+\d+\s*:\s*(.*)$', multiLine: true);
      return re.allMatches(out).map((m) => m.group(1)!.trim()).where((e) => e.isNotEmpty).toList();
    } catch (_) {
      return <String>[];
    }
  }

  static Process? _ap;

  /// Kompyuta inawasha hotspot yake (Wi-Fi Direct, bila internet).
  static Future<String?> startHotspot(String ssid, String pass) async {
    await stopHotspot();
    const script = r'''
try {
  [Windows.Devices.WiFiDirect.WiFiDirectAdvertisementPublisher,Windows.Devices.WiFiDirect,ContentType=WindowsRuntime] | Out-Null
  [Windows.Security.Credentials.PasswordCredential,Windows.Security.Credentials,ContentType=WindowsRuntime] | Out-Null
  $p = New-Object Windows.Devices.WiFiDirect.WiFiDirectAdvertisementPublisher
  $a = $p.Advertisement
  $a.IsAutonomousGroupOwnerEnabled = $true
  $a.LegacySettings.IsEnabled = $true
  $a.LegacySettings.Ssid = $env:PG_SSID
  $c = New-Object Windows.Security.Credentials.PasswordCredential
  $c.Password = $env:PG_PASS
  $a.LegacySettings.Passphrase = $c
  $p.Start()
  Start-Sleep 2
  if ("$($p.Status)" -ne 'Started') { 'FAIL'; exit 1 }
  'OK'
  [Console]::In.ReadLine() | Out-Null
  $p.Stop()
} catch { 'FAIL' }
''';
    try {
      final proc = await Process.start('powershell', ['-NoProfile', '-Command', script],
          environment: {'PG_SSID': ssid, 'PG_PASS': pass});
      _ap = proc;
      proc.stderr.drain<void>();
      final first = await proc.stdout
          .transform(const SystemEncoding().decoder)
          .first
          .timeout(const Duration(seconds: 20));
      if (first.trim().startsWith('OK')) return null;
    } catch (_) {}
    await stopHotspot();
    return 'unsupported';
  }

  static Future<void> stopHotspot() async {
    _ap?.kill();
    _ap = null;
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
