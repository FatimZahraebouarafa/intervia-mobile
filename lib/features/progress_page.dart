import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/theme.dart';

String pct(Object? value) =>
    value is num ? '${value.toStringAsFixed(1)} %' : '—';

class ProgressPage extends StatefulWidget {
  final ApiClient api;
  const ProgressPage({super.key, required this.api});
  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  Json? dashboard;
  List<Json> sessions = [], plans = [];
  bool busy = true;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.api.dashboard();
      final history = await widget.api.history();
      final result = await widget.api.request('/api/candidate/learning-plans');
      if (mounted) {
        setState(() {
          dashboard = data;
          sessions = history.where((s) => s['status'] == 'COMPLETED').toList();
          plans = (result as List).map(asJson).toList();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> create(String id) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.request(
        '/api/candidate/learning-plans',
        body: {'interviewId': id},
        responseTimeout: const Duration(seconds: 155),
      );
      if (mounted) await load();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> task(String plan, String id, String status) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = asJson(
        await widget.api.request(
          '/api/candidate/learning-plans/${Uri.encodeComponent(plan)}/tasks/${Uri.encodeComponent(id)}',
          method: 'PATCH',
          body: {'status': status},
        ),
      );
      if (mounted) {
        setState(
          () => plans = plans.map((p) => p['id'] == plan ? result : p).toList(),
        );
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Ma progression',
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          'Suivez vos entretiens classiques et votre plan de travail.',
          style: TextStyle(color: muted),
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null) ErrorPanel(message: error!, retry: load),
        if (dashboard != null) ...[
          const SizedBox(height: 16),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Évolution des scores',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Moyenne : ${pct(dashboard!['averageScore'])} · Meilleur : ${pct(dashboard!['bestScore'])}',
                ),
                const SizedBox(height: 14),
                if ((dashboard!['progress'] as List? ?? []).isEmpty)
                  const Text(
                    'Terminez un entretien pour voir votre évolution.',
                  ),
                for (final p
                    in (dashboard!['progress'] as List? ?? []).reversed.take(
                      15,
                    )) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          (p['date'] ?? '').toString().split('T').first,
                        ),
                      ),
                      Text(pct(p['score'])),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: ((p['score'] as num).toDouble() / 100)
                        .clamp(0.0, 1.0)
                        .toDouble(),
                    color: sage,
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Bilans et recommandations',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          if (sessions.isEmpty) const Text('Aucun entretien terminé.'),
          for (final row in sessions)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['job'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(pct(row['globalScore'])),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => InsightsPage(
                                api: widget.api,
                                id: row['id'].toString(),
                                job: row['job'].toString(),
                              ),
                            ),
                          ),
                          child: const Text('Bilan et conseils'),
                        ),
                        if (!plans.any((p) => p['interviewId'] == row['id']))
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => create(row['id'].toString()),
                            child: const Text('Créer un plan'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 22),
          const Text(
            'Plans de progression',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          if (plans.isEmpty)
            const Text('Créez un plan à partir d’un entretien terminé.'),
          for (final plan in plans)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan['job'].toString(),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${plan['completedTasks']}/${plan['totalTasks']} tâches · ${plan['remainingMinutes']} min restantes',
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: ((plan['progress'] as num? ?? 0).toDouble() / 100)
                          .clamp(0.0, 1.0)
                          .toDouble(),
                      color: sage,
                    ),
                    for (final t in (plan['tasks'] as List? ?? []))
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(t['title'].toString()),
                        subtitle: Text(
                          'Semaine ${t['weekNumber']} · ${t['durationMinutes']} min · ${t['status']}',
                        ),
                        children: [
                          Text(t['description'].toString()),
                          const SizedBox(height: 8),
                          DropdownButton<String>(
                            isExpanded: true,
                            value:
                                const [
                                  'TODO',
                                  'IN_PROGRESS',
                                  'COMPLETED',
                                ].contains(t['status'])
                                ? t['status'] as String
                                : 'TODO',
                            items: const [
                              DropdownMenuItem(
                                value: 'TODO',
                                child: Text('À faire'),
                              ),
                              DropdownMenuItem(
                                value: 'IN_PROGRESS',
                                child: Text('En cours'),
                              ),
                              DropdownMenuItem(
                                value: 'COMPLETED',
                                child: Text('Terminée'),
                              ),
                            ],
                            onChanged: busy
                                ? null
                                : (v) {
                                    if (v != null) {
                                      task(
                                        plan['id'].toString(),
                                        t['id'].toString(),
                                        v,
                                      );
                                    }
                                  },
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    ),
  );
}

class InsightsPage extends StatefulWidget {
  final ApiClient api;
  final String id, job;
  const InsightsPage({
    super.key,
    required this.api,
    required this.id,
    required this.job,
  });
  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage> {
  Json? assessment, technical, recs;
  bool busy = true;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final path =
          '/api/candidate/interviews/${Uri.encodeComponent(widget.id)}';
      final a = asJson(await widget.api.request('$path/assessment'));
      final t = asJson(await widget.api.request('$path/technical-analysis'));
      final r = asJson(await widget.api.request('$path/recommendations'));
      if (mounted) {
        setState(() {
          assessment = a;
          technical = t;
          recs = r;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bilan des compétences')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          widget.job,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null) ErrorPanel(message: error!, retry: load),
        if (assessment != null) ...[
          const SizedBox(height: 12),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Score global : ${pct(assessment!['globalScore'])}',
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                for (final d in (assessment!['dimensions'] as List? ?? []))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(d['label'].toString()),
                    subtitle: Text(d['recommendation'].toString()),
                    trailing: Text(pct(d['score'])),
                  ),
              ],
            ),
          ),
        ],
        if (technical != null) ...[
          const SizedBox(height: 14),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Analyse technique',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                Text('Couverture : ${pct(technical!['coverage'])}'),
                for (final s in (technical!['skills'] as List? ?? []))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s['label'].toString()),
                    subtitle: Text(s['recommendation'].toString()),
                    trailing: Text(pct(s['score'])),
                  ),
              ],
            ),
          ),
        ],
        if (recs != null) ...[
          const SizedBox(height: 14),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Recommandations',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                Text(recs!['summary'].toString()),
                for (final r in (recs!['recommendations'] as List? ?? []))
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(r['title'].toString()),
                    subtitle: Text(
                      '${r['skill']} · ${r['durationMinutes']} min',
                    ),
                    children: [
                      Text(r['description'].toString()),
                      Text('Exercice : ${r['exercise']}'),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
