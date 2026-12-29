import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide Material;
import 'package:flutter_scene/scene.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../../core/arena.dart';
import '../../core/car.dart' show Car, CarKind, wrapDistance;
import '../../core/track.dart';
import '../../net/race_session.dart';
import '../theme.dart';
import 'car_mesh.dart';
import 'dents.dart';
import 'gfx.dart';
import 'mesh_builder.dart';
import 'power_mesh.dart';
import 'world_mesh.dart';

/// Bitta mashinaning 3D tugunlari.
class _CarNode {
  _CarNode(this.root, this.body, this.flame, this.shadow, this.shield,
      this.wind, this.wheels, this.source, this.parts);
  final Node root, body, flame;
  final Node? shadow;
  final Node shield, wind;

  /// G'ildiraklar: tuguni, joyi, radiusga bo'lingan kattaligi, oldingimi.
  final List<(Node, vm.Vector3, double, bool)> wheels;
  double travel = 0, steer = 0;

  /// Asl model va shikastlanganda almashadigan qismlari.
  final CarModel source;
  final List<(Node, MeshBuilder, Material, bool)> parts;
  final dents = DentMap();
  int _shown = 0;
  double _wait = 0;

  /// Ishdan chiqqandan beri o'tgan vaqt.
  double outFor = 0;

  /// Shikast o'zgargan bo'lsa, kuzovni qayta quradi. Qirilish uzluksiz
  /// bo'lgani uchun sekundiga bir necha martadan oshmaydi.
  void refresh(bool night, double dt) {
    _wait -= dt;
    if (_shown == dents.stamp || _wait > 0) return;
    _shown = dents.stamp;
    _wait = 0.22;
    for (final (node, mesh, material, paint) in parts) {
      node.mesh = Mesh(
          RaceView3D._litGeometry(dents.apply(mesh, paint: paint), night),
          material);
    }
  }

  /// Zarbadan keyingi aylanish, radian.
  double spin = 0;
  double lastAngle = 0, lastSpeed = 0, roll = 0, pitch = 0;
  bool placed = false;
}

/// Bitta rang va sinf uchun tayyor geometriya: hamma nusxalar ulashadi.
class _CarMeshes {
  _CarMeshes(this.source, bool night)
      : paint = RaceView3D._litGeometry(source.paint, night),
        trim = RaceView3D._litGeometry(source.trim, night),
        metal = RaceView3D._litGeometry(source.metal, night),
        glass = RaceView3D._litGeometry(source.glass, night),
        tire = RaceView3D._litGeometry(source.tire, night),
        rim = RaceView3D._litGeometry(source.rim, night),
        lights = RaceView3D._geometry(source.lights);

  final CarModel source;
  final MeshGeometry paint, trim, metal, glass, tire, rim, lights;
}

/// Poyganing 3D ko'rinishi. GPU umuman ishlamasa [create] `null` qaytaradi.
class RaceView3D {
  RaceView3D._(this.session) {
    _checkCaches();
    _buildStatic();
    _me = _addCar(carColors[session.me.color], session.me.kind);
    for (final r in session.remotes.values) {
      _cars[r.info.id] = _addCar(carColors[r.info.color], r.info.kind);
    }
    _buildPowers();
    _yaw = session.car.angle;
    _camZ = session.car.z;
    _camSlope = session.car.slope;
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
          debugPrint('3D mavjud emas: $e');
          return false;
        }
      }();

  static const _guardKey = '3d_sinovda';

  /// Drayver xatosi butun ilovani qotirishi mumkin, uni Dart ushlay olmaydi.
  /// Shuning uchun 3D oldidan belgi qo'yamiz va kadrlar barqaror ketgach
  /// olib tashlaymiz. Belgi qolib ketgan bo'lsa, demak oldingi safar qotgan:
  /// grafika bir daraja yengillashadi.
  static bool get _guarded => !Platform.isIOS && !Platform.isMacOS;
  static bool _guardChecked = false;

  static Future<RaceView3D?> create(RaceSession session) async {
    if (!await warmUp()) return null;
    if (_guarded) {
      final prefs = await SharedPreferences.getInstance();
      if (!_guardChecked && (prefs.getBool(_guardKey) ?? false)) {
        final lower = math.max(0, Gfx.quality.index - 1);
        await Gfx.save(GfxQuality.values[lower]);
      }
      _guardChecked = true;
      await prefs.setBool(_guardKey, true);
    }
    // Yuqori daraja ishlamasa, eng yengilida yana bir urinib ko'ramiz.
    for (final q in {Gfx.quality, GfxQuality.yengil}) {
      RaceView3D? view;
      try {
        Gfx.quality = q;
        await Gfx.prepare();
        view = RaceView3D._(session);
        await view._compileShaders();
        return view;
      } catch (e, st) {
        debugPrint('3D sahna qurilmadi (${q.title}): $e\n$st');
        view?.dispose();
      }
    }
    return null;
  }

  static final _prepared = <(String, GfxQuality)>{};

  /// Lobbida chaqiriladi: dunyo va shaderlar poyga boshlanguncha tayyor bo'ladi.
  static Future<void> prepare(Track track) async {
    if (!_prepared.add((track.id, Gfx.quality))) return;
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

  static final _worlds =
      <String,
          (
        List<(Finish, MeshGeometry)>,
        List<MeshGeometry>,
        List<(vm.Vector3, Color)>
      )>{};
  static final _skies = <TrackTheme, MeshGeometry>{};
  static final _models = <(Color, bool, CarKind), _CarMeshes>{};
  static final _parts = <String, MeshGeometry>{};
  static GfxQuality? _cachedFor;

  /// Daraja almashsa, geometriya ham boshqacha: eskisi tashlanadi.
  static void _checkCaches() {
    if (_cachedFor == Gfx.quality) return;
    _cachedFor = Gfx.quality;
    _worlds.clear();
    _skies.clear();
    _models.clear();
    _parts.clear();
  }

  static bool get _light => Gfx.quality.baked;

  final RaceSession session;
  final _scene = Scene();
  final _camera = PerspectiveCamera(fovNear: 0.3, fovFar: 1400);
  final _cars = <int, _CarNode>{};
  late final _CarNode _me;
  late final Node _sky;
  late final MeshGeometry _skidGeometry;
  double _camZ = 0, _camSlope = 0;
  double _yaw = 0, _fov = 0.95, _skidIn = 0;
  int _frames = 0;
  int? _watching;
  int _puffTurn = 0;
  int _skidStamp = -1;

  bool get _night => session.track.theme == TrackTheme.night;

  static MeshGeometry _geometry(MeshBuilder m) {
    final textured = !_light && m.finish != Finish.plain && m.finish != Finish.tuft;
    final (uv, tangents) = textured ? m.uvAndTangents : (null, null);
    return MeshGeometry.fromArrays(
      positions: m.positions,
      normals: m.normals,
      colors: m.colors,
      texCoords: uv,
      tangents: tangents,
      indices: m.indices,
    );
  }

  static final _sunDirection = vm.Vector3(0.55, -0.75, 0.5);

  /// Yoritiladigan geometriya: yengil rejimda yorug'lik rangga singdiriladi.
  static MeshGeometry _litGeometry(MeshBuilder m, bool night) => !_light
      ? _geometry(m)
      : MeshGeometry.fromArrays(
          positions: m.positions,
          normals: m.normals,
          colors: night
              ? m.bakedColors(_sunDirection, vm.Vector3(0.34, 0.38, 0.55),
                  vm.Vector3(0.30, 0.32, 0.42))
              : m.bakedColors(_sunDirection, vm.Vector3(0.85, 0.80, 0.70),
                  vm.Vector3(0.42, 0.45, 0.50)),
          indices: m.indices,
        );

  /// Soya xaritasiga chizilmaydi: porlovchi, shaffof yoki juda mayda narsalar.
  static Node _noShadow(Node n) => n..shadowCastingMode = ShadowCastingMode.off;

  static MeshGeometry _part(String name, MeshBuilder Function() build) =>
      _parts[name] ??= _geometry(build());

  /// Qayta ishlatiladigan tugunlar: faqat yaqindagi kuchlar chiziladi.
  final _pickups = <Power, List<Node>>{};
  final _eagles = <(Node, Node, Node)>[];
  final _storms = <Node>[], _ropes = <Node>[];

  void _buildPowers() {
    Node hidden(MeshGeometry g, {bool blend = false, Material? material}) {
      final n = Node(
          mesh: Mesh(g, material ?? Gfx.glow(blend: blend, strength: 1.25)))
        ..visible = false;
      _scene.add(n);
      return n;
    }

    for (final p in Power.values) {
      final g = _part('kuch${p.name}', () => buildPickup(p));
      _pickups[p] = [for (var i = 0; i < 8; i++) hidden(g)];
    }
    for (var i = 0; i < 6; i++) {
      final body = hidden(_part('burgut', buildEagleBody),
          material: Gfx.matte(0.8));
      final wings = [
        for (final s in const [-1.0, 1.0])
          Node(
              mesh: Mesh(
                  _part('qanot$s', () => buildEagleWing(s)), Gfx.matte(0.8))),
      ];
      wings.forEach(body.add);
      _eagles.add((body, wings[0], wings[1]));
      _storms.add(hidden(_part('boron', buildStorm), blend: true));
      _ropes.add(hidden(_part('arqon', buildRope)));
    }
  }

  void _updatePowers() {
    final s = session, track = s.track, t = s.raceTime;
    for (final list in _pickups.values) {
      for (final n in list) {
        n.visible = false;
      }
    }
    final spots = s.pickups.isEmpty
        ? const <(double, double)>[]
        : Arena.spotsOf(track);
    final near = <(double, int)>[];
    for (var i = 0; i < spots.length && i < s.pickups.length; i++) {
      if (s.pickups[i] == null) continue;
      final d = wrapDistance(spots[i].$1 - s.car.progress, track.length);
      if (d > -250 && d < 3400) near.add((d.abs(), i));
    }
    near.sort((a, b) => a.$1.compareTo(b.$1));
    final used = <Power, int>{};
    for (final (_, i) in near) {
      final p = s.pickups[i]!, k = used[p] ?? 0;
      if (k >= _pickups[p]!.length) continue;
      used[p] = k + 1;
      final (at, lateral) = spots[i];
      final (x, y) = track.pointAt(at, lateral);
      final h = track.heightAt(at) * worldScale;
      _pickups[p]![k]
        ..visible = true
        ..localTransform = (vm.Matrix4.translation(
            toWorld(x, y, h + 1.25 + math.sin(t * 2.4 + i) * 0.12))
          // To'liq aylanmaydi: belgisi doim o'qilib turadi.
          ..rotateY(-track.angleAt(at) + math.sin(t * 1.8 + i) * 0.55));
    }

    var eagle = 0, storm = 0, rope = 0;
    for (final h in s.hazards) {
      if (h.power == Power.burgut && eagle < _eagles.length) {
        final (body, left, right) = _eagles[eagle++];
        final (x, y) = track.pointAt(h.s, h.lateral);
        body
          ..visible = true
          ..localTransform = (vm.Matrix4.translation(
              toWorld(x, y, track.heightAt(h.s) * worldScale + 1.7))
            ..rotateY(-track.angleAt(h.s)));
        final flap = 0.15 + math.sin(t * 17 + h.id) * 0.55;
        left.localTransform = vm.Matrix4.rotationX(flap);
        right.localTransform = vm.Matrix4.rotationX(-flap);
      } else if (h.power == Power.boron && storm < _storms.length) {
        final (x, y) = track.pointAt(h.s);
        _storms[storm++]
          ..visible = true
          ..localTransform = (vm.Matrix4.translation(
              toWorld(x, y, track.heightAt(h.s) * worldScale))
            ..rotateY(t * 1.9 + h.id));
      } else if (h.power == Power.arqon && rope < _ropes.length) {
        final a = _positionOf(h.owner), b = _positionOf(h.target);
        if (a == null || b == null) continue;
        final d = b - a, len = d.length;
        if (len < 0.1) continue;
        _ropes[rope++]
          ..visible = true
          ..localTransform = (vm.Matrix4.translation(a)
            ..rotateY(math.atan2(-d.z, d.x))
            ..rotateZ(math.asin((d.y / len).clamp(-1.0, 1.0)))
            ..multiply(vm.Matrix4.diagonal3Values(len, 1, 1)));
      }
    }
    for (var i = eagle; i < _eagles.length; i++) {
      _eagles[i].$1.visible = false;
    }
    for (var i = storm; i < _storms.length; i++) {
      _storms[i].visible = false;
    }
    for (var i = rope; i < _ropes.length; i++) {
      _ropes[i].visible = false;
    }
  }

  vm.Vector3? _positionOf(int? id) {
    if (id == session.me.id) {
      final c = session.car;
      return toWorld(c.x, c.y, c.z * worldScale + 0.7);
    }
    final r = session.remotes[id];
    return r == null ? null : toWorld(r.x, r.y, r.z * worldScale + 0.7);
  }

  void _fightLook(_CarNode n, bool shield, bool wind, bool stunned, double dt) {
    n.shield.visible = shield;
    if (shield) {
      n.shield.localTransform = vm.Matrix4.rotationY(session.raceTime * 1.3);
    }
    n.wind.visible = wind;
    if (stunned) {
      n.spin += 9 * dt;
    } else if (n.spin > 0) {
      // Aylanish yarim yo'lda qotmaydi, to'liq burilib tugaydi.
      final full = (n.spin / (2 * math.pi)).ceil() * 2 * math.pi;
      n.spin = n.spin + 9 * dt >= full ? 0 : n.spin + 9 * dt;
    }
  }

  void _buildStatic() {
    final track = session.track, night = _night;
    final (lit, glow, lamps) = _worlds[track.id] ??= () {
      final w = WorldMesh(track, rich: Gfx.quality >= GfxQuality.yuqori);
      return (
        [
          for (final m in w.lit.split(130)) (m.finish, _litGeometry(m, night)),
        ],
        [for (final m in w.glow.split(130)) _geometry(m)],
        w.lamps,
      );
    }();
    for (final (finish, g) in lit) {
      final n = Node(mesh: Mesh(g, Gfx.surface(finish)))..shadowStatic = true;
      // Yo'l va suv yassi, o'tlar mayda: ularning soyasi baribir ko'rinmaydi.
      if (finish == Finish.asphalt ||
          finish == Finish.water ||
          finish == Finish.tuft) {
        _noShadow(n);
      }
      _scene.add(n);
    }
    final neon = Gfx.glow(strength: night ? 3 : 2);
    for (final g in glow) {
      _scene.add(_noShadow(Node(mesh: Mesh(g, neon))));
    }

    if (Gfx.quality >= GfxQuality.yuqori) {
      for (final (at, color) in lamps) {
        _scene.add(Node()
          ..localTransform = vm.Matrix4.translation(at)
          ..addComponent(PointLightComponent(PointLight(
            color: vm.Vector3(
                color.r * color.r, color.g * color.g, color.b * color.b),
            intensity: night ? 55 : 70,
            range: 26,
          ))));
      }
    }

    // Kunduzi osmonni dvigatel hisoblaydi, bizdan faqat uzoqdagi tog'lar.
    final sky = _skies[track.theme] ??= _geometry(
        buildSky(track.theme, mountainsOnly: !_light && !night));
    _sky = _noShadow(Node(mesh: Mesh(sky, Gfx.glow())))
      ..frustumCulled = false;
    _scene.add(_sky);
    if (!_light && !night) {
      _sky.add(_noShadow(Node(
          mesh: Mesh(
              _part('bulut${track.theme.name}', () => buildClouds(track.theme)),
              Gfx.glow(blend: true))))
        ..frustumCulled = false);
    }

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
    _scene.add(
        _noShadow(Node(mesh: Mesh(_skidGeometry, Gfx.glow(blend: true))))
          ..frustumCulled = false);

    Gfx.light(_scene, track.theme);
    _buildPuffs();
  }

  late final _smoke = WorldPuffs(), _dirt = WorldPuffs();
  late final _sparks = WorldPuffs(), _soot = WorldPuffs(), _fire = WorldPuffs();
  final _puffs = <(WorldPuffs, Spawner, double)>[];
  double _lastShake = 0, _sparkFor = 0;

  void _buildPuffs() {
    void emitter(WorldPuffs shape, double rate, vm.Vector4 from, vm.Vector4 to,
        {required FloatDistribution life,
        required FloatDistribution size,
        required double grow,
        double gravity = 0,
        bool glowing = false,
        int max = 260}) {
      final spawner = Spawner();
      final material = SpriteMaterial(colorTexture: Gfx.puff);
      if (glowing) material.blending = MaterialBlending.additive;
      final system = ParticleSystem(
        maxParticles: max,
        shape: shape,
        spawner: spawner,
        lifetime: life,
        startSize: size,
        startSpeed: const ConstantFloat(1),
        startRotation: const UniformFloat(0, 6.28),
        startAngularVelocity: const UniformFloat(-1, 1),
        modules: [
          if (gravity != 0) AccelerationModule(vm.Vector3(0, -gravity, 0)),
          LinearDragModule(glowing ? 0.4 : 1.4),
          const RotationModule(),
          SizeOverLifeModule(CurveFloat(ParticleCurve(
              [const ParticleKeyframe(0, 1), ParticleKeyframe(1, grow)]))),
          ColorOverLifeModule(GradientColor(
              ColorGradient([ColorStop(0, from), ColorStop(1, to)]))),
        ],
      );
      _scene.add(Node()
        ..frustumCulled = false
        ..addComponent(
            ParticleEmitterComponent(system: system, material: material)));
      _puffs.add((shape, spawner, rate));
    }

    final k = _night ? 0.28 : 0.85;
    // Shikastlangan mashina tutuni va olovi hamma darajada ko'rinadi: bu
    // bezak emas, o'yin ma'lumoti.
    emitter(_soot, 26, vm.Vector4(0.05, 0.05, 0.055, 0.62),
        vm.Vector4(0.10, 0.10, 0.11, 0),
        life: const UniformFloat(0.9, 1.7),
        size: const UniformFloat(0.45, 0.8),
        grow: 4.2,
        max: 420);
    emitter(_fire, 60, vm.Vector4(4.5, 1.9, 0.35, 0.9),
        vm.Vector4(1.6, 0.25, 0.03, 0),
        life: const UniformFloat(0.25, 0.6),
        size: const UniformFloat(0.35, 0.75),
        grow: 0.5,
        glowing: true);
    if (_light) return;
    emitter(_smoke, 110, vm.Vector4(k, k, k, 0.26), vm.Vector4(k, k, k, 0),
        life: const UniformFloat(0.6, 1.3),
        size: const UniformFloat(0.7, 1.2),
        grow: 3.4);
    emitter(
        _dirt,
        80,
        vm.Vector4(0.42 * k, 0.32 * k, 0.18 * k, 0.5),
        vm.Vector4(0.42 * k, 0.32 * k, 0.18 * k, 0),
        life: const UniformFloat(0.5, 1.0),
        size: const UniformFloat(0.6, 1.1),
        grow: 2.8);
    emitter(_sparks, 420, vm.Vector4(6, 3.2, 0.9, 1), vm.Vector4(3, 0.6, 0.1, 0),
        life: const UniformFloat(0.25, 0.7),
        size: const UniformFloat(0.07, 0.16),
        grow: 0.3,
        gravity: 9,
        glowing: true);
  }

  /// Drift tutuni, chekkadagi chang va zarba uchqunlari.
  void _updatePuffs(double dt) {
    final track = session.track, car = session.car;
    for (final (shape, _, _) in _puffs) {
      shape.clear();
    }
    _burning(_me, car.x, car.y, car.z, car.angle, car.vx, car.vy,
        session.health, session.me.kind);
    for (final r in session.remotes.values) {
      _burning(_cars[r.info.id]!, r.x, r.y, r.z, r.angle, r.vx, r.vy, r.health,
          r.info.kind);
    }
    if (_light) return _setRates();
    void wheels(double x, double y, double z, double angle, double vx,
        double vy, bool sliding, double speed, double progress) {
      if (speed < 120) return;
      final c = math.cos(angle), s = math.sin(angle);
      final drift = v3(vx, 0, vy) * worldScale * 0.12 + v3(0, 0.7, 0);
      final pos = track.locate(x, y, progress);
      final dirt = pos.lateral.abs() > track.halfAt(pos.s) + 4;
      if (!sliding && !dirt) return;
      for (final side in const [-11.0, 11.0]) {
        (dirt ? _dirt : _smoke).add(
            toWorld(x - c * 17 - s * side, y - s * 17 + c * side,
                z * worldScale + 0.25),
            drift,
            1.1);
      }
    }

    if (!car.airborne && !car.fallen) {
      wheels(car.x, car.y, car.z, car.angle, car.vx, car.vy, car.sliding,
          car.speed, car.progress);
    }
    for (final r in session.remotes.values) {
      if (r.airborne || r.fallen) continue;
      wheels(r.x, r.y, r.z, r.angle, r.vx, r.vy, r.sliding,
          math.sqrt(r.vx * r.vx + r.vy * r.vy), r.progress);
      if (r.stunned) {
        _sparks.add(toWorld(r.x, r.y, r.z * worldScale + 0.8),
            v3(0, 3, 0), 7);
      }
    }
    if (session.shake > _lastShake + 0.12) _sparkFor = 0.14;
    _lastShake = session.shake;
    if (_sparkFor > 0 || car.stun > 0) {
      _sparkFor -= dt;
      final v = v3(car.vx, 0, car.vy) * worldScale * 0.5;
      _sparks.add(toWorld(car.x, car.y, car.z * worldScale + 0.5),
          v + v3(0, 2.5, 0), 8);
    }
    _setRates();
  }

  void _setRates() {
    for (final (shape, spawner, rate) in _puffs) {
      final many = shape == _soot || shape == _fire;
      spawner.rate = shape.waiting == 0
          ? 0
          : rate * (many ? math.min(shape.waiting, 12) : 1);
    }
  }

  /// Joni yarmidan kam mashina tutaydi; chorakdan kam qolsa olov ham chiqadi.
  void _burning(_CarNode n, double x, double y, double z, double angle,
      double vx, double vy, double health, CarKind kind) {
    if (!n.root.visible || (health >= 50 && n.outFor == 0)) return;
    // Motor joyi: Lochinda orqada, qolganlarida kapot ostida.
    final at = kind == CarKind.lochin ? -13.0 : 17.0;
    final p = toWorld(x + math.cos(angle) * at, y + math.sin(angle) * at,
        z * worldScale + (kind == CarKind.arxar ? 1.2 : 0.95));
    final v = v3(vx, 0, vy) * worldScale * 0.25 + v3(0, 1.7, 0);
    // O'z tutunim yo'lni to'smasin: siyrakroq va tezroq yuqoriga ketadi.
    final mine = n == _me && n.outFor == 0;
    if (mine) {
      v.y = 4.2;
      if (++_puffTurn % 3 != 0) return;
    }
    final many = n.outFor > 0 ? 5 : health < 25 && !mine ? 3 : 1;
    for (var i = 0; i < many; i++) {
      _soot.add(p, v, 0.7);
    }
    if (n.outFor > 0 || health < 25) _fire.add(p, v * 1.1, 0.8);
    if (n.outFor > 0 && n.outFor < 0.5) {
      for (var i = 0; i < 6; i++) {
        _fire.add(p, v3(0, 3, 0), 7);
        if (!_light) _sparks.add(p, v3(0, 4, 0), 13);
      }
    }
  }

  /// Zarbalarni kuzovga tushiradi, ishdan chiqqanini esa yo'ldan oladi.
  void _updateDamage(double dt) {
    for (final (id, damage, angle) in session.dents) {
      final n = id == session.me.id ? _me : _cars[id];
      if (n == null) continue;
      if (damage == null) {
        n.dents.repair();
      } else if (damage >= 60) {
        n.dents.wreck(angle);
      } else {
        n.dents.hit(damage, angle);
      }
    }
    session.dents.clear();
    for (final (n, out) in [
      (_me, session.out),
      for (final r in session.remotes.values) (_cars[r.info.id]!, r.out),
    ]) {
      n.refresh(_night, dt);
      if (out) n.outFor += dt;
      if (n.outFor > 4) n.root.visible = false;
    }
  }

  _CarNode _addCar(Color color, CarKind kind) {
    final n = _buildCar(color, kind, _night);
    _scene.add(n.root);
    return n;
  }

  static _CarNode _buildCar(Color color, CarKind kind, bool night) {
    final model = _models[(color, night, kind)] ??=
        _CarMeshes(buildCarModel(color, kind), night);
    final paint = Gfx.paint(), plastic = Gfx.matte(0.62);
    final steel = Gfx.matte(0.22, 0.95), window = Gfx.glass();
    final body = Node(mesh: Mesh(model.paint, paint));
    final trim = Node(mesh: Mesh(model.trim, plastic));
    // Mayda metall qismlar soyasi kuzov soyasi ichida qoladi.
    final metal = _noShadow(Node(mesh: Mesh(model.metal, steel)));
    body
      ..add(trim)
      ..add(metal)
      ..add(_noShadow(Node(
          mesh: Mesh(model.lights, Gfx.glow(strength: night ? 3 : 2.2)))));
    final glass = Node(mesh: Mesh(model.glass, window));
    _noShadow(glass);
    body.add(glass);
    final flame = Node(
        mesh: Mesh(_part('flame', buildFlame),
            Gfx.glow(blend: true, strength: 3)))
      ..visible = false;
    body.add(_noShadow(flame));
    final root = Node()..add(body);
    final tire = Gfx.matte(0.88), rim = Gfx.matte(0.28, 0.85);
    final m = model.source;
    final wheels = <(Node, vm.Vector3, double, bool)>[];
    for (final front in const [true, false]) {
      final radius = front ? m.frontR : m.rearR;
      for (final side in const [-1.0, 1.0]) {
        final node = Node(mesh: Mesh(model.tire, tire))
          ..add(_noShadow(Node(mesh: Mesh(model.rim, rim))));
        final at = v3(front ? m.frontX : m.rearX, radius, side * m.wheelZ);
        root.add(node);
        wheels.add((node, at, radius / m.rearR, front));
        node.localTransform = vm.Matrix4.translation(at)
          ..scaleByDouble(radius / m.rearR, radius / m.rearR, 1, 1);
      }
    }
    if (night) {
      if (_light) {
        root.add(Node(
            mesh: Mesh(_part('beams', buildBeams), Gfx.glow(blend: true))));
      } else {
        root.add(Node()
          ..localTransform = vm.Matrix4.translationValues(2.2, 0.75, 0)
          ..addComponent(SpotLightComponent(SpotLight(
            color: vm.Vector3(1, 0.92, 0.74),
            intensity: 85,
            range: 45,
            direction: vm.Vector3(1, -0.09, 0),
            innerConeAngle: 0.16,
            outerConeAngle: 0.5,
          ))));
      }
    }
    Node? shadow;
    if (_light) {
      shadow = Node(
          mesh: Mesh(_part('blob', buildBlobShadow), Gfx.glow(blend: true)));
      root.add(shadow);
    }
    final shield = Node(
        mesh: Mesh(_part('gumbaz', buildShield), Gfx.glow(blend: true)))
      ..visible = false;
    final wind =
        Node(mesh: Mesh(_part('shamol', buildWind), Gfx.glow(blend: true)))
          ..visible = false;
    root
      ..add(_noShadow(shield))
      ..add(_noShadow(wind));
    final src = model.source;
    return _CarNode(root, body, flame, shadow, shield, wind, wheels, src, [
      (body, src.paint, paint, true),
      (trim, src.trim, plastic, false),
      (metal, src.metal, steel, false),
      (glass, src.glass, window, false),
    ]);
  }

  void _poseCar(_CarNode n, double x, double y, double z, double angle,
      double slope, double clearance, double speed, bool nitro, double dt) {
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

    n.root.localTransform = vm.Matrix4.translation(toWorld(x, y, z * worldScale))
      ..rotateY(-angle)
      ..rotateZ(math.atan(slope))
      ..rotateY(n.spin);
    // Soya mashina bilan ko'tarilmaydi, yerda qoladi.
    n.shadow?.localTransform =
        vm.Matrix4.translationValues(0, -clearance * worldScale, 0);
    n.body.localTransform = vm.Matrix4.translationValues(0, 0.02, 0)
      ..rotateX(n.roll)
      ..rotateZ(n.pitch);
    _turnWheels(n, yawRate, speed, dt);
    n.flame.visible = nitro;
    if (nitro) {
      final f = 0.8 + 0.35 * math.sin(session.raceTime * 70 + x);
      // Alanga uzunligi titraydi, asosi esa mashina orqasida qoladi.
      n.flame.localTransform =
          vm.Matrix4.translationValues(-2.1 * (1 - f), 0, 0)
            ..multiply(vm.Matrix4.diagonal3Values(f, 1, 1));
    }
  }

  /// G'ildiraklar yo'l tezligida aylanadi, oldingilari burilish tomonga qaraydi.
  static void _turnWheels(_CarNode n, double yawRate, double speed, double dt) {
    final metres = speed * worldScale * dt;
    n.travel = (n.travel + metres / 0.4) % (2 * math.pi);
    final want = (yawRate * 0.22).clamp(-0.5, 0.5);
    n.steer += (want - n.steer) * (1 - math.exp(-10 * dt));
    for (final (node, at, k, front) in n.wheels) {
      node.localTransform = vm.Matrix4.translation(at)
        ..rotateY(front ? -n.steer : 0)
        ..rotateZ(-n.travel)
        ..scaleByDouble(k, k, 1, 1);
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
    _fightLook(_me, session.shield, car.wind > 0, car.stun > 0, dt);
    _poseCar(_me, car.x, car.y, car.z, car.angle, car.slope, car.clearance,
        car.speed, car.nitroOn, dt);
    _cars.removeWhere((id, node) {
      if (session.remotes.containsKey(id)) return false;
      _scene.remove(node.root);
      return true;
    });
    for (final r in session.remotes.values) {
      _fightLook(_cars[r.info.id]!, r.shield, r.wind, r.stunned, dt);
      _poseCar(_cars[r.info.id]!, r.x, r.y, r.z, r.angle, r.slope, r.clearance,
          math.sqrt(r.vx * r.vx + r.vy * r.vy), r.nitroOn, dt);
    }

    _updatePowers();
    _updateDamage(dt);
    _updatePuffs(dt);
    if (!_light) {
      Gfx.tick(session.raceTime);
      // Nitro va shamolda chetlar biroz bo'linib, tezlik hissi kuchayadi.
      _scene.postProcess.chromaticAberration
        ..enabled = true
        ..intensity = car.nitroOn || car.wind > 0 ? 0.10 : 0;
    }

    // Mashinasi ishdan chiqqan o'yinchi peshqadamni kuzatadi.
    final seen = session.watched;
    if (seen?.info.id != _watching) {
      _watching = seen?.info.id;
      if (seen != null) {
        _yaw = seen.angle;
        _camZ = seen.z;
      }
    }
    final (fx, fy, fz, angle, slope, fvx, fvy) = seen == null
        ? (car.x, car.y, car.z, car.angle, car.slope, car.vx, car.vy)
        : (seen.x, seen.y, seen.z, seen.angle, seen.slope, seen.vx, seen.vy);
    final speed = math.sqrt(fvx * fvx + fvy * fvy);
    final airborne = seen?.airborne ?? car.airborne;
    final fallen = seen?.fallen ?? car.fallen;

    // Driftda kamera biroz harakat yo'nalishiga qaraydi — burilish ko'rinadi.
    var want = angle;
    if (speed > 60) {
      final slip = wrapAngle(math.atan2(fvy, fvx) - angle);
      if (slip.abs() < 1.6) want += slip * 0.4;
    }
    _yaw = wrapAngle(_yaw + wrapAngle(want - _yaw) * (1 - math.exp(-7 * dt)));
    final boost = speed / Car.maxSpeed;
    final fov = 0.92 + 0.16 * boost + ((seen?.nitroOn ?? car.nitroOn) ? 0.12 : 0);
    _fov += (fov - _fov) * (1 - math.exp(-4 * dt));

    // Jarga tushganda kamera tepada qolib, mashina ortidan qaraydi.
    final jumped = (fz - _camZ).abs() > 60 && !fallen && !airborne;
    if (jumped) {
      _camZ = fz;
      _yaw = angle;
    } else if (!fallen) {
      _camZ += (fz - _camZ) * (1 - math.exp(-16 * dt));
    }
    final lean = airborne || fallen ? 0.0 : slope;
    _camSlope += (lean - _camSlope) * (1 - math.exp(-5 * dt));

    final at = toWorld(fx, fy, _camZ * worldScale);
    final look = fallen ? (fz - _camZ) * worldScale * 0.5 : 0.0;
    final dir = v3(math.cos(_yaw), 0, math.sin(_yaw));
    final w = session.shake * 0.35, t = session.raceTime;
    final jolt = v3(math.sin(t * 71) * w, math.cos(t * 83) * w * 0.6, 0);
    _camera
      ..fovRadiansY = _fov
      ..position = at - dir * (7.4 + boost) + v3(0, 3.3 - _camSlope * 5, 0) + jolt
      ..target = at + dir * 7 + v3(0, 0.7 + _camSlope * 7 + look, 0) + jolt * 0.5;
    _sky.localTransform =
        vm.Matrix4.translationValues(_camera.position.x,
        session.track.hilly ? _camera.position.y - 3.3 : 0, _camera.position.z);

    _skidIn -= dt;
    if (_skidIn <= 0 && marks.stamp != _skidStamp) {
      _skidIn = 0.08;
      _skidStamp = marks.stamp;
      _skidGeometry.updatePositions(marks.worldPositions());
    }
    _scene.update(dt);
  }

  void render(Canvas canvas, Size size, double devicePixelRatio) {
    final ratio = math.min(devicePixelRatio, Gfx.quality.pixelRatio);
    final scale = Gfx.upscale.scale;
    _scene.renderScale = scale;
    final filter = Gfx.sharpenFilter(devicePixelRatio / (ratio * scale));
    if (filter != null) {
      canvas.saveLayer(Offset.zero & size, Paint()..imageFilter = filter);
    }
    _scene.render(_camera, canvas,
        viewport: Offset.zero & size, pixelRatio: ratio);
    if (filter != null) canvas.restore();
  }

  /// Dunyo nuqtasini ekranga proyeksiyalaydi; kamera orqasida bo'lsa `null`.
  Offset? project(double x, double y, double z, double height, Size size) {
    final p = _camera.worldToScreen(
        toWorld(x, y, z * worldScale + height), size.toSize2D());
    return p?.toOffset();
  }

  /// Kameradan masofa, metrda.
  double distanceTo(double x, double y, double z) =>
      _camera.position.distanceTo(toWorld(x, y, z * worldScale));
}

/// Drift paytida asfaltda qoladigan izlar.
class SkidMarks {
  static const maxQuads = 400;

  /// Har bir iz bo'lagi ketma-ket ikki nuqta.
  final List<Offset> points = [];
  final List<double> _heights = [];

  /// Izlar o'zgarganini bildiradi.
  int stamp = 0;
  final Map<int, (Offset, Offset, double)> _last = {};

  void track(int id, double x, double y, double angle, bool sliding,
      [double z = 0]) {
    if (!sliding) {
      _last.remove(id);
      return;
    }
    final c = math.cos(angle), s = math.sin(angle);
    final back = Offset(x - c * 14, y - s * 14);
    final side = Offset(-s * 11, c * 11);
    final now = (back + side, back - side, z);
    final prev = _last[id];
    if (prev != null) {
      final d = (now.$1 - prev.$1).distance;
      if (d < 14) return;
      if (d < 90) {
        points.addAll([prev.$1, now.$1, prev.$2, now.$2]);
        _heights.addAll([prev.$3, z, prev.$3, z]);
        stamp++;
      }
      if (points.length > maxQuads * 2) {
        points.removeRange(0, points.length - maxQuads * 2);
        _heights.removeRange(0, _heights.length - maxQuads * 2);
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
      final ha = _heights[i], hb = _heights[i + 1];
      for (final (p, h) in [(a - n, ha), (a + n, ha), (b + n, hb), (b - n, hb)]) {
        final v = toWorld(p.dx, p.dy, h * worldScale + 0.03);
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
        (view.distanceTo(r.x, r.y, r.z), r),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final taken = <Rect>[];
    for (final (distance, r) in near) {
      if (distance > 70) break;
      final at = view.project(r.x, r.y, r.z, 2, size);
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

/// Bosh sahifa va lobbydagi ko'rgazma: tanlangan mashina supa ustida aylanadi.
class CarShowroom {
  CarShowroom._(this.color, this.kind) {
    RaceView3D._checkCaches();
    Gfx.light(_scene, TrackTheme.mountain);
    _scene.directionalLight = DirectionalLight(
      direction: vm.Vector3(-0.45, -0.8, -0.65),
      intensity: 3.2,
      castsShadow: Gfx.quality >= GfxQuality.orta,
      shadowMaxDistance: 24,
    );
    _scene.screenSpaceReflections.enabled = false;
    _scene.fog.enabled = false;
    _scene.skybox = null;
    _scene.environmentIntensity = 0.95;
    _scene.exposure = 0.95;
    final floor = MeshBuilder()
      ..lathe(v3(0, -0.5, 0),
          [(4.3, 0), (4.3, 0.34), (4.0, 0.5), (0, 0.5)], 48, Palette.cobaltLight);
    // Supa ustidagi sakkiz qirrali koshin naqshi.
    for (var i = 0; i < 16; i++) {
      vm.Vector3 p(int k, double r) {
        final a = k * math.pi / 8;
        return v3(math.cos(a) * r, 0.012, math.sin(a) * r);
      }

      final a = i.isEven ? 3.7 : 2.9, b = i.isEven ? 2.9 : 3.7;
      floor.flat(p(i, a), p(i + 1, b), p(i + 1, b - 0.22), p(i, a - 0.22),
          i.isEven ? Palette.turquoise : Palette.saffron);
    }
    _turn = Node(
        mesh: Mesh(RaceView3D._litGeometry(floor, false), Gfx.matte(0.25, 0.2)));
    _scene.add(_turn);
    _car = RaceView3D._buildCar(color, kind, false).root;
    _turn.add(_car);
  }

  static Future<CarShowroom?> create(Color color, CarKind kind) async {
    if (!await RaceView3D.warmUp()) return null;
    try {
      await Gfx.prepare();
      return CarShowroom._(color, kind);
    } catch (e) {
      debugPrint("Ko'rgazma ochilmadi: $e");
      return null;
    }
  }

  final _scene = Scene();
  final _camera = PerspectiveCamera(fovRadiansY: 0.55)
    ..position = vm.Vector3(0, 2.3, 7.9)
    ..target = vm.Vector3(0, 0.55, 0);
  late final Node _turn;
  late Node _car;
  Color color;
  CarKind kind;
  double _angle = 0.6;

  void show(Color c, CarKind k) {
    if (c == color && k == kind) return;
    color = c;
    kind = k;
    _turn.remove(_car);
    _car = RaceView3D._buildCar(c, k, false).root;
    _turn.add(_car);
  }

  void paint(Canvas canvas, Size size, double dt, double pixelRatio) {
    _angle += dt * 0.45;
    _turn.localTransform = vm.Matrix4.rotationY(_angle);
    _scene
      ..update(dt)
      ..render(_camera, canvas,
          viewport: Offset.zero & size,
          pixelRatio: math.min(pixelRatio, Gfx.quality.pixelRatio));
  }

  void dispose() => _scene.dispose();
}
