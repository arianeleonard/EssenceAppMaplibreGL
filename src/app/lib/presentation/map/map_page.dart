import 'package:app/business/stations/fuel_type.dart';
import 'package:app/presentation/map/map_controller.dart';
import 'package:app/presentation/map/map_page_viewmodel.dart';
import 'package:app/presentation/map/widgets/fuel_type_filter_bar.dart';
import 'package:app/presentation/map/widgets/station_detail_sheet.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  late final MapPageViewModel _viewModel;
  late final MapController _mapController;

  bool _isUpdatingMap = false;

  /// Tracks the last rendered state to avoid redundant GeoJSON builds.
  FuelType? _lastRenderedFuelType;
  int _lastRenderedStationCount = -1;

  // Quebec province fallback camera position.
  static const CameraPosition _quebecCamera = CameraPosition(
    target: LatLng(53.0, -70.0),
    zoom: 5.0,
  );

  @override
  void initState() {
    super.initState();
    _viewModel = MapPageViewModel();
    _mapController = MapController(
      onStationTapped: _onStationTapped,
      onMapTappedEmpty: () => _viewModel.selectStation(null),
      onLoadingChanged: (loading) {
        if (mounted) setState(() => _isUpdatingMap = loading);
      },
    );
    _viewModel.addListener(_onViewModelChanged);
  }

  @override
  void dispose() {
    _viewModel.removeListener(_onViewModelChanged);
    _viewModel.dispose();
    _mapController.dispose();
    super.dispose();
  }

  // ──────────────────────────────────────────────────────────────────────────
  // ViewModel listener
  // ──────────────────────────────────────────────────────────────────────────

  void _onViewModelChanged() {
    setState(() {});
    final fuelType = _viewModel.selectedFuelType;
    final stationCount = _viewModel.stations.length;
    if (fuelType != _lastRenderedFuelType ||
        stationCount != _lastRenderedStationCount) {
      _lastRenderedFuelType = fuelType;
      _lastRenderedStationCount = stationCount;
      // Intentionally unawaited — generation guard in MapController handles
      // concurrent calls.
      _updateMapSource();
    }
  }

  Future<void> _updateMapSource() async {
    final stations = _viewModel.stations;
    final fuelType = _viewModel.selectedFuelType;
    final geoJson = _viewModel.buildGeoJson(stations, fuelType);
    await _mapController.updateStations(geoJson);
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Station tap / bottom sheet
  // ──────────────────────────────────────────────────────────────────────────

  void _onStationTapped(int stationId) {
    if (!mounted) return;
    _viewModel.selectStation(stationId);
    final station = _viewModel.selectedStation;
    if (station == null) return;
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StationDetailSheet(
        station: station,
        lastUpdated: _viewModel.lastUpdated,
      ),
    ).whenComplete(() => _viewModel.selectStation(null));
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Map lifecycle
  // ──────────────────────────────────────────────────────────────────────────

  Future<void> _onStyleLoaded() async {
    // Read cluster_max_zoom from Firebase Remote Config (default: 14).
    // Returns 0 when the key is not yet fetched; fall back to 14 in that case.
    final remoteMaxZoom = FirebaseRemoteConfig.instance.getInt(
      'cluster_max_zoom',
    );
    final clusterMaxZoom = remoteMaxZoom > 0 ? remoteMaxZoom : 14;

    await _mapController.onStyleLoaded(clusterMaxZoom: clusterMaxZoom);
    // Load initial station data now that the map is ready.
    await _updateMapSource();
    // Best-effort: centre on user location after initial data is rendered.
    await _mapController.centerOnUserLocation();
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Build
  // ──────────────────────────────────────────────────────────────────────────

  String get _mapStyleUrl {
    final apiKey = dotenv.env['MAPTILER_API_KEY'] ?? '';
    if (apiKey.isEmpty) {
      debugPrint(
        '[MapPage] WARNING: MAPTILER_API_KEY is not set. '
        'Falling back to OpenStreetMap raster tiles.',
      );
      return 'https://demotiles.maplibre.org/style.json';
    }
    return 'https://api.maptiler.com/maps/streets/style.json?key=$apiKey';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          MaplibreMap(
            styleString: _mapStyleUrl,
            initialCameraPosition: _quebecCamera,
            onMapCreated: _mapController.onMapCreated,
            onStyleLoadedCallback: _onStyleLoaded,
            myLocationEnabled: true,
            myLocationTrackingMode: MyLocationTrackingMode.none,
            // Do not let annotation layers consume taps — all taps are handled
            // via onMapClick + queryRenderedFeaturesInRect in MapController.
            annotationConsumeTapEvents: const [AnnotationType.fill],
            onMapClick: _mapController.onMapClick,
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 0,
            right: 0,
            child: FuelTypeFilterBar(
              selectedFuelType: _viewModel.selectedFuelType,
              onFuelTypeSelected: _viewModel.selectFuelType,
            ),
          ),
          Positioned(
            right: 12,
            bottom: MediaQuery.of(context).padding.bottom + 16,
            child: FloatingActionButton.small(
              heroTag: 'my_location',
              backgroundColor: Colors.white,
              foregroundColor: Colors.black87,
              elevation: 4,
              onPressed: _mapController.centerOnUserLocation,
              child: const Icon(Icons.my_location),
            ),
          ),
          if (_isUpdatingMap)
            const Positioned.fill(
              child: ColoredBox(
                color: Colors.black26,
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }
}
