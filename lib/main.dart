import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'net/game_client.dart';
import 'ui/menu_screens.dart';
import 'ui/race_screen.dart';
import 'ui/scene3d/gfx.dart';
import 'ui/scene3d/race_view_3d.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  unawaited(SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]));
  unawaited(RaceView3D.warmUp());
  final prefs = await SharedPreferences.getInstance();
  Gfx.load(prefs);
  runApp(PoygaApp(client: GameClient(), profile: Profile(prefs)));
}

class PoygaApp extends StatelessWidget {
  const PoygaApp({super.key, required this.client, required this.profile});
  final GameClient client;
  final Profile profile;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Poyga',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: _Root(client: client, profile: profile),
      );
}

class _Root extends StatefulWidget {
  const _Root({required this.client, required this.profile});
  final GameClient client;
  final Profile profile;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  GameClient get c => widget.client;

  @override
  void initState() {
    super.initState();
    c.addListener(_onChange);
  }

  @override
  void dispose() {
    c.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    // Poyga tugasa yoki aloqa uzilsa, ochiq qolgan oynalar yopiladi.
    if (c.stage != Stage.race || c.error != null) {
      Navigator.of(context).popUntil((r) => r.isFirst);
    }
    if (c.stage == Stage.lobby) unawaited(RaceView3D.prepare(c.track));
    final error = c.error;
    if (error != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
      c.clearError();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final session = c.session;
    return switch (c.stage) {
      Stage.home => HomeScreen(client: c, profile: widget.profile),
      Stage.connecting => Scaffold(
          body: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 18),
              const Text('Ulanmoqda…'),
              const SizedBox(height: 18),
              OutlinedButton(
                  onPressed: () => c.leave(),
                  child: const Text('Bekor qilish')),
            ]),
          ),
        ),
      Stage.lobby => LobbyScreen(client: c, profile: widget.profile),
      Stage.race when session != null =>
        RaceScreen(key: ObjectKey(session), client: c, session: session),
      Stage.race => const SizedBox.shrink(),
      Stage.results => ResultsScreen(client: c),
    };
  }
}
