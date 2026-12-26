import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'screens/home.dart';
import 'screens/profiles.dart';
import 'store.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (details) => Directionality(
    textDirection: TextDirection.ltr,
    child: ColoredBox(
      color: const Color(0xFF1B1130),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Something went wrong while displaying this screen. '
            'Please restart the app.',
            style: const TextStyle(color: Color(0xFFF0E8FF), fontSize: 16),
          ),
        ),
      ),
    ),
  );
  runApp(const Startup());
}

/// Draw the first frame before opening plugins or the database.
class Startup extends StatefulWidget {
  const Startup({super.key});
  @override
  State<Startup> createState() => _StartupState();
}

class _StartupState extends State<Startup> {
  AppState? _state;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  Future<void> _start() async {
    if (mounted) setState(() => _error = null);
    try {
      final store = await Store.open().timeout(const Duration(seconds: 30));
      final prefs = await SharedPreferences.getInstance()
          .timeout(const Duration(seconds: 30));
      final state = AppState(store, prefs);
      await state.init().timeout(const Duration(seconds: 30));
      if (!mounted) return;
      setState(() => _state = state);
    } catch (error, stack) {
      debugPrint('Aura Connect startup failed: $error');
      debugPrintStack(stackTrace: stack);
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state != null) return HandwritingApp(state);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(purple),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset('assets/aura_connect_logo.webp', width: 108, height: 108),
                  const SizedBox(height: 12),
                  const Text('Aura Connect',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 20),
                  if (_error == null) ...[
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    const Text('Starting app…'),
                  ] else ...[
                    const Text('Could not start the app.'),
                    const SizedBox(height: 8),
                    SelectableText(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _start, child: const Text('Retry')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HandwritingApp extends StatelessWidget {
  const HandwritingApp(this.state, {super.key});
  final AppState state;

  @override
  Widget build(BuildContext context) => Scope(
    state: state,
    child: Builder(
      builder: (context) {
        final state = Scope.of(context);
        final profile = state.profile;
        return MaterialApp(
          title: 'Aura Connect',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(state.palette),
          home: profile == null
              ? const ProfilesScreen()
              : HomeScreen(key: ValueKey(profile.id)),
        );
      },
    ),
  );
}
