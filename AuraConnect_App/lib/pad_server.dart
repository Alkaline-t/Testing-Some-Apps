/// The phone side of the Wi-Fi link: a small WebSocket server the ESP32
/// connects to. Pure dart:io, so it can be tested without a phone.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'logic.dart';

const defaultPort = 8765;
const discoveryPort = 8766;

enum PadStatus { off, waiting, connected }

String newPairingCode() =>
    (Random.secure().nextInt(900000) + 100000).toString();

class PadServer {
  PadServer(this.code);

  String code;
  String? deviceId, error;
  double? padAspect;

  HttpServer? _http;
  RawDatagramSocket? _discovery;
  WebSocket? _pad;
  int _badCodes = 0;
  DateTime? _lockedUntil;

  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _changes = StreamController<PadStatus>.broadcast();

  /// Validated messages from the paired pad.
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  Stream<PadStatus> get changes => _changes.stream;

  int? get port => _http?.port;
  PadStatus get status => _http == null
      ? PadStatus.off
      : _pad == null
      ? PadStatus.waiting
      : PadStatus.connected;

  void _changed() => _changes.add(status);

  Future<void> start([int port = defaultPort]) async {
    await stop();
    error = null;
    try {
      _http = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _http!.listen(_accept, onError: (Object _) {});
    } on SocketException catch (e) {
      error = 'Could not open port $port: ${e.osError?.message ?? e.message}';
    }
    if (_http != null) await _startDiscovery();
    _changed();
  }

  /// Lets the pad find the phone without a typed IP address.
  Future<void> _startDiscovery() async {
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
      );
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = socket.receive();
        if (packet == null) return;
        final text = utf8.decode(packet.data, allowMalformed: true).trim();
        if (text == 'HWPAD_DISCOVER' && _http != null) {
          socket.send(
            utf8.encode('HWPAD_HERE ${_http!.port}'),
            packet.address,
            packet.port,
          );
        }
      }, onError: (Object _) {});
      _discovery = socket;
    } on SocketException {
      // Discovery is a convenience; typing the IP address still works.
    }
  }

  Future<void> stop() async {
    final pad = _pad, http = _http;
    _pad = null;
    _http = null;
    _discovery?.close();
    _discovery = null;
    deviceId = null;
    // Not awaited: a pad that vanished would delay the close handshake.
    unawaited(pad?.close());
    await http?.close(force: true);
    _changed();
  }

  void send(Map<String, dynamic> message) => _pad?.add(jsonEncode(message));

  /// Drop the current pad, for example after the code is changed.
  void unpair() {
    final pad = _pad;
    _pad = null;
    deviceId = null;
    unawaited(pad?.close());
    _changed();
  }

  Future<void> _accept(HttpRequest request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write('Handwriting pad server');
      await request.response.close();
      return;
    }
    final WebSocket socket;
    try {
      socket = await WebSocketTransformer.upgrade(
        request,
        compression: CompressionOptions.compressionOff,
      );
    } catch (_) {
      return;
    }
    socket.pingInterval = const Duration(seconds: 5);
    var paired = false;
    final helloTimeout = Timer(const Duration(seconds: 10), () {
      if (!paired) socket.close();
    });

    void refuse(String reason) {
      socket.add(jsonEncode({'type': 'pair_error', 'reason': reason}));
      socket.close();
    }

    socket.listen(
      (data) {
        if (data is! String || data.length > 4096) {
          socket.close(WebSocketStatus.messageTooBig);
          return;
        }
        Object? decoded;
        try {
          decoded = jsonDecode(data);
        } on FormatException {
          return;
        }
        final message = validateMessage(decoded);
        if (message == null) return;

        if (!paired) {
          if (message['type'] != 'hello' && message['type'] != 'pair_request') return;
          final locked = _lockedUntil;
          if (locked != null && DateTime.now().isBefore(locked)) {
            return refuse('locked');
          }
          if ((message['code'] ?? message['pair_code'] ?? message['pairing_code']) != code) {
            if (++_badCodes >= 5) {
              _badCodes = 0;
              _lockedUntil = DateTime.now().add(const Duration(minutes: 1));
            }
            return refuse('bad_code');
          }
          paired = true;
          helloTimeout.cancel();
          _badCodes = 0;
          unawaited(_pad?.close());
          _pad = socket;
          deviceId = '${message['device_id'] ?? message['device'] ?? 'ESP32'}';
          final w = message['width'], h = message['height'];
          padAspect = w is num && h is num && w > 0 && h > 0
              ? (w / h).clamp(0.3, 4.0).toDouble()
              : null;
          send({'type': 'pair_ok', 'protocol': 1});
          _changed();
          return;
        }

        if (!identical(socket, _pad)) return;
        if (message['type'] == 'ping') {
          send({'type': 'pong'});
          return;
        }
        _messages.add(message);
        if (message['type'] == 'stroke_end') send({'type': 'ack'});
      },
      onDone: () {
        helloTimeout.cancel();
        if (identical(socket, _pad)) {
          _pad = null;
          deviceId = null;
          _messages.add({'type': 'stroke_end'}); // finish a half-drawn stroke
          _changed();
        }
      },
      onError: (Object _) {},
    );
  }

  /// IPv4 addresses to show on the pairing screen, Wi-Fi first.
  static Future<List<(String, String)>> addresses() async {
    final found = <(String, String)>[];
    try {
      for (final i in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        for (final a in i.addresses) {
          if (!a.isLoopback) found.add((i.name, a.address));
        }
      }
    } on SocketException {
      return found;
    }
    int rank((String, String) e) =>
        RegExp(r'^(wlan|ap|swlan|wl|en)').hasMatch(e.$1) ? 0 : 1;
    found.sort((a, b) => rank(a) - rank(b));
    return found;
  }
}
