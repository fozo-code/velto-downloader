import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'updater.dart';
import 'velto_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VeltoApp());
}

class VeltoApp extends StatelessWidget {
  const VeltoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Velto Downloader',
      debugShowCheckedModeBanner: false,
      theme: veltoTheme(),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const MethodChannel _share = MethodChannel('velto/share');

  final TextEditingController _url = TextEditingController();
  String _format = 'video';
  bool _busy = false;
  double _progress = 0;
  String _status = 'جاهز — الصق لينك واختار الصيغة، وبعدها اضغط تحميل.';
  String? _savedPath;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readSharedText();
      Updater.check(context);
    });
  }

  Future<void> _readSharedText() async {
    if (!Platform.isAndroid) return;
    try {
      final text = await _share.invokeMethod<String>('getInitialText');
      if (text != null && text.isNotEmpty && mounted) {
        _url.text = text;
        _url.selection = TextSelection.collapsed(offset: text.length);
        setState(() {});
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  void _say(String msg, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = msg;
      _isError = error;
    });
  }

  Future<void> _start() async {
    if (_busy) return;
    final url = _url.text.trim();
    if (url.isEmpty) {
      _say('حط لينك الأول.', error: true);
      return;
    }
    setState(() {
      _busy = true;
      _progress = 0;
      _savedPath = null;
      _isError = false;
      _status = 'جاري التجهيز...';
    });
    try {
      Job job = await Api.create(url, _format);
      final id = job.id;
      for (var i = 0; i < 600; i++) {
        if (!mounted) return;
        if (job.status == 'done') {
          await _fetch(job);
          return;
        }
        if (job.status == 'error') {
          throw ApiException(job.error ?? 'فشل التحميل');
        }
        final title = job.title == null ? '' : '«${job.title}» — ';
        final label = job.status == 'queued'
            ? 'في الطابور...'
            : '$titleجاري التحميل ${job.progress}%';
        if (mounted) {
          setState(() {
            _progress = (job.progress / 100).clamp(0, 1).toDouble();
            _status = label;
          });
        }
        await Future.delayed(const Duration(milliseconds: 1200));
        job = await Api.get(id);
      }
      throw ApiException('انتهى الوقت من غير نتيجة');
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _isError = true;
          _status = e.toString().replaceFirst('ApiException: ', '');
        });
      }
    }
  }

  Future<Directory> _downloadDir() async {
    Directory base;
    if (Platform.isAndroid) {
      base = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
    } else {
      base = await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
    }
    final dir = Directory('${base.path}${Platform.pathSeparator}Velto');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _fetch(Job job) async {
    final url = job.downloadUrl;
    if (url == null || url.isEmpty) throw ApiException('الملف مش موجود');
    final name = (job.filename == null || job.filename!.isEmpty)
        ? 'velto-file'
        : job.filename!;
    final dir = await _downloadDir();
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(url)));
      final total = res.contentLength ?? job.bytes ?? 0;
      final sink = file.openWrite();
      var got = 0;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0 && mounted) {
          setState(() {
            _progress = (got / total).clamp(0, 1).toDouble();
            _status = 'جاري الحفظ ${(got * 100 / total).round()}%';
          });
        }
      }
      await sink.close();
    } finally {
      client.close();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = 1;
      _isError = false;
      _savedPath = file.path;
      _status = 'تم الحفظ: $name';
    });
  }

  Future<void> _openSaved() async {
    final path = _savedPath;
    if (path == null) return;
    if (Platform.isWindows) {
      await Process.run('explorer', [path]);
      return;
    }
    await OpenFilex.open(path);
  }

  Widget _formatChip(String value, String label) {
    final selected = _format == value;
    return Expanded(
      child: GestureDetector(
        onTap: _busy ? null : () => setState(() => _format = value),
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? C.surface3 : C.surface2,
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: selected ? C.accentSoft : C.line),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? C.text : C.muted,
              fontFamily: kSans,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.bg,
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    const Text(
                      'Velto Downloader',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: C.text,
                        fontFamily: kSans,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'يوتيوب، تيك توك، إنستجرام، فيسبوك، ريديت، ثريدز — من غير علامة مائية',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: C.muted, fontFamily: kSans, fontSize: 13),
                    ),
                    const SizedBox(height: 18),
                    SoftCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: C.surface2,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: C.line),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: TextField(
                              controller: _url,
                              enabled: !_busy,
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                  color: C.text, fontFamily: kSans, fontSize: 15),
                              decoration: const InputDecoration(
                                hintText: 'الصق لينك الفيديو هنا',
                                hintStyle: TextStyle(
                                    color: C.muted, fontFamily: kSans),
                                border: InputBorder.none,
                                contentPadding:
                                    EdgeInsets.symmetric(vertical: 16),
                              ),
                              onSubmitted: (_) => _start(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              _formatChip('video', 'فيديو MP4'),
                              const SizedBox(width: 10),
                              _formatChip('mp3', 'صوت MP3'),
                            ],
                          ),
                          const SizedBox(height: 14),
                          PillButton(
                            label: _busy ? 'جاري التحميل...' : 'تحميل',
                            light: true,
                            expand: true,
                            onTap: _busy ? null : _start,
                          ),
                          if (_busy) ...[
                            const SizedBox(height: 16),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: _progress == 0 ? null : _progress,
                                minHeight: 6,
                                backgroundColor: C.surface3,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                    C.accent),
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            _status,
                            style: TextStyle(
                              color: _isError ? C.danger : C.muted,
                              fontFamily: kSans,
                              fontSize: 14,
                              height: 1.5,
                            ),
                          ),
                          if (_savedPath != null) ...[
                            const SizedBox(height: 10),
                            PillButton(
                              label: 'فتح الملف',
                              bg: C.surface2,
                              height: 46,
                              expand: true,
                              onTap: _openSaved,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Center(
                      child: TextButton(
                        onPressed: () => Updater.check(context, manual: true),
                        child: const Text(
                          'التحقق من التحديثات',
                          style: TextStyle(
                              color: C.muted, fontFamily: kSans, fontSize: 13),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'للاستخدام الشخصي فقط. بعض المنصات بتمنع التحميل في شروط الاستخدام.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: C.muted, fontFamily: kSans, fontSize: 11.5),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
