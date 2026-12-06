import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyglide/boss.dart';
import 'package:skyglide/flight.dart';
import 'package:skyglide/flight_scene.dart';
import 'package:skyglide/main.dart';
import 'package:skyglide/memories.dart';
import 'package:skyglide/story.dart';

void main() {
  test(
    'fourteen memories, one per guardian before the nest, each readable',
    () {
      expect(memories, hasLength(14));
      expect(memoryFor(0), isNull);
      expect(memoryFor(1), same(memories.first));
      expect(memoryFor(14), same(memories.last));
      expect(memoryFor(15), isNull);
      expect(memoryFor(16), isNull);
      for (final memory in memories) {
        expect(
          readingTime(memory.line),
          lessThanOrEqualTo(memoryOutro - memoryDelay - .5),
          reason: memory.line,
        );
      }
    },
  );

  test('memories count as seen up to the latest card shown', () {
    expect(memoriesSeen(0), 0);
    expect(memorySeen(1, 0), isFalse);
    expect(memorySeen(1, 1), isTrue);
    expect(memorySeen(3, 2), isFalse);
    expect(memoriesSeen(9), 9);
    expect(memoriesSeen(40), 14);
  });

  test('the defeated guardian holds the next gate for its outro', () {
    for (final outro in [2.0, memoryOutro]) {
      final f = Flight(random: math.Random(3))
        ..bossesBeaten = 2
        ..summonBoss();
      final battle = f.fight!
        ..outro = outro
        ..phase = FightPhase.defeated
        ..phaseAt = f.age;
      final start = f.age;
      while (f.fight != null && f.age - start < 10) {
        f.steer(.5);
        f.step(1 / 60);
      }
      expect(f.crashed, isFalse);
      expect(f.age - start, closeTo(outro, .03));
      expect(f.bossesBeaten, 3);
      expect(battle.outro, outro);
    }
  });

  late FlightArt art;
  late StreamController<dynamic> motion;
  final calls = <String>[];
  Future<Flight> launchFight(
    WidgetTester tester, {
    int best = 0,
    required int memoryProgress,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    art = (await tester.runAsync(FlightArt.load))!;
    motion = StreamController<dynamic>.broadcast(sync: true);
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gameChannel, (c) async {
          calls.add('${c.method}=${c.arguments}');
          return null;
        });
    await tester.pumpWidget(
      MaterialApp(
        home: Skyglide(
          art: art,
          samples: motion.stream,
          best: best,
          storyProgress: 1,
          memoryProgress: memoryProgress,
          sound: true,
          featherBalance: 0,
        ),
      ),
    );
    await tester.tap(find.text('টেনে খেলুন'));
    await tester.pump();
    final f = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<FlightScene>()
        .single
        .flight;
    f.score = f.nextBossScore;
    f.spawnedGates = f.score;
    f.summonBoss();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tap(find.text('এবার উড়ি'));
    await tester.pump();
    f.fight!
      ..phase = FightPhase.duel
      ..hp = 1;
    expect(f.useEgg(EggType.bolt), isTrue);
    return f;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await motion.close();
    art.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gameChannel, null);
  }

  const firstLine = 'ঝোড়ো ভোরে';

  testWidgets('a new memory gets a quiet card after the first guardian', (
    tester,
  ) async {
    // A record from versions before memories must not hide the card.
    final f = await launchFight(tester, best: 5000, memoryProgress: 0);
    final battle = f.fight!;
    expect(battle.outro, memoryOutro);
    var frames = 0, sawCard = false, sawEggs = false;
    for (; frames < 90 && f.fight != null; frames++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (battle.phase != FightPhase.defeated) continue;
      final since = f.age - battle.phaseAt;
      if (since > memoryDelay + .3) {
        sawCard |=
            find.byType(MemoryCard).evaluate().isNotEmpty &&
            find.textContaining(firstLine).evaluate().isNotEmpty;
        sawEggs |= find
            .byWidgetPredicate((w) => '${w.runtimeType}' == '_EggButton')
            .evaluate()
            .isNotEmpty;
      }
    }
    expect(sawCard, isTrue);
    expect(sawEggs, isFalse);
    expect(frames, greaterThan(60));
    expect(calls, contains('cue=memory_chime'));
    expect(calls.where((c) => c == 'memoryProgress=1'), hasLength(1));
    expect(f.bossesBeaten, 1);
    expect(f.crashed, isFalse);
    await close(tester);
  });

  testWidgets('a memory seen on an earlier flight only shows in the notice', (
    tester,
  ) async {
    final f = await launchFight(tester, best: 41, memoryProgress: 1);
    expect(f.fight!.outro, 2);
    var frames = 0, sawLine = false;
    for (; frames < 40 && f.fight != null; frames++) {
      await tester.pump(const Duration(milliseconds: 100));
      sawLine |= find.textContaining(firstLine).evaluate().isNotEmpty;
      expect(find.byType(MemoryCard), findsNothing);
    }
    expect(sawLine, isTrue);
    expect(frames, lessThan(26));
    expect(calls, isNot(contains('cue=memory_chime')));
    expect(calls.where((c) => c.startsWith('memoryProgress=')), isEmpty);
    await close(tester);
  });

  testWidgets('the story book lists collected memories', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    art = (await tester.runAsync(FlightArt.load))!;
    motion = StreamController<dynamic>.broadcast(sync: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gameChannel, (c) async => null);
    await tester.pumpWidget(
      MaterialApp(
        home: Skyglide(
          art: art,
          samples: motion.stream,
          best: 141,
          storyProgress: 1,
          memoryProgress: 3,
          sound: false,
          featherBalance: 0,
        ),
      ),
    );
    await tester.tap(find.byTooltip('গল্প আবার দেখুন'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(storyTitle), findsOneWidget);
    expect(find.text('ঘরে ফেরা'), findsNothing);
    await tester.tap(find.text('পথের স্মৃতি'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('পথের স্মৃতি  ·  ৩/১৪'), findsOneWidget);
    expect(find.byType(MemoryPortrait), findsNWidgets(3));
    expect(find.textContaining(firstLine), findsOneWidget);
    await close(tester);
  });
}
