import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';
import 'calibration.dart';
import 'pair.dart';

final _shapes = <double, String>{
  1.6: '16:10 landscape',
  16 / 9: '16:9 landscape',
  4 / 3: '4:3 landscape',
  0.75: '3:4 portrait',
};

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _backup(BuildContext context) async {
    try {
      final json = await Scope.read(context).store.exportJson();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/handwriting_backup.json');
      await file.writeAsString(json);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } catch (e) {
      if (context.mounted) toast(context, 'Backup failed: $e');
    }
  }

  Future<void> _restore(BuildContext context) async {
    final app = Scope.read(context);
    try {
      final picked = await openFile();
      if (picked == null) return;
      await app.store.importJson(await picked.readAsString());
      if (context.mounted) toast(context, 'Backup restored');
    } catch (e) {
      if (context.mounted) toast(context, 'Could not restore: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context);
    final profile = app.profile;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          heading('Theme'),
          Row(
            spacing: 12,
            children: [
              for (final p in const [beige, purple])
                Expanded(child: _ThemeCard(p, selected: app.palette == p)),
            ],
          ),
          heading('Writing'),
          SegmentedButton<Paper>(
            segments: [
              for (final p in Paper.values)
                ButtonSegment(value: p, label: Text(p.name)),
            ],
            selected: {app.paper},
            onSelectionChanged: (v) => app.setPaper(v.first),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<double>(
            initialValue: _shapes.containsKey(app.aspect) ? app.aspect : 1.6,
            decoration: const InputDecoration(
              labelText: 'Pad shape for new notes',
            ),
            items: [
              for (final e in _shapes.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => app.setAspect(v!),
          ),
          SwitchListTile(
            title: const Text('Show text while writing'),
            value: app.livePreview,
            onChanged: app.setLivePreview,
          ),
          SwitchListTile(
            title: const Text('Keep screen on while writing'),
            value: app.keepAwake,
            onChanged: app.setKeepAwake,
          ),
          heading('Pad'),
          ListTile(
            leading: const Icon(Icons.wifi),
            title: const Text('Connect ESP32 pad'),
            onTap: () => open(context, const PairScreen()),
          ),
          if (profile != null) ...[
            heading('Recognition for ${profile.name}'),
            ModelTile(profile.language),
            ListTile(
              leading: const Icon(Icons.draw),
              title: const Text('Add handwriting samples'),
              onTap: () => open(context, CalibrationScreen(profile: profile)),
            ),
            ListTile(
              leading: const Icon(Icons.psychology),
              title: const Text('Learned corrections and samples'),
              onTap: () => open(context, LearnedScreen(profile: profile)),
            ),
          ],
          heading('Your data'),
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: const Text('Back up all profiles'),
            subtitle: const Text('The file is not encrypted. Keep it safe.'),
            onTap: () => _backup(context),
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('Restore a backup'),
            onTap: () => _restore(context),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Notes and handwriting stay on this phone. The app uses the '
              'internet only to download recognition models (Google ML Kit, '
              'which may send Google usage statistics). The pad link is '
              'protected by a pairing code but is not encrypted, so use a '
              'Wi-Fi network you trust. Delete a profile to erase its data.',
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard(this.palette, {required this.selected});
  final AppPalette palette;
  final bool selected;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => Scope.read(context).setPalette(palette),
    borderRadius: BorderRadius.circular(16),
    child: Container(
      height: 96,
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          width: selected ? 3 : 1,
          color: selected ? palette.primary : palette.accent,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          Icon(
            selected ? Icons.check_circle : Icons.circle,
            color: palette.primary,
            size: 32,
          ),
          Text(palette.label, style: TextStyle(color: palette.text)),
        ],
      ),
    ),
  );
}

/// Everything the app remembers about a profile's handwriting, deletable.
class LearnedScreen extends StatefulWidget {
  const LearnedScreen({super.key, required this.profile});
  final Profile profile;

  @override
  State<LearnedScreen> createState() => _LearnedScreenState();
}

class _LearnedScreenState extends State<LearnedScreen> {
  List<CorrectionRule> _rules = [];
  List<Sample> _samples = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = Scope.read(context).store;
    final rules = await store.rules(widget.profile);
    final samples = await store.samples(widget.profile.id);
    if (mounted) {
      setState(() {
        _rules = rules;
        _samples = samples;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = Scope.read(context).store;
    Widget remove(Future<void> Function() action) => IconButton(
      icon: const Icon(Icons.delete_outline),
      onPressed: () async {
        await action();
        await _load();
      },
    );
    return Scaffold(
      appBar: AppBar(title: Text('Learned: ${widget.profile.name}')),
      body: ListView(
        children: [
          const ListTile(title: Text('Corrections')),
          if (_rules.isEmpty)
            const ListTile(
              subtitle: Text('None yet. Fix words after "To text".'),
            ),
          for (final r in _rules)
            ListTile(
              title: Text('${r.observed}  →  ${r.preferred}'),
              subtitle: Text('Seen ${r.count} time(s)'),
              trailing: remove(() => store.deleteRule(r.id)),
            ),
          const Divider(),
          const ListTile(title: Text('Handwriting samples')),
          if (_samples.isEmpty) const ListTile(subtitle: Text('None yet.')),
          for (final s in _samples)
            ListTile(
              title: Text(s.expected),
              subtitle: Text('Read as: ${s.recognized}'),
              trailing: remove(() => store.deleteSample(s.id)),
            ),
        ],
      ),
    );
  }
}
