import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class Job {
  final String id;
  final String status;
  final int progress;
  final String? title;
  final String? filename;
  final int? bytes;
  final String? downloadUrl;
  final String? error;

  Job({
    required this.id,
    required this.status,
    required this.progress,
    this.title,
    this.filename,
    this.bytes,
    this.downloadUrl,
    this.error,
  });

  factory Job.fromJson(Map<String, dynamic> m) => Job(
        id: (m['id'] ?? '').toString(),
        status: (m['status'] ?? 'queued').toString(),
        progress: (m['progress'] is num) ? (m['progress'] as num).toInt() : 0,
        title: m['title']?.toString(),
        filename: m['filename']?.toString(),
        bytes: (m['bytes'] is num) ? (m['bytes'] as num).toInt() : null,
        downloadUrl: m['download_url']?.toString(),
        error: m['error']?.toString(),
      );
}

class Api {
  static const String base = 'https://dl.velto.cyou';

  static Future<Job> create(String url, String format) async {
    final r = await http
        .post(
          Uri.parse('$base/api/jobs'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'url': url, 'format': format}),
        )
        .timeout(const Duration(seconds: 30));
    final Map<String, dynamic> m =
        jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (r.statusCode >= 400) {
      throw ApiException((m['error'] ?? 'خطأ ${r.statusCode}').toString());
    }
    return Job.fromJson(m);
  }

  static Future<Job> get(String id) async {
    final r = await http
        .get(Uri.parse('$base/api/jobs/$id'))
        .timeout(const Duration(seconds: 30));
    final Map<String, dynamic> m =
        jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (r.statusCode >= 400) {
      throw ApiException((m['error'] ?? 'خطأ ${r.statusCode}').toString());
    }
    return Job.fromJson(m);
  }
}
