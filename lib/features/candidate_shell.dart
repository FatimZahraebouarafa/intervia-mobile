import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/theme.dart';
import 'interview_page.dart';
import 'live_history.dart';
import 'cv_page.dart';
import 'progress_page.dart';
import 'profile_page.dart';

String score(Object? n) =>
    n is num ? '${n.toStringAsFixed(n == n.roundToDouble() ? 0 : 1)} %' : '—';
String display(Object? v) => v?.toString() ?? '—';
String dateLabel(Object? v) {
  final date = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
  return date == null
      ? 'Date inconnue'
      : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}

class CandidateShell extends StatefulWidget {
  final ApiClient api;
  final Candidate candidate;
  final VoidCallback onLogout;
  final ValueChanged<Candidate> onProfileChanged;
  const CandidateShell({
    super.key,
    required this.api,
    required this.candidate,
    required this.onLogout,
    required this.onProfileChanged,
  });
  @override
  State<CandidateShell> createState() => _CandidateShellState();
}

class _CandidateShellState extends State<CandidateShell> {
  int index = 0;
  late Future<Json> dashboard;
  Future<List<Json>>? history;
  @override
  void initState() {
    super.initState();
    dashboard = widget.api.dashboard();
  }

  void select(int value) => setState(() {
    index = value;
    if (value == 1) history = widget.api.history();
  });
  Future<void> refreshDashboard() async {
    final next = widget.api.dashboard();
    setState(() => dashboard = next);
    try {
      await next;
    } catch (_) {}
  }

  Future<void> refreshHistory() async {
    final next = widget.api.history();
    setState(() => history = next);
    try {
      await next;
    } catch (_) {}
  }

  Future<void> openInterview([String? id]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InterviewPage(api: widget.api, resumeId: id),
      ),
    );
    if (!mounted) return;
    if (index == 1) {
      await refreshHistory();
      if (!mounted) return;
      // Refresh the hidden dashboard safely too.
      await refreshDashboard();
    } else {
      await refreshDashboard();
    }
  }

  void resumeInterview(Json row) {
    final id = row['id'];
    if (id is String && id.isNotEmpty) openInterview(id);
  }

  Widget newInterviewButton() => FilledButton.icon(
    onPressed: () => openInterview(),
    icon: const Icon(Icons.add_circle_outline),
    label: const Text('Nouvel entretien'),
  );

  void openReport(Json row) {
    final id = row['id'];
    if (id is! String || id.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ReportPage(api: widget.api, id: id, job: display(row['job'])),
      ),
    );
  }

  // Attach handlers even if a future finishes after the user changes tab.
  Widget dashboardPage() => FutureBuilder<Json>(
    future: dashboard,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snap.hasError) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ErrorPanel(
              message: snap.error.toString(),
              retry: refreshDashboard,
            ),
          ),
        );
      }
      final data = snap.data!;
      final recent = (data['recentInterviews'] as List? ?? [])
          .whereType<Json>()
          .toList();
      final total = data['totalInterviews'] is num
          ? data['totalInterviews'] as num
          : 0;
      final completed = data['completedInterviews'] is num
          ? data['completedInterviews'] as num
          : 0;
      return RefreshIndicator(
        onRefresh: refreshDashboard,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Text(
              'Bonjour, ${widget.candidate.firstName} !',
              style: const TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w800,
                letterSpacing: -.9,
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'Un entretien à la fois, avancez vers votre objectif.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 16),
            newInterviewButton(),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: ink,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.insights_rounded, color: Color(0xffedaa92)),
                      SizedBox(width: 9),
                      Text(
                        'Vos entretiens classiques',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: _metric(
                          'Score moyen',
                          score(data['averageScore']),
                          Colors.white,
                        ),
                      ),
                      Flexible(
                        child: _metric(
                          'Meilleur score',
                          score(data['bestScore']),
                          const Color(0xffb6d6bd),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  LinearProgressIndicator(
                    value: total > 0
                        ? (completed / total).clamp(0.0, 1.0).toDouble()
                        : 0,
                    color: const Color(0xffe99d80),
                    backgroundColor: Colors.white24,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '$completed entretiens terminés sur $total',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Panel(
                    child: _metric(
                      'Entretiens',
                      display(data['totalInterviews']),
                      ink,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Panel(
                    child: _metric(
                      'En cours',
                      display(data['inProgressInterviews']),
                      action,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Dernières sessions',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () => select(1),
                  child: const Text('Tout voir'),
                ),
              ],
            ),
            if (recent.isEmpty)
              const Panel(
                child: Text('Aucun entretien enregistré pour le moment.'),
              ),
            for (final row in recent) ...[
              const SizedBox(height: 10),
              InterviewTile(
                row: row,
                onReport: () => openReport(row),
                onResume: () => resumeInterview(row),
              ),
            ],
          ],
        ),
      );
    },
  );

  Widget historyPage() => FutureBuilder<List<Json>>(
    future: history,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snap.hasError) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ErrorPanel(
              message: snap.error.toString(),
              retry: refreshHistory,
            ),
          ),
        );
      }
      final rows = snap.data ?? [];
      return RefreshIndicator(
        onRefresh: refreshHistory,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Entretiens classiques',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'Retrouvez vos simulations et leurs rapports.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 20),
            newInterviewButton(),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => LiveHistoryPage(api: widget.api),
                ),
              ),
              icon: const Icon(Icons.videocam_outlined),
              label: const Text('Historique Live'),
            ),
            const SizedBox(height: 14),
            if (rows.isEmpty)
              const Panel(
                child: Text('Aucun entretien dans votre historique.'),
              ),
            for (final row in rows) ...[
              InterviewTile(
                row: row,
                onReport: () => openReport(row),
                onResume: () => resumeInterview(row),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      );
    },
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Brand(),
      actions: [
        IconButton(
          tooltip: 'Nouvel entretien',
          onPressed: () => openInterview(),
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: switch (index) {
        1 => historyPage(),
        2 => CvPage(api: widget.api),
        3 => ProgressPage(api: widget.api),
        4 => ProfilePage(
          api: widget.api,
          candidate: widget.candidate,
          onChanged: widget.onProfileChanged,
          onLogout: widget.onLogout,
        ),
        _ => dashboardPage(),
      },
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: index,
      onDestinationSelected: select,
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.space_dashboard_outlined),
          selectedIcon: Icon(Icons.space_dashboard),
          label: 'Accueil',
        ),
        NavigationDestination(icon: Icon(Icons.history), label: 'Historique'),
        NavigationDestination(
          icon: Icon(Icons.description_outlined),
          label: 'CV',
        ),
        NavigationDestination(
          icon: Icon(Icons.insights_outlined),
          label: 'Progrès',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Profil',
        ),
      ],
    ),
  );
}

Widget _metric(String label, String value, Color color) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(
      value,
      style: TextStyle(color: color, fontSize: 26, fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: 4),
    Text(
      label,
      style: TextStyle(
        color: color == Colors.white || color == const Color(0xffb6d6bd)
            ? Colors.white70
            : muted,
      ),
    ),
  ],
);

class InterviewTile extends StatelessWidget {
  final Json row;
  final VoidCallback onReport, onResume;
  const InterviewTile({
    super.key,
    required this.row,
    required this.onReport,
    required this.onResume,
  });
  @override
  Widget build(BuildContext context) {
    final finished = row['status'] == 'COMPLETED';
    return Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: finished ? const Color(0xffe1ecdf) : peach,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              finished ? Icons.check_circle_outline : Icons.pending_outlined,
              color: finished ? sage : action,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  display(row['job']),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${display(row['level'])} · ${dateLabel(row['createdAt'])}',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
                const SizedBox(height: 6),
                Text(
                  finished
                      ? 'Terminé · ${score(row['globalScore'])}'
                      : 'En cours · ${display(row['answeredQuestions'])}/${display(row['totalQuestions'])} réponses',
                  style: TextStyle(color: finished ? sage : action),
                ),
                if (finished)
                  TextButton(
                    onPressed: onReport,
                    child: const Text('Voir le rapport'),
                  )
                else if (row['status'] == 'IN_PROGRESS')
                  TextButton(
                    onPressed: onResume,
                    child: const Text('Reprendre l’entretien'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ReportPage extends StatefulWidget {
  final ApiClient api;
  final String id, job;
  const ReportPage({
    super.key,
    required this.api,
    required this.id,
    required this.job,
  });
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  late Future<Json> report;
  @override
  void initState() {
    super.initState();
    report = widget.api.report(widget.id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Rapport d’entretien')),
    body: FutureBuilder<Json>(
      future: report,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: ErrorPanel(
                message: snap.error.toString(),
                retry: () =>
                    setState(() => report = widget.api.report(widget.id)),
              ),
            ),
          );
        }
        final data = snap.data!;
        final rows = (data['evaluations'] as List? ?? []).whereType<Json>();
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              widget.job,
              style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Panel(
              child: _metric('Score global', score(data['globalScore']), sage),
            ),
            const SizedBox(height: 16),
            for (final row in rows) ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Question ${display(row['number'])} · ${score(row['score'])}',
                      style: const TextStyle(
                        color: action,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      display(row['question']),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Votre réponse',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(display(row['answer'])),
                    for (final item in [
                      ('Points forts', 'strengths'),
                      ('À améliorer', 'weaknesses'),
                    ]) ...[
                      const SizedBox(height: 12),
                      Text(
                        item.$1,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      for (final text in (row[item.$2] as List? ?? []))
                        Text('• $text'),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Réponse suggérée',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(display(row['suggestedAnswer'])),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        );
      },
    ),
  );
}
