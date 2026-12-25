import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'velto_theme.dart';

const String kRepo = 'FOZO-code/velto-downloader';
const String kReleasesApi = 'https://api.github.com/repos/$kRepo/releases/latest';

class ReleaseInfo {
  final String version;
  final String? apkUrl;
  final int apkSize;
  final String? zipUrl;
  final int zipSize;
  ReleaseInfo(this.version, this.apkUrl, this.apkSize, this.zipUrl, this.zipSize);
}

/// مقارنة إصدارات حقيقية: 1.10.0 أكبر من 1.9.9، والمساواة مش تحديث.
bool isNewer(String remote, String local) {
  List<int> parse(String v) => v
      .replaceAll(RegExp(r'^v'), '')
      .split(RegExp(r'[.+-]'))
      .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
  final a = parse(remote);
  final b = parse(local);
  final n = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

class Updater {
  /// بترجع نسخة البرنامج المثبتة فعليًا (مش ثابت في الكود).
  static Future<String> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version.isEmpty ? '0.0.0' : info.version;
  }

  static Future<ReleaseInfo?> latest() async {
    final r = await http.get(
      Uri.parse(kReleasesApi),
      headers: {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) return null;
    final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final tag = (m['tag_name'] ?? '').toString();
    if (tag.isEmpty) return null;
    String? apk;
    int apkSize = 0;
    String? zip;
    int zipSize = 0;
    for (final a in (m['assets'] as List? ?? const [])) {
      final name = (a['name'] ?? '').toString().toLowerCase();
      final url = (a['browser_download_url'] ?? '').toString();
      final size = (a['size'] is num) ? (a['size'] as num).toInt() : 0;
      if (name.endsWith('.apk')) {
        apk = url;
        apkSize = size;
      } else if (name.endsWith('.zip')) {
        zip = url;
        zipSize = size;
      }
    }
    return ReleaseInfo(tag.replaceFirst(RegExp(r'^v'), ''), apk, apkSize, zip, zipSize);
  }

  static Future<void> check(BuildContext context, {bool manual = false}) async {
    final installed = await currentVersion();
    ReleaseInfo? rel;
    try {
      rel = await latest();
    } catch (_) {
      rel = null;
    }
    if (!context.mounted) return;
    if (rel == null) {
      if (manual) _toast(context, 'تعذر التحقق من التحديث.');
      return;
    }
    final r = rel;
    if (!isNewer(r.version, installed)) {
      if (manual) _toast(context, 'أنت على أحدث إصدار ($installed).');
      return;
    }
    final size = Platform.isAndroid ? r.apkSize : r.zipSize;
    final url = Platform.isAndroid ? r.apkUrl : r.zipUrl;
    if (url == null || url.isEmpty) return;
    final mb = (size / 1048576).toStringAsFixed(1);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(C.r)),
        title: Text('تحديث متاح — ${r.version}',
            style: const TextStyle(
                color: C.text, fontFamily: kSans, fontWeight: FontWeight.w600)),
        content: Text('حجم التحديث $mb ميجا. التحميل هيتم جوه البرنامج.',
            style: const TextStyle(color: C.muted, fontFamily: kSans)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('لاحقًا',
                style: TextStyle(color: C.muted, fontFamily: kSans)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('حدث الآن',
                style: TextStyle(
                    color: C.text,
                    fontFamily: kSans,
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (go == true) await _install(url, r.version);
  }

  static void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  static Future<void> _install(String url, String version) async {
    final dir = await getTemporaryDirectory();
    if (Platform.isAndroid) {
      final file = File('${dir.path}/velto-$version.apk');
      await _download(url, file);
      await OpenFilex.open(file.path,
          type: 'application/vnd.android.package-archive');
      return;
    }
    // Windows: نزّل الـ zip، فكّه، واستبدل الملفات بعد ما البرنامج يقفل.
    final zip = File('${dir.path}/velto-$version.zip');
    await _download(url, zip);
    final outDir = Directory('${dir.path}/velto-$version');
    if (await outDir.exists()) await outDir.delete(recursive: true);
    await outDir.create(recursive: true);
    final bytes = await zip.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final name = f.name.split('/').last;
      if (name.isEmpty) continue;
      final target = File('${outDir.path}${Platform.pathSeparator}$name');
      await target.writeAsBytes(f.content as List<int>);
    }
    final exePath = Platform.resolvedExecutable;
    final exeDir = File(exePath).parent.path;
    final bat = File('${dir.path}${Platform.pathSeparator}velto-apply.bat');
    final script = [
      '@echo off',
      'timeout /t 2 /nobreak >nul',
      'xcopy /Y /E "${outDir.path}\\*" "$exeDir\\" >nul',
      'start "" "$exePath"',
      'rmdir /s /q "${outDir.path}"',
      'del "%~f0"',
    ].join('\r\n');
    await bat.writeAsString(script);
    await Process.start('cmd', ['/c', 'start', '/min', '/b', bat.path],
        mode: ProcessStartMode.detached);
    exit(0);
  }

  static Future<void> _download(String url, File target) async {
    final client = http.Client();
    final req = http.Request('GET', Uri.parse(url));
    final res = await client.send(req);
    final sink = target.openWrite();
    await res.stream.pipe(sink);
    await sink.close();
    client.close();
  }
}
