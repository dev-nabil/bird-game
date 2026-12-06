import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'boss.dart';

class FightArt {
  FightArt(this.bosses, this.chicks, this.eggs);
  final Map<BossKind, ui.Image?> bosses;
  final ui.Image? chicks, eggs;
  static Future<FightArt> load(
    Future<ui.Image> Function(String) loadImage,
  ) async {
    Future<ui.Image?> optional(String name) async {
      try {
        return await loadImage(name);
      } catch (_) {
        return null;
      }
    }

    final images = await Future.wait([
      for (final kind in BossKind.values) optional(kind.sprite),
      optional('chicks'),
      optional('eggs'),
    ]);
    return FightArt(
      {for (final kind in BossKind.values) kind: images[kind.index]},
      images[BossKind.values.length],
      images.last,
    );
  }

  void dispose() {
    for (final image in [...bosses.values, chicks, eggs]) {
      image?.dispose();
    }
  }
}

void drawAtlasCell(
  Canvas c,
  ui.Image sheet,
  int count,
  int index,
  Rect dest,
  Paint paint,
) {
  final cell = sheet.width / count;
  c.drawImageRect(
    sheet,
    Rect.fromLTWH(index * cell, 0, cell, sheet.height.toDouble()),
    dest,
    paint,
  );
}

void _bird(
  Canvas c,
  Offset at,
  double size,
  ui.Image? sheet,
  int count,
  int frame,
  Color accent,
  bool frozen,
) {
  final bounds = Rect.fromCenter(center: at, width: size, height: size);
  if (sheet != null) {
    final ink = Paint()..filterQuality = FilterQuality.medium;
    if (frozen) {
      ink.colorFilter = const ColorFilter.mode(
        Color(0xff81e4ff),
        BlendMode.modulate,
      );
    }
    drawAtlasCell(c, sheet, count, frame, bounds, ink);
    return;
  }
  c.save();
  c.translate(at.dx, at.dy);
  c.scale(size);
  final body = Rect.fromLTWH(-.34, -.13, .68, .30);
  final ink = Paint()
    ..shader = LinearGradient(
      colors: [frozen ? Colors.cyanAccent : accent, const Color(0xff234658)],
    ).createShader(body);
  c.drawOval(body, ink);
  ink.shader = null;
  final wingY = [-.43, -.08, .39][frame % 3];
  for (final delta in [.06, 0.0]) {
    c.drawPath(
      Path()
        ..moveTo(-.06, 0)
        ..quadraticBezierTo(.12, wingY * .8, .42 + delta, wingY)
        ..quadraticBezierTo(.27, .10, 0, .10)
        ..close(),
      ink
        ..color = Color.lerp(
          accent,
          const Color(0xff244559),
          delta == 0 ? .4 : .7,
        )!,
    );
  }
  c.drawCircle(const Offset(-.23, -.06), .13, ink..color = accent);
  c.drawPath(
    Path()
      ..moveTo(-.31, -.07)
      ..lineTo(-.49, -.02)
      ..lineTo(-.31, .01)
      ..close(),
    ink..color = const Color(0xffffcb66),
  );
  c.drawCircle(
    const Offset(-.27, -.09),
    .035,
    ink..color = const Color(0xff132b40),
  );
  c.restore();
}

void _dashed(Canvas c, Path path, Paint pen) {
  for (final metric in path.computeMetrics()) {
    for (double d = 0; d < metric.length; d += 11) {
      c.drawPath(metric.extractPath(d, math.min(d + 6, metric.length)), pen);
    }
  }
}

void paintFight(
  Canvas c,
  Size size,
  BossFight f,
  FightArt art,
  double now,
  double t,
) {
  final w = size.width, h = size.height;
  final accent = Color(f.spec.kind.accent),
      ink = Paint()..filterQuality = FilterQuality.medium;
  Offset at(double x, double y) => Offset(x * w, y * h);
  void zone(Rect bounds, bool armed) {
    c.drawRect(
      bounds,
      Paint()..color = accent.withValues(alpha: armed ? .76 : .12),
    );
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = armed ? 2.5 : 1.8
      ..color = (armed ? Colors.white : accent).withValues(alpha: .92);
    final path = Path()..addRect(bounds);
    if (armed) {
      c.drawPath(path, edge);
    } else {
      _dashed(c, path, edge);
    }
  }

  for (final b in f.bands) {
    zone(
      Rect.fromLTRB(b.x0 * w, (b.y - b.half) * h, b.x1 * w, (b.y + b.half) * h),
      now >= b.armedAt,
    );
  }
  for (final wall in f.walls) {
    final left = (wall.x - Wall.halfWidth) * w,
        right = (wall.x + Wall.halfWidth) * w;
    zone(
      Rect.fromLTRB(left, 0, right, (wall.gapCenter - Wall.gapHalf) * h),
      now >= wall.armedAt,
    );
    zone(
      Rect.fromLTRB(left, (wall.gapCenter + Wall.gapHalf) * h, right, h),
      now >= wall.armedAt,
    );
  }
  for (final s in f.shots) {
    final center = at(s.x, s.y);
    if (now < s.armedAt) {
      final p = Path()..moveTo(center.dx, center.dy);
      final travel = s.vx < -.001 ? math.max(0.0, (s.x - .12) / -s.vx) : .7;
      for (var i = 1; i <= 10; i++) {
        final dt = travel * i / 10;
        p.lineTo(
          (s.x + s.vx * dt) * w,
          (s.y + s.vy * dt + .5 * s.gravity * dt * dt) * h,
        );
      }
      final edge = Paint()
        ..color = accent.withValues(alpha: .85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      _dashed(c, p, edge);
      c.drawCircle(center, s.r * w, edge);
    } else {
      final r = s.r * w;
      c.save();
      c.translate(center.dx, center.dy);
      c.rotate(math.atan2(-s.vy * h, -s.vx * w));
      final shape = Path();
      switch (f.spec.kind.style) {
        case AttackStyle.storm:
          shape
            ..moveTo(-r * 1.4, 0)
            ..lineTo(r, -r * .8)
            ..lineTo(r * .4, 0)
            ..lineTo(r, r * .8)
            ..close();
        case AttackStyle.frost:
          shape
            ..moveTo(-r * 1.5, 0)
            ..lineTo(r * .25, -r * .65)
            ..lineTo(r * 1.2, 0)
            ..lineTo(r * .25, r * .65)
            ..close();
        case AttackStyle.stars:
          for (var i = 0; i < 10; i++) {
            final a = i * math.pi / 5 + t * 2,
                radius = r * (i.isEven ? 1.15 : .52);
            final x = radius * math.cos(a), y = radius * math.sin(a);
            if (i == 0) {
              shape.moveTo(x, y);
            } else {
              shape.lineTo(x, y);
            }
          }
          shape.close();
        case AttackStyle.ember:
          shape
            ..moveTo(r * 2.2, 0)
            ..quadraticBezierTo(r * .2, -r * 1.4, -r * .7, -r * .7)
            ..quadraticBezierTo(-r * 1.5, 0, -r * .7, r * .7)
            ..quadraticBezierTo(r * .3, r * 1.3, r * 2.2, 0)
            ..close();
        case AttackStyle.moon:
          shape.addOval(Rect.fromCircle(center: Offset.zero, radius: r));
      }
      c.drawPath(
        shape,
        Paint()
          ..color = const Color(0xff244257)
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
      c.drawPath(shape, Paint()..color = accent);
      c.drawCircle(Offset.zero, r * .33, Paint()..color = Colors.white);
      c.restore();
    }
  }
  final frame = const [0, 1, 2, 1][(t * 7).floor() % 4];
  final pos = at(f.x, f.y);
  if (f.shielded || f.enraged) {
    final r =
        w *
        f.sizeFactor *
        (f.shielded ? .118 : .15) *
        (1 + .04 * math.sin(t * 5));
    final color = f.shielded ? accent : const Color(0xffff7054);
    c.drawCircle(pos, r, Paint()..color = color.withValues(alpha: .16));
    c.drawCircle(
      pos,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: .84),
    );
  }
  c.save();
  c.translate(pos.dx, pos.dy);
  if (f.phase == FightPhase.defeated) c.rotate(-(now - f.phaseAt) * .72);
  _bird(
    c,
    Offset.zero,
    w * f.scale,
    art.bosses[f.spec.kind],
    3,
    frame,
    accent,
    now < f.frozenUntil,
  );
  c.restore();
  for (final chick in f.chicks) {
    _bird(
      c,
      at(chick.x, chick.y),
      w * .112,
      art.chicks,
      5,
      f.spec.kind.style.index,
      accent,
      now < chick.frozenUntil,
    );
  }
  for (final egg in f.eggs) {
    final center = at(egg.x, egg.y),
        diameter = w * (egg.type == EggType.bomb ? .085 : .066);
    final box = Rect.fromCenter(
      center: center,
      width: diameter,
      height: diameter,
    );
    if (art.eggs case final sheet?) {
      drawAtlasCell(c, sheet, 4, egg.type.index, box, ink);
    } else {
      final shell = Rect.fromCenter(
        center: center,
        width: diameter * .62,
        height: diameter * .82,
      );
      final base = switch (egg.type) {
        EggType.bomb => const Color(0xff292d40),
        EggType.bolt => const Color(0xff9364ca),
        _ => Color(egg.type.accent),
      };
      c.drawOval(shell, Paint()..color = base);
      if (egg.type == EggType.bomb) {
        c.drawLine(
          shell.topCenter,
          shell.topRight + Offset(0, -diameter * .08),
          Paint()
            ..color = Colors.amber
            ..strokeWidth = 2,
        );
      } else if (egg.type == EggType.bolt) {
        c.drawPath(
          Path()
            ..moveTo(center.dx + 2, shell.top + 2)
            ..lineTo(center.dx - 3, center.dy)
            ..lineTo(center.dx + 2, center.dy)
            ..lineTo(center.dx - 2, shell.bottom - 2),
          Paint()
            ..color = Colors.amberAccent
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
  }
  final zapAge = now - f.lastZap;
  if (zapAge < .25 && f.zapPath.length > 1) {
    final p = Path()..moveTo(f.zapPath.first.x * w, f.zapPath.first.y * h);
    for (var i = 1; i < f.zapPath.length; i++) {
      final a = f.zapPath[i - 1], b = f.zapPath[i];
      for (var j = 1; j <= 6; j++) {
        p.lineTo(
          (a.x + (b.x - a.x) * j / 6) * w,
          (a.y + (b.y - a.y) * j / 6) * h + (j == 6 ? 0 : (j.isOdd ? 4 : -4)),
        );
      }
    }
    c.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..color = Colors.yellowAccent.withValues(alpha: 1 - zapAge / .25),
    );
  }
  final boomAge = now - f.lastBoom;
  if (boomAge < .35) {
    c.drawCircle(
      at(f.boomX, f.boomY),
      w * BossFight.blastRadius * (.1 + .9 * boomAge / .35),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.amberAccent.withValues(alpha: 1 - boomAge / .35),
    );
  }
}
