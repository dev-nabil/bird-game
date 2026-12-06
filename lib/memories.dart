import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'fight_scene.dart';
import 'flight_scene.dart';
import 'story.dart';

/// What the round portrait beside a memory shows.
enum MemoryFace { eldest, middle, youngest, all, feather, calls, parent, cage }

class Memory {
  const Memory(this.face, this.line);
  final MemoryFace face;
  final String line;
}

/// One memory after each guardian on the way back to the Crown. The 15th
/// guardian opens the nest, so the reunion film follows it instead.
const memories = [
  Memory(
    MemoryFace.eldest,
    '$jhilik প্রথম উড়েছিল এমনই এক ঝোড়ো ভোরে। পড়ে গিয়েও আবার উঠেছিল।',
  ),
  Memory(
    MemoryFace.middle,
    'চাঁদ উঠলে $megla ঘুমোত না। তারা গুনত, আর প্রতিবার ভুল করত।',
  ),
  Memory(
    MemoryFace.youngest,
    'শীতের রাতে $tuku সবসময় মাঝখানে ঢুকে পড়ত। সবচেয়ে উষ্ণ জায়গাটা ওর।',
  ),
  Memory(MemoryFace.all, 'প্রথম মাছটা ধরে তিনজনই বলেছিল, "আমি ধরেছি!"'),
  Memory(
    MemoryFace.feather,
    'বাতাসে ভেসে এল একটা ছোট্ট নীল পালক। $tukuর। ওরা এই পথেই গেছে।',
  ),
  Memory(
    MemoryFace.eldest,
    '$jhilik বলত, বড় হয়ে সে সবার আগে উড়বে, ছোটদের পথ দেখাবে।',
  ),
  Memory(
    MemoryFace.middle,
    'ভয় পেলে $megla গান গাইত। খুব বেসুরো, খুব সুন্দর।',
  ),
  Memory(
    MemoryFace.youngest,
    '$tukuর ডাক আসত সবার শেষে। মাছরাঙা প্রতিবার অপেক্ষা করত।',
  ),
  Memory(
    MemoryFace.calls,
    'মেঘের ফাঁকে খুব ক্ষীণ: দুটো ডাক… একটু থেমে… তৃতীয়টা।',
  ),
  Memory(
    MemoryFace.calls,
    'দূরের চূড়া থেকে তিনটি ডাক শোনা গেল। এবার একটু জোরে।',
  ),
  Memory(
    MemoryFace.parent,
    'ডানা ভারী হয়ে আসে। তবু প্রতিটা ফটক মানে বাসার আরও কাছে।',
  ),
  Memory(MemoryFace.parent, 'ওরা কি এখনও ভোরে ডাকে? নাকি ভাবছে কেউ আসবে না?'),
  Memory(
    MemoryFace.youngest,
    'চূড়ার বাতাসে $tukuর গলা। ও এখনও সবার শেষে ডাকে। আসছি।',
  ),
  Memory(MemoryFace.cage, 'মেঘ সরল। ওই তো সোনালি খাঁচা! আর মাত্র একজন প্রহরী।'),
];

/// The defeated guardian falls for this long when a new memory is shown.
const memoryOutro = 6.8;

/// The victory notice holds this long before the memory appears.
const memoryDelay = 1.2;

Memory? memoryFor(int guardian) => guardian >= 1 && guardian <= memories.length
    ? memories[guardian - 1]
    : null;

/// [progress] is the latest guardian whose card has been shown. Guardians
/// come in order, so every memory up to it has been seen.
bool memorySeen(int guardian, int progress) => guardian <= progress;

int memoriesSeen(int progress) => progress.clamp(0, memories.length);

double _unit(double x) => x.clamp(0.0, 1.0);
double _smooth(double x) {
  final t = _unit(x);
  return t * t * (3 - 2 * t);
}

const _gold = Color(0xffffd591), _ivory = Color(0xfffff7df);

/// A memory shown while the defeated guardian falls away. [time] counts
/// seconds since the card began; it lasts [memoryOutro] − [memoryDelay].
class MemoryCard extends StatelessWidget {
  const MemoryCard({
    super.key,
    required this.art,
    required this.guardian,
    required this.time,
  });
  final FlightArt art;
  final int guardian;
  final double time;

  @override
  Widget build(BuildContext context) {
    final memory = memoryFor(guardian)!;
    final still = MediaQuery.disableAnimationsOf(context);
    final span = memoryOutro - memoryDelay;
    final shown = still
        ? 1.0
        : _smooth(time / .55) * (1 - _smooth((time - (span - .5)) / .45));
    final words = memory.line.split(' ');
    final size = MediaQuery.sizeOf(context);
    return IgnorePointer(
      child: Opacity(
        opacity: shown,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -.52),
                  radius: .95,
                  colors: [Color(0xb3091822), Color(0x40091822)],
                ),
              ),
            ),
            const ColoredBox(color: Color(0x1fffb46b)),
            Align(
              alignment: const Alignment(0, -.52),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.min(360, size.width - 48),
                ),
                child: Semantics(
                  liveRegion: true,
                  label: memory.line,
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.translate(
                          offset: Offset(0, 10 * (1 - shown)),
                          child: MemoryPortrait(
                            art: art,
                            face: memory.face,
                            size: 92,
                            time: still ? 1 : time,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 22, height: 1, color: _gold),
                            const SizedBox(width: 9),
                            Flexible(
                              child: Text(
                                'পথের স্মৃতি  ·  ${banglaDigits(guardian)}/${banglaDigits(memories.length)}',
                                style: const TextStyle(
                                  color: _gold,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  letterSpacing: .3,
                                ),
                              ),
                            ),
                            const SizedBox(width: 9),
                            Container(width: 22, height: 1, color: _gold),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text.rich(
                          TextSpan(
                            children: [
                              for (var i = 0; i < words.length; i++)
                                TextSpan(
                                  text: wordWithBreak(words, i),
                                  style: TextStyle(
                                    color: _ivory.withValues(
                                      alpha: still
                                          ? 1
                                          : _smooth(
                                              (time - .35 - i * .11) / .4,
                                            ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: 'Hind',
                            fontSize: 19,
                            height: 1.5,
                            shadows: [
                              Shadow(color: Color(0xcc000000), blurRadius: 10),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The round portrait of a memory: a chick, the family, a feather, the
/// calls, the parent or the cage.
class MemoryPortrait extends StatelessWidget {
  const MemoryPortrait({
    super.key,
    required this.art,
    required this.face,
    this.size = 92,
    this.time = 1,
  });
  final FlightArt art;
  final MemoryFace face;
  final double size, time;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [Color(0xff2c5566), Color(0xff0d2733)],
        ),
        border: Border.all(color: _gold.withValues(alpha: .85), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xffffc46b).withValues(alpha: .35),
            blurRadius: size * .3,
          ),
        ],
      ),
      child: ClipOval(
        child: CustomPaint(painter: _PortraitPainter(art, face, time)),
      ),
    ),
  );
}

class _PortraitPainter extends CustomPainter {
  _PortraitPainter(this.art, this.face, this.time);
  final FlightArt art;
  final MemoryFace face;
  final double time;
  final _paint = Paint()..filterQuality = FilterQuality.medium;

  void _chick(Canvas c, int index, Offset at, double width) => drawAtlasCell(
    c,
    art.family,
    3,
    index,
    Rect.fromCenter(center: at, width: width, height: width),
    _paint,
  );

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, center = s.center(Offset.zero);
    c.drawCircle(
      center,
      w * .5,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xffffd38a).withValues(alpha: .42),
            const Color(0x00ffd38a),
          ],
        ).createShader(Offset.zero & s),
    );
    switch (face) {
      case MemoryFace.eldest:
      case MemoryFace.middle:
      case MemoryFace.youngest:
        _chick(c, face.index, center.translate(0, w * .04), w * .98);
      case MemoryFace.all:
        _chick(c, 1, center.translate(w * .2, w * .06), w * .62);
        _chick(c, 0, center.translate(-w * .18, -w * .02), w * .62);
        _chick(c, 2, center.translate(w * .02, w * .16), w * .56);
      case MemoryFace.feather:
        c.save();
        c.translate(center.dx, center.dy);
        c.rotate(.55 + math.sin(time * 2) * .12);
        drawFeather(
          c,
          w * .26,
          fill: const Color(0xff4fb4e6),
          edge: const Color(0xff123a5c),
          quill: const Color(0xffffe0b0),
        );
        c.restore();
      case MemoryFace.calls:
        final pen = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = w * .035;
        // Two calls together, a gap, then the late one.
        for (final (x, i) in [(-.26, 0), (-.1, 1), (.24, 2)]) {
          final at = center.translate(w * x, 0);
          final age = (time - .3 - [0, .3, .9][i]) % 2.4;
          for (var k = 0; k < 2; k++) {
            final u = _unit((age - k * .15) / 1.1);
            pen.color = _gold.withValues(alpha: (1 - u) * .9);
            c.drawCircle(at, w * (.04 + .14 * u), pen);
          }
          c.drawCircle(at, w * .045, Paint()..color = _gold);
        }
      case MemoryFace.parent:
        drawAtlasCell(
          c,
          art.bird,
          3,
          1,
          Rect.fromCenter(
            center: center.translate(-w * .04, 0),
            width: w * 1.05,
            height: w * 1.05,
          ),
          _paint,
        );
      case MemoryFace.cage:
        final nest = Rect.fromCenter(
          center: center.translate(0, w * .14),
          width: w * .86,
          height: w * .86 * 2 / 3,
        );
        c.drawImageRect(
          art.nest,
          Rect.fromLTWH(
            0,
            0,
            art.nest.width.toDouble(),
            art.nest.height.toDouble(),
          ),
          nest,
          _paint,
        );
        final bars = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = _gold;
        final base = Offset(nest.center.dx, nest.top + nest.height * .56);
        for (final bend in [-1.0, -.5, 0.0, .5, 1.0]) {
          final x = base.dx + bend * nest.width * .44;
          c.drawPath(
            Path()
              ..moveTo(x, base.dy)
              ..quadraticBezierTo(
                base.dx + bend * nest.width * .46,
                base.dy - w * .42,
                base.dx,
                base.dy - w * .5,
              ),
            bars,
          );
        }
    }
  }

  @override
  bool shouldRepaint(_PortraitPainter old) =>
      old.art != art || old.face != face || old.time != time;
}

/// The memories collected so far, for the story book on the title screen.
Future<void> showMemoryAlbum(
  BuildContext context,
  FlightArt art,
  int progress,
) {
  final seen = [for (var n = 1; n <= memoriesSeen(progress); n++) n];
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xff092e3b),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * .75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
              child: Text(
                'পথের স্মৃতি  ·  ${banglaDigits(seen.length)}/${banglaDigits(memories.length)}',
                style: const TextStyle(
                  fontFamily: 'Hind',
                  fontWeight: FontWeight.w600,
                  fontSize: 20,
                  color: _ivory,
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 14),
                children: [
                  for (final n in seen)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 4,
                      ),
                      leading: MemoryPortrait(
                        art: art,
                        face: memories[n - 1].face,
                        size: 48,
                      ),
                      title: Text(
                        memories[n - 1].line,
                        style: const TextStyle(
                          fontFamily: 'Hind',
                          fontSize: 15.5,
                          height: 1.4,
                          color: _ivory,
                        ),
                      ),
                      subtitle: Text(
                        'স্মৃতি ${banglaDigits(n)}',
                        style: const TextStyle(color: _gold, fontSize: 12.5),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
