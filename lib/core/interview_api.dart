import 'api.dart';

Never invalidInterview() => throw const ApiException(
  'Réponse d’entretien inattendue. Reprenez la session depuis l’historique.',
);
String requiredText(Json j, String key) {
  final value = j[key];
  if (value is! String || value.trim().isEmpty) invalidInterview();
  return value;
}

num validScore(Object? value) {
  if (value is! num || !value.isFinite || value < 0 || value > 100) {
    invalidInterview();
  }
  return value;
}

class InterviewQuestion {
  final String sessionId, text, category, difficulty;
  final int number, total;
  const InterviewQuestion(
    this.sessionId,
    this.text,
    this.category,
    this.difficulty,
    this.number,
    this.total,
  );
  factory InterviewQuestion.fromJson(Json j) {
    final n = j['number'], t = j['total'];
    if (n is! int || t is! int || n < 1 || n > t || t > 5) invalidInterview();
    return InterviewQuestion(
      requiredText(j, 'sessionId'),
      requiredText(j, 'question'),
      requiredText(j, 'category'),
      requiredText(j, 'difficulty'),
      n,
      t,
    );
  }
}

Json validateEvaluation(Object? value, int number) {
  final j = asJson(value);
  if (j['number'] != number) invalidInterview();
  for (final key in ['question', 'answer', 'suggestedAnswer']) {
    requiredText(j, key);
  }
  for (final key in [
    'accuracyScore',
    'relevanceScore',
    'clarityScore',
    'structureScore',
    'score',
  ]) {
    validScore(j[key]);
  }
  for (final key in ['strengths', 'weaknesses']) {
    final list = j[key];
    if (list is! List || list.any((v) => v is! String || v.trim().isEmpty)) {
      invalidInterview();
    }
  }
  return j;
}

Json validateReport(Object? value, {int? expectedTotal}) {
  final j = asJson(value);
  validScore(j['globalScore']);
  final rows = j['evaluations'];
  if (rows is! List ||
      rows.isEmpty ||
      rows.length > 5 ||
      (expectedTotal != null && rows.length != expectedTotal)) {
    invalidInterview();
  }
  for (var i = 0; i < rows.length; i++) {
    validateEvaluation(rows[i], i + 1);
  }
  return j;
}

class InterviewResume {
  final InterviewQuestion question;
  final Json config;
  final List<Json> history;
  final String? pendingAnswer;
  const InterviewResume(
    this.question,
    this.config,
    this.history,
    this.pendingAnswer,
  );
  factory InterviewResume.fromJson(Json j, String id) {
    final question = InterviewQuestion.fromJson(asJson(j['question']));
    final config = asJson(j['config']);
    requiredText(config, 'job');
    final history = j['history'], pending = j['pendingAnswer'];
    if (question.sessionId != id ||
        history is! List ||
        history.length != question.number - 1 ||
        (pending != null &&
            (pending is! String ||
                pending.trim().isEmpty ||
                pending.length > 4000))) {
      invalidInterview();
    }
    return InterviewResume(
      question,
      config,
      List.generate(
        history.length,
        (i) => validateEvaluation(history[i], i + 1),
      ),
      pending as String?,
    );
  }
}

class InterviewAnswer {
  final Json evaluation;
  final InterviewQuestion? next;
  final Json? report;
  const InterviewAnswer(this.evaluation, this.next, this.report);
  factory InterviewAnswer.fromJson(Json j, InterviewQuestion question) {
    final evaluation = validateEvaluation(j['evaluation'], question.number);
    if (question.number == question.total) {
      if (j['nextQuestion'] != null) invalidInterview();
      return InterviewAnswer(
        evaluation,
        null,
        validateReport(j['report'], expectedTotal: question.total),
      );
    }
    final next = InterviewQuestion.fromJson(asJson(j['nextQuestion']));
    if (j['report'] != null ||
        next.sessionId != question.sessionId ||
        next.number != question.number + 1 ||
        next.total != question.total) {
      invalidInterview();
    }
    return InterviewAnswer(evaluation, next, null);
  }
}

class InterviewApi {
  final ApiClient api;
  const InterviewApi(this.api);
  static const aiTimeout = Duration(seconds: 155);
  Future<InterviewQuestion> start(Json config, {Json? cv}) async {
    final j = asJson(
      await api.request(
        cv == null ? '/api/interviews/question' : '/api/interviews/cv-question',
        body: cv == null ? config : {'config': config, 'cv': cv},
        responseTimeout: aiTimeout,
      ),
    );
    final q = InterviewQuestion.fromJson(j);
    if (q.number != 1) invalidInterview();
    return q;
  }

  Future<InterviewResume> resume(String id) async => InterviewResume.fromJson(
    asJson(
      await api.request('/api/interviews/${Uri.encodeComponent(id)}/resume'),
    ),
    id,
  );
  Future<InterviewAnswer> answer(InterviewQuestion q, String text) async {
    final j = asJson(
      await api.request(
        '/api/interviews/answer',
        body: {
          'sessionId': q.sessionId,
          'number': q.number,
          'answer': text.trim(),
        },
        responseTimeout: aiTimeout,
      ),
    );
    return InterviewAnswer.fromJson(j, q);
  }

  Future<List<Json>> cvHistory() async {
    final result = await api.request('/api/candidate/cv/history');
    if (result is! List) invalidInterview();
    return result.map(asJson).toList();
  }
}
