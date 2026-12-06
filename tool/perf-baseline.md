# Skyglide performance baseline (2D renderer, before the 3D work)

Measured 2026-12-06 on the Honor ALI-NX1, a profile build of 1.8.0+15. The device has a Snapdragon 6 Gen 1 / Adreno 710, Android 15 and Vulkan 1.3, and its panel supports 60 and 120 Hz.

Harness: [integration_test/perf_test.dart](../integration_test/perf_test.dart)

```sh
PERF_LABEL=baseline flutter drive --profile -d <serial> \
  --driver=test_driver/perf_driver.dart --target=integration_test/perf_test.dart
```

Frame data comes from the engine's `FrameTiming` reports. The report is written to `build/perf/<label>.json`, and each scenario is also printed as a `PERF` line in the log. In the flight scenario an autopilot steers to each gate centre with bosses off. The fight scenario uses the boss pilot from `test/boss_test.dart` against guardian 1.

**The harness ran at 60 Hz.** It measured a 16.74 ms vsync interval for every scenario, with no touch input. The Honor switches refresh rate on its own: several spike windows ran at 8.37 ms (120 Hz) after a screencap or touch. To compare against 120 Hz numbers, pin the phone's refresh rate first.

## Results

All times are in milliseconds.

| Scenario | Frames | fps | Build p50 / p90 / p99 | Raster p50 / p90 / p99 | Raster worst | Frames over budget |
|---|---|---|---|---|---|---|
| Title (8 s) | 566 | 59.7 | 0.80 / 1.83 / 2.30 | 3.67 / 4.50 / 5.04 | 7.52 | 0 |
| Flight (60 s, reached score 48) | 3674 | 59.7 | 1.03 / 2.46 / 5.87 | 3.06 / 3.63 / 4.28 | 6.63 | 0 |
| Fight (30 s, guardian 1, won) | 1881 | 59.7 | 1.91 / 2.79 / 3.99 | 3.48 / 4.12 / 4.84 | 8.65 | 1 |
| Opening film (25 s) | 1585 | 59.7 | 1.53 / 2.37 / 4.25 | 4.48 / 9.42 / 11.56 | 15.88 | 0 |

## Takeaways

- **Gameplay has a lot of headroom at 60 Hz.** Build plus raster at p90 is under about 7 ms.
- **120 Hz is a separate, cheap win.** The flight and fight raster p99 of about 5 ms already fits an 8.3 ms budget. Requesting the 120 Hz display mode would double smoothness on this phone. The opening film's raster p90 of 9.4 ms would miss at 120 Hz.
- **The 3D renderer is compared against these numbers.** It must be measured at the same refresh rate.

## APK size (arm64 release)

From `flutter build apk --release --target-platform android-arm64 --analyze-size`:

| Part | Size |
|---|---|
| **APK total** | **25.5 MB (25,504,211 bytes)** |
| `lib/arm64-v8a` (engine and Dart AOT) | 15 MB |
| `flutter_assets` (webp art, fonts) | 5 MB |
| `classes.dex` | 236 KB |
| WAV cues in `res/raw` | the rest |

## Phase 1 spike: flutter_scene 0.24.6 (2026-12-06)

The spike scene is one skinned kingfisher (828 triangles, flap clip) and one moving arch gate (a capital plus shaft tiles, about 10 nodes), drawn over the 2D valley with 2D hitbox guides. It runs with `flutter run --profile --dart-define=SKYGLIDE_SPIKE=true`. All numbers are from the Honor at 60 Hz.

| Variant | Build p90 | Raster p90 | Notes |
|---|---|---|---|
| 13 materials per bird, 5 + 4 per column piece | 6.0 | 8.2 | The draw calls dominate. |
| Vertex colours: 1 material per bird, 2 per piece | 3.7–4.0 | 2.1–2.4 | MSAA at full resolution (the tier "high" default). |
| Same, with a sun light and exposure 1.25 | 3.7–3.9 | 2.0–2.4 | This is the look-gate build. |
| Impeller forced to OpenGL ES | 3.0 | 9.0 (at 120 Hz) | The 3D layer works, and AA falls back to FXAA. |

All times are in milliseconds.

- **Lowering resolution doesn't help.** Once the draw calls were cut, render scales of 0.75 and 0.6 brought no gain.
- **Compared with the 2D flight baseline,** UI-thread build goes up about 1.3 ms and raster goes down about 1.3 ms. This is the spike scene only. The full game scene is measured in Phase 2.
- **The first frames stall.** Raster p99 reaches about 40 ms on the very first frames even with `scene.warmUp`, so this must happen behind the title screen.
- **Failure modes:**
  - With OpenGL ES the 3D layer renders, so it is supported.
  - With Impeller off, `Scene()` throws synchronously from `gpuContext` with "Flutter GPU requires the Impeller rendering backend". The app survives if the call is caught. The capability probe must touch `gpuContext` inside try/catch before it builds any Scene, then run the pixel probe. The probe reads back `drawn(241,33,33,255)` on Vulkan and GLES.
- **Alignment holds.** Gate lips sit on the hitbox lines and the bird sits inside the hitbox ellipse. The z = 0 back-plane rule works under perspective. flutter_scene's view is left-handed (screen right is -x with the camera on +z), and `WorldMap` handles that.
- **APK grows by 2.8 MB,** from 25.5 to 28.3 MB arm64. About 3 MB of that is flutter_scene shader and lighting assets; the models are about 95 KB.

### Heavy load: 3 gates on screen and 12 skinned birds

This is close to a busy fight. The gates are spaced like the ribbon and echo courses, each bird has 1 material, and each column piece has 2. Run it with `--dart-define=SPIKE_HEAVY=true`. Times are p90 in milliseconds.

| AA / scale | Build p90 | Raster p90 |
|---|---|---|
| MSAA, scale 1 | 9.9–10.0 | 14.8–15.5 |
| MSAA, scale 0.75 | 7.8–10.2 | 12.1–12.3 |
| FXAA, scale 1 | 9.7–10.4 | 12.6–12.9 |
| FXAA, scale 0.6 | 10.0–10.3 | 6.5 |

- **Raster cost scales with draw calls and resolution.** About 84 draw calls (column pieces dominate) push MSAA at full resolution near the 16.7 ms budget. FXAA at scale 0.6 brings raster down to 6.5 ms.
- **Build cost now matters.** UI-thread build p90 is about 10 ms. That is 3D encoding plus skinning for 12 rigs, and it adds to the game's own work (about 2.5 ms p90). A 60 Hz frame fits with roughly 4 ms to spare. 120 Hz (8.3 ms) is out of reach for 3D in busy scenes.
- **Optimisations not yet applied:**
  - Merge each column into one mesh (a cap and its shafts), or use `InstancedMesh`. That cuts about 72 column draw calls to about 12.
  - Make the chicks rigid, unskinned meshes with node-level bobbing.
  - Default to FXAA at about 0.75 scale on high-end devices, plus adaptive render scale (`renderQuality.adaptive`).
- **The 2D renderer is lighter in every scenario.** Its build plus raster p90 is under 7 ms, and it could run at 120 Hz.
