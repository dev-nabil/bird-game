import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../flight.dart';

enum ColumnPiece { cap, shaft }

/// Maps the game's normalized coordinates (x across the width, y down the
/// height, both 0..1, as used by [Flight]) to the 3D world.
///
/// World units: the screen is 1.0 tall, y is up, and z = 0 is the collision
/// plane. flutter_scene's view is left-handed: with the camera on +z, screen
/// right is world -x, so x = -(nx - .5) * aspect and models that face +x are
/// turned half a turn about y to face screen right. The camera looks down -z from
/// [distance] with a [fovY] vertical field of view, so the z = 0 plane fills
/// the screen exactly and anything drawn there lines up with the hitboxes.
/// Gate pieces extend from z = 0 towards the camera: under perspective the
/// nearer faces project away from the screen centre, so the edge nearest a
/// gap is always the z = 0 edge.
class WorldMap {
  WorldMap(Size size) : aspect = size.width / size.height;
  final double aspect;

  static const fovY = 30 * math.pi / 180;
  static final distance = .5 / math.tan(fovY / 2);

  /// Model units per gate width in the Blender column pieces.
  static const capHeight = .69;

  /// The kingfisher GLB is about 1.25 units from tail to beak.
  static const birdModelLength = 1.25;

  /// On-screen bird length as a share of the screen width.
  static const birdLength = .23;

  double get gateWidth => Flight.gateWidth * aspect;

  vm.Vector3 world(double nx, double ny, [double z = 0]) =>
      vm.Vector3(-(nx - .5) * aspect, .5 - ny, z);

  /// Maps a world point at depth z = 0 back to normalized screen space.
  (double, double) normalized(vm.Vector3 p) => (.5 - p.x / aspect, .5 - p.y);

  PerspectiveCamera camera({double side = 1}) => PerspectiveCamera(
    fovRadiansY: fovY,
    position: vm.Vector3(0, 0, side * distance),
    target: vm.Vector3.zero(),
    up: vm.Vector3(0, 1, 0),
    fovNear: .05,
    fovFar: 10,
  );

  /// The bird at [Flight.birdX], nose pitched down by [pitch] radians (the
  /// 2D renderer's `verticalSpeed * .25`, positive when descending).
  vm.Matrix4 birdTransform(
    double ny, {
    double pitch = 0,
    double x = Flight.birdX,
  }) {
    final s = birdLength * aspect / birdModelLength;
    // The model's nose (+x) turns to world -x (screen right); a positive
    // z rotation then tips it towards -y (screen down).
    return vm.Matrix4.translation(world(x, ny))
      ..rotateZ(pitch)
      ..rotateY(math.pi)
      ..scaleByDouble(s, s, s, 1);
  }

  /// Column pieces for one side of a gate whose left edge is at [gateX]
  /// and whose lip (the gap edge) is at [lipY]. The ceiling column is the
  /// floor column turned 180 degrees about the view axis, which keeps the
  /// triangle winding intact.
  List<(ColumnPiece, vm.Matrix4)> columnPieces(
    double gateX,
    double lipY, {
    required bool ceiling,
  }) {
    final w = gateWidth;
    final lip = world(gateX + Flight.gateWidth / 2, lipY);
    final sign = ceiling ? 1.0 : -1.0;
    // Distance from the lip to the screen edge, in gate widths.
    final reach = (ceiling ? .5 - lip.y : lip.y + .5) / w;
    vm.Matrix4 at(double offset) {
      final m = vm.Matrix4.translation(
        lip + vm.Vector3(0, sign * offset * w, 0),
      );
      if (ceiling) m.rotateZ(math.pi);
      return m..scaleByDouble(w, w, w, 1);
    }

    final out = <(ColumnPiece, vm.Matrix4)>[(ColumnPiece.cap, at(0))];
    for (var k = capHeight; k < reach + .2; k += 1) {
      out.add((ColumnPiece.shaft, at(k)));
    }
    return out;
  }
}
