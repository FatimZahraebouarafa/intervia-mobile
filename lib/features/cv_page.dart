import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/native.dart';
import '../core/theme.dart';

class CvPage extends StatefulWidget {
  final ApiClient api;
  const CvPage({super.key, required this.api});
  @override
  State<CvPage> createState() => _CvPageState();
}

class _CvPageState extends State<CvPage> {
  final cv = TextEditingController(), offer = TextEditingController();
  bool consent = false, busy = false, historyLoading = true;
  String? error, fileName, historyError;
  List<Json> history = [];
  Json? selected;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    cv.dispose();
    offer.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      historyLoading = true;
      historyError = null;
    });
    try {
      final list = await widget.api.request('/api/candidate/cv/history');
      if (mounted) {
        setState(() => history = (list as List).map(asJson).toList());
      }
    } catch (e) {
      if (mounted) setState(() => historyError = e.toString());
    } finally {
      if (mounted) setState(() => historyLoading = false);
    }
  }

  Future<void> importDocument() async {
    if (busy) return;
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
      if (mounted) {
        setState(() {
          cv.text = data['text'].toString();
          fileName = file.name;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> analyze() async {
    if (busy ||
        !consent ||
        cv.text.trim().length < 30 ||
        offer.text.trim().length < 30) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = asJson(
        await widget.api.request(
          '/api/candidate/cv/analyze',
          body: {
            'cv': cv.text.trim(),
            'jobOffer': offer.text.trim(),
            'consent': true,
          },
          responseTimeout: const Duration(seconds: 155),
        ),
      );
      if (mounted) {
        setState(() => selected = data);
        await load();
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open(String id) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = asJson(
        await widget.api.request(
          '/api/candidate/cv/history/${Uri.encodeComponent(id)}',
        ),
      );
      if (mounted) setState(() => selected = data);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove(String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Supprimer cette analyse ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.request(
        '/api/candidate/cv/history/${Uri.encodeComponent(id)}',
        method: 'DELETE',
      );
      if (mounted) {
        if (selected?['id'] == id) setState(() => selected = null);
        await load();
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const Text(
        'Analyse CV',
        style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800),
      ),
      const Text(
        'Comparez votre profil à une offre d’emploi.',
        style: TextStyle(color: muted),
      ),
      const SizedBox(height: 18),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : importDocument,
              icon: const Icon(Icons.upload_file),
              label: const Text('Importer PDF, DOCX ou TXT'),
            ),
            if (fileName != null)
              Text(fileName!, style: const TextStyle(color: muted)),
            const SizedBox(height: 10),
            TextField(
              controller: cv,
              enabled: !busy,
              minLines: 4,
              maxLines: 8,
              maxLength: 30000,
              decoration: const InputDecoration(labelText: 'Texte du CV'),
              onChanged: (_) => setState(() => consent = false),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: offer,
              enabled: !busy,
              minLines: 4,
              maxLines: 8,
              maxLength: 20000,
              decoration: const InputDecoration(labelText: 'Offre d’emploi'),
              onChanged: (_) => setState(() => consent = false),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: consent,
              onChanged: busy
                  ? null
                  : (v) => setState(() => consent = v ?? false),
              title: const Text(
                'J’autorise Gemini à analyser ce contenu professionnel.',
              ),
            ),
            const Text(
              'Retirez les coordonnées et informations personnelles inutiles.',
              style: TextStyle(color: muted, fontSize: 12),
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed:
                  !busy &&
                      consent &&
                      cv.text.trim().length >= 30 &&
                      offer.text.trim().length >= 30
                  ? analyze
                  : null,
              child: const Text('Analyser ma candidature'),
            ),
          ],
        ),
      ),
      if (busy)
        const Padding(
          padding: EdgeInsets.all(12),
          child: LinearProgressIndicator(),
        ),
      if (error != null) Text(error!, style: const TextStyle(color: action)),
      if (selected != null) ...[
        const SizedBox(height: 18),
        CvResult(data: asJson(selected!['analysis'])),
      ],
      const SizedBox(height: 22),
      Row(
        children: [
          const Expanded(
            child: Text(
              'Analyses enregistrées',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      if (historyLoading) const LinearProgressIndicator(),
      if (historyError != null)
        Text(historyError!, style: const TextStyle(color: action)),
      if (!historyLoading && history.isEmpty)
        const Panel(child: Text('Aucune analyse enregistrée.')),
      for (final row in history)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row['jobTitle'].toString(),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text('${row['compatibilityScore']} % de compatibilité'),
                Row(
                  children: [
                    TextButton(
                      onPressed: busy ? null : () => open(row['id'].toString()),
                      child: const Text('Consulter'),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => remove(row['id'].toString()),
                      child: const Text('Supprimer'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

class CvResult extends StatelessWidget {
  final Json data;
  const CvResult({super.key, required this.data});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          data['jobTitle'].toString(),
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
        ),
        Text(
          '${data['compatibilityScore']} %',
          style: const TextStyle(
            fontSize: 36,
            color: sage,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(data['summary'].toString()),
        const SizedBox(height: 14),
        const Text(
          'Critères de l’offre',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        for (final row in (data['criteria'] as List? ?? []))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(row['requirement'].toString()),
            subtitle: Text('${row['status']} — ${row['evidence']}'),
          ),
        for (final item in const [
          ('Points forts', 'strengths'),
          ('Compétences manquantes', 'missingSkills'),
          ('Recommandations', 'recommendations'),
          ('Questions suggérées', 'interviewQuestions'),
        ]) ...[
          const SizedBox(height: 12),
          Text(
            item.$1,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          for (final row in (data[item.$2] as List? ?? []))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $row'),
            ),
        ],
      ],
    ),
  );
}
