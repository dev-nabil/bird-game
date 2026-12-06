import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyglide/boss.dart';
import 'package:skyglide/flight.dart';
import 'package:skyglide/flight_scene.dart';
import 'package:skyglide/main.dart';

void main() {
  for (final tilt in [false, true]) {
    testWidgets(
      'boss HUD, cast, steering, knockout and continue with ${tilt ? "tilt" : "touch"}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 840);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final art = (await tester.runAsync(FlightArt.load))!;
        expect(art.fightArt.bosses.values, everyElement(isNotNull));
        expect(art.fightArt.chicks, isNotNull);
        expect(art.fightArt.eggs, isNotNull);
        final motion = StreamController<dynamic>.broadcast(sync: true);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final events = <Object?>[];
        messenger.setMockMethodCallHandler(gameChannel, (call) async {
          if (call.method == 'cue' ||
              call.method == 'featherBalance' ||
              call.method == 'discoverBird') {
            events.add(call.arguments);
          }
          return null;
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Skyglide(
              storyProgress: 1,
              art: art,
              samples: motion.stream,
              best: 0,
              sound: true,
              featherBalance: 100,
            ),
          ),
        );
        await tester.tap(
          tilt
              ? find.byIcon(Icons.flight_takeoff_rounded)
              : find.byType(TextButton).first,
        );
        await tester.pump();
        var stamp = 0;
        Future<void> frame() async {
          if (tilt) motion.add([stamp += 50, 7.0, 7.0]);
          await tester.pump(const Duration(milliseconds: 50));
        }

        for (var i = 0; i < 10; i++) {
          await frame();
        }
        final f = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<FlightScene>()
            .single
            .flight;
        f.summonBoss();
        final battle = f.fight!;
        await frame();
        expect(find.text(battle.spec.kind.birdName), findsOneWidget);
        expect(events.where((e) => e == battle.spec.kind.id), hasLength(1));
        final age = f.age, target = f.target;
        await tester.dragFrom(const Offset(80, 330), const Offset(12, -40));
        for (var i = 0; i < 60; i++) {
          await frame();
        }
        expect(
          (f.age, f.target, battle.phase),
          (age, target, FightPhase.intro),
        );
        expect(events, isNot(contains('boss_roar')));
        await tester.tap(find.text('এবার উড়ি'));
        for (var i = 0; i < 10; i++) {
          await frame();
        }
        expect(find.text(battle.spec.title), findsOneWidget);
        expect(find.byIcon(Icons.favorite), findsNWidgets(3));
        expect(events, contains('boss_roar'));
        for (var i = 0; i < 48; i++) {
          await frame();
        }
        expect(battle.phase, FightPhase.waves);
        final finger = await tester.startGesture(
          const Offset(80, 330),
          pointer: 1001,
        );
        await finger.moveTo(const Offset(80, 280));
        for (final type in [EggType.ice, EggType.bolt, EggType.bomb]) {
          expect(find.text(type.title), findsOneWidget);
          await tester.tap(find.text(type.title));
          await frame();
          expect(battle.remaining(type), greaterThan(0));
        }
        expect(f.boostHeld, isFalse);
        if (!tilt) expect(f.target, closeTo(280 / 840, .001));
        await finger.up();
        expect(events, containsAll(['ice', 'zap']));
        // Move into the duel with a wounded boss, then lose three hearts to contact.
        battle.killed = battle.spec.waveSize;
        await frame();
        battle.hp = battle.spec.hp - 5;
        for (var hit = 0; hit < 3; hit++) {
          while (battle.invulnerableUntil > f.age) {
            await frame();
          }
          battle.chicks.add(Chick(Flight.birdX, f.y, 2, 0));
          await frame();
        }
        expect(f.crashed, isTrue);
        final hp = battle.hp, balance = f.featherBalance;
        expect(find.textContaining(battle.spec.kind.title), findsOneWidget);
        await tester.tap(find.byIcon(Icons.restore_rounded));
        await tester.pump();
        expect(battle.hp, hp);
        for (var i = 0; i < 10; i++) {
          await frame();
        }
        expect(f.fight, same(battle));
        expect(f.crashed, isFalse);
        expect(f.featherBalance, balance - Flight.reviveCost);
        expect(find.byIcon(Icons.favorite), findsNWidgets(3));
        await tester.pumpWidget(const SizedBox());
        await motion.close();
        art.dispose();
        messenger.setMockMethodCallHandler(gameChannel, null);
      },
    );
  }
}
