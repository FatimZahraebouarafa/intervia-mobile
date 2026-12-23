import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/theme.dart';

String formatScore(Object? n) => n is num ? '${n.toStringAsFixed(1)} %' : '—';

class LiveHistoryPage extends StatefulWidget {
  final ApiClient api;
  const LiveHistoryPage({super.key, required this.api});
  @override
  State<LiveHistoryPage> createState() => _LiveHistoryPageState();
}

class _LiveHistoryPageState extends State<LiveHistoryPage> {
  int page = 0;
  bool busy = true, hasNext = false;
  String? error;
  List<Json> items = [];
  @override
  void initState() {
    super.initState();
    load(0);
  }

  Future<void> load(int p) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = asJson(
        await widget.api.request('/api/candidate/live/interviews?page=$p'),
      );
      if (mounted) {
        setState(() {
          page = p;
          items = (data['items'] as List).map(asJson).toList();
          hasNext = data['hasNext'] == true;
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
    appBar: AppBar(title: const Text('Historique Live')),
    body: busy
        ? const Center(child: CircularProgressIndicator())
        : error != null
        ? Center(
            child: ErrorPanel(message: error!, retry: () => load(page)),
          )
        : RefreshIndicator(
            onRefresh: () => load(page),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                if (items.isEmpty)
                  const Panel(child: Text('Aucun entretien Live enregistré.')),
                for (final row in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Panel(
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.videocam_outlined,
                          color: action,
                        ),
                        title: Text(row['job'].toString()),
                        subtitle: Text(
                          '${row['status']} · ${row['durationSeconds']} s · ${formatScore(row['globalScore'])}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => LiveDetailPage(
                                api: widget.api,
                                id: row['id'].toString(),
                              ),
                            ),
                          );
                          if (mounted) load(page);
                        },
                      ),
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: page > 0 ? () => load(page - 1) : null,
                      child: const Text('Précédent'),
                    ),
                    Text('Page ${page + 1}'),
                    TextButton(
                      onPressed: hasNext ? () => load(page + 1) : null,
                      child: const Text('Suivant'),
                    ),
                  ],
                ),
              ],
            ),
          ),
  );
}

class LiveDetailPage extends StatefulWidget {
  final ApiClient api;
  final String id;
  const LiveDetailPage({super.key, required this.api, required this.id});
  @override
  State<LiveDetailPage> createState() => _LiveDetailPageState();
}

class _LiveDetailPageState extends State<LiveDetailPage> {
  Json? data;
  bool busy = true;
  String? error;
  String get path =>
      '/api/candidate/live/interviews/${Uri.encodeComponent(widget.id)}';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool evaluate = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final j = asJson(
        await widget.api.request(
          evaluate ? '$path/evaluate' : path,
          method: evaluate ? 'POST' : 'GET',
          responseTimeout: const Duration(seconds: 155),
        ),
      );
      if (mounted) setState(() => data = j);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = data?['summary'] as Map?,
        report = data?['evaluation'] as Map?;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Rapport Live'),
        actions: [
          IconButton(
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(error!, style: const TextStyle(color: action)),
          if (summary != null) ...[
            Text(
              summary['job'].toString(),
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            Text('${summary['status']} · ${summary['durationSeconds']} s'),
            const SizedBox(height: 12),
            if (report == null)
              Panel(
                child: Column(
                  children: [
                    Text(
                      summary['evaluable'] == true
                          ? 'La transcription est prête à être évaluée.'
                          : 'Rapport indisponible : entretien non terminé ou transcription insuffisante.',
                    ),
                    if (summary['evaluable'] == true && !busy)
                      FilledButton(
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('Générer le rapport ?'),
                              content: const Text(
                                'Cette opération utilise Gemini une fois. Le rapport sera ensuite conservé.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: const Text('Annuler'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('Générer'),
                                ),
                              ],
                            ),
                          );
                          if (ok == true && mounted) load(evaluate: true);
                        },
                        child: const Text('Générer mon rapport'),
                      ),
                  ],
                ),
              )
            else
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formatScore(report['globalScore']),
                      style: const TextStyle(
                        fontSize: 36,
                        color: sage,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(report['summary'].toString()),
                    for (final pair in const [
                      ('Exactitude', 'accuracyScore'),
                      ('Pertinence', 'relevanceScore'),
                      ('Clarté', 'clarityScore'),
                      ('Structure', 'structureScore'),
                    ])
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(pair.$1),
                        trailing: Text(formatScore(report[pair.$2])),
                      ),
                    for (final pair in const [
                      ('Points forts', 'strengths'),
                      ('À améliorer', 'weaknesses'),
                    ]) ...[
                      Text(
                        pair.$1,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      for (final item in (report[pair.$2] as List? ?? []))
                        Text('• $item'),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Réponse suggérée',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(report['suggestedAnswer'].toString()),
                  ],
                ),
              ),
            const SizedBox(height: 20),
            const Text(
              'Transcription',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            for (final row in (data?['transcript'] as List? ?? []))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row['source'] == 'user' ? 'Vous' : 'Recruteur',
                        style: const TextStyle(
                          color: action,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(row['text'].toString()),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
