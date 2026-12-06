import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'courses.dart';
import 'bird_book.dart';
import 'boss.dart';
import 'fight_scene.dart';

import 'dart:ui' as ui show Image;

import 'flight.dart';
import 'flight_scene.dart';
import 'memories.dart';
import 'render/spike.dart';
import 'story.dart';

const gameChannel = MethodChannel('skyglide/game');
const tiltChannel = EventChannel('skyglide/tilt');
const navy = Color(0xff123b49),
    deep = Color(0xff092e3b),
    ivory = Color(0xfffff7df),
    gold = Color(0xffffcd68);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  if (const bool.fromEnvironment('SKYGLIDE_SPIKE')) {
    runApp(const SpikeApp());
    return;
  }
  final saved =
      await gameChannel.invokeMapMethod<String, dynamic>('read') ?? {};
  final art = await FlightArt.load();
  runApp(
    MaterialApp(
      title: 'Skyglide',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        fontFamily: 'Hind',
        colorScheme: ColorScheme.fromSeed(seedColor: navy),
      ),
      home: Skyglide(
        art: art,
        samples: tiltChannel.receiveBroadcastStream(),
        best: saved['best'] as int? ?? 0,
        featherBalance: saved['featherBalance'] as int? ?? 0,
        sound: saved['sound'] as bool? ?? true,
        storyProgress: saved['storyProgress'] as int? ?? 0,
        memoryProgress: saved['memoryProgress'] as int? ?? 0,
        discoveredBirds:
            (saved['discoveredBirds'] as List?)?.whereType<String>().toSet() ??
            const {},
      ),
    ),
  );
}

enum Stage {
  title,
  opening,
  calibrating,
  flying,
  discovery,
  paused,
  ended,
  reunion,
}

TextStyle lettering(double size, {Color color = ivory, bool italic = true}) =>
    TextStyle(
      fontFamily: 'Barlow',
      fontSize: size,
      height: 1,
      color: color,
      fontWeight: FontWeight.w800,
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    );

class Skyglide extends StatefulWidget {
  const Skyglide({
    super.key,
    required this.art,
    required this.samples,
    required this.best,
    required this.sound,
    this.featherBalance = 0,
    this.storyProgress = 0,
    this.memoryProgress = 0,
    this.discoveredBirds = const {},
  });
  final FlightArt art;
  final Stream<dynamic> samples;
  final int best, featherBalance;
  final int storyProgress;

  /// The latest guardian whose memory card has been shown, on any flight.
  final int memoryProgress;
  final Set<String> discoveredBirds;
  final bool sound;
  @override
  State<Skyglide> createState() => _SkyglideState();
}

class _SkyglideState extends State<Skyglide>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  var stage = Stage.title, steering = TiltSteering();
  late Flight flight = Flight(featherBalance: widget.featherBalance);
  late int best = widget.best;
  late bool sound = widget.sound;
  late int storyProgress = widget.storyProgress;
  late int memoryProgress = widget.memoryProgress;
  late final Set<String> discoveredBirds = {...widget.discoveredBirds};
  bool storyReplay = false;
  bool touch = false, newBest = false;
  String? sensorIssue;
  late final Ticker ticker;
  final sceneTime = ValueNotifier<double>(0);
  Duration? previous;
  final holdTimers = <int, Timer>{};
  final boostPointers = <int>{};
  int? steeringPointer;
  Offset steeringOrigin = Offset.zero;
  StreamSubscription<dynamic>? stream;
  Timer? watchdog;
  final lastSample = Stopwatch(), calibratingFor = Stopwatch();
  int generation = 0;
  double neutralY = .5;
  (BossFight?, FightPhase?, int?, int?, int?)? lastFightHud;
  BossFight? memoryChimed;
  double seenHurt = -10, seenKill = -10, seenBoom = -10, seenZap = -10;
  bool get live => stage == Stage.flying || stage == Stage.calibrating;
  bool get watchingStory => stage == Stage.opening || stage == Stage.reunion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = createTicker(update)..start();
  }

  void send(String command, Object value) =>
      unawaited(gameChannel.invokeMethod<void>(command, value));
  void cue(String name) {
    if (sound) send('cue', name);
  }

  void cast(EggType type) {
    final oldBalance = flight.featherBalance;
    if (stage != Stage.flying || !flight.useEgg(type)) return;
    if (type == EggType.ice) cue('ice');
    if (flight.featherBalance != oldBalance) {
      send('featherBalance', flight.featherBalance);
    }
  }

  // Saves a run that beats the record. Runs at a crash and at every pause,
  // so the record survives "home" and Android closing a paused app.
  void saveBest() {
    if (flight.score <= best) return;
    best = flight.score;
    newBest = true;
    send('best', best);
  }

  void update(Duration elapsed) {
    final dt = (elapsed - (previous ?? elapsed)).inMicroseconds / 1e6;
    previous = elapsed;
    if (stage != Stage.title &&
        stage != Stage.flying &&
        stage != Stage.calibrating) {
      return;
    }
    if (stage == Stage.flying) {
      final oldScore = flight.score, oldFeathers = flight.feathers;
      final oldShield = flight.hasShield, oldCourse = flight.course;
      final oldWins = flight.bossesBeaten;
      flight.step(dt, aspect: MediaQuery.sizeOf(context).aspectRatio);
      final battle = flight.fight;
      final hud = (
        battle,
        battle?.phase,
        battle?.hp,
        battle?.hearts,
        battle?.killed,
      );
      final fightChanged = hud != lastFightHud;
      final previousFight = lastFightHud?.$1;
      if (battle != null) {
        if (battle != previousFight) {
          if (discoveredBirds.add(battle.spec.kind.id)) {
            send('discoverBird', battle.spec.kind.id);
            disconnect();
            saveBest();
            stage = Stage.discovery;
          } else {
            cue('boss_roar');
          }
          seenHurt = seenKill = seenBoom = seenZap = -10;
          // A memory not seen on an earlier flight gets a quiet moment.
          if (memoryFor(battle.spec.number) != null &&
              !memorySeen(battle.spec.number, memoryProgress)) {
            battle.outro = memoryOutro;
          }
        }
        if (battle.phase == FightPhase.defeated &&
            lastFightHud?.$2 != battle.phase) {
          cue('victory');
        }
        if (battle.phase == FightPhase.defeated &&
            battle.outro >= memoryOutro &&
            memoryChimed != battle &&
            flight.age - battle.phaseAt >= memoryDelay) {
          memoryChimed = battle;
          cue('memory_chime');
          rememberMemory(battle.spec.number);
        }
        if (seenKill != battle.lastKill) cue('chick_pop');
        if (seenHurt != battle.lastHurt && oldShield == flight.hasShield) {
          cue('hurt');
        }
        if (seenBoom != battle.lastBoom) cue('boom');
        if (seenZap != battle.lastZap) cue('zap');
        seenHurt = battle.lastHurt;
        seenKill = battle.lastKill;
        seenBoom = battle.lastBoom;
        seenZap = battle.lastZap;
      }
      lastFightHud = hud;
      if (oldFeathers != flight.feathers) {
        send('featherBalance', flight.featherBalance);
      }
      if (oldWins < Course.crown.index &&
          flight.bossesBeaten == Course.crown.index) {
        saveBest();
        rememberStory(2);
        showFilm(StoryFilm.reunion);
        return;
      }
      if (flight.crashed) {
        disconnect();
        cue('stop');
        setState(() {
          stage = Stage.ended;
          saveBest();
        });
      } else if (oldScore != flight.score ||
          oldFeathers != flight.feathers ||
          oldShield != flight.hasShield ||
          fightChanged) {
        if (oldShield != flight.hasShield) {
          cue(flight.hasShield ? 'shield' : 'shatter');
        } else if (oldFeathers != flight.feathers &&
            previousFight == null &&
            battle == null) {
          cue('feather');
        }
        if (oldScore != flight.score) {
          cue(oldCourse != flight.course ? 'chapter' : 'pass');
        }
        setState(() {});
      }
    }
    sceneTime.value += dt.clamp(0, .12);
  }

  void press(PointerDownEvent event, double height) {
    if (touch && steeringPointer == null) {
      steeringPointer = event.pointer;
      steeringOrigin = event.localPosition;
      flight.steer(event.localPosition.dy / height);
    }
    if (flight.fight != null) return;
    holdTimers[event.pointer] = Timer(const Duration(milliseconds: 180), () {
      holdTimers.remove(event.pointer);
      if (stage != Stage.flying || flight.fight != null) return;
      boostPointers.add(event.pointer);
      if (!flight.boostHeld) setState(() => flight.boostHeld = true);
    });
  }

  void drag(PointerMoveEvent event, double height) {
    if (!touch || steeringPointer != event.pointer) return;
    if ((event.localPosition - steeringOrigin).distance > 12) {
      // An immediate drag steers at cruise speed. A second finger can boost independently.
      holdTimers.remove(event.pointer)?.cancel();
    }
    flight.steer(event.localPosition.dy / height);
  }

  void release(PointerEvent event) {
    holdTimers.remove(event.pointer)?.cancel();
    if (steeringPointer == event.pointer) steeringPointer = null;
    if (boostPointers.remove(event.pointer) &&
        boostPointers.isEmpty &&
        flight.boostHeld) {
      setState(() => flight.boostHeld = false);
    }
  }

  void disconnect() {
    if (watchingStory) send('storyAudio', 'stop');
    for (final timer in holdTimers.values) {
      timer.cancel();
    }
    holdTimers.clear();
    boostPointers.clear();
    steeringPointer = null;
    flight.clearBoost();
    generation++;
    watchdog?.cancel();
    watchdog = null;
    unawaited(stream?.cancel());
    stream = null;
    lastSample.stop();
    calibratingFor.stop();
    send('awake', false);
  }

  void start({required bool useTouch, bool resume = false}) {
    if (!resume && storyProgress == 0) {
      touch = useTouch;
      showFilm(StoryFilm.opening);
      return;
    }
    disconnect();
    if (!resume) flight = Flight(featherBalance: flight.featherBalance);
    neutralY = flight.y;
    flight.steer(neutralY);
    previous = null;
    setState(() {
      touch = useTouch;
      stage = touch ? Stage.flying : Stage.calibrating;
      // A record set earlier in this run still counts after a resume.
      if (!resume) newBest = false;
      sensorIssue = null;
    });
    send('awake', true);
    if (touch) return;
    final token = generation;
    steering = TiltSteering();
    lastSample
      ..reset()
      ..start();
    calibratingFor
      ..reset()
      ..start();
    stream = widget.samples.listen(
      (dynamic event) {
        if (token != generation || !live) return;
        final reading = event as List;
        final target = steering.sample(
          reading[0] as int,
          reading[1] as double,
          reading[2] as double,
        );
        lastSample.reset();
        if (target == null) return;
        if (stage == Stage.calibrating) {
          previous = null;
          setState(() => stage = Stage.flying);
        }
        // A continue can begin at either edge. The full tilt range must still
        // reach both ends of the screen from the new neutral height.
        final range = target < .5 ? neutralY - .075 : .925 - neutralY;
        flight.steer(neutralY + (target - .5) * range / .425);
      },
      onError: (Object err) {
        if (token == generation) {
          pause('কাত করার সেন্সর পাওয়া যায়নি। টাচেও উড়তে পারবেন।');
        }
      },
      onDone: () {
        if (token == generation) pause('সেন্সরের সংযোগ থেমেছে।');
      },
    );
    watchdog = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (lastSample.elapsedMilliseconds > 2400) {
        pause('সেন্সরের সাড়া পাওয়া যায়নি।');
      } else if (stage == Stage.calibrating &&
          calibratingFor.elapsedMilliseconds > 4000) {
        pause('ফোনটা সোজা হাতে ধরে আবার চেষ্টা করুন।');
      }
    });
  }

  void pause([String? issue]) {
    if (!live) return;
    disconnect();
    setState(() {
      stage = Stage.paused;
      sensorIssue = issue;
      saveBest();
    });
  }

  void home() {
    disconnect();
    setState(() {
      stage = Stage.title;
      flight = Flight(featherBalance: flight.featherBalance);
      sensorIssue = null;
    });
  }

  void continueFromCrash() {
    if (stage != Stage.ended || !flight.revive()) return;
    send('featherBalance', flight.featherBalance);
    start(useTouch: touch, resume: true);
  }

  void finishDiscovery() {
    if (stage != Stage.discovery) return;
    cue('boss_roar');
    start(useTouch: touch, resume: true);
  }

  Future<void> leaveDiscovery() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('শুরুতে ফিরে যাবে?'),
        content: const Text('এই পাখির কার্ড তোমার বইয়ে জমা হয়েছে।'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('পড়তে ফিরি'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('শুরুতে ফিরি'),
          ),
        ],
      ),
    );
    if (mounted && leave == true) home();
  }

  void rememberStory(int chapter) {
    if (chapter <= storyProgress) return;
    storyProgress = chapter;
    send('storyProgress', chapter);
  }

  void rememberMemory(int guardian) {
    if (guardian <= memoryProgress) return;
    memoryProgress = guardian;
    send('memoryProgress', guardian);
  }

  void showFilm(StoryFilm film, {bool replay = false}) {
    disconnect();
    storyReplay = replay;
    setState(
      () => stage = film == StoryFilm.opening ? Stage.opening : Stage.reunion,
    );
    send('awake', true);
  }

  void finishFilm() {
    final opening = stage == Stage.opening;
    if (!opening && stage != Stage.reunion) return;
    rememberStory(opening ? 1 : 2);
    if (storyReplay) {
      home();
    } else {
      start(useTouch: touch, resume: !opening);
    }
  }

  Future<void> replayStory() async {
    final seen = memoriesSeen(memoryProgress);
    if (storyProgress < 2 && seen == 0) {
      showFilm(StoryFilm.opening, replay: true);
      return;
    }
    final choice = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: deep,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in StoryFilm.values)
              if (f == StoryFilm.opening || storyProgress >= 2)
                ListTile(
                  textColor: ivory,
                  iconColor: gold,
                  leading: Icon(
                    f == StoryFilm.opening
                        ? Icons.auto_stories
                        : Icons.home_rounded,
                  ),
                  title: Text(f == StoryFilm.opening ? storyTitle : 'ঘরে ফেরা'),
                  onTap: () => Navigator.pop(ctx, f),
                ),
            if (seen > 0)
              ListTile(
                textColor: ivory,
                iconColor: gold,
                leading: const Icon(Icons.auto_awesome_outlined),
                title: const Text('পথের স্মৃতি'),
                trailing: Text(
                  '${banglaDigits(seen)}/${banglaDigits(memories.length)}',
                  style: const TextStyle(color: gold),
                ),
                onTap: () => Navigator.pop(ctx, memories),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice is StoryFilm) {
      showFilm(choice, replay: true);
    } else if (choice == memories) {
      await showMemoryAlbum(context, widget.art, memoryProgress);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (watchingStory) {
      send(
        'storyAudio',
        state == AppLifecycleState.resumed ? 'resume' : 'pause',
      );
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    disconnect();
    ticker.dispose();
    sceneTime.dispose();
    super.dispose();
  }

  void toggleSound() {
    setState(() => sound = !sound);
    send('sound', sound);
  }

  Widget circleButton(IconData icon, String label, VoidCallback action) =>
      IconButton(
        onPressed: action,
        tooltip: label,
        style: IconButton.styleFrom(
          backgroundColor: deep.withValues(alpha: .83),
          foregroundColor: ivory,
          minimumSize: const Size(46, 46),
          side: const BorderSide(color: Color(0x55fff7df)),
        ),
        icon: Icon(icon, size: 21),
      );

  Widget action(String label, IconData icon, VoidCallback press) =>
      FilledButton.icon(
        onPressed: press,
        style: FilledButton.styleFrom(
          backgroundColor: gold,
          foregroundColor: deep,
          minimumSize: const Size(double.infinity, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        icon: Icon(icon, size: 22),
        label: Text(
          label,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        ),
      );

  Widget secondary(String text, VoidCallback press) => TextButton(
    onPressed: press,
    style: TextButton.styleFrom(
      foregroundColor: ivory,
      minimumSize: const Size(60, 44),
    ),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
  );

  Widget menuPanel() {
    final paused = stage == Stage.paused;
    final nextCourse = flight.course == Course.crown
        ? null
        : Course.values[flight.course.index + 1];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 350),
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
          decoration: BoxDecoration(
            color: deep.withValues(alpha: .96),
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: const Color(0xffb8a774), width: 1.5),
            boxShadow: const [BoxShadow(blurRadius: 25, color: Colors.black26)],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                paused
                    ? Icons.pause_circle_outline
                    : newBest
                    ? Icons.emoji_events_rounded
                    : Icons.air_rounded,
                color: gold,
                size: 34,
              ),
              const SizedBox(height: 8),
              Text(
                paused
                    ? 'উড়ানে বিরতি'
                    : newBest
                    ? 'নতুন রেকর্ড!'
                    : 'উড়ান শেষ',
                style: const TextStyle(
                  color: ivory,
                  fontSize: 27,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              if (sensorIssue != null)
                Text(
                  sensorIssue!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: gold, fontSize: 16),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final item in [
                    ('গেট', flight.score),
                    ('লেভেল', flight.level),
                    ('জমা পালক', flight.featherBalance),
                    ('সেরা', best),
                  ])
                    Expanded(
                      child: Column(
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${item.$2}',
                              style: lettering(40, color: gold, italic: false),
                            ),
                          ),
                          Text(
                            item.$1,
                            style: const TextStyle(color: ivory, fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (flight.fight case final battle? when !paused)
                Text(
                  '${battle.spec.kind.title} · বাকি ${(100 * battle.hp / battle.spec.hp).ceil()}%',
                  style: const TextStyle(color: gold, fontSize: 16),
                ),
              if (nextCourse != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'পরের অঞ্চল · ${nextCourse.title} · লেভেল ${nextCourse.level}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: ivory, fontSize: 15),
                  ),
                ),
              const SizedBox(height: 16),
              if (!paused && flight.canRevive) ...[
                action(
                  'এখান থেকে উড়ুন · ${Flight.reviveCost} পালক',
                  Icons.restore_rounded,
                  continueFromCrash,
                ),
                secondary('শুরু থেকে খেলুন', () => start(useTouch: touch)),
              ] else ...[
                if (!paused)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'এখান থেকে ফিরতে আরও ${Flight.reviveCost - flight.featherBalance}টি পালক লাগবে।',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: gold, fontSize: 15),
                    ),
                  ),
                action(
                  paused ? 'চালিয়ে যান' : 'আবার উড়ুন',
                  Icons.play_arrow_rounded,
                  () => start(useTouch: touch, resume: paused),
                ),
              ],
              if (paused && !touch)
                secondary(
                  'টাচ দিয়ে চালিয়ে যান',
                  () => start(useTouch: true, resume: true),
                ),
              secondary('শুরুতে ফিরুন', home),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (stage == Stage.discovery) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (popped) return;
          leaveDiscovery();
        },
        child: BirdCardPage(
          bird: flight.fight!.spec.kind,
          onFly: finishDiscovery,
        ),
      );
    }
    if (watchingStory) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, result) {
          if (!popped) home();
        },
        child: Scaffold(
          backgroundColor: deep,
          body: StoryCinema(
            key: ValueKey(stage),
            art: widget.art,
            film: stage == Stage.opening
                ? StoryFilm.opening
                : StoryFilm.reunion,
            onFinish: finishFilm,
            onCue: (name) {
              if (sound) send('storyCue', name);
            },
          ),
        ),
      );
    }
    final title = stage == Stage.title;
    final battle = flight.fight;
    final recalling =
        battle != null &&
        battle.phase == FightPhase.defeated &&
        battle.outro >= memoryOutro;
    final course = flight.course;
    final gatesIntoCourse =
        flight.score - (course.level - 1) * Flight.pointsPerLevel;
    final moonEntry =
        flight.level == Flight.moonLevel &&
        flight.score % Flight.pointsPerLevel < 4;
    final levelLabel = course == Course.gardens && flight.inMoonValley
        ? 'চাঁদের উপত্যকা  ·  লেভেল ${flight.level}'
        : course != Course.valley
        ? '${course.title}  ·  লেভেল ${flight.level}'
        : flight.justLeveledUp
        ? 'লেভেল আপ!  ·  লেভেল ${flight.level}'
        : 'লেভেল ${flight.level}';
    return PopScope(
      canPop: title,
      onPopInvokedWithResult: (popped, result) {
        if (popped) return;
        if (live) {
          pause();
        } else {
          home();
        }
      },
      child: Scaffold(
        backgroundColor: deep,
        body: LayoutBuilder(
          builder: (context, box) {
            final h = box.maxHeight, w = box.maxWidth;
            return Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    painter: FlightScene(
                      art: widget.art,
                      flight: flight,
                      lobby: title,
                      time: () => sceneTime.value,
                      frames: sceneTime,
                    ),
                  ),
                ),
                if (title)
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, .25, .51, .76, 1],
                          colors: [
                            Color(0x17193e43),
                            Colors.transparent,
                            Colors.transparent,
                            Color(0x48123440),
                            Color(0xf2092b38),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (stage == Stage.flying)
                  Positioned.fill(
                    child: Semantics(
                      label: battle != null
                          ? (touch ? 'টেনে চালান' : 'ফোন কাত করে চালান')
                          : touch
                          ? 'টেনে চালান, চেপে ধরে বুস্ট দিন'
                          : 'চেপে ধরে বুস্ট দিন',
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (e) => press(e, h),
                        onPointerMove: (e) => drag(e, h),
                        onPointerUp: release,
                        onPointerCancel: release,
                      ),
                    ),
                  ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: IgnorePointer(
                              child: battle != null && live && !recalling
                                  ? _BossBar(battle)
                                  : Wrap(
                                      spacing: 7,
                                      runSpacing: 4,
                                      children: [
                                        if (title)
                                          _Pill(
                                            Icons.emoji_events_outlined,
                                            'সেরা  $best',
                                          )
                                        else ...[
                                          _Pill(
                                            Icons.flag_outlined,
                                            'গেট  ${flight.score}',
                                          ),
                                          if (flight.inMoonValley)
                                            _Pill(
                                              flight.hasShield
                                                  ? Icons.shield
                                                  : Icons.nightlight_outlined,
                                              flight.hasShield
                                                  ? 'ঢাল প্রস্তুত'
                                                  : 'ঢাল ${flight.moonCharge}/${Flight.shieldCost}',
                                            ),
                                        ],
                                        _Pill(
                                          Icons.eco_outlined,
                                          '${flight.featherBalance}',
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (title && storyProgress > 0)
                            circleButton(
                              Icons.auto_stories_outlined,
                              'গল্প আবার দেখুন',
                              replayStory,
                            ),
                          if (live)
                            circleButton(Icons.pause_rounded, 'বিরতি', pause)
                          else
                            circleButton(
                              sound
                                  ? Icons.volume_up_outlined
                                  : Icons.volume_off_outlined,
                              sound ? 'শব্দ বন্ধ করুন' : 'শব্দ চালু করুন',
                              toggleSound,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (title) ...[
                  Positioned(
                    top: h * .185,
                    left: 12,
                    right: 12,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Semantics(
                          header: true,
                          child: Text(
                            'SKYGLIDE',
                            style:
                                lettering(
                                  math.min(96, w * .245),
                                  color: ivory,
                                ).copyWith(
                                  letterSpacing: -1.8,
                                  shadows: const [
                                    Shadow(color: navy, offset: Offset(2, 4)),
                                    Shadow(color: navy, blurRadius: 7),
                                  ],
                                ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: SafeArea(
                      top: false,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 430),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(25, 8, 25, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'মুকুটদুর্গে তোমার তিন ছানা। ওদের ডাকে পথ চিনে ফেরো।',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: ivory,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 18,
                                  shadows: [Shadow(color: deep, blurRadius: 5)],
                                ),
                              ),
                              const SizedBox(height: 12),
                              action(
                                'উড়ান শুরু',
                                Icons.flight_takeoff_rounded,
                                () => start(useTouch: false),
                              ),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 16,
                                children: [
                                  secondary(
                                    'টেনে খেলুন',
                                    () => start(useTouch: true),
                                  ),
                                  secondary('পাখির বই', () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => BirdBook(
                                          discovered: discoveredBirds,
                                        ),
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (stage == Stage.calibrating)
                  Center(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 18),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: deep.withValues(alpha: .93),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Text(
                        'যেভাবে খেলবেন, সেভাবে এক মুহূর্ত ফোনটি ধরুন।',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: ivory, fontSize: 17),
                      ),
                    ),
                  ),
                if (stage == Stage.flying && battle == null)
                  SafeArea(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: IgnorePointer(
                        child: Padding(
                          padding: const EdgeInsets.all(13),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (flight.score == 0) ...[
                                _Pill(
                                  touch
                                      ? Icons.touch_app
                                      : Icons.screen_rotation_alt,
                                  touch
                                      ? 'টেনে চালান। বুস্ট দিতে ধরে রেখে টানুন।'
                                      : 'ফোনের ওপরের দিক তুললে পাখি ওপরে উঠবে',
                                ),
                                const SizedBox(height: 5),
                              ],
                              if (moonEntry ||
                                  (course != Course.valley &&
                                      gatesIntoCourse < 4)) ...[
                                _Pill(
                                  moonEntry
                                      ? Icons.nightlight_round
                                      : Icons.explore_outlined,
                                  moonEntry
                                      ? 'ফাঁক দুলবে। ৩টি চাঁদপালক তুললে ঢাল পাবেন।'
                                      : course.hint,
                                ),
                                const SizedBox(height: 5),
                              ],
                              if (flight.boostHeld)
                                const Align(
                                  alignment: Alignment.centerRight,
                                  child: _Pill(Icons.bolt_rounded, 'বুস্ট'),
                                ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Semantics(
                                  liveRegion: true,
                                  child: _Pill(
                                    flight.justLeveledUp
                                        ? Icons.celebration_outlined
                                        : flight.inMoonValley
                                        ? Icons.nightlight_round
                                        : Icons.layers_outlined,
                                    levelLabel,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (stage == Stage.flying && battle != null) ...[
                  if (battle.phase == FightPhase.intro ||
                      (battle.phase == FightPhase.defeated && !recalling))
                    Center(
                      child: IgnorePointer(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _Pill(
                            battle.shielded ? Icons.shield : Icons.emoji_events,
                            battle.shielded
                                ? 'বস আসছে · ${battle.spec.title}\nআগুন ডিম নিজেই ছুটবে'
                                : 'বস পরাজিত · +${battle.spec.reward} পালক${switch (memoryFor(battle.spec.number)) {
                                    final memory? => '\n${memory.line}',
                                    null => '',
                                  }}',
                          ),
                        ),
                      ),
                    ),
                  if (recalling)
                    Positioned.fill(
                      child: ListenableBuilder(
                        listenable: sceneTime,
                        builder: (context, _) {
                          final since = flight.age - battle.phaseAt;
                          return since < memoryDelay
                              ? Center(
                                  child: IgnorePointer(
                                    child: _Pill(
                                      Icons.emoji_events,
                                      'বস পরাজিত · +${battle.spec.reward} পালক',
                                    ),
                                  ),
                                )
                              : MemoryCard(
                                  art: widget.art,
                                  guardian: battle.spec.number,
                                  time: since - memoryDelay,
                                );
                        },
                      ),
                    )
                  else
                    Positioned(
                      right: 12,
                      bottom: 12,
                      child: SafeArea(
                        child: ListenableBuilder(
                          listenable: sceneTime,
                          builder: (context, _) => Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final type in [
                                EggType.ice,
                                EggType.bolt,
                                EggType.bomb,
                              ])
                                _EggButton(
                                  type,
                                  battle,
                                  widget.art.fightArt.eggs,
                                  () => cast(type),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
                if (stage == Stage.paused || stage == Stage.ended) ...[
                  const ColoredBox(color: Color(0x4d103a49)),
                  SafeArea(child: menuPanel()),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BossBar extends StatelessWidget {
  const _BossBar(this.battle);
  final BossFight battle;
  @override
  Widget build(BuildContext context) {
    final accent = Color(battle.spec.kind.accent);
    final title = battle.spec.title;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: deep.withValues(alpha: .90),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: accent.withValues(alpha: .6)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: ivory,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Semantics(
                label: 'জীবন ${battle.hearts}/3',
                child: Row(
                  children: [
                    for (var i = 0; i < 3; i++)
                      Icon(
                        i < battle.hearts
                            ? Icons.favorite
                            : Icons.favorite_border,
                        color: i < battle.hearts
                            ? const Color(0xffff9791)
                            : ivory,
                        size: 16,
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (battle.shielded)
            Row(
              children: [
                Icon(Icons.shield_outlined, color: accent, size: 15),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'বাচ্চা ${battle.killed}/${battle.spec.waveSize}',
                    style: const TextStyle(color: ivory),
                  ),
                ),
              ],
            )
          else ...[
            const SizedBox(height: 3),
            Semantics(
              label: 'বসের শক্তি ${battle.hp}/${battle.spec.hp}',
              child: Row(
                children: [
                  for (var i = 0; i < 10; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 2),
                        child: LinearProgressIndicator(
                          value: (battle.hp / battle.spec.hp * 10 - i).clamp(
                            0,
                            1,
                          ),
                          color: accent,
                          backgroundColor: Colors.white24,
                          minHeight: 5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (battle.enraged)
              const Text('রাগী', style: TextStyle(color: Color(0xffffad92))),
          ],
        ],
      ),
    );
  }
}

class _EggButton extends StatelessWidget {
  const _EggButton(this.type, this.battle, this.sheet, this.cast);
  final EggType type;
  final BossFight battle;
  final ui.Image? sheet;
  final VoidCallback cast;
  @override
  Widget build(BuildContext context) {
    final wait = battle.remaining(type), ready = battle.active && wait == 0;
    final color = Color(type.accent);
    return Semantics(
      button: true,
      enabled: ready,
      onTap: ready ? cast : null,
      label: type.title,
      value: wait > 0 ? '${wait.ceil()} সেকেন্ড' : null,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(left: 5),
          child: Material(
            color: deep.withValues(alpha: .93),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              onTap: ready ? cast : null,
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: 55,
                  maxWidth: 55,
                  minHeight: 66,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox.square(
                      dimension: 34,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Opacity(
                            opacity: ready ? 1 : .43,
                            child: sheet == null
                                ? Icon(switch (type) {
                                    EggType.ice => Icons.ac_unit,
                                    EggType.bolt => Icons.bolt,
                                    EggType.bomb => Icons.brightness_7,
                                    _ => Icons.local_fire_department,
                                  }, color: color)
                                : CustomPaint(painter: _EggIcon(sheet!, type)),
                          ),
                          if (wait > 0)
                            CircularProgressIndicator(
                              value: wait / type.cooldown,
                              strokeWidth: 2.5,
                              color: color,
                            ),
                          if (wait > 0)
                            Center(
                              child: Text(
                                '${wait.ceil()}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      type.title,
                      style: const TextStyle(color: ivory, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EggIcon extends CustomPainter {
  const _EggIcon(this.sheet, this.type);
  final ui.Image sheet;
  final EggType type;
  @override
  void paint(Canvas c, Size s) => drawAtlasCell(
    c,
    sheet,
    4,
    type.index,
    Offset.zero & s,
    Paint()..filterQuality = FilterQuality.medium,
  );
  @override
  bool shouldRepaint(_EggIcon old) => old.sheet != sheet || old.type != type;
}

class _Pill extends StatelessWidget {
  const _Pill(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: deep.withValues(alpha: .83),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0x55fff7df)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: gold),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              color: ivory,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
