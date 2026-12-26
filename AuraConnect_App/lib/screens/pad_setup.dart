import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../pad_server.dart';

class PadSetupScreen extends StatefulWidget {
  const PadSetupScreen({super.key, required this.port, required this.code});
  final int port;
  final String code;

  @override
  State<PadSetupScreen> createState() => _PadSetupScreenState();
}

class _PadSetupScreenState extends State<PadSetupScreen> {
  static const channel = MethodChannel('handwriting/setup');
  final ssid = TextEditingController();
  final password = TextEditingController();
  List<String> addresses = [];
  String? address;
  String? message;
  bool busy = false, visible = false;

  @override
  void initState() {
    super.initState();
    refreshAddresses();
  }

  Future<void> refreshAddresses() async {
    final found = await PadServer.addresses();
    final wifi = found.where((e) =>
      RegExp(r'^(wlan|wifi|swlan|wl)', caseSensitive: false).hasMatch(e.$1)
    ).map((e) => e.$2).toSet().toList();
    if (mounted) setState(() {
      addresses = wifi;
      if (!wifi.contains(address)) address = wifi.isEmpty ? null : wifi.first;
    });
  }

  Future<void> connect() async {
    if (busy) return;
    final name = ssid.text;
    final pass = password.text;
    final ip = address;
    if (name.isEmpty || utf8.encode(name).length > 32 ||
        utf8.encode(pass).length > 64 || ip == null) {
      setState(() => message = 'Enter a Wi-Fi name and connect the phone to your home Wi-Fi first.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() { busy = true; message = 'Choose HWPAD in the Android Wi-Fi prompt…'; });
    try {
      await channel.invokeMethod<bool>('configure', {
        'ssid': name, 'pass': pass,
        'uri': 'ws://$ip:${widget.port}/device', 'code': widget.code,
      });
      if (mounted) setState(() {
        password.clear();
        message = 'Wi-Fi details were sent. The pad will restart and try to connect. Return to the Connect screen; if it still says Waiting after about a minute, refresh the phone Wi-Fi address and set it up again.';
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => message = e.message ?? 'Setup failed. Try again.');
    } on MissingPluginException {
      if (mounted) setState(() => message = 'Phone setup is unavailable on this device.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    ssid.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Set up pad from phone')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('1. Connect the phone to your home Wi-Fi.\n'
          '2. Power the pad. If already configured, hold BOOT for 4 seconds and release.\n'
          '3. Enter the home Wi-Fi details below, then tap Send setup.'),
      const SizedBox(height: 20),
      TextField(controller: ssid, enabled: !busy,
        decoration: const InputDecoration(labelText: 'Home Wi-Fi name')),
      TextField(controller: password, enabled: !busy, obscureText: !visible,
        autocorrect: false, enableSuggestions: false,
        decoration: InputDecoration(labelText: 'Home Wi-Fi password',
          suffixIcon: IconButton(onPressed: () => setState(() => visible = !visible),
            icon: Icon(visible ? Icons.visibility_off : Icons.visibility)))),
      const SizedBox(height: 16),
      if (addresses.isEmpty)
        TextButton(onPressed: busy ? null : refreshAddresses,
          child: const Text('Find phone Wi-Fi address'))
      else
        Row(children: [
          Expanded(child: DropdownButtonFormField<String>(
            value: address, decoration: const InputDecoration(labelText: 'Phone Wi-Fi address'),
            items: [for (final ip in addresses) DropdownMenuItem(value: ip, child: Text(ip))],
            onChanged: busy ? null : (v) => setState(() => address = v),
          )),
          IconButton(
            tooltip: 'Refresh phone Wi-Fi address',
            onPressed: busy ? null : refreshAddresses,
            icon: const Icon(Icons.refresh),
          ),
        ]),
      const SizedBox(height: 16),
      FilledButton(onPressed: busy ? null : connect, child: const Text('Send setup')),
      if (message != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(message!)),
      const SizedBox(height: 12),
      const Text('Requires Android 10 or newer and the updated pad firmware. '
          'Use a trusted 2.4 GHz home network. Keep only the pad you want to set up in setup mode.'),
    ]),
  );
}
