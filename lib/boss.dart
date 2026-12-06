import 'dart:math' as math;

import 'birds.dart';
import 'flight.dart' show Flight;

export 'birds.dart';

enum EggType {
  fire('আগুন', .34, 0xffff994c),
  ice('বরফ', 4, 0xff8deaff),
  bolt('বজ্র', 5, 0xffffda68),
  bomb('বোমা', 6, 0xffc6adfb);

  const EggType(this.title, this.cooldown, this.accent);
  final String title;
  final double cooldown;
  final int accent;
}

class BossSpec {
  BossSpec(this.number) : assert(number > 0);
  final int number;
  BossKind get kind => BossKind.values[(number - 1) % BossKind.values.length];
  int get tier => math.min(3, (number - 1) ~/ 5 + 1);
  String get title => '${kind.title} · স্তর ${const ['১', '২', '৩'][tier - 1]}';
  int get hp => [30, 48, 70][tier - 1] + 7 * math.max(0, (number - 1) ~/ 5 - 2);
  int get waveSize => 4 + 2 * tier;
  int get reward => 5 + 5 * tier;
  int get chickHp => tier == 3 ? 2 : 1;
  double get pace => [2.4, 2.0, 1.6][tier - 1];
  double get shotSpeed => 1 + .15 * (tier - 1);
}

enum FightPhase { intro, waves, duel, defeated }

class Chick {
  Chick(this.x, this.y, this.hp, this.wobble);
  double x, y, frozenUntil = -1;
  final double wobble;
  int hp;
  static const radius = .039;
}

class Egg {
  Egg(this.type, this.x, this.y);
  final EggType type;
  double x, y;
  bool reflected = false;
}

class Shot {
  Shot(
    this.x,
    this.y,
    this.vx,
    this.vy,
    this.armedAt, {
    this.gravity = 0,
    this.turnRate = 0,
    this.r = .024,
  });
  double x, y, vx, vy;
  final double armedAt, gravity, turnRate, r;
}

class Band {
  Band(this.y, this.armedAt, {this.dash = false});
  final double y, armedAt;
  final bool dash;
  double get half => dash ? .042 : .036;
  double get x0 => .04;
  double get x1 => .84;
  double get until => armedAt + (dash ? .72 : .52);
}

class Wall {
  Wall(this.x, this.gapCenter, this.armedAt, this.speed);
  double x;
  final double gapCenter, armedAt, speed;
  static const gapHalf = .15, halfWidth = .023;
}

// Coordinates are fractions of screen width and height. Radii use screen width.
class BossFight {
  BossFight(int number, this.random, {double now = 0})
    : spec = BossSpec(number),
      phaseAt = now,
      _now = now {
    hp = spec.hp;
    _drift = random.nextDouble() * 2 * math.pi;
  }
  final BossSpec spec;
  final math.Random random;
  late final double _drift;
  late int hp;
  int hearts = 3, killed = 0, _attack = 0;
  double phaseAt, _now, _birdY = .5, _aspect = .5;
  double x = .92, y = .5;
  double _nextChick = 0, _nextAttack = 0, _nextPair = 0;
  double invulnerableUntil = -1, frozenUntil = -1;
  double lastHurt = -10, lastKill = -10, lastBoom = -10, lastZap = -10;
  double boomX = 0, boomY = 0;
  final zapPath = <math.Point<double>>[];
  final cooldowns = <EggType, double>{};
  final chicks = <Chick>[], eggs = <Egg>[], shots = <Shot>[];
  final bands = <Band>[], walls = <Wall>[];
  FightPhase phase = FightPhase.intro;

  /// Seconds the defeated guardian takes to fall before the next gate.
  /// The game lengthens it when a new story memory is shown.
  double outro = 2;
  static const warning = .7, blastRadius = .23;
  bool get shielded => phase == FightPhase.intro || phase == FightPhase.waves;
  bool get active => phase == FightPhase.waves || phase == FightPhase.duel;
  bool get enraged => phase == FightPhase.duel && hp * 2 <= spec.hp;
  double get sizeFactor => switch (spec.number) {
    14 => 1.34, // The hornbill and peacock guard the Crown nest together.
    15 => 1.48,
    _ => 1,
  };
  double get scale => sizeFactor * (.21 + .12 * ((.92 - x) / .14).clamp(0, 1));
  double remaining(EggType type) => math.max(0, (cooldowns[type] ?? 0) - _now);

  bool use(EggType type) {
    if (!active || hearts <= 0 || remaining(type) > 0) return false;
    cooldowns[type] = _now + type.cooldown;
    if (type == EggType.bolt) {
      lastZap = _now;
      zapPath
        ..clear()
        ..add(math.Point(Flight.birdX, _birdY));
      final targets = chicks.toList()..sort((a, b) => a.x.compareTo(b.x));
      for (final chick in targets.take(4)) {
        zapPath.add(math.Point(chick.x, chick.y));
        _hitChick(chick, 2);
      }
      zapPath.add(math.Point(x, y));
      _hurtBoss(3);
    } else {
      eggs.add(Egg(type, Flight.birdX + .06, _birdY));
    }
    return true;
  }

  void _hitChick(Chick chick, int damage) {
    chick.hp -= damage;
    if (chick.hp <= 0 && chicks.remove(chick)) {
      killed++;
      lastKill = _now;
    }
  }

  void _hurtBoss(int damage) {
    if (phase != FightPhase.duel) return;
    hp = math.max(0, hp - damage);
    if (hp == 0) {
      phase = FightPhase.defeated;
      phaseAt = _now;
      chicks.clear();
      shots.clear();
      bands.clear();
      walls.clear();
    }
  }

  double _distance(double ax, double ay, double bx, double by) {
    final dx = ax - bx, dy = (ay - by) / _aspect;
    return math.sqrt(dx * dx + dy * dy);
  }

  void _explode(Egg e) {
    lastBoom = _now;
    boomX = e.x;
    boomY = e.y;
    for (final c in chicks.toList()) {
      if (_distance(e.x, e.y, c.x, c.y) < blastRadius + Chick.radius) {
        _hitChick(c, 3);
      }
    }
    shots.removeWhere((s) => _distance(e.x, e.y, s.x, s.y) < blastRadius + s.r);
    if (_distance(e.x, e.y, x, y) < blastRadius + .09 * sizeFactor) {
      _hurtBoss(8);
    }
  }

  bool _moveEgg(Egg e, double dt) {
    if (e.reflected) {
      e.x -= .72 * dt;
      e.y -= .16 * dt;
      return e.x < -.05 || e.y < -.05;
    }
    e.x += (e.type == EggType.bomb ? .88 : 1.22) * dt;
    final hitBoss =
        _distance(e.x, e.y, x, y) < (shielded ? .115 : .13) * sizeFactor;
    if (hitBoss && shielded) {
      e.reflected = true;
      return false;
    }
    final chick = chicks
        .where((c) => _distance(e.x, e.y, c.x, c.y) < .068)
        .firstOrNull;
    if (e.type == EggType.bomb) {
      // Detonate on contact, or at the boss's horizontal depth on a miss.
      if (chick != null || hitBoss || e.x >= x) {
        _explode(e);
        return true;
      }
    } else if (chick != null) {
      if (e.type == EggType.ice) chick.frozenUntil = _now + 2.5;
      _hitChick(chick, e.type == EggType.ice ? 0 : 1);
      return true;
    } else if (hitBoss) {
      if (e.type == EggType.ice) frozenUntil = _now + 2.5;
      _hurtBoss(e.type == EggType.ice ? 2 : 1);
      return true;
    }
    return e.x > 1.12;
  }

  void _spawnChick(double offset) {
    if (chicks.length >= 4) return;
    chicks.add(
      Chick(
        x - .055,
        (y + offset).clamp(.12, .88),
        spec.chickHp,
        random.nextDouble() * math.pi * 2,
      ),
    );
  }

  void _telegraph() {
    final arm = _now + warning, speed = .38 * spec.shotSpeed;
    final advanced = enraged || spec.tier == 3;
    final variant = _attack++ % (advanced ? 3 : 2);
    void aimed({double turn = 0, double gravity = 0}) {
      final duration = (x - .05 - Flight.birdX) / speed;
      final vy = ((_birdY - y) / duration - .5 * gravity * duration).clamp(
        -.32,
        .32,
      );
      shots.add(
        Shot(x - .05, y, -speed, vy, arm, turnRate: turn, gravity: gravity),
      );
    }

    void fan() {
      final mid = y.clamp(.33, .67);
      for (final lane in [-1, 0, 1]) {
        shots.add(
          Shot(
            x - .04,
            mid + lane * .29,
            -speed * .9,
            lane * .015,
            arm,
            r: .021,
          ),
        );
      }
    }

    void wall() => walls.add(Wall(x, _birdY.clamp(.22, .78), arm, speed * .85));
    switch (spec.kind.style) {
      case AttackStyle.storm:
        if (variant == 0) {
          aimed();
        } else if (variant == 1) {
          bands.add(Band(_birdY, arm, dash: true));
        } else {
          fan();
        }
      case AttackStyle.moon:
        if (variant == 0) {
          wall();
        } else if (variant == 1) {
          aimed(turn: .09);
        } else {
          fan();
        }
      case AttackStyle.frost:
        if (variant == 0) {
          fan();
        } else if (variant == 1) {
          wall();
        } else {
          aimed(gravity: .18);
        }
      case AttackStyle.ember:
        if (variant == 0) {
          bands.add(Band(_birdY, arm));
        } else if (variant == 1) {
          aimed(gravity: .24);
        } else {
          fan();
        }
      case AttackStyle.stars:
        if (variant == 0) {
          fan();
        } else if (variant == 1) {
          aimed(turn: .12);
        } else {
          wall();
        }
    }
  }

  bool _advanceHazards(double dt) {
    var hit = false;
    for (final s in shots) {
      if (_now < s.armedAt) continue;
      s.vy += (s.gravity + ((_birdY - s.y) * 3).clamp(-1, 1) * s.turnRate) * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      if (Flight.touchesCircle(s.x, s.y, s.r, _birdY, _aspect)) hit = true;
    }
    shots.removeWhere((s) => s.x < -.06 || s.y < -.12 || s.y > 1.12);
    bands.removeWhere((b) => _now >= b.until);
    for (final b in bands) {
      if (_now < b.armedAt) continue;
      if (b.dash) {
        final progress = (_now - b.armedAt) / (b.until - b.armedAt);
        x = .78 - .62 * math.sin(math.pi * progress);
        y = b.y;
      } else if (Flight.birdX >= b.x0 &&
          Flight.birdX <= b.x1 &&
          (_birdY - b.y).abs() < b.half + Flight.birdRadiusY) {
        hit = true;
      }
    }
    for (final wall in walls) {
      if (_now < wall.armedAt) continue;
      wall.x -= wall.speed * dt;
      if ((wall.x - Flight.birdX).abs() < Wall.halfWidth + Flight.birdRadiusX &&
          (_birdY - wall.gapCenter).abs() + Flight.birdRadiusY > Wall.gapHalf) {
        hit = true;
      }
    }
    walls.removeWhere((w) => w.x < -.08);
    return hit;
  }

  int step(
    double dt, {
    required double birdY,
    required double aspect,
    required double now,
  }) {
    _now = now;
    _aspect = aspect;
    _birdY = birdY;
    if (phase == FightPhase.defeated) {
      eggs.clear();
      y += dt * (.16 + .32 * (now - phaseAt));
      return 0;
    }
    if (phase == FightPhase.intro && now - phaseAt >= 2) {
      phase = FightPhase.waves;
      phaseAt = now;
      _nextChick = now;
    }
    if (phase != FightPhase.duel || now >= frozenUntil) {
      y +=
          ((.5 + .25 * math.sin(now * .85 + _drift)) - y) *
          (1 - math.exp(-dt * 3));
    }
    if (!active) return 0;
    if (phase == FightPhase.waves && killed >= spec.waveSize) {
      phase = FightPhase.duel;
      phaseAt = now;
      _nextAttack = now + 1;
      _nextPair = now + 7;
    }
    if (phase == FightPhase.waves && now >= _nextChick) {
      _spawnChick(0);
      _nextChick = now + .85;
    }
    if (phase == FightPhase.duel) {
      x += (.78 - x) * (1 - math.exp(-dt * 2));
      if (now >= frozenUntil && now >= _nextAttack) {
        _telegraph();
        _nextAttack = now + spec.pace * (enraged ? .75 : 1);
      }
      if (now >= _nextPair) {
        _spawnChick(-.08);
        _spawnChick(.08);
        _nextPair = now + 8;
      }
    }
    var hit = false;
    for (final chick in chicks) {
      if (now >= chick.frozenUntil) {
        chick.x -= (.21 + .02 * spec.tier) * dt;
        final tracking = spec.tier > 1 ? (_birdY - chick.y) * .3 : 0;
        chick.y =
            (chick.y + (.09 * math.sin(now * 4 + chick.wobble) + tracking) * dt)
                .clamp(.08, .92);
      }
    }
    use(EggType.fire);
    eggs.removeWhere((e) => _moveEgg(e, dt));
    if (phase == FightPhase.defeated) return 0;
    chicks.removeWhere((c) {
      if (Flight.touchesCircle(c.x, c.y, Chick.radius, birdY, aspect)) {
        hit = true;
        return true;
      }
      return c.x < -.06;
    });
    hit = _advanceHazards(dt) || hit;
    if (phase == FightPhase.duel &&
        Flight.touchesCircle(x, y, .083 * sizeFactor, birdY, aspect)) {
      hit = true;
    }
    if (hit && now >= invulnerableUntil) {
      invulnerableUntil = now + 1.2;
      lastHurt = now;
      return 1;
    }
    return 0;
  }

  void reviveClear() {
    hearts = 3;
    invulnerableUntil = _now + 2;
    chicks.removeWhere((c) => _distance(c.x, c.y, Flight.birdX, _birdY) < .32);
    shots.removeWhere((s) => _distance(s.x, s.y, Flight.birdX, _birdY) < .32);
  }
}
