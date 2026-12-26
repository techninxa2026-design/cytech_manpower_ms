import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// HTTPS-only transport for Cytech's production Manpower API.
/// No device seed records, default passwords or client-side role grants.
class ManpowerApiException implements Exception {
  ManpowerApiException(this.status, this.message);
  final int status;
  final String message;
  @override String toString() => message;
}

class ManpowerApi {
  static const productionBaseUrl = 'https://cytechbd.com/api/v1/manpower';

  ManpowerApi({String? baseUrl})
      : baseUrl = baseUrl ?? productionBaseUrl {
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
    return multipartRequest('POST', path, fields,
        files: {fileField: filePath});
  }

  /// Sends authenticated multipart form data for admin inventory CRUD.
  /// The API validates image content again on the server; the client performs
  /// the same signature and size checks to give immediate, clear feedback.
  Future<dynamic> multipartRequest(String method, String path,
      Map<String, String> fields, {required Map<String, String> files}) async {
    if (files.isEmpty && fields.isEmpty) {
      throw ArgumentError('Multipart requests must contain a field or a file.');
    }
    final boundary = 'cytech-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1000000)}';
    final req = await _client.openUrl(method.toUpperCase(), Uri.parse('$baseUrl$path'))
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
    final fileEntries = files.entries.toList();
    for (var fileNumber = 0; fileNumber < fileEntries.length; fileNumber++) {
      final entry = fileEntries[fileNumber];
      final file = File(entry.value);
      if (!await file.exists()) {
        throw ManpowerApiException(0, 'Selected image is no longer available. Choose it again.');
      }
      final permit=entry.key=='permit'&&(path=='/attendance/scan'||path=='/attendance/publish');
      final limitMb=permit?20:5;
      if (await file.length() > limitMb * 1024 * 1024) {
        throw ManpowerApiException(0, 'Images must be $limitMb MB or smaller.');
      }
      final header = await file.openRead(0, 12)
          .fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      final isJpeg = header.length >= 3 &&
          header[0] == 0xff && header[1] == 0xd8 && header[2] == 0xff;
      final isPng = header.length >= 8 &&
          header[0] == 137 && header[1] == 80 && header[2] == 78 && header[3] == 71 &&
          header[4] == 13 && header[5] == 10 && header[6] == 26 && header[7] == 10;
      final isWebp = header.length == 12 &&
          String.fromCharCodes(header.sublist(0, 4)) == 'RIFF' &&
          String.fromCharCodes(header.sublist(8, 12)) == 'WEBP';
      if (!isJpeg && !isPng && !isWebp) {
        throw ManpowerApiException(0, 'Choose a valid JPG, PNG or WEBP image.');
      }
      final mime = isJpeg ? 'image/jpeg' : isPng ? 'image/png' : 'image/webp';
      final ext = isJpeg ? '.jpg' : isPng ? '.png' : '.webp';
      req.add(utf8.encode('--$boundary\r\n'
          'Content-Disposition: form-data; name="${entry.key}"; filename="image$fileNumber$ext"\r\n'
          'Content-Type: $mime\r\n\r\n'));
      await req.addStream(file.openRead());
      if (fileNumber < fileEntries.length - 1) req.add(utf8.encode('\r\n'));
    }
    req.add(utf8.encode(files.isEmpty
        ? '--$boundary--\r\n'
        : '\r\n--$boundary--\r\n'));
    return _readResponse(req);
  }

  /// Private Work Event document upload. Unlike inventory photos, this accepts
  /// PDF/Word/TXT as well as images, with server-side signature checks.
  Future<dynamic> multipartWorkEvent(String path,Map<String,String> fields,
      {Uint8List? documentBytes,String? documentName}) async {
    const limit=5*1024*1024;
    if(documentBytes!=null&&(documentBytes.isEmpty||documentBytes.length>limit))
      throw ManpowerApiException(0,'Document must be no more than 5 MB.');
    final fileName=(documentName??'').replaceAll(RegExp(r'[/\\\x00-\x1f]'),'_');
    if(documentBytes!=null&&fileName.isEmpty)
      throw ManpowerApiException(0,'Document name is required.');
    final boundary='cytech-event-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(999999)}';
    final req=await _client.postUrl(Uri.parse('$baseUrl$path'))
        .timeout(const Duration(seconds:25));
    req.headers.set(HttpHeaders.acceptHeader,'application/json');
    req.headers.set(HttpHeaders.cacheControlHeader,'no-store');
    req.headers.set(HttpHeaders.contentTypeHeader,'multipart/form-data; boundary=$boundary');
    if(token!=null)req.headers.set(HttpHeaders.authorizationHeader,'Bearer $token');
    for(final entry in fields.entries){
      req.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; '
        'name="${entry.key}"\r\n\r\n${entry.value}\r\n'));
    }
    if(documentBytes!=null){
      req.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; '
        'name="document"; filename="$fileName"\r\n'
        'Content-Type: application/octet-stream\r\n\r\n'));
      req.add(documentBytes);
      req.add(utf8.encode('\r\n'));
    }
    req.add(utf8.encode('--$boundary--\r\n'));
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
