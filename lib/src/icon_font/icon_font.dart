/// SVG → TrueType (including COLR/CPAL) and TrueType → RGBA/PNG.
///
/// Only Dart SDK imports; usable on the VM and in the browser. File I/O belongs
/// to the caller. See README.md in this directory for the supported SVG subset.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

part 'geometry.dart';
part 'svg.dart';
part 'truetype.dart';
part 'raster.dart';
part 'theme.dart';
