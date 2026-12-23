import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intervia/core/api.dart';

Future<void> extendedContract() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final requests = <String>[];
  bool uploaded = false;
  server.listen((req) async {
    final body = await req.expand((chunk) => chunk).toList();
    requests.add('${req.method} ${req.uri.path}');
    if (req.uri.path == '/api/auth/login') {
      req.response.write(
        jsonEncode({
          'userId': '1',
          'firstName': 'Test',
          'lastName': 'User',
          'email': 'test@example.com',
          'role': 'CANDIDATE',
          'token': 'fake',
          'tokenType': 'Bearer',
        }),
      );
    } else {
      if (req.headers.value('authorization') != 'Bearer fake') {
        req.response.statusCode = 401;
      } else if (req.uri.path == '/api/candidate/profile/avatar' &&
          req.method == 'GET') {
        if (uploaded) {
          req.response.add([255, 216, 255, 217]);
        } else {
          req.response.statusCode = 404;
        }
      } else if (req.uri.path == '/api/candidate/profile/avatar' &&
          req.method == 'PUT') {
        final text = latin1.decode(body);
        if (!text.contains('name="file"; filename="photo.jpg"') ||
            !text.contains('Content-Type: image/jpeg') ||
            !req.headers.contentType.toString().contains(
              'multipart/form-data',
            )) {
          req.response.statusCode = 400;
        } else {
          uploaded = true;
          req.response.statusCode = 204;
        }
      } else if (req.method == 'DELETE') {
        uploaded = false;
        req.response.statusCode = 204;
      } else if (req.method == 'PATCH' || req.method == 'PUT') {
        req.response.write(jsonEncode({'ok': true}));
      } else if (req.uri.path == '/api/candidate/live/ticket') {
        req.response.write(jsonEncode({'ticket': 'fake-ticket'}));
      } else if (req.method == 'POST' && req.uri.path.endsWith('/evaluate')) {
        req.response.write(jsonEncode({'evaluation': null}));
      } else {
        req.response.statusCode = 404;
      }
    }
    await req.response.close();
  });
  final api = ApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
  void verify(bool value) {
    if (!value) throw StateError('Contrat HTTP invalide.');
  }

  try {
    await api.authenticate({'email': 'test@example.com', 'password': 'test'});
    const path = '/api/candidate/profile/avatar';
    verify(await api.request(path, binary: true, allowNotFound: true) == null);
    await api.upload(
      path,
      'PUT',
      'photo.jpg',
      'image/jpeg',
      Uint8List.fromList([255, 216, 255, 217]),
    );
    final photo = await api.request(path, binary: true) as Uint8List;
    verify(photo.length == 4 && photo.first == 255);
    await api.request(path, method: 'DELETE');
    verify(await api.request(path, binary: true, allowNotFound: true) == null);
    verify(
      asJson(
            await api.request(
              '/api/candidate/profile',
              method: 'PUT',
              body: {'firstName': 'Test'},
            ),
          )['ok'] ==
          true,
    );
    verify(
      asJson(
            await api.request(
              '/api/candidate/learning-plans/p/tasks/t',
              method: 'PATCH',
              body: {'status': 'COMPLETED'},
            ),
          )['ok'] ==
          true,
    );
    verify(
      asJson(
            await api.request(
              '/api/candidate/live/ticket',
              body: {'consent': true, 'shareVideo': false},
            ),
          )['ticket'] ==
          'fake-ticket',
    );
    verify(
      asJson(
        await api.request(
          '/api/candidate/live/interviews/i/evaluate',
          method: 'POST',
        ),
      ).containsKey('evaluation'),
    );
    verify(
      requests.contains('PUT /api/candidate/profile/avatar') &&
          requests.contains('DELETE /api/candidate/profile/avatar'),
    );
  } finally {
    api.close();
    await server.close(force: true);
  }
}

void main() {
  test(
    'HTTP PATCH PUT DELETE, multipart, binaire, ticket et evaluation',
    extendedContract,
  );
}
