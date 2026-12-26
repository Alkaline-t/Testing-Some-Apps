import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../pad_server.dart';
import '../widgets.dart';
import 'pad_setup.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key});
  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  late Future<List<(String, String)>> _addresses = PadServer.addresses();

  @override
  Widget build(BuildContext context) {
    final app = Scope.of(context);
    final pad = app.pad;
    final big = Theme.of(context).textTheme.displayMedium;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Image.asset('assets/aura_connect_logo.webp', width: 34, height: 34),
            const SizedBox(width: 10),
            const Text('Aura Connect'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh address',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() => _addresses = PadServer.addresses()),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: SwitchListTile(
              value: pad.status != PadStatus.off,
              onChanged: app.setServer,
              title: Text(switch (pad.status) {
                PadStatus.connected => 'Connected to ${pad.deviceId}',
                PadStatus.waiting => 'Waiting for the pad',
                PadStatus.off => 'Server is off',
              }),
              subtitle: Text(pad.error ?? 'Phone and pad on the same Wi-Fi'),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.wifi),
            label: const Text('Set up pad from phone'),
            onPressed: pad.status == PadStatus.off ? null : () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => PadSetupScreen(port: app.port, code: pad.code)),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text('Pairing code'),
                  SelectableText(pad.code, style: big),
                  TextButton(
                    onPressed: app.renewCode,
                    child: const Text('New code'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder(
            future: _addresses,
            builder: (context, snapshot) {
              final list = snapshot.data ?? const [];
              return Card(
                child: Column(
                  children: [
                    if (list.isEmpty)
                      const ListTile(
                        title: Text('No network address found'),
                        subtitle: Text('Join Wi-Fi, then refresh'),
                      ),
                    for (final (name, ip) in list)
                      ListTile(
                        title: Text('ws://$ip:${app.port}/device'),
                        subtitle: Text(name),
                        trailing: const Icon(Icons.copy),
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: ip));
                          toast(context, 'IP address copied');
                        },
                      ),
                    ListTile(
                      title: Text('Port ${app.port}'),
                      trailing: const Icon(Icons.edit),
                      onTap: () async {
                        final v = await askText(context, 'Port', '${app.port}');
                        final port = int.tryParse(v ?? '');
                        if (port != null && port > 1023 && port < 65536) {
                          await app.setServer(true, port);
                        }
                      },
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '1. Connect this phone and the ESP32 to the same Wi-Fi.\n'
                '2. Tap Set up pad from phone to send the connection details.\n'
                '3. Power the pad. The status above turns to Connected.\n'
                '4. Open a note and write.\n\n'
                'If it still says Waiting after setup, refresh the phone Wi-Fi address and set up the pad again. The pad returns to setup automatically if it cannot join Wi-Fi. Guest networks may block devices from seeing each other; try a trusted 2.4 GHz network.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
