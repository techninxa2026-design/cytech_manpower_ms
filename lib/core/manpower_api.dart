import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// HTTPS-only transport for Cytech's production Manpower API.
/// No device seed records, default passwords or client-side role grants.
class ManpowerApiException implements Exception {
  ManpowerApiException(this.status, this.message);
  final int status;
  final String message;
  @override String toString() => message;
}

class ManpowerApi {
  ManpowerApi({String? baseUrl})
      : baseUrl = baseUrl ??
            const String.fromEnvironment('CYTECH_MANPOWER_API_BASE',
                defaultValue: 'https://cytechbd.com/api/v1/manpower') {
    if (Uri.parse(this.baseUrl).scheme != 'https') {
      throw ArgumentError('Production API connections must use HTTPS.');
    }
  }
  final String baseUrl;
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20);
  String? token;

  Future<dynamic> request(String method, String path, {Object? body}) async {
    final req = await _client.openUrl(method, Uri.parse('$baseUrl$path'))
        .timeout(const Duration(seconds: 25));
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    req.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    if (token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      req.add(utf8.encode(jsonEncode(body)));
    }
    return _readResponse(req);
  }

  Future<dynamic> multipart(String path, Map<String, String> fields,
      {required String fileField, required String filePath}) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw ManpowerApiException(0, 'Work Permit photo is not available.');
    }
    final boundary = 'cytech-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1000000)}';
    final req = await _client.postUrl(Uri.parse('$baseUrl$path'))
        .timeout(const Duration(seconds: 25));
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    req.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    req.headers.set(HttpHeaders.contentTypeHeader, 'multipart/form-data; boundary=$boundary');
    if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    for (final item in fields.entries) {
      req.add(utf8.encode('--$boundary\r\n'
          'Content-Disposition: form-data; name="${item.key}"\r\n\r\n'
          '${item.value}\r\n'));
    }
    final header = await file.openRead(0, 12)
        .fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    final isPng = header.length >= 8 &&
        header[0] == 137 && header[1] == 80 && header[2] == 78 && header[3] == 71;
    final isWebp = header.length >= 12 &&
        String.fromCharCodes(header.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(header.sublist(8, 12)) == 'WEBP';
    final mime = isPng ? 'image/png' : isWebp ? 'image/webp' : 'image/jpeg';
    final ext = isPng ? '.png' : isWebp ? '.webp' : '.jpg';
    req.add(utf8.encode('--$boundary\r\n'
        'Content-Disposition: form-data; name="$fileField"; filename="upload$ext"\r\n'
        'Content-Type: $mime\r\n\r\n'));
    await req.addStream(file.openRead());
    req.add(utf8.encode('\r\n--$boundary--\r\n'));
    return _readResponse(req);
  }

  Future<List<int>> bytes(String path) async {
    final req = await _client.getUrl(Uri.parse('$baseUrl$path'))
        .timeout(const Duration(seconds: 25));
    if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    final response = await req.close().timeout(const Duration(seconds: 60));
    final bytes = await response.fold<List<int>>(<int>[], (buffer, segment) => buffer..addAll(segment));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ManpowerApiException(response.statusCode, 'Unable to download private evidence.');
    }
    return bytes;
  }

  Future<dynamic> _readResponse(HttpClientRequest req) async {
    final response = await req.close().timeout(const Duration(seconds: 60));
    final raw = await utf8.decoder.bind(response).join();
    dynamic data;
    try { data = raw.isEmpty ? null : jsonDecode(raw); }
    on FormatException { data = null; }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'Server request failed (HTTP ${response.statusCode}).';
      if (data is Map) {
        message = (data['error'] ?? data['detail'] ?? data['title'] ?? message).toString();
      }
      throw ManpowerApiException(response.statusCode, message);
    }
    return data;
  }

  void dispose() => _client.close(force: true);
}
