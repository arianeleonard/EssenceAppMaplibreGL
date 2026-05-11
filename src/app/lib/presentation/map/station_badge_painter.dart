import 'dart:developer' as developer;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// Generates and caches composite price-badge PNG bitmaps for the map's
/// [SymbolLayer]. Each badge is a colored rounded rectangle with a gas-pump
/// icon on the left and the price text on the right.
///
/// Call [registerMissingBadges] before each [setGeoJsonSource] to ensure every
/// badge key referenced by the GeoJSON features is already uploaded to the
/// [MaplibreMapController]. Previously registered keys are skipped.
class StationBadgePainter {
  final Set<String> _registeredKeys = {};

  /// Maximum number of badge images kept in the MapLibre controller.
  /// When the limit is reached the cache is cleared so stale images do not
  /// accumulate indefinitely.
  static const int _maxCacheSize = 300;

  static const List<Color> _categoryColors = [
    Color(0xFF15803d), // green-700  — cheapest quartile
    Color(0xFFd97706), // amber-600  — second quartile
    Color(0xFFea580c), // orange-600 — third quartile
    Color(0xFFdc2626), // red-600    — most expensive quartile
  ];

  static ui.Image? _cachedGasIcon;

  static Future<ui.Image?> _getGasIcon() async {
    if (_cachedGasIcon != null) return _cachedGasIcon;
    try {
      final byteData = await rootBundle.load('assets/default_gas_icon.png');
      final codec = await ui.instantiateImageCodec(
        byteData.buffer.asUint8List(),
      );
      final frame = await codec.getNextFrame();
      _cachedGasIcon = frame.image;
    } catch (_) {}
    return _cachedGasIcon;
  }

  /// Clears the cache. Call this when the map controller is recycled.
  void reset() => _registeredKeys.clear();

  /// Ensures every badge key referenced by [geoJson] features is uploaded to
  /// [controller]. Missing badges are generated and uploaded; known keys are
  /// skipped. The N/D badge is always guaranteed to exist.
  Future<void> registerMissingBadges(
    Map<String, dynamic> geoJson,
    MaplibreMapController controller,
  ) async {
    final features = geoJson['features'] as List<dynamic>;

    // Evict cache if it has grown beyond the limit.
    if (_registeredKeys.length >= _maxCacheSize) {
      _registeredKeys.clear();
    }

    // Collect unique properties maps for keys not yet registered.
    final Map<String, Map<String, dynamic>> toRegister = {};
    for (final f in features) {
      final props =
          (f as Map<String, dynamic>)['properties'] as Map<String, dynamic>;
      final key = props['badgeKey'] as String;
      if (!_registeredKeys.contains(key) && !toRegister.containsKey(key)) {
        toRegister[key] = props;
      }
    }
    // Always ensure the N/D badge.
    if (!_registeredKeys.contains('badge_nd') &&
        !toRegister.containsKey('badge_nd')) {
      toRegister['badge_nd'] = {
        'priceText': 'N/D',
        'priceCategory': 0,
        'hasPrice': false,
      };
    }

    if (toRegister.isEmpty) return;
    debugPrint(
      '[Perf] BadgePainter: registering ${toRegister.length} new badges',
    );
    developer.Timeline.startSync(
      'BadgePainter.registerMissingBadges',
      arguments: {'newBadges': toRegister.length},
    );
    final totalSw = Stopwatch()..start();

    // Build badge images in parallel batches. A single giant Future.wait with
    // 100+ tasks floods the raster thread and starves the event loop for
    // ~500ms. Batching in groups of 15 keeps each batch under ~200ms of raster
    // pressure while still being much faster than fully sequential rendering.
    developer.Timeline.startSync('BadgePainter.buildImages');
    final renderSw = Stopwatch()..start();
    const renderBatchSize = 15;
    final entries = toRegister.entries.toList();
    final rendered = <(String, Uint8List)>[];
    for (var i = 0; i < entries.length; i += renderBatchSize) {
      final batch = entries.sublist(
        i,
        (i + renderBatchSize).clamp(0, entries.length),
      );
      final batchResults = await Future.wait(
        batch.map((entry) async {
          final key = entry.key;
          final props = entry.value;
          final hasPrice = props['hasPrice'] as bool;
          final priceText = props['priceText'] as String;
          final priceCategory = hasPrice
              ? (props['priceCategory'] as num).toInt()
              : 0;
          final color = hasPrice
              ? _categoryColors[priceCategory]
              : const Color(0xFF9CA3AF);
          final badgeSw = Stopwatch()..start();
          final bytes = await _buildBadgeImage(priceText, color);
          debugPrint(
            '[Perf] badge "$key" render: ${badgeSw.elapsedMilliseconds}ms',
          );
          return (key, bytes);
        }),
      );
      rendered.addAll(batchResults);
    }
    developer.Timeline.finishSync();
    debugPrint(
      '[Perf] BadgePainter.buildImages: ${renderSw.elapsedMilliseconds}ms for ${rendered.length} badges (batched parallel)',
    );

    developer.Timeline.startSync('BadgePainter.uploadImages');
    final uploadSw = Stopwatch()..start();
    // Upload all badge images in parallel. Platform channel calls are queued
    // on the platform thread and can be dispatched concurrently from Dart.
    // Yield every 5 completions to keep the event loop responsive.
    const uploadBatchSize = 5;
    for (var i = 0; i < rendered.length; i += uploadBatchSize) {
      final batch = rendered.sublist(
        i,
        (i + uploadBatchSize).clamp(0, rendered.length),
      );
      await Future.wait(
        batch.map((entry) async {
          final (key, bytes) = entry;
          await controller.addImage(key, bytes);
          _registeredKeys.add(key);
        }),
      );
      // Yield to the event loop between batches so frames and timers are not
      // starved during a large initial upload (100+ images).
      if (i + uploadBatchSize < rendered.length) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    developer.Timeline.finishSync();
    debugPrint(
      '[Perf] BadgePainter.uploadImages: ${uploadSw.elapsedMilliseconds}ms for ${rendered.length} badges (parallel batches)',
    );

    developer.Timeline.finishSync();
    debugPrint(
      '[Perf] BadgePainter total: ${totalSw.elapsedMilliseconds}ms for ${toRegister.length} badges',
    );
  }

  /// Renders a complete pin badge as a PNG bitmap at 2× density:
  /// a colored rounded rectangle containing a gas pump icon on the left
  /// and the price text on the right.
  static Future<Uint8List> _buildBadgeImage(
    String priceText,
    Color bgColor,
  ) async {
    const double scale = 2.0;
    const double iconW = 12.0;
    const double iconH = 15.0;
    const double gap = 5.0;
    const double hPad = 10.0;
    const double vPad = 6.0;
    const double radius = 9.0;
    const double fontSize = 12.0;

    final textPainter = TextPainter(
      text: TextSpan(
        text: priceText,
        style: const TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final double textW = textPainter.width;
    final double textH = textPainter.height;
    final double h = vPad * 2 + textH.clamp(iconH, double.infinity);
    // Minimum width keeps badge dimensions consistent across different price
    // string lengths (e.g. '9.9¢' vs '199.9¢').
    const double minW = 64.0;
    // Downward pointer triangle height (logical px).
    const double tipH = 8.0;
    final double w = (hPad + iconW + gap + textW + hPad).clamp(
      minW,
      double.infinity,
    );
    final double totalH = h + tipH;

    final int pw = (w * scale).ceil();
    final int ph = (totalH * scale).ceil();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, pw.toDouble(), ph.toDouble()),
    );
    canvas.scale(scale);

    // Background.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, w, h),
        const Radius.circular(radius),
      ),
      Paint()..color = bgColor,
    );

    // Downward pointer triangle anchored at the bottom centre of the badge.
    // Combined with iconAnchor: 'bottom' in the symbol layer, the tip of the
    // triangle points to the exact station coordinate on the map.
    final tipCx = w / 2;
    canvas.drawPath(
      Path()
        ..moveTo(tipCx - 7, h)
        ..lineTo(tipCx + 7, h)
        ..lineTo(tipCx, h + tipH)
        ..close(),
      Paint()..color = bgColor,
    );

    // Gas pump icon from asset.
    final ix = hPad;
    final iy = (h - iconH) / 2;
    final gasIcon = await _getGasIcon();
    if (gasIcon != null) {
      canvas.drawImageRect(
        gasIcon,
        Rect.fromLTWH(
          0,
          0,
          gasIcon.width.toDouble(),
          gasIcon.height.toDouble(),
        ),
        Rect.fromLTWH(ix, iy, iconW, iconH),
        Paint(),
      );
    }

    // Price text.
    textPainter.paint(canvas, Offset(hPad + iconW + gap, (h - textH) / 2));

    final picture = recorder.endRecording();
    final img = await picture.toImage(pw, ph);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }
}
