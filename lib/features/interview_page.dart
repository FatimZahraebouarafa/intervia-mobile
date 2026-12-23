import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/interview_api.dart';
import '../core/theme.dart';
import '../core/native.dart';
import 'live_page.dart';

class InterviewPage extends StatefulWidget {
  final ApiClient api;
  final String? resumeId;
  const InterviewPage({super.key, required this.api, this.resumeId});
  @override
  State<InterviewPage> createState() => _InterviewPageState();
}

class _InterviewPageState extends State<InterviewPage> {
  final job = TextEditingController(),
      cv = TextEditingController(),
      answer = TextEditingController();
  late final InterviewApi service = InterviewApi(widget.api);
  String level = 'Junior', type = 'Mixte', language = 'Francais';
  String? error, pending, sessionId;
  bool liveMode = false;
  bool busy = false,
      personal = false,
      savedSource = true,
      consent = false,
      loadingCv = false;
  List<Json> analyses = [];
  String? analysisId, cvError;
  InterviewQuestion? question;
  InterviewAnswer? result;
  Json? finalReport;
  @override
  void initState() {
    super.initState();
    sessionId = widget.resumeId;
    if (sessionId != null) loadSession();
  }

  @override
  void dispose() {
    job.dispose();
    cv.dispose();
    answer.dispose();
    super.dispose();
  }

  Future<void> loadCv() async {
    if (loadingCv) return;
    setState(() {
      loadingCv = true;
      cvError = null;
    });
    try {
      final data = await service.cvHistory();
      if (mounted) {
        setState(() {
          analyses = data;
          if (!analyses.any((a) => a['id'] == analysisId)) {
            analysisId = null;
            consent = false;
          }
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => cvError = e.message);
    } finally {
      if (mounted) setState(() => loadingCv = false);
    }
  }

  Future<void> loadSession() async {
    if (busy || sessionId == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final state = await service.resume(sessionId!);
      if (!mounted) return;
      setState(() {
        job.text = state.config['job'] as String;
        final keepDraft = question?.number == state.question.number;
        final previousDraft = answer.text;
        question = state.question;
        result = null;
        pending = state.pendingAnswer;
        answer.text = pending ?? (keepDraft ? previousDraft : '');
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.status == 409) {
        try {
          final report = validateReport(await widget.api.report(sessionId!));
          if (mounted) setState(() => finalReport = report);
        } on ApiException catch (reportError) {
          if (mounted) setState(() => error = reportError.message);
        }
      } else {
        setState(() => error = e.message);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool get validSetup =>
      job.text.trim().isNotEmpty &&
      job.text.trim().length <= 100 &&
      (!personal ||
          (consent &&
              (savedSource
                  ? analysisId != null
                  : cv.text.trim().length >= 30 && cv.text.length <= 30000)));
  Future<void> start() async {
    if (busy || !validSetup) return;
    FocusScope.of(context).unfocus();
    if (liveMode) {
      final config = {
        'job': job.text.trim(),
        'level': level,
        'type': type,
        'language': language,
      };
      final contextCv = personal
          ? {
              'consent': true,
              if (savedSource)
                'analysisId': analysisId
              else
                'cvText': cv.text.trim(),
            }
          : null;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) =>
              LivePage(api: widget.api, config: config, cv: contextCv),
        ),
      );
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final q = await service.start(
        {
          'job': job.text.trim(),
          'level': level,
          'type': type,
          'language': language,
        },
        cv: !personal
            ? null
            : {
                'consent': true,
                if (savedSource)
                  'analysisId': analysisId
                else
                  'cvText': cv.text.trim(),
              },
      );
      if (!mounted) return;
      setState(() {
        question = q;
        sessionId = q.sessionId;
        cv.clear();
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(
          () => error =
              '${e.message} Vérifiez votre historique avant de relancer.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> importCv() async {
    setState(() {
      busy = true;
      error = null;
      consent = false;
    });
    try {
      final file = await NativeBridge.pick(photo: false);
      if (file == null) return;
      final data = asJson(
        await widget.api.upload(
          '/api/candidate/cv/extract',
          'POST',
          file.name,
          file.mime,
          file.bytes,
        ),
      );
      if (mounted) setState(() => cv.text = data['text'].toString());
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    final q = question;
    final text = pending ?? answer.text.trim();
    if (busy || q == null || text.isEmpty || text.length > 4000) return;
    FocusScope.of(context).unfocus();
    // Backend persists pendingAnswer before Gemini. Retry exactly the same text.
    setState(() {
      busy = true;
      error = null;
      pending = text;
      answer.text = text;
    });
    try {
      final response = await service.answer(q, text);
      if (!mounted) return;
      setState(() {
        result = response;
        pending = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void advance() {
    final response = result;
    if (response == null) return;
    setState(() {
      if (response.report != null) {
        finalReport = response.report;
      } else {
        question = response.next;
        answer.clear();
        result = null;
        error = null;
      }
    });
  }

  Widget choice(
    String label,
    String value,
    Map<String, String> values,
    ValueChanged<String> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: values.entries
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
          .toList(),
      onChanged: busy
          ? null
          : (v) {
              if (v != null) setState(() => change(v));
            },
    ),
  );
  Widget waiting(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Column(
      children: [
        const LinearProgressIndicator(),
        const SizedBox(height: 10),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted),
        ),
      ],
    ),
  );
  Widget failure() => error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        );
  Widget setup() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    liveMode ? Icons.videocam : Icons.edit_note,
                    color: const Color(0xffedaa92),
                    size: 32,
                  ),
                  SizedBox(height: 10),
                  Text(
                    liveMode ? 'Entretien Live' : 'Entretien classique',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    liveMode
                        ? 'Conversation avec le recruteur vocal.'
                        : '5 questions adaptatives et un rapport détaillé.',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
            Image.asset(
              liveMode
                  ? 'assets/intervia/live.webp'
                  : 'assets/intervia/classic.webp',
              width: 105,
              fit: BoxFit.contain,
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(
            value: false,
            label: Text('Questions'),
            icon: Icon(Icons.edit_note),
          ),
          ButtonSegment(
            value: true,
            label: Text('Live'),
            icon: Icon(Icons.videocam_outlined),
          ),
        ],
        selected: {liveMode},
        onSelectionChanged: busy
            ? null
            : (v) => setState(() => liveMode = v.first),
      ),
      const SizedBox(height: 22),
      const Text(
        'Comment souhaitez-vous vous entraîner ?',
        style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 12),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(
            value: false,
            label: Text('Par sujet'),
            icon: Icon(Icons.topic_outlined),
          ),
          ButtonSegment(
            value: true,
            label: Text('Par CV'),
            icon: Icon(Icons.description_outlined),
          ),
        ],
        selected: {personal},
        onSelectionChanged: busy
            ? null
            : (values) {
                setState(() {
                  personal = values.first;
                  consent = false;
                  error = null;
                });
                if (personal && savedSource) loadCv();
              },
      ),
      const SizedBox(height: 14),
      if (personal && !savedSource)
        OutlinedButton.icon(
          onPressed: busy ? null : importCv,
          icon: const Icon(Icons.upload_file),
          label: const Text('Importer un CV'),
        ),
      if (personal)
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              choice(
                'Source du CV',
                savedSource ? 'saved' : 'text',
                {
                  'saved': 'Analyse enregistrée',
                  'text': 'Coller le texte du CV',
                },
                (v) {
                  savedSource = v == 'saved';
                  consent = false;
                  if (savedSource) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) loadCv();
                    });
                  }
                },
              ),
              if (savedSource) ...[
                if (loadingCv)
                  const LinearProgressIndicator()
                else if (cvError != null) ...[
                  Text(cvError!),
                  TextButton(
                    onPressed: busy ? null : loadCv,
                    child: const Text('Réessayer'),
                  ),
                ] else if (analyses.isEmpty)
                  const Text(
                    'Aucune analyse enregistrée. Utilisez le texte de votre CV.',
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: analyses.any((a) => a['id'] == analysisId)
                        ? analysisId
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Analyse CV'),
                    items: analyses
                        .where((a) => a['id'] is String)
                        .map(
                          (a) => DropdownMenuItem<String>(
                            value: a['id'] as String,
                            child: Text(
                              a['jobTitle']?.toString() ?? 'Analyse',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            analysisId = v;
                            consent = false;
                            final selected = analyses.firstWhere(
                              (a) => a['id'] == v,
                            );
                            final title =
                                selected['jobTitle']?.toString() ?? '';
                            job.text = title.length > 100
                                ? title.substring(0, 100)
                                : title;
                          }),
                  ),
              ] else
                TextField(
                  controller: cv,
                  enabled: !busy,
                  minLines: 4,
                  maxLines: 7,
                  maxLength: 30000,
                  decoration: const InputDecoration(
                    labelText: 'Contenu professionnel du CV',
                    alignLabelWithHint: true,
                  ),
                  onChanged: (_) => setState(() => consent = false),
                ),
              const SizedBox(height: 8),
              const Text(
                'Retirez les coordonnées et données personnelles inutiles. Le contexte professionnel est conservé avec la session pour permettre sa reprise.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: consent,
                onChanged: busy
                    ? null
                    : (v) => setState(() => consent = v ?? false),
                title: const Text(
                  'J’autorise l’utilisation de ce contexte par Gemini pour cet entretien.',
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 22),
      TextField(
        controller: job,
        enabled: !busy,
        maxLength: 100,
        decoration: const InputDecoration(
          labelText: 'Poste ou sujet ciblé',
          hintText: 'Ex. Ingénieur DevOps',
        ),
        onChanged: (_) => setState(() {}),
      ),
      choice('Niveau', level, {
        'Junior': 'Junior',
        'Intermediaire': 'Intermédiaire',
        'Senior': 'Senior',
      }, (v) => level = v),
      choice('Type', type, {
        'Mixte': 'Mixte',
        'Technique': 'Technique',
        'RH': 'RH',
      }, (v) => type = v),
      choice('Langue', language, {
        'Francais': 'Français',
        'Anglais': 'Anglais',
      }, (v) => language = v),
      failure(),
      if (busy) waiting('Le recruteur prépare votre première question…'),
      FilledButton.icon(
        onPressed: !busy && validSetup ? start : null,
        icon: const Icon(Icons.arrow_forward),
        label: Text(
          liveMode ? 'Accéder à la salle Live' : 'Démarrer l’entretien',
        ),
      ),
      const SizedBox(height: 18),
    ],
  );
  Widget questionPage() {
    final q = question!;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                job.text.isEmpty ? 'Entretien' : job.text,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                ),
              ),
            ),
            Text(
              '${q.number} / ${q.total}',
              style: const TextStyle(
                color: action,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: q.number / q.total,
          borderRadius: BorderRadius.circular(8),
        ),
        const SizedBox(height: 22),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Chip(label: Text(q.category)),
                  Chip(label: Text(q.difficulty)),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Question du recruteur',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 7),
              Text(
                q.text,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (result != null) ...[
          EvaluationPanel(data: result!.evaluation),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: advance,
            icon: const Icon(Icons.arrow_forward),
            label: Text(
              result!.report != null
                  ? 'Voir mon rapport final'
                  : 'Question suivante',
            ),
          ),
        ] else ...[
          TextField(
            controller: answer,
            enabled: !busy && pending == null,
            minLines: 5,
            maxLines: 10,
            maxLength: 4000,
            decoration: const InputDecoration(
              labelText: 'Votre réponse',
              alignLabelWithHint: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (pending != null && !busy)
            const Text(
              'Cette réponse est verrouillée pour permettre une reprise sans doublon.',
              style: TextStyle(color: muted),
            ),
          failure(),
          if (busy)
            waiting(
              'Gemini évalue votre réponse. Cela peut prendre un moment…',
            ),
          FilledButton.icon(
            onPressed: busy || answer.text.trim().isEmpty ? null : submit,
            icon: const Icon(Icons.send_outlined),
            label: Text(
              pending == null
                  ? 'Envoyer ma réponse'
                  : 'Renvoyer la même réponse',
            ),
          ),
          if (error != null)
            TextButton(
              onPressed: busy ? null : loadSession,
              child: const Text('Actualiser la session'),
            ),
        ],
        const SizedBox(height: 10),
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Reprendre plus tard'),
        ),
      ],
    );
  }

  Widget reportPage() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: ink,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.check_circle_outline,
              color: Color(0xffb6d6bd),
              size: 40,
            ),
            const SizedBox(height: 10),
            const Text(
              'Entretien terminé',
              style: TextStyle(
                color: Colors.white,
                fontSize: 23,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              formatScore(finalReport!['globalScore']),
              style: const TextStyle(
                color: Color(0xffb6d6bd),
                fontSize: 42,
                fontWeight: FontWeight.w800,
              ),
            ),
            const Text('Score global', style: TextStyle(color: Colors.white70)),
          ],
        ),
      ),
      const SizedBox(height: 20),
      for (final row in (finalReport!['evaluations'] as List)) ...[
        EvaluationPanel(data: asJson(row)),
        const SizedBox(height: 12),
      ],
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Retour à mon espace'),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        finalReport != null
            ? 'Votre rapport'
            : question != null
            ? 'Entretien'
            : 'Nouvel entretien',
      ),
    ),
    body: SafeArea(
      top: false,
      child: finalReport != null
          ? reportPage()
          : question != null
          ? questionPage()
          : sessionId != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: busy
                    ? waiting('Reprise de l’entretien…')
                    : ErrorPanel(
                        message: error ?? 'Session indisponible.',
                        retry: loadSession,
                      ),
              ),
            )
          : setup(),
    ),
  );
}

String formatScore(Object? n) =>
    n is num ? '${n.toStringAsFixed(n == n.roundToDouble() ? 0 : 1)} %' : '—';

class EvaluationPanel extends StatelessWidget {
  final Json data;
  const EvaluationPanel({super.key, required this.data});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Question ${data['number']}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(
              formatScore(data['score']),
              style: const TextStyle(
                color: sage,
                fontWeight: FontWeight.bold,
                fontSize: 23,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          data['question'].toString(),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text('Votre réponse : ${data['answer']}'),
        const SizedBox(height: 14),
        for (final entry in const [
          ('Exactitude professionnelle', 'accuracyScore'),
          ('Pertinence', 'relevanceScore'),
          ('Clarté', 'clarityScore'),
          ('Structure', 'structureScore'),
        ]) ...[
          Row(
            children: [
              Expanded(
                child: Text(entry.$1, style: const TextStyle(color: muted)),
              ),
              Text(formatScore(data[entry.$2])),
            ],
          ),
          const SizedBox(height: 5),
          LinearProgressIndicator(
            value: (data[entry.$2] as num).toDouble() / 100,
            color: sage,
            borderRadius: BorderRadius.circular(6),
          ),
          const SizedBox(height: 8),
        ],
        for (final entry in const [
          ('Points forts', 'strengths'),
          ('À améliorer', 'weaknesses'),
        ]) ...[
          const SizedBox(height: 10),
          Text(entry.$1, style: const TextStyle(fontWeight: FontWeight.bold)),
          if ((data[entry.$2] as List).isEmpty)
            const Text('Aucun élément identifié.'),
          for (final item in (data[entry.$2] as List)) Text('• $item'),
        ],
        const SizedBox(height: 12),
        const Text(
          'Réponse suggérée',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        Text(data['suggestedAnswer'].toString()),
      ],
    ),
  );
}
