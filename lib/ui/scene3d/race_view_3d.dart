import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide Material;
import 'package:flutter_scene/scene.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../../core/car.dart' show Car;
import '../../core/track.dart';
import '../../net/race_session.dart';
import '../theme.dart';
import 'car_mesh.dart';
import 'mesh_builder.dart';
import 'world_mesh.dart';

/// Bitta mashinaning 3D tugunlari.
class _CarNode {
  _CarNode(this.root, this.body, this.flame);
  final Node root, body, flame;
  double lastAngle = 0, lastSpeed = 0, roll = 0, pitch = 0;
  bool placed = false;
}

/// Poyganing 3D ko'rinishi. GPU ishlamasa [create] `null` qaytaradi va ekran
/// 2D ko'rinishda qoladi.
class RaceView3D {
  RaceView3D._(this.session) {
    _buildStatic();
    _me = _addCar(carColors[session.me.color]);
    for (final r in session.remotes.values) {
      _cars[r.info.id] = _addCar(carColors[r.info.color]);
    }
    _yaw = session.car.angle;
  }

  static Future<bool>? _ready;

  /// Shader va GPU'ni tayyorlaydi; ilova ochilganda bir marta chaqiriladi.
  static Future<bool> warmUp() => _ready ??= () async {
        // Testlarda GPU yo'q.
        if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
        try {
          await Scene.initializeStaticResources();
          return true;
        } catch (e) {
          debugPrint('3D mavjud emas, 2D ishlatiladi: $e');
          return false;
        }
      }();

  static const _guardKey = '3d_sinovda';

  /// Oldingi safar 3D qotib qolgan yoki yiqilgan: o'yinchi o'zi so'ramaguncha
  /// 2D ishlatiladi.
  static bool blocked = false;

  /// Drayver xatosi butun ilovani qotirishi mumkin, uni Dart ushlay olmaydi.
  /// Shuning uchun 3D oldidan belgi qo'yamiz va kadrlar barqaror ketgach
  /// olib tashlaymiz. Belgi qolib ketgan bo'lsa, demak oldingi safar qotgan.
  static bool get _guarded => !Platform.isIOS && !Platform.isMacOS;

  static Future<RaceView3D?> create(RaceSession session,
      {bool retry = false}) async {
    if (!await warmUp()) return null;
    if (_guarded) {
      final prefs = await SharedPreferences.getInstance();
      blocked = !retry && (prefs.getBool(_guardKey) ?? false);
      if (blocked) return null;
      await prefs.setBool(_guardKey, true);
    }
    try {
      final view = RaceView3D._(session);
      await view._compileShaders();
      return view;
    } catch (e, st) {
      debugPrint('3D sahna qurilmadi, 2D ishlatiladi: $e\n$st');
      return null;
    }
  }

  static final _prepared = <TrackTheme>{};

  /// Lobbida chaqiriladi: dunyo va shaderlar poyga boshlanguncha tayyor bo'ladi.
  static Future<void> prepare(Track track) async {
    if (!_prepared.add(track.theme)) return;
    const a = PlayerInfo(1, '', 0, false), b = PlayerInfo(2, '', 1, true);
    final view = await create(RaceSession(
        track: track, laps: 1, me: a, grid: const [a, b], startInMs: 1000));
    view
      ?..confirmHealthy()
      ..dispose();
  }

  /// Hamma materialni (nitro alangasini ham) ko'rinmas kadrda bir marta chizadi.
  Future<void> _compileShaders() async {
    final cars = [_me, ..._cars.values];
    update(1 / 60, SkidMarks());
    for (final c in cars) {
      c.flame.visible = true;
    }
    await _scene.warmUp([RenderView(camera: _camera)],
        includeOffscreen: true, sliceBudget: const Duration(milliseconds: 8));
    for (final c in cars) {
      c.flame.visible = false;
    }
  }

  void dispose() => _scene.dispose();

  static final _worlds = <String, (MeshGeometry, MeshGeometry?)>{};
  static final _skies = <TrackTheme, MeshGeometry>{};
  static final _bodies = <(Color, bool), MeshGeometry>{};
  static final _parts = <String, MeshGeometry>{};

  /// Apple'dan tashqari GPU'lar juda xilma-xil, Windows'da esa PBR shaderlar
  /// birinchi kadrda uzoq kompilyatsiya qilinadi: u yerda yengil sozlamalar.
  static final bool _light = !Platform.isIOS && !Platform.isMacOS;

  final RaceSession session;
  final _scene = Scene();
  final _camera = PerspectiveCamera(fovNear: 0.3, fovFar: 1400);
  final _cars = <int, _CarNode>{};
  late final _CarNode _me;
  late final Node _sky;
  late final MeshGeometry _skidGeometry;
  double _yaw = 0, _fov = 0.95, _skidIn = 0;
  int _frames = 0;
  int _skidStamp = -1;

  bool get _night => session.track.theme == TrackTheme.night;

  static MeshGeometry _geometry(MeshBuilder m) => MeshGeometry.fromArrays(
        positions: m.positions,
        normals: m.normals,
        colors: m.colors,
        indices: m.indices,
      );

  static final _sunDirection = vm.Vector3(0.55, -0.75, 0.5);

  /// Yoritiladigan geometriya: yengil rejimda yorug'lik rangga singdiriladi.
  MeshGeometry _litGeometry(MeshBuilder m) => !_light
      ? _geometry(m)
      : MeshGeometry.fromArrays(
          positions: m.positions,
          normals: m.normals,
          colors: _night
              ? m.bakedColors(_sunDirection, vm.Vector3(0.34, 0.38, 0.55),
                  vm.Vector3(0.30, 0.32, 0.42))
              : m.bakedColors(_sunDirection, vm.Vector3(0.85, 0.80, 0.70),
                  vm.Vector3(0.42, 0.45, 0.50)),
          indices: m.indices,
        );

  /// Yengil rejimda PBR o'rniga oddiy material ishlatiladi.
  static Material _lit(double roughness, [double metal = 0]) => _light
      ? UnlitMaterial()
      : (PhysicallyBasedMaterial()
        ..roughnessFactor = roughness
        ..metallicFactor = metal);

  static UnlitMaterial _glow({bool blend = false}) =>
      blend
          ? (UnlitMaterial()
            ..alphaMode = AlphaMode.blend
            ..doubleSided = true)
          : UnlitMaterial();

  void _buildStatic() {
    final track = session.track;
    final (lit, glow) = _worlds[track.id] ??= () {
      final w = WorldMesh(track);
      return (_litGeometry(w.lit), w.glow.isEmpty ? null : _geometry(w.glow));
    }();
    _scene.addMesh(Mesh(lit, _lit(0.95)));
    if (glow != null) _scene.addMesh(Mesh(glow, _glow()));

    final sky = _skies[track.theme] ??= _geometry(buildSky(track.theme));
    _sky = Node(mesh: Mesh(sky, _glow()))..frustumCulled = false;
    _scene.add(_sky);

    _skidGeometry = MeshGeometry.fromArrays(
      positions: Float32List(SkidMarks.maxQuads * 12),
      normals: Float32List(SkidMarks.maxQuads * 12),
      colors: Float32List.fromList([
        for (var i = 0; i < SkidMarks.maxQuads * 4; i++) ...[
          0.01, 0.01, 0.012, 0.45, //
        ],
      ]),
      indices: [
        for (var q = 0; q < SkidMarks.maxQuads; q++)
          for (final k in const [0, 1, 2, 0, 2, 3]) q * 4 + k,
      ],
      storage: GeometryStorage.updatable,
    );
    _scene.add(Node(mesh: Mesh(_skidGeometry, _glow(blend: true)))
      ..frustumCulled = false);

    _scene
      ..toneMapping = ToneMappingMode.linear
      ..environmentIntensity = _night ? 0.12 : 0.75
      ..directionalLight = DirectionalLight(
        direction: _sunDirection,
        color: _night ? vm.Vector3(0.62, 0.70, 1) : vm.Vector3(1, 0.95, 0.84),
        intensity: _night ? 2.6 : 2.3,
        castsShadow: !_light,
        shadowCascadeCount: 2,
        shadowMaxDistance: 90,
        shadowMapResolution: 1536,
      );
  }

  _CarNode _addCar(Color color) {
    MeshGeometry part(String name, MeshBuilder Function() build) =>
        _parts[name] ??= _geometry(build());
    final body = Node(
        mesh: Mesh(_bodies[(color, _night)] ??= _litGeometry(buildCarBody(color)),
            _lit(0.32, 0.1)))
      ..add(Node(mesh: Mesh(part('lights', buildCarLights), _glow())));
    final flame =
        Node(mesh: Mesh(part('flame', buildFlame), _glow(blend: true)))
          ..visible = false;
    body.add(flame);
    final root = Node(mesh: 
            Mesh(
                _parts['wheels$_night'] ??= _litGeometry(buildWheels()),
                _lit(0.8)))
      ..add(body);
    if (_night) {
      root.add(Node(mesh: Mesh(part('beams', buildBeams), _glow(blend: true))));
    }
    if (_light) {
      root.add(
          Node(mesh: Mesh(part('blob', buildBlobShadow), _glow(blend: true))));
    }
    _scene.add(root);
    return _CarNode(root, body, flame);
  }

  void _poseCar(_CarNode n, double x, double y, double angle, double speed,
      bool nitro, double dt) {
    if (!n.placed) {
      n
        ..placed = true
        ..lastAngle = angle
        ..lastSpeed = speed;
    }
    // Burilishda tashqariga, gaz/tormozda orqaga-oldinga og'ish.
    final yawRate = wrapAngle(angle - n.lastAngle) / dt;
    final accel = (speed - n.lastSpeed) / dt;
    n
      ..lastAngle = angle
      ..lastSpeed = speed;
    final roll = (-yawRate * speed * 0.00011).clamp(-0.13, 0.13);
    final pitch = (accel * 0.00009).clamp(-0.05, 0.05);
    final k = 1 - math.exp(-9 * dt);
    n.roll += (roll - n.roll) * k;
    n.pitch += (pitch - n.pitch) * k;

    n.root.localTransform = vm.Matrix4.translation(toWorld(x, y))
      ..rotateY(-angle);
    n.body.localTransform = vm.Matrix4.translationValues(0, 0.02, 0)
      ..rotateX(n.roll)
      ..rotateZ(n.pitch);
    n.flame.visible = nitro;
    if (nitro) {
      final f = 0.8 + 0.35 * math.sin(session.raceTime * 70 + x);
      // Alanga uzunligi titraydi, asosi esa mashina orqasida qoladi.
      n.flame.localTransform =
          vm.Matrix4.translationValues(-2.1 * (1 - f), 0, 0)
            ..multiply(vm.Matrix4.diagonal3Values(f, 1, 1));
    }
  }

  /// 3D barqaror ishladi (yoki ekran tirik holda yopildi).
  void confirmHealthy() {
    if (_frames < 0) return;
    _frames = -1;
    if (_guarded) {
      SharedPreferences.getInstance().then((p) => p.remove(_guardKey));
    }
  }

  void update(double dt, SkidMarks marks) {
    if (dt <= 0) return;
    if (_frames >= 0 && ++_frames > 180) confirmHealthy();
    final car = session.car;
    _poseCar(_me, car.x, car.y, car.angle, car.speed, car.nitroOn, dt);
    _cars.removeWhere((id, node) {
      if (session.remotes.containsKey(id)) return false;
      _scene.remove(node.root);
      return true;
    });
    for (final r in session.remotes.values) {
      _poseCar(_cars[r.info.id]!, r.x, r.y, r.angle,
          math.sqrt(r.vx * r.vx + r.vy * r.vy), r.nitroOn, dt);
    }

    // Driftda kamera biroz harakat yo'nalishiga qaraydi — burilish ko'rinadi.
    var want = car.angle;
    if (car.speed > 60) {
      final slip = wrapAngle(math.atan2(car.vy, car.vx) - car.angle);
      if (slip.abs() < 1.6) want += slip * 0.4;
    }
    _yaw = wrapAngle(_yaw + wrapAngle(want - _yaw) * (1 - math.exp(-7 * dt)));
    final boost = car.speed / Car.maxSpeed;
    final fov = 0.92 + 0.16 * boost + (car.nitroOn ? 0.12 : 0);
    _fov += (fov - _fov) * (1 - math.exp(-4 * dt));

    final at = toWorld(car.x, car.y);
    final dir = v3(math.cos(_yaw), 0, math.sin(_yaw));
    final w = session.shake * 0.35, t = session.raceTime;
    final jolt = v3(math.sin(t * 71) * w, math.cos(t * 83) * w * 0.6, 0);
    _camera
      ..fovRadiansY = _fov
      ..position = at - dir * (7.4 + boost) + v3(0, 3.3, 0) + jolt
      ..target = at + dir * 7 + v3(0, 0.7, 0) + jolt * 0.5;
    _sky.localTransform =
        vm.Matrix4.translationValues(_camera.position.x, 0, _camera.position.z);

    _skidIn -= dt;
    if (_skidIn <= 0 && marks.stamp != _skidStamp) {
      _skidIn = 0.08;
      _skidStamp = marks.stamp;
      _skidGeometry.updatePositions(marks.worldPositions());
    }
    _scene.update(dt);
  }

  void render(Canvas canvas, Size size, double devicePixelRatio) {
    _scene.render(_camera, canvas,
        viewport: Offset.zero & size,
        pixelRatio: math.min(devicePixelRatio, _light ? 1.5 : 2));
  }

  /// Dunyo nuqtasini ekranga proyeksiyalaydi; kamera orqasida bo'lsa `null`.
  Offset? project(double x, double y, double height, Size size) {
    final p = _camera.worldToScreen(toWorld(x, y, height), size.toSize2D());
    return p?.toOffset();
  }

  /// Kameradan masofa, metrda.
  double distanceTo(double x, double y) =>
      _camera.position.distanceTo(toWorld(x, y));
}

/// Drift paytida asfaltda qoladigan izlar (2D va 3D uchun umumiy).
class SkidMarks {
  static const maxQuads = 400;

  /// Har bir iz bo'lagi ketma-ket ikki nuqta.
  final List<Offset> points = [];

  /// Izlar o'zgarganini bildiradi.
  int stamp = 0;
  final Map<int, (Offset, Offset)> _last = {};

  void track(int id, double x, double y, double angle, bool sliding) {
    if (!sliding) {
      _last.remove(id);
      return;
    }
    final c = math.cos(angle), s = math.sin(angle);
    final back = Offset(x - c * 14, y - s * 14);
    final side = Offset(-s * 11, c * 11);
    final now = (back + side, back - side);
    final prev = _last[id];
    if (prev != null) {
      final d = (now.$1 - prev.$1).distance;
      if (d < 14) return;
      if (d < 90) {
        points.addAll([prev.$1, now.$1, prev.$2, now.$2]);
        stamp++;
      }
      if (points.length > maxQuads * 2) {
        points.removeRange(0, points.length - maxQuads * 2);
      }
    }
    _last[id] = now;
  }

  Float32List worldPositions() {
    final out = Float32List(maxQuads * 12);
    var o = 0;
    for (var i = 0; i + 1 < points.length; i += 2) {
      final a = points[i], b = points[i + 1];
      final d = (b - a) / (b - a).distance;
      final n = Offset(-d.dy, d.dx) * 2.6;
      for (final p in [a - n, a + n, b + n, b - n]) {
        final v = toWorld(p.dx, p.dy, 0.03);
        out[o++] = v.x;
        out[o++] = v.y;
        out[o++] = v.z;
      }
    }
    return out;
  }
}

class RacePainter3D extends CustomPainter {
  RacePainter3D(this.view, this.pixelRatio, Listenable repaint)
      : super(repaint: repaint);

  final RaceView3D view;
  final double pixelRatio;
  final _names = <int, TextPainter>{};

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    view.render(canvas, size, pixelRatio);
    // Yaqindagi ismlar birinchi; ustma-ust tushganlari ko'rsatilmaydi.
    final near = [
      for (final r in view.session.remotes.values)
        (view.distanceTo(r.x, r.y), r),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final taken = <Rect>[];
    for (final (distance, r) in near) {
      if (distance > 70) break;
      final at = view.project(r.x, r.y, 2, size);
      if (at == null) continue;
      final tp = _names[r.info.id] ??= TextPainter(
        text: TextSpan(
            text: r.info.name,
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Palette.sand,
                shadows: [Shadow(color: Color(0xCC080F26), blurRadius: 5)])),
        textDirection: TextDirection.ltr,
      )..layout();
      final box = (at - Offset(tp.width / 2, tp.height)) & tp.size;
      if (taken.any(box.overlaps)) continue;
      taken.add(box);
      tp.paint(canvas, box.topLeft);
    }
  }

  @override
  bool shouldRepaint(RacePainter3D old) =>
      old.view != view || old.pixelRatio != pixelRatio;
}
