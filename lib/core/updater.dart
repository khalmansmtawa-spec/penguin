import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'i18n.dart';

/// Repo ya GitHub ("mtumiaji/jina"). Inawekwa na GitHub Actions wakati wa build
/// (--dart-define=UPDATE_REPO=...). Ikiwa tupu, usasishaji umezimwa.
const String kUpdateRepo = String.fromEnvironment('UPDATE_REPO');

const String kAndroidAsset = 'PENGUIN-android.apk';
const String kWindowsAsset = 'PENGUIN-Setup.exe';

enum UpdateStatus { disabled, upToDate, available, failed }

class UpdateInfo {
  UpdateInfo({
    required this.version,
    required this.assetName,
    required this.url,
    required this.size,
    this.sha256Hex,
    this.notes,
  });
  final String version;
  final String assetName;
  final String url;
  final int size;
  final String? sha256Hex;
  final String? notes;
}

class UpdateCheck {
  UpdateCheck(this.status, [this.info]);
  final UpdateStatus status;
  final UpdateInfo? info;
}

/// Linganisha matoleo kama "1.2.0" na "1.10.1". Inarudisha <0, 0 au >0.
int compareVersions(String a, String b) {
  List<int> parse(String v) => v
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split('+')
      .first
      .split('-')
      .first
      .split('.')
      .map((s) => int.tryParse(s) ?? 0)
      .toList();
  final x = parse(a), y = parse(b);
  final n = x.length > y.length ? x.length : y.length;
  for (var i = 0; i < n; i++) {
    final p = i < x.length ? x[i] : 0;
    final q = i < y.length ? y[i] : 0;
    if (p != q) return p.compareTo(q);
  }
  return 0;
}

/// Usasishaji wa kiotomatiki kupitia GitHub Releases.
class Updater {
  static const MethodChannel _ch = MethodChannel('penguin/update');

  static bool get supported =>
      kUpdateRepo.contains('/') && (Platform.isAndroid || Platform.isWindows);

  static Future<String> currentVersion() async {
    try {
      return (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      return '';
    }
  }

  /// Angalia kama kuna toleo jipya kwenye GitHub (inahitaji internet).
  static Future<UpdateCheck> check() async {
    if (!supported) return UpdateCheck(UpdateStatus.disabled);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final cur = await currentVersion();
      if (cur.isEmpty) return UpdateCheck(UpdateStatus.failed);
      final req = await client.getUrl(Uri.parse(
          'https://api.github.com/repos/$kUpdateRepo/releases/latest'));
      req.headers.set('User-Agent', 'PENGUIN-updater');
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) return UpdateCheck(UpdateStatus.failed);
      final m = jsonDecode(body);
      if (m is! Map) return UpdateCheck(UpdateStatus.failed);
      final tag = m['tag_name']?.toString() ?? '';
      if (tag.isEmpty) return UpdateCheck(UpdateStatus.failed);
      final remote = tag.replaceFirst(RegExp(r'^[vV]'), '');
      if (compareVersions(remote, cur) <= 0) {
        return UpdateCheck(UpdateStatus.upToDate);
      }
      final wanted = Platform.isAndroid ? kAndroidAsset : kWindowsAsset;
      final assets = m['assets'];
      if (assets is List) {
        for (final a in assets) {
          if (a is Map && a['name'] == wanted && a['browser_download_url'] != null) {
            final digest = a['digest']?.toString() ?? '';
            return UpdateCheck(
              UpdateStatus.available,
              UpdateInfo(
                version: remote,
                assetName: wanted,
                url: a['browser_download_url'].toString(),
                size: a['size'] is int ? a['size'] as int : 0,
                sha256Hex: digest.startsWith('sha256:') ? digest.substring(7) : null,
                notes: m['body']?.toString(),
              ),
            );
          }
        }
      }
      // Toleo jipya lipo lakini faili la jukwaa hili bado halijapakiwa.
      return UpdateCheck(UpdateStatus.failed);
    } catch (_) {
      return UpdateCheck(UpdateStatus.failed);
    } finally {
      client.close(force: true);
    }
  }

  /// Pakua installer/APK kwenye folda ya muda.
  static Future<File> download(
      UpdateInfo u, void Function(int got, int total) onProgress) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}${u.assetName}');
    if (await file.exists()) await file.delete();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(u.url));
      req.headers.set('User-Agent', 'PENGUIN-updater');
      final res = await req.close();
      if (res.statusCode != 200) throw Exception('http_${res.statusCode}');
      final total = res.contentLength > 0 ? res.contentLength : u.size;
      final sink = file.openWrite();
      var got = 0;
      try {
        await for (final chunk in res) {
          sink.add(chunk);
          got += chunk.length;
          onProgress(got, total);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (u.size > 0 && got != u.size) {
        await file.delete();
        throw Exception(tr('faili halijakamilika'));
      }
      final want = u.sha256Hex;
      if (want != null && want.isNotEmpty) {
        final got256 = (await sha256.bind(file.openRead()).first).toString();
        if (got256.toLowerCase() != want.toLowerCase()) {
          await file.delete();
          throw Exception(tr('faili limeharibika (sha256 hailingani)'));
        }
      }
      return file;
    } finally {
      client.close(force: true);
    }
  }

  /// Sakinisha. Android: 'started' au 'need_permission'.
  /// Windows: inaendesha installer kimya kimya na kufunga app (hairudi).
  static Future<String> install(File f) async {
    if (Platform.isAndroid) {
      final r = await _ch.invokeMethod<String>('installApk', {'path': f.path});
      return r ?? 'started';
    }
    if (Platform.isWindows) {
      await _installWindows(f);
      return 'started';
    }
    return 'unsupported';
  }

  static String _t(String sw) => tr(sw).replaceAll("'", "''");

  static String _ps(String v) => "'${v.replaceAll("'", "''")}'";

  static const String _updateScript = r'''
$ErrorActionPreference = 'Continue'
$Installer = __INSTALLER__
$AppExe = __APPEXE__
$AppPid = __PID__
$Log = __LOG__
$InstLog = __INSTLOG__
$Host.UI.RawUI.WindowTitle = '@@T0@@'
function L($m) {
  try { Add-Content -Path $Log -Value ("{0} {1}" -f (Get-Date -Format s), $m) } catch {}
  Write-Host $m
}
L '@@T1@@'
L '@@T2@@'
try {
  $p = Get-Process -Id $AppPid -ErrorAction Stop
  if (-not $p.WaitForExit(15000)) { $p.Kill(); $p.WaitForExit(5000) | Out-Null }
} catch {}
Get-Process -Name transfer -ErrorAction SilentlyContinue | ForEach-Object {
  try { if ($_.Path -eq $AppExe) { $_.Kill(); $_.WaitForExit(5000) | Out-Null } } catch {}
}
Start-Sleep -Seconds 1
$code = -1
try {
  L '@@T3@@'
  $silent = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS /FORCECLOSEAPPLICATIONS /SP- /LOG="' + $InstLog + '"'
  $proc = Start-Process -FilePath $Installer -ArgumentList $silent -Verb RunAs -Wait -PassThru -ErrorAction Stop
  $code = $proc.ExitCode
  L ("@@T4@@" + $code)
} catch {
  L ("@@T5@@" + $_.Exception.Message)
}
if ($code -ne 0) {
  L '@@T6@@'
  try {
    $proc = Start-Process -FilePath $Installer -Verb RunAs -Wait -PassThru -ErrorAction Stop
    $code = $proc.ExitCode
    L ("@@T7@@" + $code)
  } catch {
    L ("@@T8@@" + $_.Exception.Message)
  }
}
Start-Sleep -Seconds 6
if (-not (Get-Process -Name transfer -ErrorAction SilentlyContinue)) {
  if (Test-Path $AppExe) {
    L '@@T9@@'
    Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $AppExe + '"')
  }
}
if ($code -ne 0) {
  L ('@@T10@@' + $code + '@@T11@@' + $Log)
  Start-Sleep -Seconds 10
}
''';

  /// Windows: andika script ya msaidizi, iendeshe kwenye dirisha linaloonekana (ili ombi la
  /// UAC lionekane mbele), kisha funga app. Script inasubiri app ifungwe, inaendesha
  /// installer kwa ruhusa ya Administrator, ikishindwa inajaribu installer ya kawaida, na
  /// mwishowe inafungua PENGUIN tena. Kila hatua imeandikwa kwenye penguin-update.log.
  static Future<void> _installWindows(File installer) async {
    final tmp = installer.parent.path;
    final sep = Platform.pathSeparator;
    final scriptPath = '$tmp${sep}penguin-update.ps1';
    final logPath = '$tmp${sep}penguin-update.log';
    final script = _updateScript
        .replaceAll('__INSTALLER__', _ps(installer.path))
        .replaceAll('__APPEXE__', _ps(Platform.resolvedExecutable))
        .replaceAll('__PID__', '$pid')
        .replaceAll('__INSTLOG__', _ps('$logPath.installer.txt'))
        .replaceAll('__LOG__', _ps(logPath))
        .replaceAll('@@T0@@', _t('PENGUIN - Inasasisha'))
        .replaceAll('@@T1@@', _t('PENGUIN: Inasasisha programu. Usifunge dirisha hili.'))
        .replaceAll('@@T2@@', _t('Inasubiri PENGUIN ifungwe...'))
        .replaceAll('@@T3@@', _t('Kubali ruhusa ya Administrator (Yes) inapoombwa...'))
        .replaceAll('@@T4@@', _t('Installer (kimya) exit code: '))
        .replaceAll('@@T5@@', _t('Installer (kimya) imeshindwa kuanza: '))
        .replaceAll('@@T6@@', _t('Inajaribu installer ya kawaida (fuata maelekezo kwenye dirisha lake)...'))
        .replaceAll('@@T7@@', _t('Installer (kawaida) exit code: '))
        .replaceAll('@@T8@@', _t('Installer (kawaida) imeshindwa kuanza: '))
        .replaceAll('@@T9@@', _t('Inafungua PENGUIN...'))
        .replaceAll('@@T10@@', _t('Usasishaji haukukamilika (code '))
        .replaceAll('@@T11@@', _t('). Maelezo: '));
    await File(scriptPath).writeAsString(script);
    await Process.start(
      'cmd.exe',
      ['/c', 'start', '', 'powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', scriptPath],
      mode: ProcessStartMode.detached,
    );
    await Future<void>.delayed(const Duration(seconds: 2));
    exit(0);
  }
}
