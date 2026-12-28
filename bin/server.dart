import 'dart:io';

import 'package:poyga/net/race_server.dart';

/// Internet orqali o'ynash uchun alohida server:
///   dart run bin/server.dart [port]
Future<void> main(List<String> args) async {
  final port = int.tryParse(
          args.firstOrNull ?? Platform.environment['PORT'] ?? '') ??
      RaceServer.defaultPort;
  final server = await RaceServer.start(port: port);
  stdout.writeln('Poyga serveri ${server.port}-portda ishlamoqda');
}
