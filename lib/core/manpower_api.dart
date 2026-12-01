import 'dart:convert';
import 'dart:io';

/// HTTPS transport for the real CytechBD SQL-backed Manpower API.
/// No offline/demo fallback is permitted in this client.
class ManpowerApiException implements Exception {
  const ManpowerApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;
  @override
  String toString() => 'Manpower API error: $statusCode — $message';
}

class ManpowerApiClient {
  ManpowerApiClient({HttpClient? client, Uri? baseUri})
      : _client = client ?? HttpClient(),
        baseUri = baseUri ??
            Uri.parse('https://cytechbd.com/api/v1/manpower/');

  final HttpClient _client;
  final Uri baseUri;
  String? _token;

  bool get isAuthenticated => _token != null;

  /// Tokens must be restored by the caller from OS-backed secure storage,
  /// never from shared_preferences or source-controlled configuration.
  void restoreToken(String token) {
    if (token.isEmpty) throw ArgumentError.value(token, 'token');
    _token = token;
  }

  void clearToken() => _token = null;

  Uri _url(String path, [Map<String, String>? query]) {
    if (baseUri.scheme != 'https') {
      throw StateError('The Manpower API requires HTTPS.');
    }
    if (path.startsWith('/') || path.contains('..')) {
      throw ArgumentError.value(path, 'path');
    }
    final url = baseUri.resolve(path);
    if (url.origin != baseUri.origin) {
      throw StateError('Cross-origin API path rejected.');
    }
    return query == null ? url : url.replace(queryParameters: query);
  }

  Future<dynamic> request(String method, String path,
      {Map<String, String>? query,
      Object? body,
      bool authenticated = true}) async {
    if (authenticated && _token == null) {
      throw const ManpowerApiException(401, 'Please sign in.');
    }
    final req = await _client.openUrl(method, _url(path, query));
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (authenticated) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close();
    final raw = await utf8.decoder.bind(res).join();
    dynamic result;
    if (raw.isNotEmpty) {
      try {
        result = jsonDecode(raw);
      } on FormatException {
        throw ManpowerApiException(res.statusCode, 'Invalid server response.');
      }
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final error = result is Map ? result['error'] : null;
      throw ManpowerApiException(res.statusCode,
          error is String ? error : 'The request failed.');
    }
    return result;
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    final result = await request('POST', 'auth/login',
        authenticated: false, body: {'username': username, 'password': password});
    if (result is! Map ||
        result['token'] is! String ||
        result['user'] is! Map ||
        result['expiresAt'] is! String) {
      throw const ManpowerApiException(502, 'Invalid login response.');
    }
    _token = result['token'] as String;
    return Map<String, dynamic>.from(result);
  }

  Future<void> register(String name, String username, String password) async {
    await request('POST', 'auth/register', authenticated: false,
        body: {'name': name, 'username': username, 'password': password});
  }

  Future<void> logout() async {
    try {
      if (_token != null) await request('POST', 'auth/logout');
    } finally {
      clearToken();
    }
  }

  Future<Map<String, dynamic>> me() async =>
      Map<String, dynamic>.from(await request('GET', 'auth/me') as Map);

  Future<Map<String, dynamic>> bootstrap() async =>
      Map<String, dynamic>.from(await request('GET', 'bootstrap') as Map);

  Future<void> saveTeam(Map<String, dynamic> data) async {
    await request('POST', 'teams', body: data);
  }

  Future<void> saveGroup(Map<String, dynamic> data) async {
    await request('POST', 'groups', body: data);
  }

  Future<void> assignGroupMembers(Map<String, dynamic> data) async {
    await request('POST', 'groups/assign', body: data);
  }

  Future<void> postMessage(String groupId, String text) async {
    await request('POST', 'groups/$groupId/messages', body: {'text': text});
  }

  Future<void> complain(String groupId, String text) async {
    await request('POST', 'groups/$groupId/complaints', body: {'text': text});
  }

  Future<void> publishNotice(Map<String, dynamic> data) async {
    await request('POST', 'notices', body: data);
  }

  Future<void> approveAttendance(String reportId) async {
    await request('POST', 'attendance/$reportId/approve');
  }

  Future<dynamic> payroll(String month, {String? groupId}) async =>
      request('GET', 'payroll', query: {
        'month': month,
        if (groupId != null) 'groupId': groupId,
      });

  void close() => _client.close(force: true);
}
