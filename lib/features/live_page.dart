import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/native.dart';
import '../core/theme.dart';
import 'live_history.dart';

class LivePage extends StatefulWidget {
  final ApiClient api;
  final Json config;
  final Json? cv;
  const LivePage({super.key, required this.api, required this.config, this.cv});
  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  WebSocket? socket;
  StreamSubscription<dynamic>? subscription;
  Timer? timeout, clock;
  bool consent = false,
      useCamera = true,
      share = false,
      busy = false,
      ready = false,
      finishing = false,
      micMuted = false,
      mock = false,
      completed = false,
      disposed = false;
  int? textureId;
  int elapsed = 0;
  int run = 0;
  String? id, error;
  final Map<String, Json> transcripts = {};
  @override
  void initState() {
    super.initState();
    NativeBridge.channel.setMethodCallHandler(onNative);
  }

  Future<void> onNative(MethodCall call) async {
    if (disposed) return;
    if (call.method == 'mediaPaused' || call.method == 'mediaError') {
      if (ready || busy) {
        await close(
          errorMessage: call.method == 'mediaPaused'
              ? 'Session interrompue : application en arrière-plan.'
              : call.arguments?.toString() ?? 'Périphérique interrompu.',
        );
      }
      return;
    }
    if (!ready || finishing || socket?.readyState != WebSocket.open) return;
    if (call.method == 'audio' && !micMuted && call.arguments is Uint8List) {
      socket!.add(
        jsonEncode({
          'type': 'audio',
          'data': base64Encode(call.arguments as Uint8List),
        }),
      );
    } else if (call.method == 'video' && share && call.arguments is Uint8List) {
      socket!.add(
        jsonEncode({
          'type': 'video',
          'data': base64Encode(call.arguments as Uint8List),
        }),
      );
    }
  }

  Future<void> start() async {
    if (busy || ready || !consent) return;
    final current = ++run;
    setState(() {
      busy = true;
      error = null;
      completed = false;
      elapsed = 0;
      transcripts.clear();
      id = null;
      micMuted = false;
    });
    try {
      await NativeBridge.permissions(useCamera);
      if (disposed || current != run) return;
      if (useCamera) {
        final t = await NativeBridge.camera(share);
        if (disposed || current != run) {
          await NativeBridge.stop();
          return;
        }
        setState(() => textureId = t);
      }
      // Start mic/player first; microphone packets are dropped until authenticated ready.
      await NativeBridge.startAudio();
      if (disposed || current != run) {
        await NativeBridge.stop();
        return;
      }
      final ticket = asJson(
        await widget.api.request(
          '/api/candidate/live/ticket',
          body: {
            'config': widget.config,
            'consent': true,
            'shareVideo': useCamera && share,
            if (widget.cv != null) 'cv': widget.cv,
          },
        ),
      );
      if (disposed || current != run) return;
      if (ticket['ticket'] is! String) {
        throw const ApiException('Ticket Live invalide.');
      }
      final uri = widget.api.base.replace(
        scheme: widget.api.base.scheme == 'https' ? 'wss' : 'ws',
        path: '/api/live/socket',
      );
      final ws = await WebSocket.connect(uri.toString(), customClient: widget.api.liveHttpClient)
          .timeout(const Duration(seconds: 15));
      if (disposed || current != run) {
        await ws.close();
        return;
      }
      socket = ws;
      subscription = ws.listen(
        (data) {
          if (current == run) event(data);
        },
        onError: (Object e) {
          if (current == run) {
            close(errorMessage: 'Connexion WebSocket interrompue.');
          }
        },
        onDone: () {
          if (current == run && !completed) {
            close(
              errorMessage: 'Connexion terminée. Consultez l’historique Live.',
            );
          }
        },
      );
      ws.add(jsonEncode({'type': 'authenticate', 'ticket': ticket['ticket']}));
      timeout = Timer(const Duration(seconds: 45), () {
        if (current == run && !ready) {
          close(errorMessage: 'Le recruteur Live ne répond pas.');
        }
      });
    } catch (e) {
      if (!disposed && current == run) {
        await close(
          errorMessage: e is ApiException
              ? e.message
              : e is PlatformException
              ? e.message ?? 'Autorisation ou périphérique indisponible.'
              : 'Connexion Live impossible.',
        );
      }
    }
  }

  void event(dynamic raw) {
    if (disposed || raw is! String) return;
    Json j;
    try {
      j = asJson(jsonDecode(raw));
    } catch (_) {
      return;
    }
    final type = j['event_type'] ?? j['type'];
    if (type == 'ready') {
      if (ready) return;
      timeout?.cancel();
      setState(() {
        id = j['interviewId'] as String?;
        mock = j['mock'] == true;
        ready = true;
        busy = false;
      });
      clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (disposed || !ready) return;
        setState(() => elapsed++);
        if (elapsed >= 590) finish();
      });
    } else if (type == 'output.audio.append' &&
        j['data'] is String &&
        !finishing) {
      try {
        final bytes = base64Decode(j['data'] as String);
        if (bytes.length <= 262144 && bytes.length.isEven) {
          unawaited(NativeBridge.play(bytes).catchError((_) {}));
        }
      } catch (_) {}
    } else if (type == 'output.interrupted') {
      unawaited(NativeBridge.flush().catchError((_) {}));
    } else if ((type == 'output.transcript.start' ||
            type == 'output.transcript.delta') &&
        j['transcription_type'] != 'interim' &&
        j['transcript_id'] is String) {
      final key = j['transcript_id'] as String, prev = transcripts[key];
      final source = j['source'] == 'user' || j['source'] == 'model'
          ? j['source']
          : prev?['source'];
      if (source == null) return;
      final text = '${prev?['text'] ?? ''}${j['text'] ?? ''}';
      setState(() {
        transcripts[key] = {
          'source': source,
          'text': text.length > 4000 ? text.substring(0, 4000) : text,
        };
        if (transcripts.length > 200) {
          transcripts.remove(transcripts.keys.first);
        }
      });
    } else if (type == 'completed' ||
        type == 'interaction.completed' ||
        (type == 'interaction.status_update' && j['status'] == 'completed')) {
      if (j['interviewId'] is String) id = j['interviewId'] as String;
      close(done: true);
    } else if (type == 'error' ||
        type == 'interaction.cancelled' ||
        type == 'interaction.requires_reconnection' ||
        (type == 'interaction.status_update' && j['status'] == 'failed')) {
      close(
        errorMessage: (j['text'] ?? j['code'] ?? 'Session Live interrompue.')
            .toString(),
      );
    }
  }

  Future<void> finish() async {
    if (!ready || finishing) return;
    setState(() => finishing = true);
    clock?.cancel();
    try {
      await NativeBridge.stop();
    } catch (_) {}
    if (disposed) return;
    setState(() => textureId = null);
    try {
      socket?.add(jsonEncode({'type': 'finish'}));
    } catch (_) {
      await close(errorMessage: 'Impossible de terminer la session.');
      return;
    }
    timeout?.cancel();
    timeout = Timer(const Duration(seconds: 45), () {
      close(
        errorMessage: 'Clôture non confirmée. Consultez l’historique Live.',
      );
    });
  }

  Future<void> close({String? errorMessage, bool done = false}) async {
    final closingRun = ++run;
    timeout?.cancel();
    clock?.cancel();
    final sub = subscription;
    subscription = null;
    final ws = socket;
    socket = null;
    if (!disposed && mounted) {
      setState(() {
        ready = false;
        busy = true;
        finishing = false;
        textureId = null;
        completed = done;
        error = errorMessage;
      });
    }
    try {
      await NativeBridge.stop();
    } catch (_) {}
    try {
      await sub?.cancel();
    } catch (_) {}
    try {
      await ws?.close().timeout(const Duration(seconds: 3));
    } catch (_) {}
    if (!disposed && mounted && closingRun == run) setState(() => busy = false);
  }

  @override
  void dispose() {
    disposed = true;
    NativeBridge.channel.setMethodCallHandler(null);
    unawaited(close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Entretien Live')),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: ink,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                const CircleAvatar(
                  radius: 34,
                  backgroundColor: peach,
                  child: Icon(Icons.auto_awesome, color: action, size: 38),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Recruteur Intervia',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  completed
                      ? 'Entretien terminé'
                      : finishing
                      ? 'Clôture en cours…'
                      : ready
                      ? (mock
                            ? 'Mode test local'
                            : 'En direct · ${(elapsed ~/ 60).toString().padLeft(2, '0')}:${(elapsed % 60).toString().padLeft(2, '0')}')
                      : busy
                      ? 'Connexion en cours…'
                      : 'Prêt à vous entraîner',
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (textureId != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: AspectRatio(
                aspectRatio: 3 / 4,
                child: Texture(textureId: textureId!),
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!busy && !ready && !completed) ...[
            Text(
              widget.config['job'].toString(),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            SwitchListTile(
              title: const Text('Caméra locale'),
              value: useCamera,
              onChanged: (v) => setState(() {
                useCamera = v;
                if (!v) share = false;
                consent = false;
              }),
            ),
            SwitchListTile(
              title: const Text('Partager des images avec Gemini'),
              subtitle: const Text('Une image par seconde au maximum.'),
              value: share,
              onChanged: useCamera
                  ? (v) => setState(() {
                      share = v;
                      consent = false;
                    })
                  : null,
            ),
            CheckboxListTile(
              value: consent,
              onChanged: (v) => setState(() => consent = v ?? false),
              title: const Text(
                'J’autorise l’utilisation de mon microphone et, si activée, de ma caméra partagée par Gemini. La transcription peut être conservée pour le rapport.',
              ),
            ),
            const Text(
              'Durée maximale : 10 minutes. Intervia ne conserve pas les enregistrements audio/vidéo.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: consent ? start : null,
              icon: const Icon(Icons.mic),
              label: const Text('Démarrer'),
            ),
          ],
          if (busy) const LinearProgressIndicator(),
          if (ready) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: finishing
                        ? null
                        : () async {
                            try {
                              await NativeBridge.mute(!micMuted);
                              if (mounted) setState(() => micMuted = !micMuted);
                            } catch (_) {
                              await close(
                                errorMessage: 'Microphone indisponible.',
                              );
                            }
                          },
                    icon: Icon(micMuted ? Icons.mic_off : Icons.mic),
                    label: Text(micMuted ? 'Réactiver' : 'Couper le micro'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: finishing ? null : finish,
                    icon: const Icon(Icons.call_end),
                    label: const Text('Terminer'),
                  ),
                ),
              ],
            ),
          ],
          if (completed || (!ready && !busy && id != null)) ...[
            const SizedBox(height: 12),
            if (id != null && !mock)
              FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => LiveDetailPage(api: widget.api, id: id!),
                  ),
                ),
                child: const Text('Consulter le rapport'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Retour'),
            ),
          ],
          if (transcripts.isNotEmpty) ...[
            const SizedBox(height: 20),
            const Text(
              'Transcription',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            for (final item in transcripts.values)
              if (item['text'].toString().trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item['source'] == 'user' ? 'Vous' : 'Recruteur',
                          style: const TextStyle(
                            color: action,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(item['text'].toString()),
                      ],
                    ),
                  ),
                ),
          ],
        ],
      ),
    ),
  );
}
