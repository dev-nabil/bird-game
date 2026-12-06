import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:skyglide/boss.dart';
import 'package:skyglide/flight.dart';

const dt = 1 / 60, aspect = 390 / 840;

void advance(Flight f, double seconds) {
  for (var i = 0; i < (seconds / dt).ceil(); i++) {
    f.step(dt, aspect: aspect);
  }
}

void pilot(Flight f) {
  final b = f.fight!;
  var aim = b.y;
  if (b.phase == FightPhase.waves && b.chicks.isNotEmpty) {
    aim = b.chicks.first.y;
  }
  double cost(double lane) {
    var risk = 0.0;
    for (var i = 1; i <= 12; i++) {
      final t = i * .075, future = f.age + t;
      final bird = lane + (f.y - lane) * math.exp(-8 * t);
      void avoid(double delta, double safe) {
        risk = math.max(risk, (1 - delta.abs() / safe).clamp(0, 1) * (3.5 - t));
      }

      for (final s in b.shots) {
        if (future < s.armedAt) continue;
        final travel = t - math.max(0, s.armedAt - f.age);
        if ((s.x + s.vx * travel - Flight.birdX).abs() <
            Flight.birdRadiusX + s.r + .025) {
          avoid(
            bird - s.y - s.vy * travel - .5 * s.gravity * travel * travel,
            .085,
          );
        }
      }
      for (final band in b.bands) {
        if (future >= band.armedAt && future <= band.until) {
          avoid(bird - band.y, band.half + .09);
        }
      }
      for (final wall in b.walls) {
        if (future < wall.armedAt) continue;
        final travel = t - math.max(0, wall.armedAt - f.age);
        if ((wall.x - wall.speed * travel - Flight.birdX).abs() < .085) {
          risk = math.max(
            risk,
            ((bird - wall.gapCenter).abs() - (Wall.gapHalf - .055)).clamp(
                  0,
                  1,
                ) *
                20,
          );
        }
      }
      for (final c in b.chicks) {
        final travel = math.max(0.0, t - math.max(0, c.frozenUntil - f.age));
        if ((c.x - (.21 + .02 * b.spec.tier) * travel - Flight.birdX).abs() <
            .087) {
          avoid(bird - c.y, .08);
        }
      }
    }
    return risk + (lane - aim).abs() + (lane - f.y).abs() * .12;
  }

  var target = .075, best = double.infinity;
  for (var i = 0; i < 20; i++) {
    final lane = .075 + .85 * i / 19, score = cost(lane);
    if (score < best) {
      best = score;
      target = lane;
    }
  }
  f.steer(target);
  for (final type in [EggType.ice, EggType.bolt, EggType.bomb]) {
    b.use(type);
  }
}

void main() {
  test('each fifth level guards its entrance, with three tiers and recurring crown bosses', () {
    for (var n = 1; n <= 25; n++) {
      final s = BossSpec(n);
      expect(s.kind, BossKind.values[(n - 1) % 15]);
      final tier = math.min(3, (n - 1) ~/ 5 + 1);
      expect(s.tier, tier);
      expect(
        s.hp,
        n <= 15
            ? [30, 48, 70][tier - 1]
            : n <= 20
            ? 77
            : 84,
      );
      expect(s.waveSize, [6, 8, 10][tier - 1]);
      expect(s.chickHp, [1, 1, 2][tier - 1]);
    }
  });
  test('gate 40 clears before the first fight and victory starts gate 41 exactly once', () {
    final f = Flight(random: math.Random(4));
    while (f.fight == null && !f.crashed && f.age < 150) {
      final gate = f.gates.where((g) => !g.passed).firstOrNull;
      if (gate != null) f.steer(gate.featherY);
      f.step(dt);
      expect(f.spawnedGates, lessThanOrEqualTo(40));
    }
    expect(f.score, 40);
    final battle = f.fight!;
    expect(f.gates, isEmpty);
    expect(battle.spec.kind, BossKind.stormEagle);
    final before = f.featherBalance;
    while (f.fight != null && !f.crashed && f.age < 265) {
      pilot(f);
      f.step(dt, aspect: aspect);
    }
    expect(f.bossesBeaten, 1);
    expect(f.spawnedGates, 41);
    expect(f.featherBalance, before + battle.killed + battle.spec.reward);
    expect(f.score, 40);
    expect(f.gates.single.center, .5);
    expect(f.gates.single.course, f.course);
    expect(f.nextBossScore, 90);
    while (f.fight == null && !f.crashed && f.age < 350) {
      final next = f.gates.where((g) => !g.passed).firstOrNull;
      if (next != null) f.steer(next.featherY);
      f.step(dt);
      expect(f.spawnedGates, lessThanOrEqualTo(90));
    }
    expect((f.score, f.fight?.spec.kind), (90, BossKind.moonOwl));
  });
  test(
    'escaping chicks are replaced, a shield reflects eggs, kills open the duel',
    () {
      final f = Flight(random: math.Random(2))..summonBoss();
      final b = f.fight!;
      f.steer(.925);
      advance(f, 17);
      expect(b.phase, FightPhase.waves);
      expect(b.killed, 0);
      expect(b.chicks.length, inInclusiveRange(1, 4));
      final old = b.chicks.toList();
      advance(f, 5);
      expect(b.chicks.where(old.contains), isEmpty);
      b.eggs.add(Egg(EggType.fire, b.x - .04, b.y));
      f.step(dt);
      expect(b.eggs.any((e) => e.reflected), isTrue);
      expect(b.hp, b.spec.hp);
      while (b.phase == FightPhase.waves && f.age < 75) {
        pilot(f);
        f.step(dt);
      }
      expect(b.phase, FightPhase.duel);
      expect(b.killed, greaterThanOrEqualTo(b.spec.waveSize));
    },
  );
  test('ice freezes for 2.5s, bolt chains four, bomb clears nearby shots and deals eight', () {
    final f = Flight()..summonBoss();
    advance(f, 2.1);
    final b = f.fight!;
    b.chicks.clear();
    final c = Chick(Flight.birdX + .068, f.y, 2, 0);
    b.chicks.add(c);
    expect(b.use(EggType.ice), isTrue);
    expect(b.use(EggType.ice), isFalse);
    f.step(dt);
    expect(c.frozenUntil - f.age, closeTo(2.5, .02));
    final x = c.x;
    advance(f, .14);
    expect(c.x, x);
    b.chicks
      ..clear()
      ..addAll(List.generate(4, (i) => Chick(.6, .3 + i * .11, 2, 0)));
    final wallet = f.featherBalance;
    expect(f.useEgg(EggType.bolt), isTrue);
    expect(f.featherBalance, wallet + 4);
    expect(f.useEgg(EggType.bolt), isFalse);
    expect(b.chicks, isEmpty);
    f.step(dt);
    expect(f.featherBalance, wallet + 4);
    b.phase = FightPhase.duel;
    b.shots.add(Shot(b.x, b.y, -.1, 0, f.age + 1));
    final far = Shot(.1, .9, -.1, 0, f.age + 1);
    b.shots.add(far);
    b.eggs.add(Egg(EggType.bomb, b.x - .03, b.y));
    final hp = b.hp;
    f.step(dt);
    expect(b.hp, hp - 8);
    expect(b.shots, contains(far));
    expect(b.shots.where((s) => s.armedAt < f.age + 1 && s != far), isEmpty);
    expect(b.lastBoom, greaterThan(0));
  });
  test('moon shield, hearts, invulnerability, knockout and paid continue share flight time', () {
    final f = Flight(featherBalance: 50)
      ..score = 90
      ..moonCharge = 3
      ..summonBoss();
    final b = f.fight!;
    advance(f, 2.1);
    void contact() {
      b.chicks.add(Chick(Flight.birdX, f.y, 1, 0));
      f.step(dt);
    }

    f.boostHeld = true;
    contact();
    expect(f.boost, 0);
    expect(f.hasShield, isFalse);
    expect(b.hearts, 3);
    for (final hearts in [2, 1, 0]) {
      advance(f, 1.22);
      contact();
      expect(b.hearts, hearts);
      if (hearts > 0) {
        contact();
        expect(b.hearts, hearts);
      }
    }
    expect(f.crashed, isTrue);
    final hp = b.hp, age = f.age, balance = f.featherBalance;
    advance(f, 1);
    expect(f.age, age);
    b.shots.add(Shot(Flight.birdX, f.y, -1, 0, age));
    expect(f.revive(), isTrue);
    expect((b.hp, b.hearts, f.featherBalance), (hp, 3, balance - 50));
    expect(b.shots, isEmpty);
    expect(b.invulnerableUntil, closeTo(age + 2, .025));
    contact();
    expect(b.hearts, 3);
  });
  test(
    'every attack is warned before impact, fans and walls leave a flight lane',
    () {
      for (var n = 1; n <= 15; n++) {
        final b = BossFight(n, math.Random(n))..phase = FightPhase.duel;
        final seen = <Object>{};
        final shapes = <String>{};
        for (var i = 1; i <= 1800; i++) {
          final now = i * dt;
          if (i == 600) b.hp = b.spec.hp ~/ 2;
          b.step(dt, birdY: .12, aspect: aspect, now: now);
          final volley = <Shot>[];
          for (final s in b.shots.where(seen.add)) {
            expect(s.armedAt - now, greaterThanOrEqualTo(.6));
            shapes.add('shot');
            volley.add(s);
          }
          for (var j = 1; j < volley.length; j++) {
            expect(
              (volley[j].y - volley[j - 1].y).abs() - 2 * volley[j].r * aspect,
              greaterThanOrEqualTo(.20),
            );
          }
          for (final band in b.bands.where(seen.add)) {
            shapes.add('band');
            expect(band.armedAt - now, greaterThanOrEqualTo(.6));
          }
          for (final wall in b.walls.where(seen.add)) {
            shapes.add('wall');
            expect(wall.armedAt - now, greaterThanOrEqualTo(.6));
            expect(Wall.gapHalf * 2, greaterThanOrEqualTo(.2));
          }
        }
        expect(seen.length, greaterThan(5));
        expect(shapes, contains('shot'));
      }
      final b = BossFight(1, math.Random(1))..phase = FightPhase.waves;
      b.shots.add(Shot(Flight.birdX, .5, 0, 0, .7));
      for (var i = 1; i < 70; i++) {
        expect(b.step(.01, birdY: .5, aspect: aspect, now: i / 100), 0);
      }
      expect(b.step(.01, birdY: .5, aspect: aspect, now: .7), 1);
    },
  );
  test('a steering pilot beats each of 15 fights on four seeds within 120 seconds', () {
    for (var n = 1; n <= 15; n++) {
      for (var seed = 0; seed < 4; seed++) {
        final f = Flight(random: math.Random(seed))
          ..bossesBeaten = n - 1
          ..summonBoss();
        final b = f.fight!;
        for (var i = 0; i < 7200 && f.fight != null && !f.crashed; i++) {
          if (i % 3 == 0) pilot(f);
          f.step(dt, aspect: aspect);
        }
        expect(
          f.bossesBeaten,
          n,
          reason:
              'fight $n seed $seed, ${b.phase}, HP ${b.hp}, hearts ${b.hearts}, time ${f.age}',
        );
        expect(b.hearts, greaterThanOrEqualTo(1));
      }
    }
  });
}
