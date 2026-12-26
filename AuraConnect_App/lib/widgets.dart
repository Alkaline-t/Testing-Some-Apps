import 'package:flutter/material.dart';

import 'app_state.dart';
import 'pad_server.dart';
import 'recognition.dart';
import 'screens/pair.dart';

Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  String action = 'Delete',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<String?> askText(
  BuildContext context,
  String title, [
  String initial = '',
]) {
  var value = initial;
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: initial,
        autofocus: true,
        onChanged: (v) => value = v,
        onFieldSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, value.trim()),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

Future<T?> open<T>(BuildContext context, Widget screen) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));

/// Connection indicator. Tapping opens pairing.
class PadChip extends StatelessWidget {
  const PadChip({super.key});

  @override
  Widget build(BuildContext context) {
    final status = Scope.of(context).pad.status;
    final (label, color) = switch (status) {
      PadStatus.connected => ('Pad on', Colors.green),
      PadStatus.waiting => ('Waiting', Colors.orange),
      PadStatus.off => ('Off', Colors.grey),
    };
    return ActionChip(
      avatar: Icon(Icons.circle, size: 12, color: color),
      label: Text(label),
      onPressed: () => open(context, const PairScreen()),
    );
  }
}

/// Shows whether a language model is on the phone and downloads it.
class ModelTile extends StatefulWidget {
  const ModelTile(this.language, {super.key, this.onReady});
  final String language;
  final VoidCallback? onReady;

  @override
  State<ModelTile> createState() => _ModelTileState();
}

class _ModelTileState extends State<ModelTile> {
  bool? _ready;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(ModelTile old) {
    super.didUpdateWidget(old);
    if (old.language != widget.language) {
      _ready = null;
      _error = null;
      _check();
    }
  }

  Future<void> _check() async {
    final language = widget.language;
    try {
      final ready = await Scope.read(context).recognizer.hasModel(language);
      if (mounted && language == widget.language) {
        setState(() => _ready = ready);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _download() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final recognizer = Scope.read(context).recognizer;
    try {
      if (!await recognizer.download(widget.language)) {
        _error = 'Download failed. Check the internet connection.';
      }
    } catch (e) {
      _error = 'Download failed: $e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _check();
    if (_ready == true) widget.onReady?.call();
  }

  @override
  Widget build(BuildContext context) {
    final supported = Scope.read(context).recognizer.supported;
    return Card(
      child: ListTile(
        leading: Icon(_ready == true ? Icons.offline_pin : Icons.translate),
        title: Text(
          'Recognition: ${languages[widget.language] ?? widget.language}',
        ),
        subtitle: Text(
          !supported
              ? 'Unavailable: needs an Android or iOS phone'
              : _error ??
                    (_ready == true
                        ? 'Ready, works offline'
                        : 'Model not on this phone. Needs internet once.'),
        ),
        trailing: _busy
            ? const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(),
              )
            : supported && _ready == false
            ? FilledButton(onPressed: _download, child: const Text('Download'))
            : null,
      ),
    );
  }
}
