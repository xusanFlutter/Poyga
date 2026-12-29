import 'dart:math' as math;

import 'car.dart';
import 'damage.dart';
import 'track.dart';

/// Trassadan yig'iladigan kuchlar.
enum Power {
  burgut('Burgut', 'Oldindagi raqibni quvadi. Drift uni adashtiradi.'),
  gumbaz('Gumbaz', 'Qisqa himoya. Vaqtida ochilsa, zarbani qaytaradi.'),
  shamol('Shamol', "Tezlik beradi, sakrashni uzaytiradi."),
  boron("Qum bo'roni", "Orqada ko'rishni to'sadi, yo'l sirpanchiq bo'ladi."),
  arqon('Arqon', 'Raqibga ilinadi: uni sekinlatadi, sizni tortadi.'),
  usta('Usta', 'Mashinani tuzatadi, lekin bir lahza sekinlatadi.');

  const Power(this.title, this.about);
  final String title, about;
}

/// Jang qatnashchisi. Vaqtlar server soatida, millisekundda.
class Fighter {
  Fighter(this.id, this.car, {required this.simulated});

  final int id;
  final Car car;

  /// Mashinasini server hisoblaydi (bot): ta'sirlar darhol qo'llanadi.
  final bool simulated;

  bool fallen = false, done = false;

  /// Mashinasi butunlay ishdan chiqqan: poyga u uchun tugagan.
  bool out = false;
  final meter = CrashMeter();
  double health = Arena.fullHealth;
  final List<Power> slots = [];
  int shieldFrom = -1, shieldUntil = -1, windUntil = -1, stunUntil = -1;
  int _nextUse = 5000;

  void resetFight() {
    fallen = done = out = car.dead = false;
    meter.take();
    health = Arena.fullHealth;
    slots.clear();
    shieldFrom = shieldUntil = windUntil = stunUntil = -1;
    _nextUse = 5000;
    car.clearEffects();
  }
}

/// Uchayotgan burgut, qum bo'roni yoki tortilgan arqon.
class Hazard {
  Hazard(this.id, this.power, this.owner, this.until,
      {this.s = 0, this.lateral = 0, this.target});

  final int id;
  final Power power;
  int owner;
  final int until;
  double s, lateral;
  int? target;
}

/// Hodisa: o'yinchi mashinasiga ta'sir va ekrandagi xabar shundan olinadi.
class ArenaEvent {
  const ArenaEvent(this.type, this.id,
      {this.by, this.seconds = 0, this.angle = 0, this.damage = 0});

  /// wind, hit, saved, out, crash, block, reflect, dodge, drag, pull, repair
  final String type;
  final int id;
  final int? by;
  final double seconds;

  /// Zarba tomoni va kuchi: kuzov shu joyidan pachoqlanadi.
  final double angle, damage;
}

/// Jang qoidalari. Faqat serverda ishlaydi: kim kuch olgani va kimga tekkanini
/// mijozlar emas, shu sinf hal qiladi.
class Arena {
  /// [powers] o'chiq bo'lsa, trassada kuch bo'lmaydi, shikast esa qoladi.
  Arena(this.track, this.fighters, this.emit,
      {math.Random? random, bool powers = true})
      : random = random ?? math.Random() {
    spots = powers ? spotsOf(track) : const [];
    kinds = [for (final _ in spots) _randomPower()];
    _respawn = List.filled(spots.length, 0);
  }

  static const fullHealth = 100.0;
  static const slotCount = 2;
  static const eagleSpeed = 1050.0;
  static const stormHalf = 170.0;
  static const _respawnMs = 7000;

  final Track track;
  final List<Fighter> fighters;
  final void Function(ArenaEvent) emit;
  final math.Random random;

  late final List<(double, double)> spots;

  /// Har joydagi kuch; `null` — olingan, hali qaytmagan.
  late final List<Power?> kinds;
  late final List<int> _respawn;
  final List<Hazard> hazards = [];
  int _nextId = 1;

  Power _randomPower() => Power.values[random.nextInt(Power.values.length)];

  static final _spotCache = <String, List<(double, double)>>{};

  /// Kuchlar joyi: har ~1400 birlikda uchtadan. Tramplin, jar va startdan uzoq.
  static List<(double, double)> spotsOf(Track track) =>
      _spotCache[track.id] ??= () {
        final out = <(double, double)>[];
        final rows = math.max(3, (track.length / 1400).round());
        for (var r = 0; r < rows; r++) {
          final s = (r + 0.6) * track.length / rows;
          if (track.gapAhead(s - 700, 1100)) continue;
          final i = (s / track.spacing).floor() % track.count;
          if (track.ramps[i]) continue;
          final w = track.halfAt(s) * 0.58;
          out.addAll([(s, -w), (s, 0.0), (s, w)]);
        }
        return out;
      }();

  Fighter? _byId(int? id) {
    for (final f in fighters) {
      if (f.id == id) return f;
    }
    return null;
  }

  bool _canBeHit(Fighter f) =>
      !f.done && !f.out && !f.fallen && !f.car.fallen;

  /// Jar oldida va havoda tegmaydi: aks holda har zarba jarga tushirardi.
  bool _exposed(Fighter f) =>
      _canBeHit(f) &&
      !f.car.airborne &&
      !track.gapAhead(f.car.progress - 60, 960);

  /// [f] dan oldinda, [within] masofadagi eng yaqin raqib.
  Fighter? ahead(Fighter f, double within) {
    Fighter? best;
    var bestD = within;
    for (final o in fighters) {
      if (identical(o, f) || !_canBeHit(o)) continue;
      // Aylana farqi muhim emas: yo'lda jismonan oldinda turgani olinadi.
      final d = wrapDistance(o.car.progress - f.car.progress, track.length);
      if (d > 20 && d < bestD) {
        best = o;
        bestD = d;
      }
    }
    return best;
  }

  bool shielded(Fighter f, int now) => now < f.shieldUntil;

  bool use(Fighter f, int slot, int now) {
    if (slot < 0 || slot >= f.slots.length) return false;
    if (!_canBeHit(f) || now < f.stunUntil) return false;
    final power = f.slots[slot];
    switch (power) {
      case Power.burgut:
        final t = ahead(f, 3200);
        if (t == null) return false;
        hazards.add(Hazard(_nextId++, power, f.id, now + 7000,
            s: f.car.progress + 40, lateral: f.car.lateral, target: t.id));
      case Power.gumbaz:
        f
          ..shieldFrom = now
          ..shieldUntil = now + 3000;
      case Power.shamol:
        f.windUntil = now + 2200;
        _effect('wind', f, 2.2);
      case Power.boron:
        hazards.add(Hazard(_nextId++, power, f.id, now + 7000,
            s: f.car.progress - stormHalf - 40, lateral: 0));
      case Power.arqon:
        final t = ahead(f, 750);
        if (t == null || !_exposed(t)) return false;
        if (shielded(t, now)) {
          emit(ArenaEvent('block', t.id, by: f.id));
        } else {
          hazards.add(
              Hazard(_nextId++, power, f.id, now + 1600, target: t.id));
          _effect('drag', t, 1.6, by: f.id);
          _effect('pull', f, 1.6);
        }
      case Power.usta:
        if (f.health >= fullHealth) return false;
        f.health = math.min(fullHealth, f.health + 60);
        _effect('repair', f, 0.5);
    }
    f.slots.removeAt(slot);
    return true;
  }

  void _effect(String type, Fighter f, double seconds,
      {int? by, double angle = 0, double damage = 0}) {
    if (f.simulated) f.car.applyEffect(type, seconds);
    emit(ArenaEvent(type, f.id,
        by: by, seconds: seconds, angle: angle, damage: damage));
  }

  /// Devor yoki boshqa mashinaga urilish. Gumbaz bundan ham saqlaydi.
  void crash(Fighter f, Crash c, int now) {
    if (f.done || f.out || shielded(f, now)) return;
    final damage = c.damage.clamp(0.0, 30.0) / math.sqrt(f.car.kind.mass);
    f.health -= damage;
    if (f.health > 0) {
      emit(ArenaEvent('crash', f.id, angle: c.angle, damage: damage));
    } else {
      _broken(f, now, angle: c.angle, damage: damage);
    }
  }

  /// Jon tugadi: Usta bo'lsa qutqaradi, bo'lmasa poyga shu ishtirokchi uchun
  /// tugaydi.
  void _broken(Fighter f, int now,
      {int? by, double angle = 0, double damage = 0}) {
    if (f.slots.remove(Power.usta)) {
      f
        ..health = 60
        ..stunUntil = now + 1200;
      _effect('saved', f, 1.2, by: by);
      return;
    }
    f
      ..health = 0
      ..out = true
      ..shieldUntil = -1
      ..windUntil = -1
      ..slots.clear();
    _effect('out', f, 0, by: by, angle: angle, damage: damage);
  }

  void tick(int now, double dt) {
    for (final f in fighters) {
      if (!f.simulated) continue;
      for (final c in f.meter.take()) {
        crash(f, c, now);
      }
    }
    _pickups(now);
    for (final h in hazards.toList()) {
      if (now >= h.until) {
        hazards.remove(h);
      } else if (h.power == Power.burgut) {
        _flyEagle(h, now, dt);
      } else if (h.power == Power.boron) {
        for (final f in fighters) {
          if (f.simulated && inStorm(track, h, f.id, f.car.progress)) {
            f.car.dust = 0.25;
          }
        }
      } else {
        final a = _byId(h.owner), b = _byId(h.target);
        if (a == null || b == null || !_canBeHit(a) || !_exposed(b)) {
          hazards.remove(h);
          for (final f in [a, b]) {
            if (f != null) _effect('release', f, 0);
          }
        }
      }
    }
    for (final f in fighters) {
      if (f.simulated) _botUse(f, now);
    }
  }

  static bool inStorm(Track track, Hazard h, int id, double progress) =>
      h.power == Power.boron &&
      h.owner != id &&
      wrapDistance(progress - h.s, track.length).abs() < stormHalf;

  void _pickups(int now) {
    for (var i = 0; i < spots.length; i++) {
      if (kinds[i] == null) {
        if (now >= _respawn[i]) kinds[i] = _randomPower();
        continue;
      }
      final (s, lateral) = spots[i];
      for (final f in fighters) {
        final c = f.car;
        if (!_canBeHit(f)) continue;
        if ((c.lateral - lateral).abs() > 30 ||
            wrapDistance(c.progress - s, track.length).abs() > 34 ||
            (c.z - track.heightAt(s)).abs() > 40) {
          continue;
        }
        // Joy to'la bo'lsa, eng eski kuch (birinchisi) yangisiga almashadi.
        if (f.slots.length >= slotCount) f.slots.removeAt(0);
        f.slots.add(kinds[i]!);
        kinds[i] = null;
        _respawn[i] = now + _respawnMs;
        break;
      }
    }
  }

  void _flyEagle(Hazard h, int now, double dt) {
    final t = _byId(h.target);
    if (t == null || !_canBeHit(t)) {
      hazards.remove(h);
      return;
    }
    final gap = wrapDistance(t.car.progress - h.s, track.length);
    // Hozircha tegib bo'lmasa, orqasida kutib uchadi.
    final hold = !_exposed(t) && gap < 260;
    final speed = hold ? t.car.speed : eagleSpeed;
    h.s += math.min(speed * dt, math.max(0, gap));
    h.lateral += (t.car.lateral - h.lateral) * (1 - math.exp(-5 * dt));
    if (hold) return;
    if (gap < 170 && t.car.sliding && t.car.speed > 200) {
      hazards.remove(h);
      emit(ArenaEvent('dodge', t.id, by: h.owner));
      return;
    }
    if (gap > 30) return;
    if (shielded(t, now)) {
      // Gumbaz zarbadan sal oldin ochilgan bo'lsa, burgut egasiga qaytadi.
      final perfect = now - t.shieldFrom < 600;
      final from = h.owner;
      if (perfect && _byId(from) != null) {
        h
          ..owner = t.id
          ..target = from;
        // Orqaga ucholmaydi: ro'paradan emas, egasining ortidan quvadi.
        h.s = _byId(from)!.car.progress - 420;
        emit(ArenaEvent('reflect', t.id, by: from));
      } else {
        hazards.remove(h);
        emit(ArenaEvent('block', t.id, by: from));
      }
      return;
    }
    hazards.remove(h);
    _damage(t, 38, h.owner, now);
  }

  void _damage(Fighter t, double amount, int by, int now) {
    // Yengil mashina ko'proq shikastlanadi.
    t.health -= amount / math.sqrt(t.car.kind.mass);
    // Burgut orqadan uradi.
    if (t.health <= 0) {
      _broken(t, now, by: by, angle: math.pi, damage: amount);
    } else {
      t.stunUntil = now + 900;
      _effect('hit', t, 0.9, by: by, angle: math.pi, damage: amount);
    }
  }

  /// Bot kuchni o'ylab ishlatadi: vaziyat mos kelguncha saqlab turadi.
  void _botUse(Fighter f, int now) {
    if (f.slots.isEmpty || now < f._nextUse || !_canBeHit(f)) return;
    for (var i = 0; i < f.slots.length; i++) {
      final c = f.car;
      final good = switch (f.slots[i]) {
        Power.burgut => ahead(f, 1800) != null,
        Power.gumbaz => hazards.any((h) =>
            h.power == Power.burgut &&
            h.target == f.id &&
            wrapDistance(c.progress - h.s, track.length) < 420),
        Power.shamol =>
          track.maxCurvature(c.progress, c.progress + 900) < 1 / 900,
        Power.boron => fighters.any((o) {
            final d = wrapDistance(c.progress - o.car.progress, track.length);
            return !identical(o, f) && d > 60 && d < 700;
          }),
        Power.arqon => switch (ahead(f, 600)) {
            final t? => _exposed(t) && !shielded(t, now),
            null => false,
          },
        Power.usta => f.health < 55,
      };
      if (good && use(f, i, now)) {
        f._nextUse = now + 3500 + random.nextInt(4000);
        return;
      }
    }
    // Ikkala joy ham band, hech biri kerak emas: keyin yana qaraydi.
    f._nextUse = now + 200;
  }
}
