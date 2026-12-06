import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'boss.dart';
import 'courses.dart';
import 'fight_scene.dart';
import 'flight_scene.dart';
import 'story.dart';

const _ink = Color(0xff091822),
    _paper = Color(0xfffff4dd),
    _gold = Color(0xffffd591);

double _unit(double x) => x.clamp(0.0, 1.0);
double _smooth(double x) {
  final t = _unit(x);
  return t * t * (3 - 2 * t);
}

double _mix(double a, double b, double u) => a + (b - a) * u;
double _between(double t, double a, double b) => _unit((t - a) / (b - a));
double _hash(double x) {
  final v = math.sin(x * 12.9898) * 43758.5453;
  return v - v.floorToDouble();
}

/// Onsets of the three chirps inside `nest_call.wav`: two close together,
/// a pause, then the youngest. Rings drawn at these times match the sound.
const _chirps = [.1, .4, 1.0];

/// The same chirps in `parent_calls.wav`, which plays the call slower.
const _parentChirps = [.13, .51, 1.28];

/// Reunion timing (seconds into the film).
const _tukuPeek = 7.6, _tukuCall = 8.65, _tukuLeaves = 8.9, _tukuFlight = 1.5;
const homewardCut = 11.2;

/// Times at which each scene cuts through ink.
const _dawnCut = 7.8;

class StoryPainter extends CustomPainter {
  StoryPainter(
    this.art,
    this.film,
    this.clock,
    this.length, {
    this.still = false,
  }) : super(repaint: clock);
  final FlightArt art;
  final StoryFilm film;
  final Animation<double> clock;
  final double length;
  final bool still;
  final _paint = Paint()..filterQuality = FilterQuality.medium;
  final _labels = <int, TextPainter>{};
  void disposeLabels() {
    for (final label in _labels.values) {
      label.dispose();
    }
    _labels.clear();
  }

  Rect _cover(ui.Image img, Size s, {double zoom = 1, double align = .5}) {
    final scale = math.max(s.width / img.width, s.height / img.height) * zoom;
    final w = img.width * scale, h = img.height * scale;
    return Rect.fromLTWH((s.width - w) * align, (s.height - h) * .46, w, h);
  }

  void _image(Canvas c, ui.Image img, Rect dest, [ColorFilter? grade]) =>
      c.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        dest,
        grade == null
            ? _paint
            : (Paint()
                ..filterQuality = FilterQuality.medium
                ..colorFilter = grade),
      );

  void _sprite(
    Canvas c,
    ui.Image sheet,
    int frame,
    Offset pos,
    double width, {
    double angle = 0,
    bool mirror = false,
  }) {
    c.save();
    c.translate(pos.dx, pos.dy);
    c.rotate(angle);
    if (mirror) c.scale(-1, 1);
    drawAtlasCell(
      c,
      sheet,
      3,
      frame,
      Rect.fromCenter(center: Offset.zero, width: width, height: width),
      _paint,
    );
    c.restore();
  }

  int _flap(double t, double speed) => [0, 1, 2, 1][(t * speed).floor() % 4];

  // ── Atmosphere ────────────────────────────────────────────────────────

  /// A colour grade applied inside the image shader: [saturation] (1 = full
  /// colour), a multiply toward [tint] by [tintAmount], then a lift toward
  /// [glow] by [glowAmount]. Blend modes that read the screen back (soft
  /// light, multiply, screen) cost a full-screen copy per draw on Impeller,
  /// so the films never use them.
  static ColorFilter? _grade({
    double saturation = 1,
    Color tint = const Color(0xffffffff),
    double tintAmount = 0,
    Color glow = const Color(0xffffffff),
    double glowAmount = 0,
  }) {
    if (saturation > .995 && tintAmount <= 0 && glowAmount <= 0) return null;
    const lr = .2126, lg = .7152, lb = .0722;
    final k = 1 - saturation;
    final channels = [
      (tint.r, glow.r, [k * lr + saturation, k * lg, k * lb]),
      (tint.g, glow.g, [k * lr, k * lg + saturation, k * lb]),
      (tint.b, glow.b, [k * lr, k * lg, k * lb + saturation]),
    ];
    return ColorFilter.matrix([
      for (final (mul, lift, row) in channels) ...[
        for (final v in row) v * (1 - tintAmount + tintAmount * mul),
        0,
        255 * glowAmount * lift,
      ],
      0,
      0,
      0,
      1,
      0,
    ]);
  }

  static final _morning = _grade(
    tint: const Color(0xffffdcae),
    tintAmount: .5,
    glow: const Color(0xffffb050),
    glowAmount: .045,
  );

  void _rays(Canvas c, Size s, Offset sun, double t, double strength) {
    if (strength <= 0) return;
    final reach = s.longestSide * 1.35;
    for (var k = 0; k < 5; k++) {
      final a =
          1.98 + k * .19 + (still ? 0 : math.sin(t * .23 + k * 1.7) * .03);
      final spread = .032 + .02 * (k % 2);
      final path = Path()
        ..moveTo(sun.dx, sun.dy)
        ..lineTo(
          sun.dx + math.cos(a - spread) * reach,
          sun.dy + math.sin(a - spread) * reach,
        )
        ..lineTo(
          sun.dx + math.cos(a + spread) * reach,
          sun.dy + math.sin(a + spread) * reach,
        )
        ..close();
      c.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.radial(sun, reach, [
            const Color(0xffffe2a6)
                .withValues(alpha: strength * (.17 + .06 * (k % 3))),
            const Color(0x00ffe2a6),
          ]),
      );
    }
    c.drawCircle(
      sun,
      s.width * .32,
      Paint()
        ..shader = ui.Gradient.radial(sun, s.width * .32, [
          const Color(0xfffff0c4).withValues(alpha: .42 * strength),
          const Color(0x00fff0c4),
        ]),
    );
  }

  /// Slow drifting specks of light.
  void _motes(
    Canvas c,
    Size s,
    double t,
    double strength, {
    int count = 26,
    Color color = const Color(0xffffe7a8),
    double rise = .018,
  }) {
    if (strength <= 0) return;
    final soft = Paint(), core = Paint();
    for (var i = 0; i < count; i++) {
      final speed = .4 + _hash(i * 5.3);
      final x =
          (_hash(i * 1.7) + (still ? 0 : math.sin(t * .3 * speed + i) * .02)) *
          s.width;
      final y =
          ((_hash(i * 3.1 + .5) - (still ? 0 : t * rise * speed)) % 1) *
          s.height;
      final twinkle = still
          ? .8
          : .5 + .5 * math.sin(t * (1.3 + speed) + i * 2.1);
      final r = 1 + 1.7 * _hash(i * 7.7);
      soft.color = color.withValues(alpha: strength * .13 * twinkle);
      core.color = color.withValues(alpha: strength * .75 * twinkle);
      c.drawCircle(Offset(x, y), r * 3.2, soft);
      c.drawCircle(Offset(x, y), r * .9, core);
    }
  }

  void _bloom(Canvas c, Offset at, double radius, double strength) {
    if (strength <= 0) return;
    c.drawCircle(
      at,
      radius,
      Paint()
        ..shader = ui.Gradient.radial(
          at,
          radius,
          [
            const Color(0xffffe3a3).withValues(alpha: _unit(.55 * strength)),
            const Color(0xffffb46b).withValues(alpha: _unit(.18 * strength)),
            const Color(0x00ffb46b),
          ],
          const [0, .45, 1],
        ),
    );
  }

  /// A call: three arcs that leave the beak and fade, like sound in air.
  void _call(
    Canvas c,
    Offset beak,
    double age,
    double unit, {
    double facing = math.pi,
    double alpha = 1,
  }) {
    if (age < 0 || age > 1.4) return;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var k = 0; k < 3; k++) {
      final u = (age - k * .13) / 1.05;
      if (u < 0 || u > 1) continue;
      final radius = unit * (.3 + 1.5 * u);
      final arc = Rect.fromCircle(center: beak, radius: radius);
      final fade = alpha * (1 - u);
      // A dark halo keeps the ring readable against bright sky.
      pen
        ..strokeWidth = unit * .26 * (1 - u * .4)
        ..color = _ink.withValues(alpha: .28 * fade);
      c.drawArc(arc, facing - .58, 1.16, false, pen);
      pen
        ..strokeWidth = unit * .12 * (1 - u * .4)
        ..color = const Color(0xfffff1c9).withValues(alpha: fade);
      c.drawArc(arc, facing - .58, 1.16, false, pen);
    }
  }

  /// Beak of a family sprite drawn at [at] with [width]; sprites face left.
  Offset _chickBeak(Offset at, double width, {bool mirror = false}) =>
      at + Offset((mirror ? 1 : -1) * width * .38, -width * .15);

  Offset _parentBeak(Offset at, double width, {bool mirror = false}) =>
      at + Offset((mirror ? -1 : 1) * width * .43, -width * .02);

  void _blueFeather(Canvas c, Offset at, double unit, double angle) {
    c.save();
    c.translate(at.dx, at.dy);
    c.rotate(angle);
    drawFeather(
      c,
      unit,
      fill: const Color(0xff4fb4e6),
      edge: const Color(0xff123a5c),
      quill: const Color(0xffffe0b0),
    );
    c.restore();
  }

  // ── Prologue: the valley home ─────────────────────────────────────────

  Rect _valley(
    Canvas c,
    Size s,
    double zoom,
    double align, [
    ColorFilter? grade,
  ]) {
    final world = _cover(art.valley, s, zoom: zoom, align: align);
    _image(c, art.valley, world, grade);
    return world;
  }

  Offset _sun(Rect world) =>
      world.topLeft + Offset(world.width * .85, world.height * .32);

  void _dawn(Canvas c, Size s, double t) {
    final w = s.width, h = s.height;
    final world = _valley(
      c,
      s,
      _mix(1.12, 1.04, _smooth(t / _dawnCut)),
      .88,
      _morning,
    );
    _rays(c, s, _sun(world), t, .9);
    final parent = Offset(
      w * .27,
      h * .45 + (still ? 0 : math.sin(t * 2.1) * h * .008),
    );
    _sprite(c, art.bird, _flap(t, 4), parent, w * .25);
    const spots = [(.60, .405), (.75, .455), (.875, .41)];
    for (var i = 0; i < 3; i++) {
      final onsets = [
        for (final cue in [3.8, 6.2]) cue + _chirps[i],
      ];
      var hop = 0.0;
      for (final onset in onsets) {
        hop = math.max(hop, math.sin(math.pi * _unit((t - onset + .05) / .3)));
      }
      final at = Offset(
        w * spots[i].$1,
        h * spots[i].$2 -
            hop * h * .014 +
            (still ? 0 : math.sin(t * (2.4 + i * .4) + i * 1.3) * h * .007),
      );
      final size = w * .2;
      _sprite(c, art.family, i, at, size, angle: still ? 0 : -.05 * hop);
      for (final onset in onsets) {
        _call(c, _chickBeak(at, size), t - onset, w * .06);
      }
    }
    _motes(c, s, t, .9);
  }

  void _silence(Canvas c, Size s, double t) {
    final w = s.width, h = s.height;
    final u = _between(t, _dawnCut, prologue);
    final grey = _smooth(u * 1.6);
    final world = _valley(
      c,
      s,
      _mix(1.04, 1.0, u),
      _mix(.88, .80, u),
      _grade(
        saturation: 1 - .68 * grey,
        tint: const Color(0xff7f98cc),
        tintAmount: .55 * grey,
      ),
    );
    _rays(c, s, _sun(world), t, .25 * (1 - grey));
    // The parent searches the empty sky, then turns at a faraway call.
    final turn = t > 10.35;
    final parent = Offset(
      w * .33,
      h * .46 + (still ? 0 : math.sin(t * 1.4) * h * .006),
    );
    _sprite(
      c,
      art.bird,
      _flap(t, 2.6),
      parent,
      w * .25,
      mirror: !turn,
      angle: turn ? -.06 : .05,
    );
    final fall = _between(t, _dawnCut + .2, prologue - .2);
    final sway = still ? .4 : math.sin(t * 2.3);
    _blueFeather(
      c,
      Offset(w * (.66 + sway * .05), h * _mix(.27, .58, fall)),
      w * .036,
      .5 + sway * .65,
    );
    for (var i = 0; i < 3; i++) {
      _call(
        c,
        Offset(w * 1.03, h * .37),
        t - 10.1 - _chirps[i],
        w * .09,
        alpha: .45,
      );
    }
    _motes(c, s, t, .35, color: const Color(0xffcfe3ff), rise: .006);
  }

  // ── The Crown ─────────────────────────────────────────────────────────

  void _cage(Canvas c, Rect nest, double open, double t) {
    if (open >= 1) return;
    final base = Offset(nest.center.dx, nest.top + nest.height * .56);
    final radius = nest.width * .48, high = nest.height * .94;
    final color = Color.lerp(const Color(0xff9ae7f1), _gold, open)!;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final bend in [-1.0, -.50, 0.0, .50, 1.0]) {
      final spread = bend * radius;
      final start = Offset(base.dx + spread, base.dy);
      final tip = Offset(base.dx + open * spread, base.dy - high * (1 - open));
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(
          base.dx + spread * 1.04,
          base.dy - high * (1 - open) * .86,
          tip.dx,
          tip.dy,
        );
      c.drawPath(
        path,
        pen
          ..color = color.withValues(alpha: (1 - open) * .13)
          ..strokeWidth = 5,
      );
      c.drawPath(
        path,
        pen
          ..color = color.withValues(alpha: (1 - open) * .84)
          ..strokeWidth = 1.25,
      );
    }
    final star = Offset(base.dx, base.dy - high * (1 - open));
    c.drawCircle(
      star,
      2.6 + math.sin(t * 3) * .5,
      Paint()..color = _gold.withValues(alpha: 1 - open),
    );
  }

  void _crown(Canvas c, Size s, double t, bool reunion) {
    final dawn = reunion ? _smooth((t - 2.35) / 1.8) : 0.0;
    // Every image of the scene shares _paint, so the grade lives there.
    _paint.colorFilter = reunion
        ? _grade(
            tint: const Color(0xffffd2a0),
            tintAmount: .42 * dawn,
            glow: const Color(0xffff9e4a),
            glowAmount: .04 * dawn,
          )
        : _grade(saturation: 1 - .38 * _smooth((t - 8.5) / 1.4));
    _crownScene(c, s, t, reunion);
    _paint.colorFilter = null;
    if (reunion) {
      _motes(c, s, t, .8 * dawn);
    } else {
      _motes(
        c,
        s,
        t,
        .5 * (1 - _smooth((t - 3.5) / 2)),
        color: const Color(0xffe7dcff),
        rise: .008,
      );
    }
  }

  void _crownScene(Canvas c, Size s, double t, bool reunion) {
    final w = s.width, h = s.height;
    final zoom = reunion
        ? _mix(1.44, 1.12, _smooth(t / 6)) + .08 * _smooth((t - 7) / 3)
        : _mix(1.52, 1.01, _smooth((t - 1) / 6));
    final world = _cover(art.crown, s, zoom: zoom, align: .94);
    final blow = reunion ? 0.0 : _between(t, 8.1, 9.55);
    c.save();
    if (!still && blow > 0 && blow < 1) {
      c.translate(
        w * .010 * math.sin(blow * 33) * (1 - blow),
        h * .004 * math.sin(blow * 40) * (1 - blow),
      );
    }
    _image(c, art.crown, world);
    final perch = Offset(
      world.left + world.width * .795,
      world.top + world.height * .460,
    );
    final nestWidth = world.width * .335;
    final nest = Rect.fromLTWH(
      perch.dx - nestWidth / 2,
      perch.dy - nestWidth * 2 / 3,
      nestWidth,
      nestWidth * 2 / 3,
    );
    final open = reunion ? _smooth((t - 2.35) / 1.65) : 0.0;
    final bob = still ? 0 : math.sin(t * 2.2) * .008 * h;
    final approach = _smooth(t / 3.4);
    final hero = reunion
        ? Offset(
            _mix(w * .10, nest.left - w * .06, _smooth(t / 2.4)),
            _mix(h * .54, perch.dy - nest.height * .74, _smooth(t / 2.4)) + bob,
          )
        : Offset(
            _mix(-w * .07, w * .28, approach) - w * .53 * _smooth(blow),
            _mix(h * .54, perch.dy - nest.height * .44, approach) +
                bob -
                h * .10 * math.sin(blow * math.pi),
          );
    if (!reunion) {
      final enter = _smooth((t - 3.5) / 2.7);
      if (enter > 0) {
        final bounds = Offset.zero & s;
        c.drawRect(
          bounds,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                const Color(0xff17213c).withValues(alpha: .51 * enter),
                const Color(0xff211c40).withValues(alpha: .20 * enter),
                Colors.transparent,
              ],
              stops: const [0, .57, 1],
            ).createShader(bounds),
        );
      }
      const guards = [BossKind.emberHornbill, BossKind.starPeacock];
      for (var i = 0; i < guards.length; i++) {
        final sheet = art.fightArt.bosses[guards[i]];
        if (sheet == null) continue;
        final near = i == 1;
        final pos = Offset(
          w * (near ? .67 : .38) + w * (1 - enter) * (near ? 1.05 : .87),
          h * (near ? .275 : .175) + math.sin(t * 1.7 + i) * h * .009,
        );
        final frame = t < 7.25
            ? _flap(t + i, 3)
            : t < 8.1
            ? 0
            : t < 8.56
            ? 2
            : _flap(t, 3);
        _sprite(
          c,
          sheet,
          frame,
          pos,
          w * (near ? .91 : .55),
          angle: near ? -.03 : .05,
        );
      }
    } else {
      _bloom(
        c,
        nest.center,
        nest.width * 1.3,
        .7 * _smooth((t - 2.3) / 1.2) * (1 - _smooth((t - 4.6) / 2)),
      );
    }
    _image(c, art.nest, nest);
    final calls = <(Offset, double)>[];
    for (var i = 0; i < 3; i++) {
      final leaves = [3.9, 4.4, _tukuLeaves][i];
      final release = reunion
          ? _smooth((t - leaves) / (i == 2 ? _tukuFlight : 1.9))
          : 0.0;
      final peek = reunion && i == 2
          ? _smooth((t - _tukuPeek) / .8) * (1 - release)
          : 0.0;
      final start = Offset(
        nest.center.dx + (i - 1) * nest.width * .227,
        nest.top +
            nest.height * (i == 1 ? .275 : .36) -
            peek * nest.height * .12,
      );
      final join =
          hero + Offset(w * [-.16, -.28, -.07][i], h * [-.027, .012, .048][i]);
      final at =
          Offset.lerp(start, join, release)! +
          Offset(
            (still || peek == 0) ? 0 : math.sin(t * 19) * peek * 1.2,
            (still ? 0 : math.sin(t * (3 + i) + i) * 2.3) -
                h * .055 * math.sin(release * math.pi),
          );
      final size = _mix(nest.width * .31, w * .117, release);
      final mirror = release > .76;
      _sprite(c, art.family, i, at, size, mirror: mirror);
      final onset = reunion ? [4.0, 4.3, _tukuCall][i] : 1.0 + _chirps[i];
      calls.add((_chickBeak(at, size, mirror: mirror), t - onset));
    }
    // The front rim occludes the chicks' feet while they are inside the cradle.
    final crop = Rect.fromLTRB(
      0,
      art.nest.height * .56,
      art.nest.width.toDouble(),
      art.nest.height.toDouble(),
    );
    c.drawImageRect(
      art.nest,
      crop,
      Rect.fromLTRB(
        nest.left,
        nest.top + nest.height * .56,
        nest.right,
        nest.bottom,
      ),
      _paint,
    );
    _cage(c, nest, open, t);
    for (final (beak, age) in calls) {
      _call(c, beak, age, w * .05);
    }
    if (reunion) {
      // Tuku reaches the parent last; the light gathers around them.
      final arrive = _smooth((t - (_tukuLeaves + _tukuFlight * .75)) / .5);
      _bloom(
        c,
        hero,
        w * .55,
        1.5 * arrive * (1 - .4 * _smooth((t - 10.9) / .4)),
      );
    }
    final heroWidth = w * (reunion ? .24 : .207);
    _sprite(
      c,
      art.bird,
      _flap(t, 5),
      hero,
      heroWidth,
      angle: reunion ? -.05 : -blow * 1.6,
    );
    if (blow > 0 && blow < 1 && !still) {
      for (var i = 0; i < 5; i++) {
        final u = _unit(blow * 1.45 - i * .085);
        final x = w * (.76 - u * 1.48), y = h * (.38 + i * .022);
        final path = Path()
          ..moveTo(x + w * .38, y - h * .085)
          ..quadraticBezierTo(x, y - h * .025, x - w * .26, y + h * .06);
        c.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = w * (.004 + (i % 2) * .005)
            ..color = _paper.withValues(alpha: .63 * math.sin(u * math.pi)),
        );
      }
    }
    if (!reunion && !still) {
      // Loose feathers torn away by the gust.
      for (var i = 0; i < 3; i++) {
        final u = _unit((t - 8.25 - i * .16) / 1.8);
        if (u <= 0 || u >= 1) continue;
        _blueFeather(
          c,
          Offset(
            w * (.42 - u * .7 + i * .06),
            h * (.30 + i * .045 + u * .12) + math.sin(u * 9 + i) * h * .01,
          ),
          w * .026,
          t * 4 + i,
        );
      }
    }
    c.restore();
  }

  // ── The way back ──────────────────────────────────────────────────────

  void _route(Canvas c, Size s, double t) {
    final w = s.width, h = s.height;
    final u = 1 - _between(t, routeStart, routeEnd);
    final camera = still
        ? (Course.at(storyLevel(t)).level - 1) / (Course.crown.level - 1)
        : u;
    final world = _cover(art.route, s, align: camera);
    _image(c, art.route, world);
    Offset point(double p) => Offset(
      world.left + _mix(w * .23, world.width - w * .30, p),
      h *
          (.43 +
              .082 * math.sin(p * 5 * math.pi) +
              .022 * math.sin(p * 12 * math.pi)),
    );
    final path = Path();
    for (final landmark in [Course.twins, Course.pistons, Course.orbit]) {
      final at = point((landmark.level - 1) / (Course.crown.level - 1));
      if (at.dx < -w * .12 || at.dx > w * 1.12) continue;
      final center = at.translate(0, -h * .09);
      final r = w * .059, motion = still ? 0.0 : t;
      final glow = Color(landmark.accent);
      final pen = Paint()
        ..color = glow
        ..strokeWidth = 1.6;
      if (landmark == Course.orbit) {
        final ellipse = Rect.fromCenter(
          center: center,
          width: r * 2.8,
          height: r * 1.5,
        );
        c.drawOval(ellipse, pen..style = PaintingStyle.stroke);
        final star =
            center +
            Offset(
              r * 1.4 * math.cos(motion * 2),
              r * .75 * math.sin(motion * 2),
            );
        c.drawCircle(star, r * .31, pen..style = PaintingStyle.fill);
        c.drawCircle(star, r * .13, Paint()..color = _paper);
      } else {
        final halfGap =
            r *
            (landmark == Course.pistons
                ? .55 + .30 * math.sin(motion * 4)
                : .77);
        for (final sign in [-1, 1]) {
          c.save();
          c.translate(center.dx, center.dy + sign * halfGap);
          c.scale(1, sign.toDouble());
          final bounds = Rect.fromLTWH(-r * .52, 0, r * 1.04, r * 1.40);
          c.drawImageRect(
            art.column,
            Rect.fromLTWH(
              0,
              0,
              art.column.width.toDouble(),
              art.column.width * 1.35,
            ),
            bounds,
            _paint,
          );
          c.drawLine(Offset(-r * .36, 1), Offset(r * .36, 1), pen);
          c.restore();
        }
        if (landmark == Course.twins) {
          c.drawPath(
            Path()
              ..moveTo(center.dx - r * .75, center.dy)
              ..lineTo(center.dx, center.dy - r * .20)
              ..lineTo(center.dx + r * .75, center.dy)
              ..lineTo(center.dx, center.dy + r * .20)
              ..close(),
            pen,
          );
        }
      }
    }
    for (var i = 0; i <= 180; i++) {
      final at = point(i / 180);
      if (i == 0) {
        path.moveTo(at.dx, at.dy);
      } else {
        path.lineTo(at.dx, at.dy);
      }
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..color = const Color(0x99112539);
    c.drawPath(path, pen);
    c.drawPath(
      path,
      pen
        ..strokeWidth = 1.5
        ..color = const Color(0xfff8d88a),
    );
    for (var n = 1; n <= Course.crown.level; n++) {
      final at = point((n - 1) / (Course.crown.level - 1));
      if (at.dx < -24 || at.dx > w + 24) continue;
      final major = n == 1 || n % 5 == 0;
      c.drawCircle(at, major ? 5 : 2, Paint()..color = _ink);
      c.drawCircle(at, major ? 3.3 : 1.2, Paint()..color = _gold);
      if (major) {
        final label = _labels.putIfAbsent(
          n,
          () => TextPainter(
            text: TextSpan(
              text: banglaDigits(n),
              style: const TextStyle(
                fontFamily: 'Hind',
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: _paper,
                shadows: [
                  Shadow(color: Colors.black, blurRadius: 4),
                  Shadow(color: Colors.black, blurRadius: 2),
                ],
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(),
        );
        label.paint(c, Offset(at.dx - label.width / 2, at.dy + 6));
      }
    }
    final pos = point(still ? camera : u);
    final flight = _between(t, routeStart, routeEnd);
    final bank = still
        ? -.13
        : -.18 -
              math.sin(flight * math.pi * 4) * .16 -
              1.6 * (1 - _smooth(flight * 8));
    _sprite(
      c,
      art.bird,
      _flap(t, 6),
      pos - Offset(0, h * .022),
      w * .23,
      angle: bank,
    );
  }

  // ── Evening in the valley: the vow ───────────────────────────────────

  void _evening(Canvas c, Size s, double t) {
    final w = s.width, h = s.height;
    final local = t - routeEnd;
    final u = _smooth(local / 3.3);
    final dusk = _smooth(local / 2.2);
    _valley(
      c,
      s,
      1.04 + .04 * _smooth(local / 7.4),
      .62,
      _grade(
        tint: const Color(0xffff9070),
        tintAmount: .66 * dusk,
        glow: const Color(0xffff6a3d),
        glowAmount: .05 * dusk,
      ),
    );
    final bounds = Offset.zero & s;
    c.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xff2b1d4f).withValues(alpha: .42),
            const Color(0x002b1d4f),
            const Color(0xff1a1431).withValues(alpha: .35),
          ],
          stops: const [0, .45, 1],
        ).createShader(bounds),
    );
    // Far beyond the clouds, the Crown still glints.
    final far = Offset(w * .86, h * .36);
    final glint = _smooth((local - 1.2) / 1.4);
    if (glint > 0) {
      final pulse = still ? 1.0 : 1 + .22 * math.sin(t * 3.1);
      _bloom(c, far, w * .12, .55 * glint);
      final r = w * .022 * pulse;
      final star = Path()
        ..moveTo(far.dx, far.dy - r * 2)
        ..quadraticBezierTo(far.dx, far.dy, far.dx + r * 2, far.dy)
        ..quadraticBezierTo(far.dx, far.dy, far.dx, far.dy + r * 2)
        ..quadraticBezierTo(far.dx, far.dy, far.dx - r * 2, far.dy)
        ..quadraticBezierTo(far.dx, far.dy, far.dx, far.dy - r * 2)
        ..close();
      c.drawPath(star, Paint()..color = _gold.withValues(alpha: glint));
    }
    final at = Offset(
      w * _mix(.70, .30, u),
      h * _mix(.32, .50, u) + (still ? 0 : math.sin(t * 1.9) * h * .007 * u),
    );
    final width = w * _mix(.22, .2, u);
    _sprite(
      c,
      art.bird,
      _flap(t, local < 3.3 ? 5 : 3.2),
      at,
      width,
      angle: _mix(-.55, -.08, u),
    );
    final toward = math.atan2(far.dy - at.dy, far.dx - at.dx);
    for (var i = 0; i < 3; i++) {
      _call(
        c,
        _parentBeak(at, width),
        t - (prologue + 28.6) - _parentChirps[i],
        w * .1,
        facing: toward,
      );
    }
    _motes(c, s, t, .7, color: const Color(0xffffc98a));
  }

  // ── Reunion: home together ────────────────────────────────────────────

  void _homeward(Canvas c, Size s, double t) {
    final u = _smooth((t - homewardCut) / 3.9), w = s.width, h = s.height;
    final world = _valley(c, s, 1.05, .70 + .14 * u, _morning);
    _rays(c, s, _sun(world), t, .85);
    final lead = Offset(
      w * _mix(.43, .62, u),
      h * (.44 - .028 * math.sin(u * math.pi)),
    );
    _sprite(c, art.bird, _flap(t, 5), lead, w * .31, angle: -.09);
    for (var i = 0; i < 3; i++) {
      final approach = _smooth((t - homewardCut - i * .27) / 2.4);
      final at =
          lead +
          Offset(
            w * [-.17, -.31, -.22][i] - w * (1 - approach) * .20,
            h * [-.055, .012, .085][i] +
                (still ? 0 : math.sin(t * 3 + i) * h * .009),
          );
      _sprite(c, art.family, i, at, w * .157, mirror: true, angle: -.07);
    }
    _motes(c, s, t, 1, count: 34);
  }

  @override
  void paint(Canvas c, Size s) {
    if (s.isEmpty) return;
    final t = clock.value * length;
    c.save();
    c.clipRect(Offset.zero & s);
    if (film == StoryFilm.reunion) {
      if (t >= homewardCut) {
        _homeward(c, s, still ? 14.5 : t);
      } else {
        _crown(
          c,
          s,
          still
              ? (t < 3.8
                    ? 2.0
                    : t < 7.0
                    ? 5.6
                    : 9.9)
              : t,
          true,
        );
      }
    } else if (t < _dawnCut) {
      _dawn(c, s, still ? 4.6 : t);
    } else if (t < prologue) {
      _silence(c, s, still ? 10.6 : t);
    } else if (t < routeStart) {
      final local = t - prologue;
      _crown(
        c,
        s,
        still
            ? (local < 4.4
                  ? 3.0
                  : local < 8
                  ? 7.7
                  : 8.7)
            : local,
        false,
      );
    } else if (t < routeEnd) {
      _route(c, s, t);
    } else {
      _evening(
        c,
        s,
        still ? (t < prologue + 28.4 ? routeEnd + 3.4 : prologue + 30.4) : t,
      );
    }
    if (!still) {
      double dip(double at, double width) => 1 - _unit((t - at).abs() / width);
      final fade = film == StoryFilm.opening
          ? [
              1 - _unit(t / 1.2),
              .45 * (1 - _smooth((t - 2.0) / .8)),
              dip(_dawnCut, .32),
              dip(prologue, .42),
              dip(routeStart, .26),
              dip(routeEnd, .3),
              _smooth((t - (length - .8)) / .8),
            ].reduce(math.max)
          : math.max(1 - _unit(t / .35), dip(homewardCut, .3));
      if (fade > 0) {
        c.drawColor(_ink.withValues(alpha: _unit(fade)), BlendMode.srcOver);
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(StoryPainter old) =>
      old.art != art ||
      old.film != film ||
      old.clock != clock ||
      old.still != still ||
      old.length != length;
}
