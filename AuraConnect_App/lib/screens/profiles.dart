import 'package:flutter/material.dart';

import '../app_state.dart';
import '../logic.dart';
import '../models.dart';
import '../recognition.dart';
import '../widgets.dart';
import 'calibration.dart';

class ProfilesScreen extends StatefulWidget {
  const ProfilesScreen({super.key});
  @override
  State<ProfilesScreen> createState() => _ProfilesScreenState();
}

class _ProfilesScreenState extends State<ProfilesScreen> {
  List<Profile>? _profiles;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await Scope.read(context).store.profiles();
    if (mounted) setState(() => _profiles = list);
  }

  Future<void> _choose(Profile p) async {
    final navigator = Navigator.of(context);
    await Scope.read(context).selectProfile(p);
    navigator.popUntil((route) => route.isFirst);
  }

  Future<void> _edit([Profile? p]) async {
    final saved = await open<Profile>(
      context,
      ProfileEditScreen(profile: p, taken: [for (final e in _profiles!) e.id]),
    );
    if (saved == null || !mounted) return;
    final state = Scope.read(context);
    if (p == null) {
      await _choose(saved);
    } else {
      if (state.profile?.id == saved.id) await state.selectProfile(saved);
      await _load();
    }
  }

  Future<void> _delete(Profile p) async {
    final ok = await confirm(
      context,
      'Delete ${p.name}?',
      'All notes, corrections and samples of ${p.id} are removed. This cannot be undone.',
    );
    if (!ok || !mounted) return;
    final state = Scope.read(context);
    await state.store.deleteProfile(p.id);
    if (state.profile?.id == p.id) {
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
      await state.selectProfile(null);
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final profiles = _profiles;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Image.asset('assets/aura_connect_logo.webp', width: 34, height: 34),
            const SizedBox(width: 10),
            const Text('Aura Connect'),
          ],
        ),
      ),
      floatingActionButton: profiles == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _edit,
              icon: const Icon(Icons.person_add),
              label: const Text('New profile'),
            ),
      body: profiles == null
          ? const Center(child: CircularProgressIndicator())
          : profiles.isEmpty
          ? const Center(child: Text('Create a profile to start writing.'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 8, 8, 16),
                  child: Text('Who is writing?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                ),
                for (final p in profiles)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        child: Text(p.name.characters.first.toUpperCase()),
                      ),
                      title: Text(p.name),
                      subtitle: Text(
                        '${p.id}  •  ${languages[p.language] ?? p.language}',
                      ),
                      onTap: () => _choose(p),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) => switch (v) {
                          'edit' => _edit(p),
                          'train' => open(
                            context,
                            CalibrationScreen(profile: p),
                          ),
                          _ => _delete(p),
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(
                            value: 'train',
                            child: Text('Handwriting samples'),
                          ),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class ProfileEditScreen extends StatefulWidget {
  const ProfileEditScreen({super.key, this.profile, required this.taken});
  final Profile? profile;
  final List<String> taken;

  @override
  State<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile?.name);
  late final _id = TextEditingController(
    text: widget.profile?.id ?? nextProfileId(widget.taken),
  );
  late final _terms = TextEditingController(text: widget.profile?.terms);
  late String _language = widget.profile?.language ?? 'en-US';

  @override
  void dispose() {
    _name.dispose();
    _id.dispose();
    _terms.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final profile = Profile(
      widget.profile?.id ?? _id.text.trim(),
      _name.text.trim(),
      _language,
      widget.profile?.createdAt ?? DateTime.now().millisecondsSinceEpoch,
      _terms.text.trim(),
    );
    await Scope.read(context).store.saveProfile(profile);
    if (mounted) Navigator.pop(context, profile);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.profile == null ? 'New profile' : 'Edit profile'),
    ),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            controller: _name,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Display name'),
            validator: (v) => v!.trim().isEmpty ? 'Enter a name' : null,
          ),
          TextFormField(
            controller: _id,
            enabled: widget.profile == null,
            maxLength: 16,
            decoration: const InputDecoration(labelText: 'Unique ID'),
            validator: (v) => v!.trim().isEmpty
                ? 'Enter an ID'
                : widget.profile == null && widget.taken.contains(v.trim())
                ? 'This ID is already used'
                : null,
          ),
          DropdownButtonFormField<String>(
            initialValue: _language,
            decoration: const InputDecoration(
              labelText: 'Handwriting language',
            ),
            items: [
              for (final e in languages.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() => _language = v!),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _terms,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'My words (names, subjects), comma separated',
              helperText: 'Preferred when the recognizer is unsure',
            ),
          ),
          const SizedBox(height: 16),
          ModelTile(_language),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Save profile')),
        ],
      ),
    ),
  );
}
