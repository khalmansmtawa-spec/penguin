import 'dart:io';

import 'package:open_filex/open_filex.dart';
import 'package:permission_handler/permission_handler.dart';

import 'history.dart';
import 'incoming.dart';

enum FileKind { image, text, pdf, video, audio, archive, other }

/// Ufikiaji wa faili zote: kuvinjari hifadhi ya kifaa, kutambua aina ya faili,
/// na kuzifungua (ndani ya app au kwa app ya mfumo).
class FileAccess {
  /// Mahali Android inapohifadhi faili zilizopokelewa (NEW RECEIVED kwenye hifadhi ya simu).
  static const String androidReceivedDir = '/storage/emulated/0/NEW RECEIVED';

  static const _images = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'wbmp'};
  static const _text = {
    'txt', 'md', 'json', 'csv', 'tsv', 'log', 'xml', 'html', 'htm', 'css', 'js', 'ts',
    'dart', 'kt', 'java', 'py', 'yaml', 'yml', 'ini', 'cfg', 'conf', 'sh', 'bat', 'ps1',
    'sql', 'srt', 'properties', 'gradle', 'c', 'h', 'cpp', 'cs', 'go', 'rs', 'php', 'rtf',
  };
  static const _video = {'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', '3gp', 'm4v', 'mpg', 'mpeg', 'm2ts', 'mts', 'ogv', 'vob', 'asf', 'rm', 'rmvb', 'f4v'};
  static const _audio = {'mp3', 'wav', 'aac', 'm4a', 'ogg', 'flac', 'opus', 'wma', 'amr', 'aiff', 'aif', 'ape', 'wv', 'mka', 'mp2', 'ac3', 'weba'};
  static const _archive = {'zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz'};

  static String extOf(String path) {
    final n = baseName(path);
    final i = n.lastIndexOf('.');
    if (i <= 0 || i == n.length - 1) return '';
    return n.substring(i + 1).toLowerCase();
  }

  static String baseName(String path) {
    final parts = path.split(RegExp(r'[\\/]')).where((e) => e.isNotEmpty).toList();
    return parts.isEmpty ? path : parts.last;
  }

  static FileKind kindOf(String path) {
    final e = extOf(path);
    if (_images.contains(e)) return FileKind.image;
    if (_text.contains(e)) return FileKind.text;
    if (e == 'pdf') return FileKind.pdf;
    if (_video.contains(e)) return FileKind.video;
    if (_audio.contains(e)) return FileKind.audio;
    if (_archive.contains(e)) return FileKind.archive;
    return FileKind.other;
  }

  /// Ruhusa ya "All files access" (Android). Kwenye Windows haihitajiki.
  static Future<bool> hasAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      if (await Permission.manageExternalStorage.isGranted) return true;
      return await Permission.storage.isGranted;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      if (await Permission.manageExternalStorage.isGranted) return true;
      final st = await Permission.manageExternalStorage.request();
      if (st.isGranted) return true;
      final s2 = await Permission.storage.request();
      return s2.isGranted;
    } catch (_) {
      return false;
    }
  }

  /// Hifadhi kuu za kifaa (simu/tablet: storage ya ndani + SD card; Windows: drives zote).
  static List<Directory> roots() {
    final out = <Directory>[];
    if (Platform.isAndroid) {
      final internal = Directory('/storage/emulated/0');
      if (internal.existsSync()) out.add(internal);
      try {
        for (final e in Directory('/storage').listSync(followLinks: false)) {
          final n = baseName(e.path);
          if (e is Directory && n != 'emulated' && n != 'self') out.add(Directory(e.path));
        }
      } catch (_) {}
    } else if (Platform.isWindows) {
      for (var c = 65; c <= 90; c++) {
        final d = Directory('${String.fromCharCode(c)}:\\');
        try {
          if (d.existsSync()) out.add(d);
        } catch (_) {}
      }
    }
    return out;
  }

  /// Njia za mkato kwenda folda zinazotumika sana.
  static List<Directory> shortcuts() {
    final out = <Directory>[];
    if (Platform.isAndroid) {
      for (final n in ['NEW RECEIVED', 'Download', 'DCIM', 'Pictures', 'Documents', 'Movies', 'Music']) {
        final d = Directory('/storage/emulated/0/$n');
        try {
          if (d.existsSync()) out.add(d);
        } catch (_) {}
      }
    } else if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'];
      if (home != null) {
        for (final n in ['Desktop\\NEW RECEIVED', 'Downloads', 'Documents', 'Desktop', 'Pictures', 'Videos', 'Music']) {
          final d = Directory('$home\\$n');
          try {
            if (d.existsSync()) out.add(d);
          } catch (_) {}
        }
      }
    }
    return out;
  }

  static bool isDir(FileSystemEntity e) {
    if (e is Directory) return true;
    if (e is Link) {
      try {
        return FileSystemEntity.isDirectorySync(e.path);
      } catch (_) {}
    }
    return false;
  }

  /// Orodha ya vilivyomo kwenye folda (folda kwanza, kisha faili; zote zinaonekana, hata zilizofichwa).
  static Future<List<FileSystemEntity>> list(Directory d) async {
    final items = <FileSystemEntity>[];
    Object? firstError;
    await for (final e in d.list(followLinks: false).handleError((Object err) {
      firstError ??= err;
    })) {
      items.add(e);
    }
    if (items.isEmpty && firstError != null) throw firstError!;
    items.sort((a, b) {
      final da = isDir(a), db = isDir(b);
      if (da != db) return da ? -1 : 1;
      return baseName(a.path).toLowerCase().compareTo(baseName(b.path).toLowerCase());
    });
    return items;
  }

  /// Njia kamili ya faili lililopokelewa (rekodi za zamani hazikuwa na njia, kwa hiyo tunakisia).
  static Future<String?> pathFor(HistoryEntry e) async {
    if (e.path != null && e.path!.isNotEmpty) return e.path;
    if (e.name.isEmpty) return null;
    if (Platform.isAndroid) {
      final candidates = [
        '$androidReceivedDir/${e.name}',
        '/storage/emulated/0/Download/NEW RECEIVED/${e.name}',
        '/storage/emulated/0/Download/PENGUIN/${e.name}',
      ];
      for (final c in candidates) {
        try {
          if (File(c).existsSync()) return c;
        } catch (_) {}
      }
      return candidates.first;
    }
    try {
      final d = await resolveSaveDir();
      return '${d.path}${Platform.pathSeparator}${e.name.replaceAll('/', Platform.pathSeparator)}';
    } catch (_) {
      return null;
    }
  }

  /// Fungua faili kwa app ya mfumo (inafungua aina YOYOTE ya faili). Inarudisha null ikifanikiwa,
  /// au ujumbe wa kosa.
  static Future<String?> openExternal(String path) async {
    try {
      if (!File(path).existsSync()) return 'file_not_found';
      if (Platform.isAndroid) {
        final r = await OpenFilex.open(path);
        return r.type == ResultType.done ? null : (r.message.isEmpty ? 'cannot_open' : r.message);
      }
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [path], mode: ProcessStartMode.detached);
        return null;
      }
      return 'unsupported';
    } catch (e) {
      return e.toString();
    }
  }
}
