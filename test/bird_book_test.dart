import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyglide/bird_book.dart';
import 'package:skyglide/birds.dart';
import 'package:skyglide/flight_scene.dart';
import 'package:skyglide/main.dart' as game;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every species has an offline portrait, animation and field reference',
    () async {
      expect(BossKind.values, hasLength(15));
      expect(BossKind.values.map((b) => b.id).toSet(), hasLength(15));
      expect(
        BossKind.values.map((b) => b.scientificName).toSet(),
        hasLength(15),
      );
      for (final bird in BossKind.values) {
        for (final path in [
          bird.portrait,
          'assets/flight/${bird.sprite}.webp',
        ]) {
          final data = await rootBundle.load(path);
          final codec = await ui.instantiateImageCodec(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
          final image = (await codec.getNextFrame()).image;
          if (path == bird.portrait) {
            expect(image.width, greaterThan(image.height));
          } else {
            expect(image.width, 3 * image.height);
          }
          image.dispose();
          codec.dispose();
        }
        expect(Uri.parse(bird.source.url).scheme, 'https');
      }
    },
  );

  testWidgets(
    'old save starts empty, meeting a bird survives restart before the duel',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final art = (await tester.runAsync(FlightArt.load))!;
      addTearDown(art.dispose);
      final saved = <String>{};
      final writes = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(game.gameChannel, (call) async {
        if (call.method == 'discoverBird') {
          writes.add(call.arguments as String);
          saved.add(call.arguments as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(game.gameChannel, null),
      );
      Future<void> launch() async {
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.35)),
              child: child!,
            ),
            home: game.Skyglide(
              art: art,
              samples: const Stream.empty(),
              sound: false,
              best: 600,
              storyProgress: 1,
              memoryProgress: 10,
              discoveredBirds: {...saved},
            ),
          ),
        );
      }

      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
      }

      Future<void> encounter() async {
        await tap('টেনে খেলুন');
        final f = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<FlightScene>()
            .single
            .flight;
        f.summonBoss();
        await tester.pump(const Duration(milliseconds: 16));
      }

      await launch();
      await tap('পাখির বই');
      expect(find.textContaining('ছবি আর পরিচয় জমবে'), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await encounter();
      final eagle = BossKind.stormEagle;
      expect(writes, [eagle.id]);
      expect(find.text('এবার উড়ি').hitTestable(), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 10));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.byType(BirdCardPage), findsOneWidget);
      await tester.scrollUntilVisible(find.text(eagle.fieldMark), 150);
      await tester.pump();
      final mark = tester.getRect(find.text(eagle.fieldMark));
      expect(mark.top, greaterThan(0));
      expect(
        mark.bottom,
        lessThan(tester.getTopLeft(find.text('এবার উড়ি')).dy),
      );
      expect(find.text('এবার উড়ি').hitTestable(), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await launch();
      await tap('পাখির বই');
      expect(find.text('চেনা পাখি  ১/১৫'), findsOneWidget);
      expect(find.text(BossKind.moonOwl.birdName), findsNothing);
      await tap(eagle.birdName);
      await tester.scrollUntilVisible(find.text(eagle.habitat), 120);
      expect(find.text(eagle.habitat), findsOneWidget);
      expect(find.text('এবার উড়ি'), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
      }
      await encounter();
      expect(find.byType(BirdCardPage), findsNothing);
      expect(writes, [eagle.id]);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
