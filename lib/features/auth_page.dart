import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/theme.dart';

class AuthPage extends StatefulWidget {
  final ApiClient api;
  final ValueChanged<Candidate> onAuthenticated;
  final String? notice;
  const AuthPage({
    super.key,
    required this.api,
    required this.onAuthenticated,
    this.notice,
  });
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController(), password = TextEditingController();
  final firstName = TextEditingController(), lastName = TextEditingController();
  bool register = false, busy = false, hidden = true;
  String? error;

  @override
  void dispose() {
    for (final c in [email, password, firstName, lastName]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final candidate = await widget.api.authenticate({
        'email': email.text.trim(),
        'password': password.text,
        if (register) 'firstName': firstName.text.trim(),
        if (register) 'lastName': lastName.text.trim(),
      }, register: register);
      if (!mounted) return;
      password.clear();
      widget.onAuthenticated(candidate);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    TextEditingController c,
    String label,
    IconData icon, {
    String? Function(String?)? validator,
    bool secret = false,
  }) => TextFormField(
    controller: c,
    enabled: !busy,
    obscureText: secret && hidden,
    keyboardType: c == email ? TextInputType.emailAddress : TextInputType.text,
    autofillHints: [
      if (c == email)
        AutofillHints.email
      else if (secret)
        (register ? AutofillHints.newPassword : AutofillHints.password)
      else if (c == firstName)
        AutofillHints.givenName
      else
        AutofillHints.familyName,
    ],
    autocorrect: !secret,
    enableSuggestions: !secret,
    validator: validator,
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      suffixIcon: secret
          ? IconButton(
              tooltip: hidden ? 'Afficher' : 'Masquer',
              onPressed: () => setState(() => hidden = !hidden),
              icon: Icon(
                hidden
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            )
          : null,
    ),
  );

  String? nameValidator(String? v) =>
      v == null || v.trim().isEmpty || v.trim().length > 100
      ? 'Saisissez un nom de 1 à 100 caractères.'
      : null;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: AutofillGroup(
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Brand(),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      height: 150,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: ink,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            right: 0,
                            bottom: 0,
                            top: 0,
                            width: 150,
                            child: Image.asset(
                              'assets/intervia/classic.webp',
                              fit: BoxFit.contain,
                            ),
                          ),
                          const Positioned(
                            left: 18,
                            top: 22,
                            bottom: 16,
                            right: 145,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'Votre avenir commence ici.',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 26),
                    Text(
                      register ? 'Créer un compte' : 'Bon retour !',
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      register
                          ? 'Préparez vos prochains entretiens.'
                          : 'Connectez-vous à votre espace candidat.',
                      style: const TextStyle(color: muted),
                    ),
                    const SizedBox(height: 22),
                    if (register) ...[
                      field(
                        firstName,
                        'Prénom',
                        Icons.person_outline,
                        validator: nameValidator,
                      ),
                      const SizedBox(height: 12),
                      field(
                        lastName,
                        'Nom',
                        Icons.person_outline,
                        validator: nameValidator,
                      ),
                      const SizedBox(height: 12),
                    ],
                    field(
                      email,
                      'Adresse email',
                      Icons.mail_outline,
                      validator: (v) =>
                          v == null ||
                              v.length > 255 ||
                              !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                  .hasMatch(v.trim())
                          ? 'Saisissez une adresse email valide.'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    field(
                      password,
                      'Mot de passe',
                      Icons.lock_outline,
                      secret: true,
                      validator: (v) =>
                          v == null ||
                              v.trim().isEmpty ||
                              utf8.encode(v).length > 72 ||
                              (register && v.length < 12)
                          ? (register
                                ? '12 caractères minimum, 72 octets maximum.'
                                : 'Mot de passe invalide.')
                          : null,
                    ),
                    if (error != null || widget.notice != null) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error ?? widget.notice!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: busy ? null : submit,
                      child: busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              register ? 'Créer mon compte' : 'Se connecter',
                            ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              register = !register;
                              error = null;
                              password.clear();
                            }),
                      child: Text(
                        register ? 'J’ai déjà un compte' : 'Créer un compte',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
