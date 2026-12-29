import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/arena.dart';
import 'package:poyga/core/track.dart';
import 'package:poyga/main.dart';
import 'package:poyga/net/game_client.dart';
import 'package:poyga/net/race_session.dart';
import 'package:poyga/ui/menu_screens.dart';
import 'package:poyga/ui/scene3d/gfx.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const sizes = {
    'telefon': Size(667, 375),
    'desktop': Size(1280, 800),
    'tor oyna': Size(420, 700),
  };
  const players = [
    PlayerInfo(1, 'Ali', 0, false),
    PlayerInfo(2, 'Alpomish', 1, true),
    PlayerInfo(3, 'Barchin', 2, true),
  ];

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    testWidgets('hamma ekran $name o\'lchamiga sig\'adi', (tester) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final client = GameClient();
      await tester.pumpWidget(PoygaApp(
          client: client,
          profile: Profile(await SharedPreferences.getInstance())));
      expect(find.text("O'yinga qo'shilish"), findsOneWidget);
      if (name != 'tor oyna') {
        final last = tester.getRect(find.text('Botlar bilan mashq'));
        expect(last.bottom, lessThan(size.height), reason: 'tugma ko\'rinsin');
      }

      client
        ..myId = 1
        ..hostId = 1
        ..code = 'ABCD'
        ..players = players
        ..stage = Stage.lobby;
      client.clearError();
      Future<void> show(Stage stage) async {
        client
          ..stage = stage
          ..error = null;
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        client.notifyListeners();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
      }

      await show(Stage.lobby);
      expect(find.text('Poygani boshlash'), findsOneWidget);
      expect(find.text('Poygani boshlash').hitTestable(), findsOneWidget);

      for (final k in ['Karvon', 'Lochin', 'Arxar', "Qo'rg'on"]) {
        expect(find.text(k), findsOneWidget);
      }

      for (final track in Track.all) {
        client.session = RaceSession(
            track: track, laps: 3, me: players[0], grid: players, startInMs: 0)
          ..pickups = [for (final _ in Arena.spotsOf(track)) Power.gumbaz]
          ..slots = [Power.burgut, Power.usta]
          ..hazards = [
            for (final p in [Power.burgut, Power.boron, Power.arqon])
              Hazard(p.index, p, 2, 0, s: 100, target: 1),
          ];
        await show(Stage.race);
        expect(find.textContaining('Aylana 1/3'), findsOneWidget);
        expect(find.byTooltip('Chiqish'), findsOneWidget);
        expect(find.textContaining('Burgut'), findsOneWidget);
        if (track == Track.all.first) {
          await tester.tap(find.byTooltip('Grafika'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          for (final u in Upscale.values) {
            expect(find.text(u.title), findsOneWidget);
          }
          await tester.ensureVisible(find.text('Tezlik'));
          await tester.pump();
          await tester.tap(find.text('Tezlik'));
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(milliseconds: 400));
          expect(Gfx.upscale, Upscale.tezlik);
          Gfx.upscale = Upscale.sifat;
        }
      }

      client.results = const [
        RaceResult(1, 'Ali', 0, 61230, 20110),
        RaceResult(2, 'Alpomish', 1, null, null),
      ];
      await show(Stage.results);
      expect(find.text("G'alaba!"), findsOneWidget);
      expect(find.text('1:01.23'), findsOneWidget);
    });
  }
}
