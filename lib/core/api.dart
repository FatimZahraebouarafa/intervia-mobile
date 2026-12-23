import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

typedef Json = Map<String, dynamic>;

class ApiException implements Exception {
  final String message;
  final int? status;
  const ApiException(this.message, [this.status]);
  @override
  String toString() => message;
}

Json asJson(Object? value) {
  if (value is Map<String, dynamic>) return value;
  throw const ApiException('Réponse du serveur invalide.');
}

class Candidate {
  final String id, firstName, lastName, email;
  const Candidate(this.id, this.firstName, this.lastName, this.email);
  factory Candidate.fromJson(Json value) {
    String requiredString(String key) {
      final item = value[key];
      if (item is! String || item.trim().isEmpty) {
        throw const ApiException('Réponse d’authentification invalide.');
      }
      return item;
    }

    if (value['role'] != 'CANDIDATE') {
      throw const ApiException(
        'Cette application est réservée aux candidats.',
        403,
      );
    }
    return Candidate(
      requiredString('userId'),
      requiredString('firstName'),
      requiredString('lastName'),
      requiredString('email'),
    );
  }
}

class ApiClient {
  static const configuredUrl = String.fromEnvironment('API_BASE_URL');
  final Uri base;
  final HttpClient _http = _createHttpClient();
  HttpClient get liveHttpClient => _http;

  // Only the public DER certificate is embedded, never the CA private key.
  // No badCertificateCallback: TLS and hostname validation remain enabled.
  static HttpClient _createHttpClient() {
    const ca = String.fromEnvironment('API_CA_BASE64');
    SecurityContext? context;
    if (ca.isNotEmpty) {
      try {
        context = SecurityContext(withTrustedRoots: false);
        final der = base64Decode(ca.trim());

        try {
          context.setTrustedCertificatesBytes(der);
        } catch (_) {
          final lines = RegExp(r'.{1,64}')
              .allMatches(base64Encode(der))
              .map((m) => m.group(0)!)
              .join('\n');

          final pem = '-----BEGIN CERTIFICATE-----\n'
              '$lines\n'
              '-----END CERTIFICATE-----\n';

          context = SecurityContext(withTrustedRoots: false);
          context.setTrustedCertificatesBytes(utf8.encode(pem));
        }
      } catch (_) {
        throw const ApiException('Certificat API local invalide.');
      }
    }
    return HttpClient(context: context)
      ..connectionTimeout = const Duration(seconds: 10);
  }
  String? _token;
  VoidCallback? onExpired;

  ApiClient({String? baseUrl})
    : base = Uri.parse(
        baseUrl ??
            (configuredUrl.isNotEmpty
                ? configuredUrl
                : (kDebugMode ? 'http://10.0.2.2:8080' : '')),
      ) {
    if (base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.path.isNotEmpty && base.path != '/') ||
        !(base.scheme == 'https' ||
            (kDebugMode &&
                base.scheme == 'http' &&
                const [
                  '10.0.2.2',
                  '127.0.0.1',
                  'localhost',
                ].contains(base.host)))) {
      _http.close(force: true);
      throw const ApiException(
        'Adresse API invalide. Une URL HTTPS est obligatoire en production.',
      );
    }
  }
  void logout() => _token = null;
  void close() {
    logout();
    _http.close(force: true);
  }

  Future<Object?> request(
    String path, {
    Json? body,
    String? method,
    Uint8List? rawBody,
    String? rawContentType,
    bool binary = false,
    bool allowNotFound = false,
    bool authenticated = true,
    Duration responseTimeout = const Duration(seconds: 35),
  }) async {
    final token = _token;
    if (authenticated && token == null) {
      throw const ApiException('Veuillez vous reconnecter.', 401);
    }
    HttpClientRequest? req;
    try {
      final uri = base.resolve(path);
      if (uri.origin != base.origin || !uri.path.startsWith('/api/')) {
        throw const ApiException('Adresse de requête invalide.');
      }
      req = await _http
          .openUrl(
            method ?? (body == null && rawBody == null ? 'GET' : 'POST'),
            uri,
          )
          .timeout(const Duration(seconds: 15));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (authenticated) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      } else if (rawBody != null) {
        req.headers.set(HttpHeaders.contentTypeHeader, rawContentType!);
        req.add(rawBody);
      }
      final response = await req.close().timeout(responseTimeout);
      final status = response.statusCode;
      if (binary && status >= 200 && status < 300) {
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(
          const Duration(seconds: 30),
        )) {
          bytes.add(chunk);
          if (bytes.length > 8 * 1024 * 1024) {
            throw const ApiException('Fichier trop volumineux.');
          }
        }
        return bytes.takeBytes();
      }
      if (status == 404 && allowNotFound) {
        await response.drain<void>();
        return null;
      }
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 30));
      if (status < 200 || status >= 300) {
        if (status == 401 && authenticated && _token == token) {
          logout();
          onExpired?.call();
        }
        // Same controlled provider error contract as the web application.
        if (uri.path.startsWith('/api/interviews/')) {
          try {
            final detail = jsonDecode(text);
            if (detail is Map &&
                detail['code'] is String &&
                RegExp(r'^GEMINI_[A-Z0-9_]+$')
                    .hasMatch(detail['code'] as String) &&
                detail['message'] is String &&
                (detail['message'] as String).isNotEmpty) {
              throw ApiException(detail['message'] as String, status);
            }
          } on FormatException {
            /* Fall back to the generic status. */
          }
        }
        throw ApiException(switch (status) {
          400 => 'Vérifiez les informations saisies.',
          401 =>
            authenticated
                ? 'Session expirée. Reconnectez-vous.'
                : 'Email ou mot de passe incorrect.',
          403 => 'Accès refusé.',
          404 => 'Ressource introuvable.',
          409 => 'Cette opération ne peut pas être effectuée.',
          429 => 'Trop de demandes. Réessayez plus tard.',
          _ => 'Service indisponible (HTTP $status).',
        }, status);
      }
      return text.isEmpty ? null : jsonDecode(text);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      req?.abort();
      throw const ApiException('Le serveur ne répond pas. Réessayez.');
    } on FormatException {
      throw const ApiException('Réponse du serveur invalide.');
    } on IOException {
      throw const ApiException(
        'Connexion impossible. Vérifiez le backend et le réseau.',
      );
    }
  }

  Future<Object?> upload(
    String path,
    String method,
    String name,
    String mime,
    Uint8List bytes,
  ) async {
    final boundary =
        'intervia${Random.secure().nextInt(1 << 32).toRadixString(16)}${DateTime.now().microsecondsSinceEpoch}';
    final safe = name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final allowedMime = const [
      'application/pdf',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'text/plain',
      'image/jpeg',
      'image/png',
    ];
    if (!allowedMime.contains(mime) ||
        bytes.isEmpty ||
        bytes.length > 5 * 1024 * 1024) {
      throw const ApiException('Fichier invalide ou trop volumineux.');
    }
    final body = BytesBuilder();
    body.add(
      utf8.encode(
        '--$boundary\r\nContent-Disposition: form-data; name="file"; filename="$safe"\r\nContent-Type: $mime\r\n\r\n',
      ),
    );
    body.add(bytes);
    body.add(utf8.encode('\r\n--$boundary--\r\n'));
    return request(
      path,
      method: method,
      rawBody: body.takeBytes(),
      rawContentType: 'multipart/form-data; boundary=$boundary',
    );
  }

  Future<Candidate> authenticate(Json body, {bool register = false}) async {
    final data = asJson(
      await request(
        '/api/auth/${register ? 'register' : 'login'}',
        body: body,
        authenticated: false,
      ),
    );
    final candidate = Candidate.fromJson(data);
    final token = data['token'];
    if (token is! String || token.isEmpty || data['tokenType'] != 'Bearer') {
      throw const ApiException('Jeton d’authentification invalide.');
    }
    _token = token;
    return candidate;
  }

  Future<Json> dashboard() async =>
      asJson(await request('/api/candidate/dashboard'));
  Future<List<Json>> history() async {
    final data = await request('/api/candidate/interviews');
    if (data is! List) throw const ApiException('Historique invalide.');
    return data.map(asJson).toList();
  }

  Future<Json> report(String id) async => asJson(
    await request(
      '/api/candidate/interviews/${Uri.encodeComponent(id)}/report',
    ),
  );
}
