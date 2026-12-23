import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/native.dart';
import '../core/theme.dart';

class ProfilePage extends StatefulWidget {
  final ApiClient api;
  final Candidate candidate;
  final ValueChanged<Candidate> onChanged;
  final VoidCallback onLogout;
  const ProfilePage({
    super.key,
    required this.api,
    required this.candidate,
    required this.onChanged,
    required this.onLogout,
  });
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final first = TextEditingController(text: widget.candidate.firstName),
      last = TextEditingController(text: widget.candidate.lastName),
      email = TextEditingController(text: widget.candidate.email);
  final password = TextEditingController(),
      old = TextEditingController(),
      next = TextEditingController(),
      confirm = TextEditingController();
  Uint8List? avatar;
  bool busy = false;
  String? message;
  @override
  void initState() {
    super.initState();
    loadAvatar();
  }

  @override
  void dispose() {
    for (final c in [first, last, email, password, old, next, confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> loadAvatar() async {
    try {
      final result = await widget.api.request(
        '/api/candidate/profile/avatar',
        binary: true,
        allowNotFound: true,
      );
      if (mounted) setState(() => avatar = result as Uint8List?);
    } catch (e) {
      if (mounted) setState(() => message = e.toString());
    }
  }

  Future<void> operation(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => message = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() => operation(() async {
    final name = first.text.trim(),
        surname = last.text.trim(),
        address = email.text.trim();
    if (name.isEmpty ||
        surname.isEmpty ||
        name.length > 100 ||
        surname.length > 100 ||
        address.length > 255 ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(address)) {
      throw const ApiException('Vérifiez le nom et l’adresse email.');
    }
    if (address != widget.candidate.email && password.text.isEmpty) {
      throw const ApiException(
        'Mot de passe actuel requis pour modifier l’email.',
      );
    }
    final result = asJson(
      await widget.api.request(
        '/api/candidate/profile',
        method: 'PUT',
        body: {
          'firstName': name,
          'lastName': surname,
          'email': address,
          if (password.text.isNotEmpty) 'currentPassword': password.text,
        },
      ),
    );
    final updated = Candidate.fromJson({...result, 'userId': result['id']});
    if (mounted) {
      password.clear();
      widget.onChanged(updated);
      setState(() => message = 'Profil enregistré.');
    }
  });
  Future<void> changePassword() => operation(() async {
    if (old.text.isEmpty ||
        next.text.length < 12 ||
        utf8.encode(next.text).length > 72 ||
        next.text != confirm.text) {
      throw const ApiException(
        '12 caractères minimum, 72 octets maximum et confirmation identique.',
      );
    }
    await widget.api.request(
      '/api/candidate/profile/password',
      method: 'PUT',
      body: {
        'currentPassword': old.text,
        'newPassword': next.text,
        'confirmPassword': confirm.text,
      },
    );
    if (mounted) {
      old.clear();
      next.clear();
      confirm.clear();
      setState(() => message = 'Mot de passe modifié.');
    }
  });
  Future<void> upload() => operation(() async {
    final file = await NativeBridge.pick(photo: true);
    if (file == null) return;
    await widget.api.upload(
      '/api/candidate/profile/avatar',
      'PUT',
      file.name,
      file.mime,
      file.bytes,
    );
    await loadAvatar();
    if (mounted) setState(() => message = 'Photo enregistrée.');
  });
  Future<void> delete() => operation(() async {
    await widget.api.request('/api/candidate/profile/avatar', method: 'DELETE');
    if (mounted) setState(() => avatar = null);
  });
  Widget field(TextEditingController c, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          enabled: !busy,
          obscureText: secret,
          enableSuggestions: !secret,
          autocorrect: !secret,
          decoration: InputDecoration(labelText: label),
        ),
      );
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const Text(
        'Mon profil',
        style: TextStyle(fontSize: 27, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 16),
      Panel(
        child: Column(
          children: [
            CircleAvatar(
              radius: 50,
              backgroundColor: peach,
              backgroundImage: avatar == null ? null : MemoryImage(avatar!),
              child: avatar == null
                  ? const Icon(Icons.person, size: 45, color: action)
                  : null,
            ),
            const SizedBox(height: 10),
            Text(
              '${widget.candidate.firstName} ${widget.candidate.lastName}',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            Text(widget.candidate.email),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: busy ? null : upload,
              icon: const Icon(Icons.photo_outlined),
              label: const Text('Changer la photo'),
            ),
            if (avatar != null)
              TextButton(
                onPressed: busy ? null : delete,
                child: const Text('Supprimer la photo'),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Informations personnelles',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 14),
            field(first, 'Prénom'),
            field(last, 'Nom'),
            field(email, 'Email'),
            field(
              password,
              'Mot de passe actuel (si changement email)',
              secret: true,
            ),
            FilledButton(
              onPressed: busy ? null : save,
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Sécurité',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 14),
            field(old, 'Mot de passe actuel', secret: true),
            field(next, 'Nouveau mot de passe', secret: true),
            field(confirm, 'Confirmer', secret: true),
            FilledButton(
              onPressed: busy ? null : changePassword,
              child: const Text('Modifier le mot de passe'),
            ),
          ],
        ),
      ),
      if (busy) const LinearProgressIndicator(),
      if (message != null)
        Padding(padding: const EdgeInsets.all(10), child: Text(message!)),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: busy ? null : widget.onLogout,
        icon: const Icon(Icons.logout),
        label: const Text('Se déconnecter'),
      ),
    ],
  );
}
