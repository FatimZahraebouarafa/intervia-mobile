import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intervia/core/api.dart';
import 'package:intervia/core/interview_api.dart';

void verify(bool ok, String label) {
  if (!ok) throw StateError(label);
  print('PASS: $label');
}

Json q(int n, {int total = 5, String id = 'session-1'}) => {
  'sessionId': id,
  'number': n,
  'total': total,
  'question': 'Question $n',
  'category': 'Technique',
  'difficulty': 'Junior',
};
Json e(int n) => {
  'number': n,
  'question': 'Question $n',
  'answer': 'Réponse $n',
  'score': 80,
  'accuracyScore': 80,
  'relevanceScore': 80,
  'clarityScore': 80,
  'structureScore': 80,
  'strengths': ['Correct'],
  'weaknesses': [],
  'suggestedAnswer': 'Exemple',
};
Future<void> runContractCheck() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final config = {
    'job': 'DevOps',
    'level': 'Junior',
    'type': 'Technique',
    'language': 'Francais',
  };
  var answerCalls = 0, attempt = 0;
  server.listen((req) async {
    req.response.headers.contentType = ContentType.json;
    final body = req.method == 'POST'
        ? jsonDecode(await utf8.decoder.bind(req).join())
        : null;
    Object? response;
    if (req.uri.path == '/api/auth/login') {
      response = {
        'userId': 'user-1',
        'role': 'CANDIDATE',
        'firstName': 'Test',
        'lastName': 'Test',
        'email': 'test@example.com',
        'token': 'fake-token',
        'tokenType': 'Bearer',
      };
    } else {
      verify(
        req.headers.value('authorization') == 'Bearer fake-token',
        'JWT on ${req.uri.path}',
      );
      switch (req.uri.path) {
        case '/api/interviews/question':
          verify(
            body['job'] == 'DevOps' && body['language'] == 'Francais',
            'start payload',
          );
          response = q(1);
        case '/api/interviews/cv-question':
          verify(
            body['cv']['analysisId'] == 'cv-1' && body['cv']['consent'] == true,
            'CV consent and analysis id',
          );
          response = q(1);
        case '/api/interviews/session-1/resume':
          response = {
            'config': config,
            'question': q(2),
            'history': [e(1)],
            'pendingAnswer': 'Réponse 2',
          };
        case '/api/interviews/answer':
          final n = body['number'] as int;
          verify(
            body['sessionId'] == 'session-1' && body['answer'] == 'Réponse $n',
            'answer payload $n',
          );
          answerCalls++;
          if (n == 2 && attempt++ == 0) {
            req.response.statusCode = 503;
            response = {
              'code': 'GEMINI_UNAVAILABLE',
              'message': 'Gemini indisponible',
            };
          } else {
            response = {
              'evaluation': e(n),
              'nextQuestion': n == 5 ? null : q(n + 1),
              'report': n == 5
                  ? {
                      'globalScore': 80,
                      'evaluations': List.generate(5, (i) => e(i + 1)),
                    }
                  : null,
            };
          }
        case '/api/candidate/cv/history':
          response = [
            {'id': 'cv-1', 'jobTitle': 'DevOps'},
          ];
        default:
          req.response.statusCode = 404;
          response = {};
      }
    }
    req.response.write(jsonEncode(response));
    await req.response.close();
  });
  final api = ApiClient(baseUrl: 'http://127.0.0.1:${server.port}');
  try {
    await api.authenticate({'email': 'test@example.com', 'password': 'test'});
    final interviews = InterviewApi(api);
    final first = await interviews.start(config);
    verify(first.number == 1 && first.total == 5, 'start five questions');
    verify(
      (await interviews.cvHistory()).single['id'] == 'cv-1',
      'saved CV history',
    );
    await interviews.start(config, cv: {'analysisId': 'cv-1', 'consent': true});
    var next = first;
    for (var n = 1; n <= 5; n++) {
      if (n == 2) {
        try {
          await interviews.answer(next, 'Réponse 2');
          throw StateError('expected API failure');
        } on ApiException catch (error) {
          verify(
            error.status == 503 && error.message == 'Gemini indisponible',
            'safe provider error',
          );
        }
        final resumed = await interviews.resume('session-1');
        verify(
          resumed.question.number == 2 &&
              resumed.pendingAnswer == 'Réponse 2' &&
              resumed.history.length == 1,
          'resume pending answer',
        );
        next = resumed.question;
      }
      final result = await interviews.answer(next, 'Réponse $n');
      if (n < 5) {
        verify(
          result.next?.number == n + 1 && result.report == null,
          'advance $n',
        );
        next = result.next!;
      } else {
        verify(
          result.next == null &&
              (result.report!['evaluations'] as List).length == 5,
          'final report',
        );
      }
    }
    verify(answerCalls == 6, 'five answers plus one explicit retry');
    final old = InterviewQuestion.fromJson(q(3, total: 3));
    verify(old.number == 3 && old.total == 3, 'legacy three-question session');
    try {
      InterviewAnswer.fromJson({
        'evaluation': e(1),
        'nextQuestion': q(3),
        'report': null,
      }, first);
      throw StateError('invalid output accepted');
    } on ApiException {
      verify(true, 'invalid next question rejected');
    }
  } finally {
    api.close();
    await server.close(force: true);
  }
}

void main() {
  test('Contrat entretien complet, reprise et rapport final', runContractCheck);
}
