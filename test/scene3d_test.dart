import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:poyga/core/arena.dart';
import 'package:poyga/core/car.dart';
import 'package:poyga/core/track.dart';
import 'package:poyga/ui/scene3d/car_mesh.dart';
import 'package:poyga/ui/scene3d/dents.dart';
import 'package:poyga/ui/scene3d/mesh_builder.dart';
import 'package:poyga/ui/scene3d/power_mesh.dart';
import 'package:poyga/ui/scene3d/race_view_3d.dart';
import 'package:poyga/ui/scene3d/world_mesh.dart';
import 'package:poyga/ui/scene3d/textures.dart';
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
    // Silliq sirtda uchlar normali har xil: uchalasining yig'indisi olinadi.
    final face = u.cross(w);
    final sum = v3(n[a] + n[b] + n[c], n[a + 1] + n[b + 1] + n[c + 1],
        n[a + 2] + n[b + 2] + n[c + 2]);
    // O'tkir qirrada silliq normal biroz og'adi, teskari yuzada esa -1 ga
    // yaqin bo'ladi.
    if (face.dot(sum) < -0.35 * face.length * sum.length - 1e-9) fail('$name: teskari uchburchak $t');
  }
}

void main() {
  for (final track in Track.all) {
    test('${track.name}: 3D dunyo to\'g\'ri quriladi', () {
      final w = WorldMesh(track);
      check(w.lit, 'dunyo', maxVertices: 900000);
      if (track.theme == TrackTheme.night) {
        check(w.glow, 'neon', maxVertices: 400000);
      }
      check(buildSky(track.theme), 'osmon', maxVertices: 20000);
      check(buildSky(track.theme, mountainsOnly: true), 'tog\'lar',
          maxVertices: 20000);
      final plain = WorldMesh(track, rich: false);
      expect(plain.lit.vertexCount, lessThan(w.lit.vertexCount + 1));
      check(plain.lit, 'yengil dunyo', maxVertices: 400000);
      if (track.hilly) {
        final all = w.lit.positions;
        final ys = [for (var i = 1; i < all.length; i += 3 * 97) all[i]];
        expect(ys.reduce(math.max), greaterThan(40), reason: 'tog\' baland');
      }
      // ignore: avoid_print
      print('${track.name}: ${w.lit.indices.length ~/ 3} + '
          '${w.glow.indices.length ~/ 3} uchburchak');
    });
  }

  for (final kind in CarKind.values) {
    test('${kind.title}: mashina qismlari to\'g\'ri', () {
      final m = buildCarModel(carColors.first, kind);
      for (final (name, part) in [
        ('kuzov', m.paint), ('oyna', m.glass), ('plastik', m.trim), //
        ('metall', m.metal), ('chiroq', m.lights), ('shina', m.tire),
        ('disk', m.rim),
      ]) {
        check(part, '${kind.name}: $name', maxVertices: 30000);
        final n = part.normals;
        for (var i = 0; i < n.length; i += 3) {
          expect(n[i] * n[i] + n[i + 1] * n[i + 1] + n[i + 2] * n[i + 2],
              closeTo(1, 0.01), reason: '${kind.name}: $name normal');
        }
      }
      final all = m.paint.positions;
      final xs = [for (var i = 0; i < all.length; i += 3) all[i]];
      expect(xs.reduce(math.max) - xs.reduce(math.min), closeTo(4.2, 0.35));
      // ignore: avoid_print
      print('${kind.title}: ${[
        m.paint, m.glass, m.trim, m.metal, m.lights, //
        m.tire, m.tire, m.tire, m.tire, m.rim, m.rim, m.rim, m.rim,
      ].fold(0, (n, p) => n + p.indices.length ~/ 3)} uchburchak');
    });
  }

  test('zarba faqat tekkan joyni ichkariga ezadi, tuzatilsa tiklanadi', () {
    final source = buildCarModel(carColors[0]).paint;
    final map = DentMap()..hit(20, 0);
    final bent = map.apply(source, paint: true);
    check(bent, 'pachoq kuzov', maxVertices: 30000);
    final a = source.positions, b = bent.positions;
    var front = 0.0, rear = 0.0;
    for (var i = 0; i < a.length; i += 3) {
      final moved = (a[i] - b[i]).abs() + (a[i + 2] - b[i + 2]).abs();
      if (a[i] > 1.7) front = math.max(front, a[i] - b[i]);
      if (a[i] < 0) rear = math.max(rear, moved);
    }
    expect(front, greaterThan(0.12));
    expect(rear, 0);
    expect(bent.colors, isNot(source.colors));
    map.repair();
    expect(identical(map.apply(source), source), isTrue);

    for (var i = 0; i < 300; i++) {
      map.hit(8, i * 0.37);
    }
    map.wreck(0);
    expect(map.dents.length, lessThanOrEqualTo(DentMap.maxDents));
    final burnt = map.apply(source, paint: true);
    expect(burnt.positions.every((v) => v.isFinite), isTrue);
    expect(burnt.colors[0], lessThan(0.15));
  });

  test('kuchlar modellari to\'g\'ri', () {
    for (final p in Power.values) {
      check(buildPickup(p), p.name, maxVertices: 2000);
    }
    check(buildEagleBody(), 'burgut', maxVertices: 1000);
    check(buildEagleWing(1), 'qanot', maxVertices: 100);
    check(buildShield(), 'gumbaz', maxVertices: 2000);
    check(buildStorm(), 'bo\'ron', maxVertices: 1000);
    check(buildRope(), 'arqon', maxVertices: 1000);
    check(buildWind(), 'shamol', maxVertices: 200);
  });

  test('alanga, nur va soya to\'g\'ri', () {
    check(buildFlame(), 'alanga', maxVertices: 1000);
    check(buildBeams(), 'fara', maxVertices: 100);
    check(buildBlobShadow(), 'soya', maxVertices: 100);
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

  test('bo\'laklashda bironta uchburchak yo\'qolmaydi', () {
    final w = WorldMesh(Track.byId('qamchiq')).lit;
    final parts = w.split(130);
    expect(parts.length, inInclusiveRange(10, 300));
    expect(parts.fold(0, (n, m) => n + m.indices.length), w.indices.length);
    for (final m in parts) {
      expect(m.colors.length, m.vertexCount * 4);
      expect(m.normals.length, m.vertexCount * 3);
    }
    // ignore: avoid_print
    print('bo\'laklar: ${parts.length}');
  });

  test('teksturalar choksiz va normal xarita to\'g\'ri', () {
    final all = generateTextures(64);
    expect(all.keys.toSet(), Finish.values.toSet()
      ..removeAll([Finish.plain, Finish.tuft]));
    for (final MapEntry(key: f, value: t) in all.entries) {
      expect(t.color.length, 64 * 64 * 4);
      for (var i = 0; i < t.normal.length; i += 4) {
        final x = t.normal[i] / 127.5 - 1, y = t.normal[i + 1] / 127.5 - 1;
        final z = t.normal[i + 2] / 127.5 - 1;
        expect(x * x + y * y + z * z, closeTo(1, 0.05), reason: f.name);
      }
      // Chap va o'ng chetlari orasidagi farq ichkaridagidan katta emas.
      double diff(int a, int b) {
        var sum = 0.0;
        for (var y = 0; y < 64; y++) {
          sum += (t.color[(y * 64 + a) * 4] - t.color[(y * 64 + b) * 4]).abs();
        }
        return sum / 64;
      }

      expect(diff(63, 0), lessThan(diff(31, 32) * 2.5 + 6), reason: f.name);
    }
  });

  test('tekstura koordinatasi va tangens har sirtda mos', () {
    final m = MeshBuilder()
      ..finish = Finish.rock
      ..box(v3(3, 0, 5), 1, 2, 0, 4, carColors[0]);
    final (uv, tan) = m.uvAndTangents;
    expect(uv.length, m.vertexCount * 2);
    for (var i = 0; i < m.vertexCount; i++) {
      final n = m.normals.sublist(i * 3, i * 3 + 3);
      final t = tan.sublist(i * 4, i * 4 + 4);
      expect(n[0] * t[0] + n[1] * t[1] + n[2] * t[2], closeTo(0, 1e-5));
      expect(t[3].abs(), 1);
    }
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
