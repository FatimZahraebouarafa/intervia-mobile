import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intervia/core/api.dart';

void main() {
  test(
    'Authentification et accès dashboard avec Bearer ; expiration 401',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var reject = false;
      server.listen((req) async {
        req.response.headers.contentType = ContentType.json;
        if (req.uri.path == '/api/auth/login') {
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
          expect(body['email'], 'test@example.com');
          expect(req.headers.value('authorization'), isNull);
          req.response.write(
            jsonEncode({
              'userId': 'abc',
              'firstName': 'Test',
              'lastName': 'Candidate',
              'email': 'test@example.com',
              'role': 'CANDIDATE',
              'tokenType': 'Bearer',
              'token': 'test-token',
            }),
          );
        } else if (req.uri.path == '/api/candidate/dashboard') {
          expect(req.headers.value('authorization'), 'Bearer test-token');
          req.response.statusCode = reject ? 401 : 200;
          req.response.write(jsonEncode({'totalInterviews': 2}));
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });
      final api = ApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
      addTearDown(() async {
        api.close();
        await server.close(force: true);
      });
      final candidate = await api.authenticate({
        'email': 'test@example.com',
        'password': 'not-a-real-password',
      });
      expect(candidate.firstName, 'Test');
      expect((await api.dashboard())['totalInterviews'], 2);
      var expired = false;
      api.onExpired = () => expired = true;
      reject = true;
      await expectLater(api.dashboard(), throwsA(isA<ApiException>()));
      expect(expired, isTrue);
      await expectLater(api.dashboard(), throwsA(isA<ApiException>()));
    },
  );

  test('Refuse un compte non candidat et une URL HTTP extérieure', () {
    expect(
      () => Candidate.fromJson({'role': 'ADMIN'}),
      throwsA(isA<ApiException>()),
    );
    expect(
      () => ApiClient(baseUrl: 'http://example.com'),
      throwsA(isA<ApiException>()),
    );
  });
}
