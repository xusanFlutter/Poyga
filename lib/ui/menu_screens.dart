import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/car.dart';
import '../core/track.dart';
import '../net/discovery.dart';
import '../net/game_client.dart';
import 'scene3d/race_view_3d.dart';
import 'theme.dart';
import 'track_art.dart';

/// O'yinchi ismi, rangi va oxirgi server manzili.
class Profile extends ChangeNotifier {
  Profile(this._prefs)
      : name = _prefs.getString('name') ?? '',
        color = (_prefs.getInt('color') ?? 0) % carColors.length,
        kind = CarKind.byName(_prefs.getString('car')),
        server = _prefs.getString('server') ?? '';

  final SharedPreferences _prefs;
  String name, server;
  int color;
  CarKind kind;

  String get displayName => name.trim().isEmpty ? "O'yinchi" : name.trim();

  void setName(String v) {
    name = v;
    unawaited(_prefs.setString('name', v));
  }

  void setServer(String v) {
    server = v;
    unawaited(_prefs.setString('server', v));
  }

  void setKind(CarKind v) {
    kind = v;
    unawaited(_prefs.setString('car', v.name));
    notifyListeners();
  }

  void setColor(int v) {
    color = v;
    unawaited(_prefs.setInt('color', v));
    notifyListeners();
  }
}

/// Ikki ustunli sahifa; tor ekranda ustunlar ustma-ust tushadi.
class _TwoPane extends StatelessWidget {
  const _TwoPane({required this.left, required this.right, this.footer});
  final Widget left, right;

  /// Asosiy tugma: chap ustun aylantirilganda ham doim ko'rinib turadi.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        minimum: const EdgeInsets.all(20),
        child: LayoutBuilder(builder: (context, box) {
          if (box.maxWidth < 620) {
            return Column(children: [
              Expanded(
                child: ListView(children: [
                  left,
                  const SizedBox(height: 24),
                  SizedBox(height: 320, child: right),
                ]),
              ),
              if (footer != null) ...[
                const SizedBox(height: 14),
                SizedBox(width: double.infinity, child: footer!),
              ],
            ]);
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1240),
              child: Row(children: [
                Expanded(
                  flex: 5,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Flexible(child: SingleChildScrollView(child: left)),
                        if (footer != null) ...[
                          const SizedBox(height: 14),
                          footer!,
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 28),
                Expanded(flex: 6, child: right),
              ]),
            ),
          );
        }),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.client, required this.profile});
  final GameClient client;
  final Profile profile;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final _name = TextEditingController(text: widget.profile.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile, c = widget.client;
    // Yotqizilgan telefonda hammasi bitta ekranga sig'ishi kerak.
    final compact = MediaQuery.sizeOf(context).height < 480;
    final title = Text('Poyga',
        style: TextStyle(
            fontSize: compact ? 40 : 60,
            height: 1,
            letterSpacing: -2,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w900));
    final nameField = TextField(
      controller: _name,
      onChanged: p.setName,
      maxLength: 14,
      textInputAction: TextInputAction.done,
      decoration:
          const InputDecoration(labelText: 'Ismingiz', counterText: ''),
    );
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) => _TwoPane(
        left: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact)
              Row(children: [
                title,
                const SizedBox(width: 18),
                Expanded(child: nameField),
              ])
            else ...[
              title,
              const SizedBox(height: 18),
              nameField,
            ],
            const SizedBox(height: 12),
            Row(children: [
              for (var i = 0; i < carColors.length; i++)
                Expanded(
                  child: _ColorDot(
                      index: i,
                      selected: i == p.color,
                      onTap: () => p.setColor(i)),
                ),
            ]),
            SizedBox(height: compact ? 12 : 18),
            FilledButton(
              onPressed: () => c.hostLan(p.displayName, p.color, p.kind),
              child: const Text("Do'stlar uchun o'yin ochish"),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => JoinScreen(client: c, profile: p))),
              child: const Text("O'yinga qo'shilish"),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => c.playSolo(p.displayName, p.color, p.kind),
              child: const Text('Botlar bilan mashq'),
            ),
          ],
        ),
        right: CarPreview(color: p.color, kind: p.kind),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot(
      {required this.index, required this.selected, required this.onTap});
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Mashina rangi ${index + 1}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 44,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                width: 2.5,
                color: selected ? Palette.sand : Colors.transparent),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
                color: carColors[index],
                borderRadius: BorderRadius.circular(5)),
          ),
        ),
      ),
    );
  }
}

/// Tanlangan mashina 3D supada aylanadi; burchagida trassa xaritasi.
class CarPreview extends StatefulWidget {
  const CarPreview(
      {super.key, required this.color, required this.kind, this.track});
  final int color;
  final CarKind kind;
  final Track? track;

  @override
  State<CarPreview> createState() => _CarPreviewState();
}

class _CarPreviewState extends State<CarPreview>
    with SingleTickerProviderStateMixin {
  final _repaint = ValueNotifier(0);
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _dt = 0;
  CarShowroom? _room;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((now) {
      _dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.1);
      _last = now;
      _repaint.value++;
    });
    unawaited(_open());
  }

  Future<void> _open() async {
    final room =
        await CarShowroom.create(carColors[widget.color], widget.kind);
    if (room == null) return;
    if (!mounted) return room.dispose();
    room.show(carColors[widget.color], widget.kind);
    setState(() => _room = room);
    unawaited(_ticker.start());
  }

  @override
  void didUpdateWidget(CarPreview old) {
    super.didUpdateWidget(old);
    _room?.show(carColors[widget.color], widget.kind);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    _room?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = _room, track = widget.track;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: DecoratedBox(
        decoration: const BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Palette.cobaltLight, Palette.night])),
        child: Stack(fit: StackFit.expand, children: [
          if (room != null)
            RepaintBoundary(
              child: CustomPaint(
                  painter: _RoomPainter(room, () => _dt,
                      MediaQuery.devicePixelRatioOf(context), _repaint)),
            ),
          if (track != null)
            Positioned(
              left: 14,
              top: 12,
              width: 170,
              height: 110,
              child: CustomPaint(painter: MiniMapPainter(track, line: 4)),
            ),
        ]),
      ),
    );
  }
}

class _RoomPainter extends CustomPainter {
  _RoomPainter(this.room, this.dt, this.pixelRatio, Listenable repaint)
      : super(repaint: repaint);
  final CarShowroom room;
  final double Function() dt;
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.isEmpty) room.paint(canvas, size, dt(), pixelRatio);
  }

  @override
  bool shouldRepaint(_RoomPainter old) => old.room != room;
}

class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key, required this.client, required this.profile});
  final GameClient client;
  final Profile profile;

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  late final _address = TextEditingController(text: widget.profile.server);
  List<FoundRoom>? _lan;
  ServerAddress? _server;
  List<FoundRoom> _serverRooms = const [];
  String? _addressError;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    unawaited(_scanLoop());
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _scanLoop() async {
    while (mounted) {
      final rooms = await scanLan();
      if (!mounted) return;
      setState(() => _lan = rooms);
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  Future<void> _check() async {
    final server = ServerAddress.tryParse(_address.text);
    if (server == null) {
      setState(() => _addressError = 'Masalan: 192.168.1.5');
      return;
    }
    widget.profile.setServer(_address.text.trim());
    setState(() {
      _checking = true;
      _addressError = null;
    });
    final rooms = await fetchRooms(server);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _server = rooms == null ? null : server;
      _serverRooms = rooms ?? const [];
      if (rooms == null) _addressError = 'Bu manzilda server javob bermadi';
    });
  }

  void _join(ServerAddress server, String? code) {
    Navigator.of(context).pop();
    unawaited(widget.client.joinServer(
        server,
        code,
        widget.profile.displayName,
        widget.profile.color,
        widget.profile.kind));
  }

  @override
  Widget build(BuildContext context) {
    final lan = _lan;
    return Scaffold(
      appBar: AppBar(
          backgroundColor: Palette.night,
          title: const Text("O'yinga qo'shilish")),
      body: SafeArea(
        minimum: const EdgeInsets.symmetric(horizontal: 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                const _Heading("Shu Wi-Fi'dagi o'yinlar"),
                if (lan == null)
                  const _Note('Qidirilmoqda…', busy: true)
                else if (lan.isEmpty)
                  const _Note(
                      "Hozircha o'yin yo'q. Do'stingiz o'yin ochsa, shu yerda "
                      "paydo bo'ladi. Ikkala qurilma bitta Wi-Fi'da bo'lsin.",
                      busy: true)
                else
                  for (final r in lan)
                    _RoomTile(r, () => _join(r.server, r.code)),
                const SizedBox(height: 20),
                const _Heading("Manzil orqali yoki internet server"),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _address,
                        autocorrect: false,
                        keyboardType: TextInputType.url,
                        onSubmitted: (_) => _check(),
                        decoration: InputDecoration(
                            hintText: '192.168.1.5',
                            errorText: _addressError),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: _checking ? null : _check,
                      child: Text(_checking ? 'Tekshirilmoqda…' : 'Ulanish'),
                    ),
                  ],
                ),
                if (_server case final server?) ...[
                  const SizedBox(height: 10),
                  for (final r in _serverRooms)
                    _RoomTile(r, () => _join(server, r.code)),
                  OutlinedButton(
                    onPressed: () => _join(server, null),
                    child: const Text('Bu serverda yangi xona ochish'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text,
            style:
                const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.busy = false});
  final String text;
  final bool busy;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          if (busy) ...[
            const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 14),
          ],
          Expanded(
              child:
                  Text(text, style: const TextStyle(color: Palette.sandDim))),
        ]),
      );
}

class _RoomTile extends StatelessWidget {
  const _RoomTile(this.room, this.onJoin);
  final FoundRoom room;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        tileColor: Palette.cobalt,
        enabled: room.open,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        title: Text(room.host,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('${Track.byId(room.track).name}, '
            "${room.players} o'yinchi"),
        trailing: Text(room.open ? "Qo'shilish" : 'Poyga ketmoqda',
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: room.open ? Palette.saffron : Palette.sandDim)),
        onTap: onJoin,
      ),
    );
  }
}

class LobbyScreen extends StatelessWidget {
  const LobbyScreen({super.key, required this.client, required this.profile});
  final GameClient client;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final c = client;
    final me = c.players.where((p) => p.id == c.myId).firstOrNull;
    return _TwoPane(
      left: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            IconButton(
                tooltip: 'Chiqish',
                onPressed: () => c.leave(),
                icon: const Icon(Icons.arrow_back_rounded)),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                  c.mode == GameMode.solo ? 'Mashq' : 'Xona ${c.code}',
                  style: const TextStyle(
                      fontSize: 28, fontWeight: FontWeight.w800)),
            ),
          ]),
          if (c.mode == GameMode.host) _HostAddress(c),
          const SizedBox(height: 12),
          _CarPicker(
            selected: me?.kind ?? profile.kind,
            color: carColors[me?.color ?? profile.color],
            onChanged: (k) {
              profile.setKind(k);
              c.chooseCar(k);
            },
          ),
          const SizedBox(height: 14),
          if (c.isHost) ..._settings(c) else _summary(c),
          const SizedBox(height: 14),
          for (final p in c.players)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                SizedBox(
                    width: 48,
                    height: 26,
                    child: CustomPaint(
                        painter: _CarIcon(carColors[p.color], p.kind))),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(p.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: p.id == c.myId
                              ? FontWeight.w800
                              : FontWeight.w500)),
                ),
                const SizedBox(width: 8),
                if (p.bot || p.id == c.hostId)
                  Text(p.bot ? 'bot' : 'host',
                      style: const TextStyle(color: Palette.sandDim)),
              ]),
            ),
        ],
      ),
      footer: c.isHost
          ? FilledButton(
              onPressed: c.startRace, child: const Text('Poygani boshlash'))
          : const _Note('Host poygani boshlashini kuting', busy: true),
      right: CarPreview(
          track: c.track,
          color: me?.color ?? 0,
          kind: me?.kind ?? profile.kind),
    );
  }

  Widget _summary(GameClient c) => Text(
      '${c.track.name}, ${c.laps} aylana, '
      "${c.powers ? 'kuchlar bilan' : 'kuchlarsiz'}",
      style: const TextStyle(fontSize: 17, color: Palette.sandDim));

  List<Widget> _settings(GameClient c) => [
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final t in Track.all)
            ChoiceChip(
              label: Text(t.name),
              selected: t == c.track,
              onSelected: (_) => c.configure(track: t.id),
            ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 24, children: [
          _Stepper('Aylana', c.laps, 1, 10, (v) => c.configure(laps: v)),
          _Stepper('Botlar', c.bots, 0, 7, (v) => c.configure(bots: v)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('Kuchlar'),
            const SizedBox(width: 8),
            Switch(
                value: c.powers,
                onChanged: (v) => c.configure(powers: v)),
          ]),
        ]),
      ];
}

/// Mashina tanlash: to'rtta kartochka va tanlanganining ko'rsatkichlari.
class _CarPicker extends StatelessWidget {
  const _CarPicker(
      {required this.selected, required this.color, required this.onChanged});
  final CarKind selected;
  final Color color;
  final ValueChanged<CarKind> onChanged;

  /// Ko'rsatkichlar fizikadagi sonlardan olinadi, qo'lda yozilmaydi.
  static List<(String, double)> _stats(CarKind k) {
    double part(double Function(CarKind) of) {
      final all = CarKind.values.map(of).toList()..sort();
      return 0.25 + 0.75 * (of(k) - all.first) / (all.last - all.first);
    }

    return [
      ('Tezlik', part((k) => k.maxSpeed)),
      ('Tezlanish', part((k) => k.accel)),
      ('Burilish', part((k) => k.turn * k.grip)),
      ("Yo'lsizlik", part((k) => k.offroad)),
      ("Og'irlik", part((k) => k.mass)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final k in CarKind.values)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Semantics(
                button: true,
                selected: k == selected,
                label: 'Mashina: ${k.title}',
                excludeSemantics: true,
                child: InkWell(
                  onTap: () => onChanged(k),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color:
                          k == selected ? Palette.cobaltLight : Palette.cobalt,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          width: 2,
                          color: k == selected
                              ? Palette.saffron
                              : Colors.transparent),
                    ),
                    child: Column(children: [
                      SizedBox(
                          width: 58,
                          height: 32,
                          child: CustomPaint(painter: _CarIcon(color, k))),
                      const SizedBox(height: 4),
                      Text(k.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 8),
      Text(selected.about,
          style: const TextStyle(fontSize: 14, color: Palette.sandDim)),
      const SizedBox(height: 6),
      Row(children: [
        for (final (label, value) in _stats(selected))
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5)),
                    const SizedBox(height: 3),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                          value: value,
                          minHeight: 6,
                          color: Palette.turquoise,
                          backgroundColor: Palette.cobalt),
                    ),
                  ]),
            ),
          ),
      ]),
    ]);
  }
}

class _HostAddress extends StatelessWidget {
  const _HostAddress(this.c);
  final GameClient c;

  @override
  Widget build(BuildContext context) {
    if (c.lanAddresses.isEmpty) {
      return const _Note("Wi-Fi topilmadi. Do'stlaringiz qo'shilishi uchun "
          "tarmoqqa ulanib, o'yinni qayta oching.");
    }
    final label =
        ServerAddress(c.lanAddresses.first, c.address!.port).label;
    return Row(children: [
      Expanded(
        child: Text.rich(TextSpan(
          style: const TextStyle(color: Palette.sandDim),
          children: [
            const TextSpan(text: "Do'stlaringiz uchun manzil: "),
            TextSpan(
                text: label,
                style: const TextStyle(
                    color: Palette.saffron,
                    fontSize: 17,
                    fontWeight: FontWeight.w800)),
          ],
        )),
      ),
      IconButton(
        tooltip: 'Nusxa olish',
        icon: const Icon(Icons.copy_rounded, size: 20),
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: label));
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Manzil nusxalandi')));
        },
      ),
    ]);
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper(this.label, this.value, this.min, this.max, this.onChanged);
  final String label;
  final int value, min, max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label),
      IconButton(
          tooltip: '$label: kamaytirish',
          onPressed: value > min ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove_rounded)),
      SizedBox(
          width: 22,
          child: Text('$value',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w800))),
      IconButton(
          tooltip: "$label: ko'paytirish",
          onPressed: value < max ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add_rounded)),
    ]);
  }
}

class _CarIcon extends CustomPainter {
  const _CarIcon(this.color, this.kind);
  final Color color;
  final CarKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / 58);
    paintCar(canvas, color, kind: kind);
  }

  @override
  bool shouldRepaint(_CarIcon old) =>
      old.color != color || old.kind != kind;
}

class ResultsScreen extends StatelessWidget {
  const ResultsScreen({super.key, required this.client});
  final GameClient client;

  @override
  Widget build(BuildContext context) {
    final c = client;
    final place = c.results.indexWhere((r) => r.id == c.myId) + 1;
    return _TwoPane(
      left: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
              place == 1
                  ? "G'alaba!"
                  : place == 0
                      ? 'Natijalar'
                      : "$place-o'rin",
              style: const TextStyle(
                  fontSize: 56,
                  height: 1.05,
                  color: Palette.saffron,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w900)),
          Text('${c.track.name}, ${c.laps} aylana',
              style: const TextStyle(fontSize: 16, color: Palette.sandDim)),
          const SizedBox(height: 24),
          if (c.isHost)
            FilledButton(
                onPressed: c.backToLobby, child: const Text('Yana poyga'))
          else
            const _Note('Host keyingi poygani tayyorlamoqda', busy: true),
          const SizedBox(height: 10),
          OutlinedButton(
              onPressed: () => c.leave(), child: const Text('Bosh sahifa')),
        ],
      ),
      right: ListView(
        children: [
          for (final (i, r) in c.results.indexed)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: r.id == c.myId ? Palette.cobaltLight : Palette.cobalt,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                SizedBox(
                    width: 28,
                    child: Text('${i + 1}',
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.w900))),
                SizedBox(
                    width: 44,
                    height: 24,
                    child: CustomPaint(
                        painter: _CarIcon(carColors[r.color], r.kind))),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(r.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700))),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                        r.out
                            ? 'Ishdan chiqdi'
                            : r.ms == null
                                ? 'Yetib kelmadi'
                                : formatMs(r.ms),
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()])),
                    if (r.best != null)
                      Text('aylana ${formatMs(r.best)}',
                          style: const TextStyle(
                              fontSize: 12.5, color: Palette.sandDim)),
                  ],
                ),
              ]),
            ),
        ],
      ),
    );
  }
}
