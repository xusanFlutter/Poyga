import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../core/car.dart';
import '../core/track.dart';
import '../net/game_client.dart';
import '../net/race_session.dart';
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

  /// Tanlov keyingi poygalarda ham saqlanadi.
  static bool _prefer3d = true;

  RaceView3D? _view3d;
  bool get _is3d => _prefer3d && _view3d != null;

  final _frame = _Frame();
  final _touch = _Touch();
  final _marks = SkidMarks();
  final _focus = FocusNode();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _sendIn = 0, _steer = 0, _zoom = 1;
  bool _hit = false, _dialogOpen = false;

  RaceSession get s => widget.session;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
    _start3d();
  }

  Future<void> _start3d({bool retry = false}) async {
    final v = await RaceView3D.create(s, retry: retry);
    if (!mounted) {
      v
        ?..confirmHealthy()
        ..dispose();
    } else if (v != null || RaceView3D.blocked) {
      setState(() => _view3d = v);
    }
  }

  void _toggleView() {
    if (_view3d != null) {
      setState(() => _prefer3d = !_prefer3d);
    } else if (RaceView3D.blocked) {
      _prefer3d = true;
      _start3d(retry: true);
    }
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

    final hit = s.shake > 0.3;
    if (hit && !_hit && _isTouch) HapticFeedback.mediumImpact();
    _hit = hit;

    if (s.started) {
      _marks.track(s.me.id, s.car.x, s.car.y, s.car.angle, s.car.sliding);
      for (final r in s.remotes.values) {
        _marks.track(r.info.id, r.x, r.y, r.angle, r.sliding);
      }
      _sendIn -= dt;
      if (_sendIn <= 0) {
        _sendIn = 1 / 30;
        widget.client.send(s.stateMessage());
      }
    }
    final target = 1 - 0.2 * (s.car.speed / Car.nitroSpeed).clamp(0.0, 1.0);
    if (_is3d) _view3d!.update(dt, _marks);
    _zoom += (target - _zoom) * (1 - math.exp(-2 * dt));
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
            if (e is KeyDownEvent &&
                e.physicalKey == PhysicalKeyboardKey.keyC) {
              _toggleView();
            }
            return KeyEventResult.handled;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                    painter: _is3d
                        ? RacePainter3D(_view3d!,
                            MediaQuery.devicePixelRatioOf(context), _frame)
                        : _RacePainter(s, _marks, () => _zoom, _frame)),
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
                if (_view3d != null || RaceView3D.blocked)
                  IconButton(
                    tooltip: _is3d ? "Tepadan ko'rish" : "3D ko'rinish",
                    onPressed: _toggleView,
                    style: IconButton.styleFrom(
                        backgroundColor: Palette.night.withValues(alpha: 0.7)),
                    icon: Icon(_is3d
                        ? Icons.map_rounded
                        : Icons.view_in_ar_rounded),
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
          alignment: Alignment.bottomCenter,
          child: ListenableBuilder(
              listenable: _frame, builder: (_, _) => _Speed(s)),
        ),
        if (_isTouch) ...[
          Align(
            alignment: Alignment.bottomLeft,
            child: _SteerPad(onChanged: (v) => _touch.steer = v),
          ),
          Align(
            alignment: Alignment.bottomRight,
            child: Row(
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
          ),
        ],
      ],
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
    } else if (s.finished) {
      text = 'Marra! ${s.position}-o\'rin';
      color = Palette.saffron;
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

/// Tepadan ko'rinish: 3D ishlamasa yoki o'yinchi o'zi tanlasa.
class _RacePainter extends CustomPainter {
  _RacePainter(this.s, this.marks, this.zoom, Listenable repaint)
      : art = TrackArt.of(s.track),
        super(repaint: repaint);

  final RaceSession s;
  final SkidMarks marks;
  final double Function() zoom;
  final TrackArt art;
  final _names = <int, TextPainter>{};

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final car = s.car;
    final scale = math.sqrt(size.width * size.height / (1250 * 680)) * zoom();
    final wobble = s.shake * 9;
    final cam = Offset(
      car.x + car.vx * 0.22 + math.sin(s.raceTime * 71) * wobble,
      car.y + car.vy * 0.22 + math.cos(s.raceTime * 83) * wobble,
    );
    final view = Rect.fromCenter(
        center: cam, width: size.width / scale, height: size.height / scale);

    canvas
      ..clipRect(Offset.zero & size)
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale)
      ..translate(-cam.dx, -cam.dy);

    art.paintGround(canvas, view);
    if (marks.points.isNotEmpty) {
      var path = Path();
      for (var i = 0; i + 1 < marks.points.length; i += 2) {
        path
          ..moveTo(marks.points[i].dx, marks.points[i].dy)
          ..lineTo(marks.points[i + 1].dx, marks.points[i + 1].dy);
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0x66101116)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5);
    }

    final night = s.track.theme == TrackTheme.night;
    final flicker = (math.sin(s.raceTime * 60) + 1) / 2;
    void draw(double x, double y, double a, int color, bool nitro) {
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(a);
      paintCar(canvas, carColors[color],
          nitro: nitro, flicker: flicker, lights: night);
      canvas.restore();
    }

    for (final r in s.remotes.values) {
      if (!view.inflate(260).contains(Offset(r.x, r.y))) continue;
      draw(r.x, r.y, r.angle, r.info.color, r.nitroOn);
    }
    draw(car.x, car.y, car.angle, s.me.color, car.nitroOn);
    art.paintDecor(canvas, view);

    for (final r in s.remotes.values) {
      if (!view.contains(Offset(r.x, r.y))) continue;
      final tp = _names[r.info.id] ??= TextPainter(
        text: TextSpan(
            text: r.info.name,
            style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: Palette.sand,
                shadows: _textShadow)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(r.x - tp.width / 2, r.y - 52));
    }
  }

  @override
  bool shouldRepaint(_RacePainter old) => old.s != s;
}
