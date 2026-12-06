// On-device frame-timing harness. Run with a connected phone:
//   PERF_LABEL=baseline flutter drive --profile \
//     --driver=test_driver/perf_driver.dart \
//     --target=integration_test/perf_test.dart
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:skyglide/birds.dart';
import 'package:skyglide/flight_scene.dart';
import 'package:skyglide/main.dart';

import '../test/boss_test.dart' show pilot;

final _timings = <FrameTiming>[];

double _pct(List<double> sorted, double p) =>
    sorted.isEmpty ? 0 : sorted[((sorted.length - 1) * p).round()];

Map<String, Object> _summary(List<FrameTiming> frames) {
  double ms(Duration d) => d.inMicroseconds / 1000;
  List<double> sorted(Iterable<double> v) => v.toList()..sort();
  final build = sorted(frames.map((f) => ms(f.buildDuration)));
  final raster = sorted(frames.map((f) => ms(f.rasterDuration)));
  final total = sorted(frames.map((f) => ms(f.totalSpan)));
  final vsync = <double>[];
  for (var i = 1; i < frames.length; i++) {
    final gap =
        (frames[i].timestampInMicroseconds(FramePhase.vsyncStart) -
            frames[i - 1].timestampInMicroseconds(FramePhase.vsyncStart)) /
        1000;
    if (gap > 0 && gap < 50) vsync.add(gap);
  }
  vsync.sort();
  // The display interval is the smallest common gap between vsyncs.
  final interval = vsync.isEmpty ? 16.67 : _pct(vsync, .1);
  final seconds = frames.length < 2
      ? 0.0
      : (frames.last.timestampInMicroseconds(FramePhase.vsyncStart) -
                frames.first.timestampInMicroseconds(FramePhase.vsyncStart)) /
            1e6;
  String r(double v) => v.toStringAsFixed(2);
  return {
    'frames': frames.length,
    'seconds': r(seconds),
    'fps': r(seconds == 0 ? 0 : (frames.length - 1) / seconds),
    'vsync_interval_ms': r(interval),
    'build_p50': r(_pct(build, .5)),
    'build_p90': r(_pct(build, .9)),
    'build_p99': r(_pct(build, .99)),
    'raster_p50': r(_pct(raster, .5)),
    'raster_p90': r(_pct(raster, .9)),
    'raster_p99': r(_pct(raster, .99)),
    'raster_worst': r(raster.isEmpty ? 0 : raster.last),
    'total_p90': r(_pct(total, .9)),
    'over_budget_build_or_raster': frames
        .where(
          (f) =>
              ms(f.buildDuration) > interval || ms(f.rasterDuration) > interval,
        )
        .length,
  };
}

Future<void> _wait(double seconds) =>
    Future<void>.delayed(Duration(microseconds: (seconds * 1e6).round()));

/// Runs [body] for [seconds] of wall time, calling it about every 16 ms,
/// then returns the frames recorded meanwhile.
Future<Map<String, Object>> _measure(
  double seconds,
  void Function() body,
) async {
  await _wait(1); // Let the previous scene settle and its timings flush.
  _timings.clear();
  final clock = Stopwatch()..start();
  while (clock.elapsedMicroseconds < seconds * 1e6) {
    body();
    await _wait(1 / 60);
  }
  await _wait(1.5); // Timings arrive in batches.
  return _summary(List.of(_timings));
}

/// Presses the button labelled [label] by calling its handler directly, so
/// entrance animations or overlays cannot swallow the tap.
void _press(WidgetTester tester, String label) {
  final button = tester.widget<ButtonStyleButton>(
    find
        .ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        )
        .first,
  );
  button.onPressed!();
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  SchedulerBinding.instance.addTimingsCallback(_timings.addAll);
  final report = <String, Object>{};
  final clock = Stopwatch()..start();
  void record(String key, Object value) {
    report[key] = value;
    binding.reportData = Map.of(report);
    debugPrint('PERF ${clock.elapsed.inSeconds}s $key ${jsonEncode(value)}');
  }

  testWidgets('frame timings: title, flight, fight, opening film', (
    tester,
  ) async {
    final view = PlatformDispatcher.instance.views.first;
    record('device', {
      'physical': '${view.physicalSize}',
      'dpr': view.devicePixelRatio,
    });
    final art = await FlightArt.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true, fontFamily: 'Hind'),
        home: Skyglide(
          storyProgress: 1,
          memoryProgress: 14,
          art: art,
          samples: const Stream.empty(),
          best: 0,
          sound: false,
          featherBalance: 100000,
          discoveredBirds: {for (final k in BossKind.values) k.id},
        ),
      ),
    );
    await tester.pump();
    record('title', await _measure(8, () {}));

    _press(tester, 'টেনে খেলুন');
    await tester.pump();
    final f = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<FlightScene>()
        .single
        .flight;
    expect(find.textContaining('গেট'), findsWidgets, reason: 'flight did not start');
    f.bosses = false;
    record(
      'flight',
      await _measure(60, () {
        final next = f.gates.where((g) => !g.passed).firstOrNull;
        if (next != null) f.steer(next.center);
      }),
    );
    record('flight_end', {
      'score': f.score,
      'level': f.level,
      'crashed': f.crashed,
    });

    final beaten = f.bossesBeaten;
    f
      ..bosses = true
      ..summonBoss();
    var calls = 0;
    record(
      'fight',
      await _measure(30, () {
        if (f.fight != null && calls++ % 2 == 0) pilot(f);
      }),
    );
    record('fight_end', {
      'won': f.bossesBeaten > beaten,
      'crashed': f.crashed,
      'hp': f.fight?.hp ?? 0,
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true, fontFamily: 'Hind'),
        home: Skyglide(
          key: const ValueKey('story'),
          art: art,
          samples: const Stream.empty(),
          best: 0,
          sound: false,
        ),
      ),
    );
    await tester.pump();
    await _wait(1);
    _press(tester, 'টেনে খেলুন');
    await tester.pump();
    record('story', await _measure(25, () {}));
    await tester.pumpWidget(const SizedBox());
    art.dispose();
  });
}
