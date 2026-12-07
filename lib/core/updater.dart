import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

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
        throw Exception('faili halijakamilika');
      }
      final want = u.sha256Hex;
      if (want != null && want.isNotEmpty) {
        final got256 = (await sha256.bind(file.openRead()).first).toString();
        if (got256.toLowerCase() != want.toLowerCase()) {
          await file.delete();
          throw Exception('faili limeharibika (sha256 hailingani)');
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
      final path = f.path.replaceAll("'", "''");
      // Start-Process -Verb RunAs inaomba UAC (installer inaweka firewall rule).
      await Process.start(
        'powershell',
        [
          '-NoProfile',
          '-WindowStyle',
          'Hidden',
          '-Command',
          "Start-Process -FilePath '$path' -ArgumentList "
              "'/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CLOSEAPPLICATIONS' -Verb RunAs",
        ],
        mode: ProcessStartMode.detached,
      );
      await Future<void>.delayed(const Duration(seconds: 3));
      exit(0);
    }
    return 'unsupported';
  }
}
