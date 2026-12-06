// Phase 1 spike: one 3D kingfisher and one arch gate from Blender, drawn with
// flutter_scene over the 2D valley, with 2D hitbox guides and a shield ring.
// Run: flutter run --profile --dart-define=SKYGLIDE_SPIKE=true
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../flight.dart';
import 'world_map.dart';

const _cameraSide = bool.fromEnvironment('SPIKE_CAMERA_FLIP') ? -1.0 : 1.0;

/// Heavy load: three gates and eleven skinned birds (a guardian stand-in and
/// ten chicks), close to the busiest gameplay screens.
const _heavy = bool.fromEnvironment('SPIKE_HEAVY');

/// No guides, ring or status text, for look screenshots.
const _clean = bool.fromEnvironment('SPIKE_CLEAN');

class SpikeApp extends StatelessWidget {
  const SpikeApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(backgroundColor: Colors.black, body: _Spike()),
  );
}

class _Spike extends StatefulWidget {
  const _Spike();
  @override
  State<_Spike> createState() => _SpikeState();
}

class _SpikeState extends State<_Spike> with SingleTickerProviderStateMixin {
  final scene = Scene();
  final frame = ValueNotifier<double>(0);
  late final Ticker ticker;
  ui.Image? valley;
  Node? bird;
  AnimationClip? flap;
  final gateNodes = <Node>[];
  Mesh? capMesh, shaftMesh;
  String status = 'loading';
  int config = -1;
  static const configs = [
    'msaa scale1',
    'msaa scale.75',
    'fxaa scale1',
    'fxaa scale.6',
  ];
  final extraBirds = <Node>[];

  void applyConfig(int i) {
    config = i;
    scene.renderQuality.tier = null;
    switch (i) {
      case 0:
        scene.renderScale = 1;
        scene.antiAliasingMode = AntiAliasingMode.auto;
      case 1:
        scene.renderScale = .75;
        scene.antiAliasingMode = AntiAliasingMode.msaa;
      case 2:
        scene.renderScale = 1;
        scene.antiAliasingMode = AntiAliasingMode.fxaa;
      case 3:
        scene.renderScale = .6;
        scene.antiAliasingMode = AntiAliasingMode.fxaa;
    }
  }

  final timings = <ui.FrameTiming>[];
  Timer? report;

  @override
  void initState() {
    super.initState();
    ticker = createTicker(
      (elapsed) => frame.value = elapsed.inMicroseconds / 1e6,
    )..start();
    SchedulerBinding.instance.addTimingsCallback(timings.addAll);
    report = Timer.periodic(const Duration(seconds: 8), (_) => _report());
    unawaited(_load());
  }

  void _report() {
    if (timings.isEmpty) return;
    double ms(Duration d) => d.inMicroseconds / 1000;
    List<double> sorted(Iterable<double> v) => v.toList()..sort();
    double pct(List<double> s, double p) => s[((s.length - 1) * p).round()];
    final build = sorted(timings.map((t) => ms(t.buildDuration)));
    final raster = sorted(timings.map((t) => ms(t.rasterDuration)));
    final gaps = <double>[];
    for (var i = 1; i < timings.length; i++) {
      gaps.add(
        (timings[i].timestampInMicroseconds(ui.FramePhase.vsyncStart) -
                timings[i - 1].timestampInMicroseconds(
                  ui.FramePhase.vsyncStart,
                )) /
            1000,
      );
    }
    gaps.sort();
    debugPrint(
      'PERF spike frames=${timings.length} '
      'vsync=${gaps.isEmpty ? 0 : pct(gaps, .1).toStringAsFixed(2)} '
      'build p50/p90/p99=${pct(build, .5).toStringAsFixed(2)}/'
      '${pct(build, .9).toStringAsFixed(2)}/${pct(build, .99).toStringAsFixed(2)} '
      'raster p50/p90/p99=${pct(raster, .5).toStringAsFixed(2)}/'
      '${pct(raster, .9).toStringAsFixed(2)}/${pct(raster, .99).toStringAsFixed(2)} '
      'config=${config < 0 ? '-' : configs[config]} '
      'aa=${scene.effectiveAntiAliasingMode.name} '
      'tier=${scene.effectiveRenderQualityTier.name} heavy=$_heavy '
      'status=$status',
    );
    timings.clear();
    if (bird != null) applyConfig((config + 1) % configs.length);
  }

  Future<void> _load() async {
    try {
      final data = await rootBundle.load('assets/flight/valley.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      valley = (await codec.getNextFrame()).image;
      final clock = Stopwatch()..start();
      await Scene.initializeStaticResources().timeout(
        const Duration(seconds: 10),
      );
      final init = clock.elapsedMilliseconds;
      final probe = await _probe().timeout(
        const Duration(seconds: 5),
        onTimeout: () => 'timeout',
      );
      final b = await Node.fromGlbAsset('assets/models/bird_kingfisher.glb');
      final cap = await Node.fromGlbAsset('assets/models/gate_cap.glb');
      final shaft = await Node.fromGlbAsset('assets/models/gate_shaft.glb');
      capMesh = cap.meshNodes.first.mesh;
      shaftMesh = shaft.meshNodes.first.mesh;
      final anim = b.findAnimationByName('flap');
      flap = anim == null
          ? null
          : (b.createAnimationClip(anim)
              ..loop = true
              ..play());
      bird = b;
      scene.add(b);
      if (_heavy) {
        for (var i = 0; i < 11; i++) {
          final extra = await Node.fromGlbAsset(
            'assets/models/bird_kingfisher.glb',
          );
          final clip = extra.findAnimationByName('flap');
          if (clip != null) {
            extra.createAnimationClip(clip)
              ..loop = true
              ..playbackTime = i * .07
              ..play();
          }
          extraBirds.add(extra);
          scene.add(extra);
        }
      }
      // Warm sun from the upper right, on the camera side, so the faces the
      // player sees are lit like the painted valley.
      scene.add(
        Node()..addComponent(
          DirectionalLightComponent.aimed(
            DirectionalLight(color: vm.Vector3(1, .93, .82), intensity: 2.6),
            vm.Vector3(.45, -.7, -.55)..normalize(),
          ),
        ),
      );
      scene.exposure = 1.25;
      scene.environmentIntensity = 1.15;
      await scene.warmUp([
        RenderView(camera: WorldMap(const Size(390, 840)).camera()),
      ]);
      status =
          'ok init=${init}ms probe=$probe anims=${b.parsedAnimations.map((a) => a.name).toList()} '
          'flap=${flap != null}';
      debugPrint('SPIKE $status');
    } catch (error, stack) {
      status = 'error $error';
      debugPrint('SPIKE_ERROR $error\n$stack');
    }
    if (mounted) setState(() {});
  }

  /// Renders one unlit cube into a tiny offscreen picture and reads the centre
  /// pixel back. A blank pixel means the 3D path draws nothing on this device.
  Future<String> _probe() async {
    final probeScene = Scene();
    probeScene.add(
      Node(
        mesh: Mesh(
          CuboidGeometry(vm.Vector3(4, 4, 4)),
          UnlitMaterial()..baseColorFactor = vm.Vector4(1, 0, 0, 1),
        ),
      ),
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    probeScene.render(
      PerspectiveCamera(position: vm.Vector3(0, 0, 6)),
      canvas,
      viewport: const Rect.fromLTWH(0, 0, 16, 16),
      pixelRatio: 1,
    );
    final image = await recorder.endRecording().toImage(16, 16);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    probeScene.dispose();
    if (bytes == null) return 'nobytes';
    final i = (8 * 16 + 8) * 4;
    final px = Uint8List.sublistView(bytes, i, i + 4);
    return px[3] > 0 && px[0] > 128
        ? 'drawn(${px.join(',')})'
        : 'blank(${px.join(',')})';
  }

  @override
  void dispose() {
    report?.cancel();
    ticker.dispose();
    scene.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      RepaintBoundary(child: CustomPaint(painter: _SpikePainter(this, frame))),
      if (!_clean)
        Positioned(
          left: 12,
          right: 12,
          bottom: 28,
          child: Text(
            status,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
    ],
  );
}

class _SpikePainter extends CustomPainter {
  _SpikePainter(this.s, this.frame) : super(repaint: frame);
  final _SpikeState s;
  final ValueNotifier<double> frame;

  @override
  void paint(Canvas canvas, Size size) {
    final t = frame.value;
    final map = WorldMap(size);
    final valley = s.valley;
    if (valley != null) {
      final src = Rect.fromLTWH(
        0,
        0,
        valley.width.toDouble(),
        valley.height.toDouble(),
      );
      final scale = math.max(size.width / src.width, size.height / src.height);
      final w = src.width * scale;
      canvas.drawImageRect(
        valley,
        src,
        Rect.fromLTWH((size.width - w) / 2, 0, w, size.height),
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    // A gate drifting right to left, looping, like Flight with spacing .72.
    final gateX = 1.1 - (t * .32) % 1.45;
    const center = .5, gap = .39;
    final gates = <(double, double)>[
      (gateX, center),
      // Ribbon/echo courses space gates .45-.47 apart: three on screen.
      if (_heavy) (gateX + .47, .42),
      if (_heavy) (gateX + .94, .56),
      if (_heavy) (gateX - .47, .58),
      if (_heavy) (gateX - .94, .44),
    ];
    // The bird follows a gentle sine through the gap.
    final birdY = .5 + .09 * math.sin(t * 1.3);
    final vy = .09 * 1.3 * math.cos(t * 1.3);
    final bird = s.bird;
    if (bird != null) {
      _placeGates(map, gates, gap);
      for (var i = 0; i < s.extraBirds.length; i++) {
        final a = t * (.9 + i * .07) + i;
        final boss = i == 0;
        s.extraBirds[i].localTransform = boss
            ? (map.birdTransform(.5 + .08 * math.sin(t * .8), x: .8)
                ..scaleByDouble(2.4, 2.4, 2.4, 1))
            : map.birdTransform(
                .5 + .3 * math.sin(a),
                x: .62 + .18 * math.cos(a * 1.3),
                pitch: .2 * math.cos(a),
              );
      }
      bird.localTransform = map.birdTransform(
        birdY,
        pitch: (vy * .25).clamp(-.32, .32),
      );
      s.flap?.playbackTimeScale = 1;
      s.scene.render(
        map.camera(side: _cameraSide),
        canvas,
        viewport: Offset.zero & size,
      );
    }
    if (_clean) return;
    // 2D overlays: hitbox guides and the shield ring around the bird.
    final guide = Paint()
      ..color = const Color(0xffff3b30)
      ..strokeWidth = 1.5;
    for (final ny in [center - gap / 2, center + gap / 2]) {
      canvas.drawLine(
        Offset(size.width * gateX - 8, size.height * ny),
        Offset(size.width * (gateX + Flight.gateWidth) + 8, size.height * ny),
        guide,
      );
    }
    final at = Offset(size.width * Flight.birdX, size.height * birdY);
    canvas.drawOval(
      Rect.fromCenter(
        center: at,
        width: size.width * Flight.birdRadiusX * 2,
        height: size.height * Flight.birdRadiusY * 2,
      ),
      guide..style = PaintingStyle.stroke,
    );
    final r = size.width * .164 * (.59 + .022 * math.sin(t * 4));
    canvas.drawCircle(at, r, Paint()..color = const Color(0x337cefff));
    canvas.drawCircle(
      at,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..color = const Color(0xffc8ffff),
    );
  }

  void _placeGates(WorldMap map, List<(double, double)> gates, double gap) {
    final cap = s.capMesh, shaft = s.shaftMesh;
    if (cap == null || shaft == null) return;
    final transforms = <(ColumnPiece, vm.Matrix4)>[];
    for (final (gateX, center) in gates) {
      if (gateX > 1.05 || gateX < -Flight.gateWidth - .05) continue;
      transforms
        ..addAll(map.columnPieces(gateX, center - gap / 2, ceiling: true))
        ..addAll(map.columnPieces(gateX, center + gap / 2, ceiling: false));
    }
    while (s.gateNodes.length < transforms.length) {
      final node = Node();
      s.gateNodes.add(node);
      s.scene.add(node);
    }
    for (var i = 0; i < s.gateNodes.length; i++) {
      final node = s.gateNodes[i];
      if (i >= transforms.length) {
        node.visible = false;
        continue;
      }
      final (piece, matrix) = transforms[i];
      final mesh = piece == ColumnPiece.cap ? cap : shaft;
      if (node.mesh != mesh) node.mesh = mesh;
      node
        ..visible = true
        ..localTransform = matrix;
    }
  }

  @override
  bool shouldRepaint(_SpikePainter old) => false;
}
