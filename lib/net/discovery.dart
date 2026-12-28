import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'race_server.dart';

/// Server manzili: "192.168.1.5", "host:4040" yoki "wss://host".
class ServerAddress {
  const ServerAddress(this.host, this.port, {this.secure = false});

  final String host;
  final int port;
  final bool secure;

  static ServerAddress? tryParse(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'ws://$s';
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty) return null;
    final secure = uri.scheme == 'wss' || uri.scheme == 'https';
    if (!secure && uri.scheme != 'ws' && uri.scheme != 'http') return null;
    final port =
        uri.hasPort ? uri.port : (secure ? 443 : RaceServer.defaultPort);
    return ServerAddress(uri.host, port, secure: secure);
  }

  Uri get ws => Uri(
      scheme: secure ? 'wss' : 'ws', host: host, port: port, path: '/ws');
  Uri get info => Uri(
      scheme: secure ? 'https' : 'http', host: host, port: port, path: '/info');

  String get label => !secure && port == RaceServer.defaultPort
      ? host
      : '${secure ? 'wss://' : ''}$host${secure && port == 443 ? '' : ':$port'}';

  @override
  bool operator ==(Object other) =>
      other is ServerAddress &&
      other.host == host &&
      other.port == port &&
      other.secure == secure;

  @override
  int get hashCode => Object.hash(host, port, secure);
}

class FoundRoom {
  const FoundRoom(this.server, this.code, this.host, this.track, this.players,
      this.open);

  final ServerAddress server;
  final String code, host, track;
  final int players;
  final bool open;
}

/// Qurilmaning mahalliy tarmoqdagi IPv4 manzillari.
Future<List<String>> localAddresses() async {
  try {
    final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final out = <String>[
      for (final i in list)
        for (final a in i.addresses)
          if (_isPrivate(a.address)) a.address,
    ];
    // Uy Wi-Fi tarmoqlari odatda 192.168.x.x — birinchi ko'rsatamiz.
    out.sort((a, b) => (a.startsWith('192.168.') ? 0 : 1)
        .compareTo(b.startsWith('192.168.') ? 0 : 1));
    return out;
  } catch (_) {
    return const [];
  }
}

bool _isPrivate(String ip) {
  final p = ip.split('.').map(int.parse).toList();
  return p[0] == 10 ||
      (p[0] == 172 && p[1] >= 16 && p[1] < 32) ||
      (p[0] == 192 && p[1] == 168);
}

/// Serverdagi xonalar ro'yxati; server topilmasa `null`.
Future<List<FoundRoom>?> fetchRooms(ServerAddress server,
    {Duration timeout = const Duration(seconds: 5)}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    return await () async {
      final res = await (await client.getUrl(server.info)).close();
      final body = await res.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map<String, dynamic>;
      if (json['app'] != 'poyga') return null;
      return [
        for (final r in json['rooms'] as List)
          FoundRoom(server, r['code'] as String, r['host'] as String,
              r['track'] as String, r['players'] as int, r['open'] as bool),
      ];
    }()
        .timeout(timeout * 2);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Wi-Fi tarmog'idagi o'yinlarni qidiradi. UDP multicast o'rniga /24 tarmoqni
/// TCP orqali tekshiramiz: iOS'da maxsus ruxsatnoma (entitlement) kerak emas.
Future<List<FoundRoom>> scanLan() async {
  final hosts = <String>{'127.0.0.1'};
  for (final ip in (await localAddresses()).take(3)) {
    final prefix = ip.substring(0, ip.lastIndexOf('.') + 1);
    hosts.addAll([for (var i = 1; i < 255; i++) '$prefix$i']);
  }
  final found = <String, FoundRoom>{};
  final queue = hosts.iterator;
  Future<void> worker() async {
    while (queue.moveNext()) {
      final rooms = await fetchRooms(
          ServerAddress(queue.current, RaceServer.defaultPort),
          timeout: const Duration(milliseconds: 500));
      for (final r in rooms ?? const <FoundRoom>[]) {
        found.putIfAbsent(r.code, () => r);
      }
    }
  }

  await Future.wait([for (var i = 0; i < 48; i++) worker()]);
  return found.values.toList()..sort((a, b) => a.host.compareTo(b.host));
}
