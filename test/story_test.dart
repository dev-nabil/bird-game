import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyglide/boss.dart';
import 'package:skyglide/courses.dart';
import 'package:skyglide/flight.dart';
import 'package:skyglide/flight_scene.dart';
import 'package:skyglide/main.dart';
import 'package:skyglide/memories.dart';
import 'package:skyglide/story.dart';

void main() {
  test('the return path visits every level and its real region in reverse', () {
    final levels = <int>{};
    for (var frame = 0; frame <= 1400; frame++) {
      levels.add(storyLevel(routeStart + frame / 100));
    }
    expect(levels, orderedEquals(List.generate(75, (i) => 75 - i)));
    expect(
      levels.map(Course.at).toSet(),
      orderedEquals(Course.values.reversed),
    );
  });

  test('every caption stays on screen long enough to read', () {
    final used = <StoryBeat>{};
    for (final film in StoryFilm.values) {
      final end =
          ((film == StoryFilm.opening ? openingLength : reunionLength) * 100)
              .round();
      var beat = storyBeat(film, 0);
      var since = 0.0;
      for (var i = 1; i <= end; i++) {
        final t = i / 100, next = storyBeat(film, t);
        if (next == beat && i < end) continue;
        expect(
          t - since,
          greaterThanOrEqualTo(readingTime(beat.caption)),
          reason: '${film.name}: ${beat.name} lasts ${t - since}s',
        );
        used.add(beat);
        beat = next;
        since = t;
      }
    }
    expect(used, containsAll(StoryBeat.values));
  });

  test('every story sound is bundled and registered with SoundPool', () {
    final kotlin = File(
      'android/app/src/main/kotlin/app/skyglide/MainActivity.kt',
    ).readAsStringSync();
    final names = {
      for (final film in StoryFilm.values) ...storyCues(film).map((c) => c.$2),
      'memory_chime',
    };
    for (final name in names) {
      expect(kotlin, contains('"$name" to pool.load(this, R.raw.$name, 1)'));
      final wav = File('android/app/src/main/res/raw/$name.wav');
      expect(wav.existsSync(), isTrue, reason: name);
      // SoundPool truncates samples much past 1 MB of PCM.
      expect(wav.lengthSync(), lessThan(900000), reason: name);
    }
    for (final film in StoryFilm.values) {
      final times = storyCues(film).map((c) => c.$1).toList();
      expect(times, orderedEquals([...times]..sort()));
    }
  });

  late FlightArt art;
  late StreamController<dynamic> motion;
  final calls = <String>[];
  Future<void> launch(
    WidgetTester tester, {
    int progress = 0,
    bool sound = true,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    art = (await tester.runAsync(FlightArt.load))!;
    motion = StreamController<dynamic>.broadcast(sync: true);
    calls.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(gameChannel, (c) async {
      calls.add('${c.method}=${c.arguments}');
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Skyglide(
          art: art,
          samples: motion.stream,
          best: 0,
          storyProgress: progress,
          sound: sound,
          featherBalance: 18,
        ),
      ),
    );
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await motion.close();
    art.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gameChannel, null);
  }

  Flight current(WidgetTester t) => t
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((w) => w.painter)
      .whereType<FlightScene>()
      .single
      .flight;

  testWidgets(
    'first flight plays the opening, pauses offscreen, then starts at level one',
    (tester) async {
      await launch(tester);
      await tester.tap(find.text('টেনে খেলুন'));
      await tester.pump();
      expect(find.text(storyTitle), findsOneWidget);
      expect(
        tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<FlightScene>(),
        isEmpty,
      );
      await tester.pump(const Duration(seconds: 2));
      expect(calls, contains('storyCue=theme_dawn'));
      expect(calls, isNot(contains('storyCue=nest_call')));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 35));
      expect(find.byType(StoryCinema), findsOneWidget);
      expect(calls, isNot(contains('storyCue=wing_gust')));
      expect(calls, contains('storyAudio=pause'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 18));
      expect(calls, contains('storyCue=wing_gust'));
      expect(calls, contains('storyAudio=resume'));
      expect(find.byType(StoryCinema), findsOneWidget);
      await tester.pump(const Duration(seconds: 24));
      expect(find.byType(StoryCinema), findsNothing);
      final flight = current(tester);
      expect((flight.level, flight.score, flight.featherBalance), (1, 0, 18));
      expect(calls.where((s) => s == 'storyProgress=1'), hasLength(1));
      await close(tester);
    },
  );

  testWidgets(
    'skipping opens tilt calibration and replay returns to the title',
    (tester) async {
      await launch(tester, sound: false);
      await tester.tap(find.text('উড়ান শুরু'));
      await tester.pump();
      expect(motion.hasListener, isFalse);
      await tester.tap(find.text(skipStory));
      await tester.pump();
      expect(motion.hasListener, isTrue);
      expect(find.textContaining('এক মুহূর্ত'), findsOneWidget);
      await tester.tap(find.byTooltip('বিরতি'));
      await tester.pump();
      await tester.tap(find.text('শুরুতে ফিরুন'));
      await tester.pump();
      await tester.tap(find.byTooltip('গল্প আবার দেখুন'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      expect(calls.where((s) => s.startsWith('storyCue=')), isEmpty);
      await tester.tap(find.text(skipStory));
      await tester.pump();
      expect(find.text('SKYGLIDE'), findsOneWidget);
      await tester.tap(find.text('টেনে খেলুন'));
      await tester.pump();
      expect(find.byType(StoryCinema), findsNothing);
      await close(tester);
    },
  );

  testWidgets(
    'only the final guardian frees the family and the same flight continues',
    (tester) async {
      await launch(tester, progress: 1);
      await tester.tap(find.text('টেনে খেলুন'));
      await tester.pump();
      final f = current(tester);
      f.bossesBeaten = 13;
      for (final kind in [BossKind.emberHornbill, BossKind.starPeacock]) {
        f.score = f.nextBossScore;
        f.spawnedGates = f.score;
        f.summonBoss();
        final battle = f.fight!;
        expect(battle.spec.kind, kind);
        expect(battle.sizeFactor, greaterThan(1));
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text(kind.birdName), findsOneWidget);
        await tester.tap(find.text('এবার উড়ি'));
        await tester.pump();
        battle.phase = FightPhase.duel;
        battle.hp = 1;
        expect(f.useEgg(EggType.bolt), isTrue);
        var frames = 0, sawMemory = false;
        for (; frames < 90 && f.fight != null; frames++) {
          await tester.pump(const Duration(milliseconds: 100));
          sawMemory |= find
              .textContaining('সোনালি খাঁচা')
              .evaluate()
              .isNotEmpty;
        }
        if (kind == BossKind.emberHornbill) {
          // The 14th guardian's memory is new, so it gets its quiet moment.
          expect(battle.outro, memoryOutro);
          expect(sawMemory, isTrue);
          expect(frames, greaterThan(60));
          expect(calls, contains('cue=memory_chime'));
          expect(calls, contains('memoryProgress=14'));
          expect(find.byType(StoryCinema), findsNothing);
          expect(f.bossesBeaten, 14);
        } else {
          // The last guardian has no memory: the reunion follows at once.
          expect(battle.outro, 2);
          expect(frames, lessThan(26));
        }
      }
      expect(
        tester.widget<StoryCinema>(find.byType(StoryCinema)).film,
        StoryFilm.reunion,
      );
      expect(calls, contains('storyProgress=2'));
      final age = f.age;
      expect((f.bossesBeaten, f.score, f.featherBalance), (15, 740, 58));
      await tester.pump(const Duration(seconds: 12));
      expect(f.age, age);
      await tester.tap(find.text(resumeJourney));
      await tester.pump();
      expect(current(tester), same(f));
      expect(f.fight, isNull);
      expect(f.gates.single.course, Course.crown);
      await tester.tap(find.byTooltip('বিরতি'));
      await tester.pump();
      await tester.tap(find.text('শুরুতে ফিরুন'));
      await tester.pump();
      await tester.tap(find.byTooltip('গল্প আবার দেখুন'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('ঘরে ফেরা'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(
        tester.widget<StoryCinema>(find.byType(StoryCinema)).film,
        StoryFilm.reunion,
      );
      await tester.tap(find.text(resumeJourney));
      await tester.pump();
      expect(find.text('SKYGLIDE'), findsOneWidget);
      expect(calls.where((s) => s == 'storyProgress=2'), hasLength(1));
      await close(tester);
    },
  );

  testWidgets('each film plays every cue once, in order, from the start', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final art = (await tester.runAsync(FlightArt.load))!;
    for (final film in StoryFilm.values) {
      final heard = <String>[];
      var finished = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StoryCinema(
            key: ValueKey(film),
            art: art,
            film: film,
            onFinish: () => finished++,
            onCue: heard.add,
          ),
        ),
      );
      final length = film == StoryFilm.opening ? openingLength : reunionLength;
      for (var t = 0.0; t < length + .3; t += .1) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(heard, storyCues(film).map((c) => c.$2).toList());
      expect(finished, film == StoryFilm.opening ? 1 : 0);
      if (film == StoryFilm.reunion) {
        expect(find.text(storyTitle), findsOneWidget);
        expect(find.text(storyAnswer), findsOneWidget);
      }
    }
    await tester.pumpWidget(const SizedBox());
    art.dispose();
  });
}
