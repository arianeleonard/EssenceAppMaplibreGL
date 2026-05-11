import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' show Point;

import 'package:app/presentation/map/station_badge_painter.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// Top-level function required by [compute]. Builds a slim GeoJSON
/// FeatureCollection containing only the properties needed by the map layers
/// ('stationId' and 'badgeKey'), stripping the badge-generation fields that
/// are only needed by [StationBadgePainter].
Map<String, dynamic> _buildSlimGeoJson(List<dynamic> features) {
  final slimFeatures = features.map((f) {
    final feature = f as Map<String, dynamic>;
    final props = feature['properties'] as Map<String, dynamic>;
    return {
      'type': 'Feature',
      'geometry': feature['geometry'],
      'properties': {
        'stationId': props['stationId'],
        'badgeKey': props['badgeKey'],
        // Required for cluster min-price aggregation.
        'minPrice': props['minPrice'],
      },
    };
  }).toList();
  return {'type': 'FeatureCollection', 'features': slimFeatures};
}

/// The setup lifecycle of the MapLibre map.
///
/// - [idle]: initial state, before [MapController.onMapCreated] fires.
/// - [loading]: controller created but style not yet loaded.
/// - [ready]: style loaded and all layers are initialised successfully.
/// - [error]: a fatal error occurred during source/layer initialisation.
enum MapSetupState { idle, loading, ready, error }

/// Handles all MapLibre map setup and interaction for the station map.
///
/// Responsibilities:
/// - Manage the map setup lifecycle via [MapSetupState]
/// - Add the GeoJSON source and all layers once the style has loaded
/// - Register badge images via [StationBadgePainter] and push GeoJSON updates
/// - Detect taps and dispatch station/cluster events to callers
/// - Handle user-location centering
///
/// The page is responsible for owning the [MapController], wiring
/// [onMapCreated] and [onStyleLoadedCallback] to the [MaplibreMap] widget,
/// and calling [updateStations] whenever the data changes.
class MapController {
  static const String sourceId = 'stations-source';
  static const String _layerClustersCircle = 'clusters-circle';
  static const String _layerClustersLabel = 'clusters-label';
  static const String _layerStationsBadge = 'stations-badge';

  /// Called when the user taps an individual station badge.
  final void Function(int stationId) onStationTapped;

  /// Called when the user taps empty map space (no feature hit).
  final void Function() onMapTappedEmpty;

  /// Called whenever the loading state changes. Passes `true` when a source
  /// update starts (after the 400 ms debounce), `false` when it completes.
  final void Function(bool isLoading) onLoadingChanged;

  MapSetupState _setupState = MapSetupState.idle;

  /// The current map setup lifecycle state.
  MapSetupState get setupState => _setupState;

  MaplibreMapController? _maplibreController;
  final StationBadgePainter _badgePainter = StationBadgePainter();

  /// Incremented on each [updateStations] call. A stale async update compares
  /// its captured value against this and bails out if they diverge, preventing
  /// an older update from overwriting a newer one.
  int _updateGeneration = 0;

  Timer? _loadingTimer;

  MapController({
    required this.onStationTapped,
    required this.onMapTappedEmpty,
    required this.onLoadingChanged,
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Lifecycle
  // ──────────────────────────────────────────────────────────────────────────

  /// Must be passed as [MaplibreMap.onMapCreated].
  void onMapCreated(MaplibreMapController controller) {
    _maplibreController = controller;
    _setupState = MapSetupState.loading;
  }

  /// Must be passed as [MaplibreMap.onStyleLoadedCallback].
  ///
  /// Adds the GeoJSON source and the three map layers. On success the state
  /// transitions to [MapSetupState.ready]; on source failure it transitions to
  /// [MapSetupState.error] and returns early.
  ///
  /// [clusterMaxZoom] controls the zoom level above which individual pins are
  /// shown instead of clusters. Defaults to 14.
  Future<void> onStyleLoaded({int clusterMaxZoom = 14}) async {
    if (_setupState == MapSetupState.ready) return;
    final controller = _maplibreController;
    if (controller == null) return;

    final initSw = Stopwatch()..start();
    developer.Timeline.startSync('Map.initialLoad');

    try {
      await controller.addSource(
        sourceId,
        GeojsonSourceProperties(
          data: <String, dynamic>{
            'type': 'FeatureCollection',
            'features': <dynamic>[],
          },
          cluster: true,
          clusterMaxZoom: clusterMaxZoom.toDouble(),
          clusterRadius: 50,
          // Aggregate the minimum price across all points in each cluster.
          // 9999.0 is the sentinel used for stations with no price for the
          // selected fuel type, so they never win against a priced station.
          clusterProperties: {
            'minPrice': [
              [
                'min',
                ['accumulated'],
                ['get', 'minPrice'],
              ],
              ['get', 'minPrice'],
            ],
          },
        ),
      );
      debugPrint('[MapController] addSource done');
    } catch (e, stack) {
      debugPrint('[MapController] ERROR during addSource: $e\n$stack');
      _setupState = MapSetupState.error;
      developer.Timeline.finishSync();
      return;
    }

    // Layer 1 — cluster background circles.
    try {
      await controller.addCircleLayer(
        sourceId,
        _layerClustersCircle,
        CircleLayerProperties(
          // Progressive sizing: 20 dp base, 30 dp for 10+, 40 dp for 50+ stations.
          circleRadius: [
            'step',
            ['get', 'point_count'],
            20.0,
            10,
            30.0,
            50,
            40.0,
          ],
          // Progressive colour: medium → dark → darkest blue.
          circleColor: [
            'step',
            ['get', 'point_count'],
            '#2563eb',
            10,
            '#1d4ed8',
            50,
            '#1e3a8a',
          ],
        ),
        filter: ['has', 'point_count'],
        enableInteraction: false,
      );
    } catch (e, stack) {
      debugPrint(
        '[MapController] ERROR adding clusters circle layer: $e\n$stack',
      );
    }

    // Layer 2 — cluster count label.
    try {
      await controller.addSymbolLayer(
        sourceId,
        _layerClustersLabel,
        SymbolLayerProperties(
          // Show the minimum price for the selected fuel type across all
          // stations in the cluster. Falls back to 'N/D' when no station
          // in the cluster has a price (all sentinels are >= 9999).
          textField: [
            'concat',
            [
              'case',
              [
                '>=',
                ['get', 'minPrice'],
                9999.0,
              ],
              'N/D',
              [
                'concat',
                [
                  'to-string',
                  ['get', 'minPrice'],
                ],
                '¢',
              ],
            ],
            '\n',
            [
              'to-string',
              ['get', 'point_count'],
            ],
          ],
          textColor: '#ffffff',
          textSize: 11.0,
          textAllowOverlap: true,
          textIgnorePlacement: true,
        ),
        filter: ['has', 'point_count'],
        enableInteraction: false,
      );
    } catch (e, stack) {
      debugPrint(
        '[MapController] ERROR adding clusters label layer: $e\n$stack',
      );
    }

    // Layer 3 — station badge (pre-rendered price badge per unique price value).
    try {
      await controller.addSymbolLayer(
        sourceId,
        _layerStationsBadge,
        SymbolLayerProperties(
          iconImage: ['get', 'badgeKey'],
          iconAnchor: 'bottom',
          iconAllowOverlap: false,
          iconIgnorePlacement: false,
        ),
        filter: [
          '!',
          ['has', 'point_count'],
        ],
        enableInteraction: false,
      );
    } catch (e, stack) {
      debugPrint(
        '[MapController] ERROR adding station badge layer: $e\n$stack',
      );
    }

    _setupState = MapSetupState.ready;
    developer.Timeline.finishSync();
    debugPrint('[Perf] Map.initialLoad: ${initSw.elapsedMilliseconds}ms');
  }

  /// Releases resources. Call from [State.dispose].
  void dispose() {
    _loadingTimer?.cancel();
    _badgePainter.reset();
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Public API
  // ──────────────────────────────────────────────────────────────────────────

  /// Updates the map source with new station data.
  ///
  /// [geoJson] must be the full-featured GeoJSON map (including badge-generation
  /// fields) as returned by [MapPageViewModel.buildGeoJson]. The slim GeoJSON
  /// written to the map source is built in a background isolate concurrently
  /// with badge registration.
  ///
  /// Returns immediately if the map is not yet [MapSetupState.ready].
  /// Calls are guarded by an update-generation counter: if a newer call arrives
  /// while badge images are still being rendered, the older call bails out.
  Future<void> updateStations(Map<String, dynamic> geoJson) async {
    final controller = _maplibreController;
    if (controller == null || _setupState != MapSetupState.ready) {
      debugPrint(
        '[MapController] updateStations skipped: '
        'controller=${controller != null}, state=$_setupState',
      );
      return;
    }

    final generation = ++_updateGeneration;
    final sw = Stopwatch()..start();
    developer.Timeline.startSync(
      'MapSource.update',
      arguments: {
        'featureCount': (geoJson['features'] as List?)?.length ?? 0,
        'generation': generation,
      },
    );

    try {
      // Show the loading overlay only if the update takes longer than 400 ms.
      _loadingTimer = Timer(const Duration(milliseconds: 400), () {
        onLoadingChanged(true);
      });

      // Start slim-GeoJSON build in a background isolate immediately so its
      // object-allocation + jsonEncode work overlaps with badge registration.
      final slimGeoJsonFuture = compute(
        _buildSlimGeoJson,
        geoJson['features'] as List<dynamic>,
      );

      // Register any badge images not yet uploaded to the controller.
      final badgeSw = Stopwatch()..start();
      developer.Timeline.startSync('MapSource.registerBadges');
      await _badgePainter.registerMissingBadges(geoJson, controller);
      developer.Timeline.finishSync();
      debugPrint(
        '[Perf] MapSource.registerBadges g$generation: '
        '${badgeSw.elapsedMilliseconds}ms',
      );

      // Bail out if a newer update started while we were building badges.
      if (generation != _updateGeneration) {
        debugPrint(
          '[MapController] updateStations g$generation: '
          'superseded by g$_updateGeneration — skipping setGeoJsonSource',
        );
        return;
      }

      final geoSw = Stopwatch()..start();
      developer.Timeline.startSync('MapSource.setGeoJson');
      final slimGeoJson = await slimGeoJsonFuture;
      await controller.setGeoJsonSource(sourceId, slimGeoJson);
      developer.Timeline.finishSync();
      debugPrint(
        '[Perf] MapSource.setGeoJson g$generation: '
        '${geoSw.elapsedMilliseconds}ms',
      );
    } catch (e, stack) {
      debugPrint(
        '[MapController] updateStations g$generation ERROR: $e\n$stack',
      );
    } finally {
      developer.Timeline.finishSync();
      debugPrint(
        '[Perf] MapSource.update g$generation total: '
        '${sw.elapsedMilliseconds}ms',
      );
      _loadingTimer?.cancel();
      _loadingTimer = null;
      onLoadingChanged(false);
    }
  }

  /// Handles a raw map tap. Queries rendered features at [point] and dispatches
  /// [onStationTapped], [onMapTappedEmpty], or a cluster zoom-in animation.
  ///
  /// Must be passed as [MaplibreMap.onMapClick].
  Future<void> onMapClick(Point<double> point, LatLng latLng) async {
    final controller = _maplibreController;
    if (controller == null) return;

    try {
      const double slop = 20.0;
      final rect = Rect.fromLTRB(
        point.x - slop,
        point.y - slop,
        point.x + slop,
        point.y + slop,
      );
      debugPrint('[MapController] onMapClick at (${point.x},${point.y})');
      final features = await controller.queryRenderedFeaturesInRect(rect, [
        _layerClustersCircle,
        _layerStationsBadge,
      ], null);
      debugPrint(
        '[MapController] queryRenderedFeaturesInRect: '
        '${features.length} features',
      );

      if (features.isEmpty) {
        onMapTappedEmpty();
        return;
      }

      final feature = features.first;
      final properties = feature['properties'] as Map<String, dynamic>?;
      final pointCount = properties?['point_count'];

      if (pointCount != null) {
        // Cluster tapped — zoom in.
        final geometry = feature['geometry'] as Map<String, dynamic>?;
        final coords = geometry?['coordinates'] as List<dynamic>?;
        if (coords != null && coords.length >= 2) {
          final lng = (coords[0] as num).toDouble();
          final lat = (coords[1] as num).toDouble();
          await controller.animateCamera(
            CameraUpdate.newLatLngZoom(
              LatLng(lat, lng),
              (controller.cameraPosition?.zoom ?? 5) + 2,
            ),
          );
        }
      } else {
        // Individual station tapped.
        final rawId = properties?['stationId'];
        debugPrint('[MapController] stationId=$rawId (${rawId.runtimeType})');
        if (rawId != null) {
          final int id;
          if (rawId is num) {
            id = rawId.toInt();
          } else {
            id = int.tryParse(rawId.toString()) ?? -1;
          }
          if (id >= 0) onStationTapped(id);
        }
      }
    } catch (e, stack) {
      debugPrint('[MapController] onMapClick ERROR: $e\n$stack');
    }
  }

  /// Requests location permission and animates the camera to the user's
  /// current position at zoom 12. Silently stays at the default view on
  /// permission denial or location error.
  Future<void> centerOnUserLocation() async {
    final controller = _maplibreController;
    if (controller == null) return;

    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.reduced,
        ),
      );
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(
          LatLng(position.latitude, position.longitude),
          12,
        ),
      );
    } catch (_) {
      // Stay at the default Quebec province view.
    }
  }
}
