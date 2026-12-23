import 'package:flutter/material.dart';

import 'core/api.dart';
import 'core/theme.dart';
import 'features/auth_page.dart';
import 'features/candidate_shell.dart';

void main() => runApp(const InterviaApp());

class InterviaApp extends StatefulWidget {
  const InterviaApp({super.key});
  @override
  State<InterviaApp> createState() => _InterviaAppState();
}

class _InterviaAppState extends State<InterviaApp> {
  final navigator = GlobalKey<NavigatorState>();
  ApiClient? api;
  Candidate? candidate;
  String? notice, configurationError;
  int authGeneration = 0;

  @override
  void initState() {
    super.initState();
    try {
      api = ApiClient()..onExpired = () => signOut(expired: true);
    } on ApiException catch (e) {
      configurationError = e.message;
    } on FormatException {
      configurationError = 'Adresse API invalide.';
    }
  }

  void signOut({bool expired = false}) {
    if (!mounted) return;
    api?.logout();
    navigator.currentState?.popUntil((route) => route.isFirst);
    setState(() {
      candidate = null;
      notice = expired
          ? 'Votre session a expiré. Veuillez vous reconnecter.'
          : null;
      authGeneration++;
    });
  }

  @override
  void dispose() {
    api?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'intervia',
    theme: interviaTheme(),
    navigatorKey: navigator,
    debugShowCheckedModeBanner: false,
    home: configurationError != null
        ? Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(configurationError!),
              ),
            ),
          )
        : candidate == null
        ? AuthPage(
            key: ValueKey(authGeneration),
            api: api!,
            notice: notice,
            onAuthenticated: (user) => setState(() {
              candidate = user;
              notice = null;
            }),
          )
        : CandidateShell(
            api: api!,
            candidate: candidate!,
            onLogout: signOut,
            onProfileChanged: (user) => setState(() => candidate = user),
          ),
  );
}
