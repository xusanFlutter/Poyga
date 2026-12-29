import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/arena.dart';
import '../core/car.dart';
import '../net/game_client.dart';
import '../net/race_session.dart';
import 'power_art.dart';
import 'scene3d/gfx.dart';
import 'scene3d/race_view_3d.dart';
import 'theme.dart';
import 'track_art.dart';

/// Ekrandagi boshqaruv holati.
class _Touch {
  double steer = 0;
  bool brake = false, drift = false, nitro = false;
}

class _Frame extends ChangeNotifier {
  void bump() => notifyListeners();
}

class RaceScreen extends StatefulWidget {
  const RaceScreen({super.key, required this.client, required this.session});

  final GameClient client;
  final RaceSession session;

  @override
  State<RaceScreen> createState() => _RaceScreenState();
}

class _RaceScreenState extends State<RaceScreen>
    with SingleTickerProviderStateMixin {
  static final bool _isTouch = defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  RaceView3D? _view3d;

  /// 3D umuman ishga tushmadi: qurilma yoki drayver qo'llamaydi.
  bool _failed = false;

  final _frame = _Frame();
  final _touch = _Touch();
  final _marks = SkidMarks();
  final _focus = FocusNode();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _fog = 0;
  double _sendIn = 0, _steer = 0;
  bool _hit = false, _dialogOpen = false;

  RaceSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
    _start3d();
  }

  Future<void> _start3d() async {
    setState(() => _failed = false);
    final v = await RaceView3D.create(s);
    if (!mounted) {
      v
        ?..confirmHealthy()
        ..dispose();
      return;
    }
    setState(() {
      _view3d = v;
      _failed = v == null;
    });
  }

  /// Grafika darajasi poyga ichida ham almashadi: sahna qayta quriladi.
  Future<void> _setQuality(GfxQuality q) async {
    if (q == Gfx.quality) return;
    await Gfx.save(q);
    final old = _view3d;
    setState(() => _view3d = null);
    old
      ?..confirmHealthy()
      ..dispose();
    await _start3d();
  }

  @override
  void dispose() {
    _view3d
      ?..confirmHealthy()
      ..dispose();
    _ticker.dispose();
    _frame.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (dt <= 0) return;
    s.tick(dt, _readInput(dt));

    _fog += ((s.car.dust > 0 ? 1.0 : 0.0) - _fog) * (1 - math.exp(-6 * dt));
    final hit = s.shake > 0.3;
    if (hit && !_hit && _isTouch) HapticFeedback.mediumImpact();
    _hit = hit;

    if (s.started) {
      _marks.track(s.me.id, s.car.x, s.car.y, s.car.angle, s.car.sliding,
          s.car.z);
      for (final r in s.remotes.values) {
        _marks.track(r.info.id, r.x, r.y, r.angle, r.sliding && !r.airborne, r.z);
      }
      _sendIn -= dt;
      if (_sendIn <= 0) {
        _sendIn = 1 / 30;
        widget.client.send(s.stateMessage());
        s.takeCrashes().forEach(widget.client.send);
      }
    }
    _view3d?.update(dt, _marks);
    _frame.bump();
  }

  /// Fizik klavishlar ishlatiladi: kirill yoki lotin yozuvida bir xil ishlaydi.
  CarInput _readInput(double dt) {
    final keys = _dialogOpen
        ? const <PhysicalKeyboardKey>{}
        : HardwareKeyboard.instance.physicalKeysPressed;
    bool k(PhysicalKeyboardKey a, [PhysicalKeyboardKey? b]) =>
        keys.contains(a) || (b != null && keys.contains(b));
    final left = k(PhysicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.keyA);
    final right = k(PhysicalKeyboardKey.arrowRight, PhysicalKeyboardKey.keyD);
    final up = k(PhysicalKeyboardKey.arrowUp, PhysicalKeyboardKey.keyW);
    final down =
        k(PhysicalKeyboardKey.arrowDown, PhysicalKeyboardKey.keyS) ||
            _touch.brake;
    // Klavishda ham rul silliq buriladi.
    final want = ((right ? 1.0 : 0) - (left ? 1.0 : 0) + _touch.steer)
        .clamp(-1.0, 1.0);
    final rate = 9 * dt;
    _steer += (want - _steer).clamp(-rate, rate);
    return CarInput(
      // Sensorli ekranda gaz avtomatik.
      throttle: up || (_isTouch && !down && !_dialogOpen) ? 1 : 0,
      brake: down ? 1 : 0,
      steer: _steer,
      drift: k(PhysicalKeyboardKey.space) || _touch.drift,
      nitro: k(PhysicalKeyboardKey.shiftLeft, PhysicalKeyboardKey.shiftRight) ||
          _touch.nitro,
    );
  }

  void _use(int slot) {
    if (slot < s.slots.length && !s.finished && !s.out) widget.client.usePower(slot);
  }

  Future<void> _confirmLeave() async {
    if (_dialogOpen) return;
    _dialogOpen = true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Poygadan chiqasizmi?'),
        content: Text(widget.client.mode == GameMode.host
            ? "Siz hostsiz: chiqsangiz, o'yin hamma uchun tugaydi."
            : "Poyga siz uchun to'xtamaydi."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Chiqish')),
          FilledButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Davom etish')),
        ],
      ),
    );
    _dialogOpen = false;
    if (!mounted) return;
    if (leave == true) {
      await widget.client.leave();
    } else {
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: (_, e) {
            if (e is KeyDownEvent &&
                e.logicalKey == LogicalKeyboardKey.escape) {
              _confirmLeave();
            }
            if (e is KeyDownEvent && !_dialogOpen) {
              if (e.physicalKey == PhysicalKeyboardKey.keyQ) _use(0);
              if (e.physicalKey == PhysicalKeyboardKey.keyE) _use(1);
            }
            return KeyEventResult.handled;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_view3d case final view?)
                RepaintBoundary(
                  child: CustomPaint(
                      painter: RacePainter3D(view,
                          MediaQuery.devicePixelRatioOf(context), _frame)),
                )
              else
                _Loading(failed: _failed, onRetry: _start3d),
              // Qum bo'roni ichida yo'l deyarli ko'rinmaydi.
              IgnorePointer(
                child: ListenableBuilder(
                  listenable: _frame,
                  builder: (_, _) => _fog < 0.02
                      ? const SizedBox.shrink()
                      : ColoredBox(
                          color: const Color(0xFFD2A45C)
                              .withValues(alpha: 0.72 * _fog)),
                ),
              ),
              SafeArea(
                minimum: const EdgeInsets.all(12),
                child: _hud(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hud() {
    return Stack(
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: ListenableBuilder(
              listenable: _frame, builder: (_, _) => _Status(s)),
        ),
        Align(
          alignment: Alignment.topRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 150,
                height: 110,
                child: CustomPaint(
                  painter: MiniMapPainter(s.track,
                      line: 4, repaint: _frame, dots: _dots),
                ),
              ),
              Column(children: [
                IconButton(
                  tooltip: 'Chiqish',
                  onPressed: _confirmLeave,
                  style: IconButton.styleFrom(
                      backgroundColor: Palette.night.withValues(alpha: 0.7)),
                  icon: const Icon(Icons.close_rounded),
                ),
                PopupMenuButton<Enum>(
                  tooltip: 'Grafika',
                  onSelected: (v) {
                    if (v is GfxQuality) unawaited(_setQuality(v));
                    if (v is Upscale) unawaited(Gfx.saveUpscale(v));
                  },
                  style: IconButton.styleFrom(
                      backgroundColor: Palette.night.withValues(alpha: 0.7)),
                  icon: const Icon(Icons.tune_rounded),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                        enabled: false, height: 32, child: Text('Grafika')),
                    for (final q in GfxQuality.values)
                      CheckedPopupMenuItem(
                          value: q,
                          checked: q == Gfx.quality,
                          child: Text(q.title)),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                        enabled: false,
                        height: 32,
                        child: Text('Aqlli kattalashtirish')),
                    for (final u in Upscale.values)
                      CheckedPopupMenuItem(
                          value: u,
                          checked: u == Gfx.upscale,
                          child: Text(u.title)),
                  ],
                ),
              ]),
            ],
          ),
        ),
        Align(
          alignment: const Alignment(0, -0.45),
          child: ListenableBuilder(
              listenable: _frame, builder: (_, _) => _CenterMessage(s)),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: ListenableBuilder(
              listenable: _frame, builder: (_, _) => _FightMessage(s)),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: ListenableBuilder(
              listenable: _frame,
              builder: (_, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (!_isTouch) _slot(0),
                      _Speed(s),
                      if (!_isTouch) _slot(1),
                    ],
                  )),
        ),
        if (_isTouch) ...[
          Align(
            alignment: Alignment.bottomLeft,
            child: _SteerPad(onChanged: (v) => _touch.steer = v),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
              ListenableBuilder(
                listenable: _frame,
                builder: (_, _) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [_slot(0), _slot(1)]),
              ),
              const SizedBox(height: 10),
              Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _HoldButton('Tormoz', Icons.stop_rounded, Palette.red,
                    (v) => _touch.brake = v),
                const SizedBox(width: 10),
                _HoldButton('Drift', Icons.cyclone_rounded, Palette.saffron,
                    (v) => _touch.drift = v),
                const SizedBox(width: 10),
                _HoldButton('Nitro', Icons.bolt_rounded, Palette.turquoise,
                    (v) => _touch.nitro = v,
                    size: 84),
              ],
            ),
            ]),
          ),
        ],
      ],
    );
  }

  /// Kuch joyi: bosilsa yoki Q / E klavishida ishlaydi.
  Widget _slot(int i) {
    if (s.pickups.isEmpty) return const SizedBox.shrink();
    final power = i < s.slots.length ? s.slots[i] : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Semantics(
        button: true,
        label: power == null ? "Bo'sh kuch joyi" : 'Kuch: ${power.title}',
        excludeSemantics: true,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => _use(i),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 62,
              height: 62,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Palette.night.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    width: 2,
                    color: power == null
                        ? Palette.sand.withValues(alpha: 0.25)
                        : Palette.sand),
              ),
              child: CustomPaint(painter: PowerIcon(power)),
            ),
            if (!_isTouch)
              Text(i == 0 ? 'Q' : 'E',
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      shadows: _textShadow)),
          ]),
        ),
      ),
    );
  }

  Iterable<(Offset, Color, bool)> _dots() sync* {
    for (final r in s.remotes.values) {
      yield (Offset(r.x, r.y), carColors[r.info.color], false);
    }
    yield (Offset(s.car.x, s.car.y), carColors[s.me.color], true);
  }
}

const _digits = [FontFeature.tabularFigures()];
const _textShadow = [Shadow(color: Color(0xCC080F26), blurRadius: 6)];

class _Status extends StatelessWidget {
  const _Status(this.s);
  final RaceSession s;

  @override
  Widget build(BuildContext context) {
    final time = (math.max(0, s.raceTime) * 1000).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 16, 10),
      decoration: BoxDecoration(
        color: Palette.night.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: '${s.position}',
                  style: const TextStyle(
                      fontSize: 40,
                      height: 1,
                      fontWeight: FontWeight.w900,
                      color: Palette.saffron)),
              TextSpan(
                  text: '/${s.remotes.length + 1}',
                  style:
                      const TextStyle(fontSize: 18, color: Palette.sandDim)),
            ]),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Aylana ${s.lap}/${s.laps}',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              Text(formatMs(s.finishMs ?? time),
                  style: const TextStyle(
                      fontSize: 15,
                      color: Palette.sandDim,
                      fontFeatures: _digits)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Yuqoridagi jang xabarlari: burgut ogohlantirishi va kim kimga tekkani.
class _FightMessage extends StatelessWidget {
  const _FightMessage(this.s);
  final RaceSession s;

  @override
  Widget build(BuildContext context) {
    final gap = s.eagleGap;
    final String text;
    final Color color;
    if (gap != null && !s.finished) {
      text = gap < 500 ? 'Burgut yaqin: drift!' : 'Burgut sizni quvmoqda';
      color = Palette.red;
    } else if (s.raceTime - s.noticeAt < 1.8) {
      text = s.notice;
      color = s.noticeGood ? Palette.turquoise : Palette.saffron;
    } else {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 230),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
            color: Palette.night.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color, width: 2)),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 16, color: color, fontWeight: FontWeight.w800)),
      ),
    );
  }
}

class _Speed extends StatelessWidget {
  const _Speed(this.s);
  final RaceSession s;

  @override
  Widget build(BuildContext context) {
    final kmh = (s.car.speed * 0.42).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(
                text: '$kmh',
                style: const TextStyle(
                    fontSize: 38,
                    height: 1.1,
                    fontWeight: FontWeight.w900,
                    fontFeatures: _digits)),
            const TextSpan(text: ' km/soat', style: TextStyle(fontSize: 14)),
          ]),
          style: const TextStyle(shadows: _textShadow),
        ),
        const SizedBox(height: 4),
        ...[
          Semantics(
            label: 'Mashina holati ${s.health.round()} foiz',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                width: 170,
                child: LinearProgressIndicator(
                  value: s.health / Arena.fullHealth,
                  minHeight: 9,
                  color: s.health >= 50
                      ? const Color(0xFF7BC96F)
                      : s.health >= 25
                          ? Palette.saffron
                          : Palette.red,
                  backgroundColor: Palette.night.withValues(alpha: 0.8),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
        ],
        Container(
          width: 170,
          height: 12,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: Palette.night.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(6),
          ),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: s.car.nitro,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: s.car.nitroOn ? Colors.white : Palette.turquoise,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CenterMessage extends StatelessWidget {
  const _CenterMessage(this.s);
  final RaceSession s;

  @override
  Widget build(BuildContext context) {
    final t = s.raceTime;
    var size = 44.0;
    var color = Palette.sand;
    final String text;
    if (t < 0) {
      final n = (-t).ceil();
      text = n > 3 ? 'Tayyorlaning' : '$n';
      if (n <= 3) size = 110;
      color = Palette.saffron;
    } else if (t < 1) {
      text = 'Olg\'a!';
      size = 80;
      color = Palette.turquoise;
    } else if (s.out && !s.finished) {
      text = t - s.outAt < 3.5
          ? 'Mashina ishdan chiqdi!'
          : 'Poyga siz uchun tugadi';
      size = 40;
      color = Palette.red;
    } else if (s.finished) {
      text = 'Marra! ${s.position}-o\'rin';
      color = Palette.saffron;
    } else if (s.car.fallen) {
      text = 'Jarga tushdingiz';
      color = Palette.red;
    } else if (s.wrongWay) {
      text = "Teskari yo'nalish";
      color = Palette.red;
    } else if (s.lastLap != null && t - s.lapStart < 2.5) {
      text = formatMs((s.lastLap! * 1000).round());
    } else {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: Text(text,
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: size,
              height: 1,
              color: color,
              fontWeight: FontWeight.w900,
              shadows: _textShadow)),
    );
  }
}

/// Chap bosh barmoq uchun rul: markazdan qancha uzoq bo'lsa, shuncha burilish.
class _SteerPad extends StatefulWidget {
  const _SteerPad({required this.onChanged});
  final ValueChanged<double> onChanged;

  @override
  State<_SteerPad> createState() => _SteerPadState();
}

class _SteerPadState extends State<_SteerPad> {
  static const _w = 210.0, _h = 96.0;
  double _value = 0;

  void _set(double v) {
    setState(() => _value = v);
    widget.onChanged(v);
  }

  void _move(PointerEvent e) =>
      _set(((e.localPosition.dx - _w / 2) / (_w * 0.36)).clamp(-1.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Rul',
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _move,
        onPointerMove: _move,
        onPointerUp: (_) => _set(0),
        onPointerCancel: (_) => _set(0),
        child: Container(
          width: _w,
          height: _h,
          decoration: BoxDecoration(
            color: Palette.night.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(_h / 2),
            border: Border.all(color: Palette.sand.withValues(alpha: 0.35)),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Align(
                  alignment: Alignment(-0.88, 0),
                  child: Icon(Icons.chevron_left_rounded, size: 40)),
              const Align(
                  alignment: Alignment(0.88, 0),
                  child: Icon(Icons.chevron_right_rounded, size: 40)),
              Align(
                alignment: Alignment(_value * 0.7, 0),
                child: Container(
                  width: 58,
                  height: 58,
                  decoration: const BoxDecoration(
                      color: Palette.sand, shape: BoxShape.circle),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HoldButton extends StatefulWidget {
  const _HoldButton(this.label, this.icon, this.color, this.onChanged,
      {this.size = 68});

  final String label;
  final IconData icon;
  final Color color;
  final ValueChanged<bool> onChanged;
  final double size;

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  bool _down = false;

  void _set(bool v) {
    setState(() => _down = v);
    widget.onChanged(v);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _down
                ? widget.color
                : Palette.night.withValues(alpha: 0.55),
            border: Border.all(color: widget.color, width: 2.5),
          ),
          child: Icon(widget.icon,
              size: widget.size * 0.5,
              color: _down ? Palette.night : widget.color),
        ),
      ),
    );
  }
}

/// Sahna tayyorlanguncha yoki 3D ishlamaganda ko'rinadigan fon.
class _Loading extends StatelessWidget {
  const _Loading({required this.failed, required this.onRetry});
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Palette.night,
        child: Center(
          child: failed
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text("Bu qurilmada 3D grafika ishga tushmadi.\n"
                      "Tizim va videokarta drayverini yangilab ko'ring.",
                      textAlign: TextAlign.center),
                  const SizedBox(height: 14),
                  FilledButton(
                      onPressed: onRetry, child: const Text('Qayta urinish')),
                ])
              : const CircularProgressIndicator(),
        ),
      );
}
