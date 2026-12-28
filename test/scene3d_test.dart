import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/track.dart';
import 'package:poyga/ui/scene3d/car_mesh.dart';
import 'package:poyga/ui/scene3d/mesh_builder.dart';
import 'package:poyga/ui/scene3d/race_view_3d.dart';
import 'package:poyga/ui/scene3d/world_mesh.dart';
import 'package:poyga/ui/theme.dart';

void check(MeshBuilder m, String name, {required int maxVertices}) {
  expect(m.vertexCount, inInclusiveRange(3, maxVertices), reason: name);
  expect(m.positions.every((v) => v.isFinite), isTrue, reason: name);
  expect(m.indices.every((i) => i >= 0 && i < m.vertexCount), isTrue,
      reason: name);
  expect(m.colors.every((c) => c >= 0 && c <= 1), isTrue, reason: name);
  // Har bir uchburchak old tomoni bilan normal tomonga qaragan.
  final p = m.positions, n = m.normals, ix = m.indices;
  for (var t = 0; t < ix.length; t += 3) {
    final a = ix[t] * 3, b = ix[t + 1] * 3, c = ix[t + 2] * 3;
    final u = v3(p[b] - p[a], p[b + 1] - p[a + 1], p[b + 2] - p[a + 2]);
    final w = v3(p[c] - p[a], p[c + 1] - p[a + 1], p[c + 2] - p[a + 2]);
    final front = u.cross(w).dot(v3(n[a], n[a + 1], n[a + 2]));
    if (front <= -1e-6) fail('$name: teskari uchburchak $t');
  }
}

void main() {
  for (final track in Track.all) {
    test('${track.name}: 3D dunyo to\'g\'ri quriladi', () {
      final w = WorldMesh(track);
      check(w.lit, 'dunyo', maxVertices: 400000);
      if (track.theme == TrackTheme.night) {
        check(w.glow, 'neon', maxVertices: 400000);
      }
      check(buildSky(track.theme), 'osmon', maxVertices: 20000);
      // ignore: avoid_print
      print('${track.name}: ${w.lit.indices.length ~/ 3} + '
          '${w.glow.indices.length ~/ 3} uchburchak');
    });
  }

  test('mashina qismlari to\'g\'ri', () {
    final body = buildCarBody(carColors.first);
    check(body, 'kuzov', maxVertices: 5000);
    check(buildWheels(), 'g\'ildirak', maxVertices: 5000);
    check(buildCarLights(), 'chiroq', maxVertices: 100);
    check(buildFlame(), 'alanga', maxVertices: 1000);
    check(buildBeams(), 'fara', maxVertices: 100);
    check(buildBlobShadow(), 'soya', maxVertices: 100);
    final xs = [for (var i = 0; i < body.positions.length; i += 3) body.positions[i]];
    expect(xs.reduce(math.max) - xs.reduce(math.min), closeTo(4.2, 0.3));
  });

  test('singdirilgan yorug\'lik: quyoshli tomon soyadagidan yorqinroq', () {
    final m = MeshBuilder()
      ..box(v3(0, 0, 0), 1, 1, 0, 1, carColors[4]);
    final c = m.bakedColors(v3(0.5, -0.7, 0), v3(1, 1, 1), v3(0.4, 0.4, 0.4));
    expect(c.every((x) => x >= 0 && x <= 1), isTrue);
    double at(double nx) {
      final n = m.normals;
      for (var i = 0; i < m.vertexCount; i++) {
        if ((n[i * 3] - nx).abs() < 1e-3) return c[i * 4];
      }
      return -1;
    }

    expect(at(-1), greaterThan(at(1)));
    expect(at(1), greaterThan(0));
  });

  test('2D dagi o\'ng tomon 3D da ham o\'ng tomon', () {
    // Harakat +x bo'ylab: o'yinda o'ng tomon +y, 3D'da (o'ng qo'l) +z.
    final right = toWorld(0, 1) - toWorld(0, 0);
    final forward = toWorld(1, 0) - toWorld(0, 0);
    expect(forward.cross(v3(0, 1, 0)).dot(right), greaterThan(0));
  });

  test('drift izlari chegaradan oshmaydi', () {
    final m = SkidMarks();
    for (var i = 0; i < 2000; i++) {
      m.track(1, i * 20.0, 0, 0, true);
    }
    expect(m.points.length, SkidMarks.maxQuads * 2);
    expect(m.worldPositions().every((v) => v.isFinite), isTrue);
  });
}
