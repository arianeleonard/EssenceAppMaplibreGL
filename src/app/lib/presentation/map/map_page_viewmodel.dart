import 'package:app/business/stations/fuel_type.dart';
import 'package:app/business/stations/station.dart';
import 'package:app/business/stations/stations_service.dart';
import 'package:app/presentation/mvvm/view_model.dart';
import 'package:get_it/get_it.dart';

class MapPageViewModel extends ViewModel {
  final _stationsService = GetIt.I<StationsService>();

  /// MapPage is a plain StatefulWidget (not MvvmWidget), so the property-
  /// tracking recording system is never active. Override to ensure every
  /// property change unconditionally calls notifyListeners().
  @override
  void notifyPropertyChanged(String propertyName) => notifyListeners();

  FuelType get selectedFuelType => get('selectedFuelType', FuelType.regular);

  List<Station> get stations => getFromStream(
    'stations',
    () => _stationsService.stationsStream,
    <Station>[],
  );

  int? get selectedStationId => get<int?>('selectedStationId', null);

  Station? get selectedStation {
    final id = selectedStationId;
    if (id == null) return null;
    return stations.where((s) => s.id == id).firstOrNull;
  }

  DateTime? get lastUpdated => _stationsService.lastUpdated;

  void selectFuelType(FuelType fuelType) => set('selectedFuelType', fuelType);

  void selectStation(int? id) => set('selectedStationId', id);

  /// Builds a GeoJSON FeatureCollection map from [stations] for the given
  /// [fuelType]. Each feature carries:
  /// - `stationId`: the station's [Station.id]
  /// - `priceText`: formatted price string (e.g. "189.9¢") or "N/D"
  /// - `priceCategory`: 0=green (cheapest quartile) … 3=red (most expensive)
  /// - `hasPrice`: true when [fuelType] is available at this station
  ///
  /// Categories are quartiles computed only from prices of [fuelType], so
  /// Régulier, Super, and Diesel are each ranked against themselves.
  Map<String, dynamic> buildGeoJson(List<Station> stations, FuelType fuelType) {
    final availablePrices = stations
        .map((s) => s.priceFor(fuelType))
        .where((p) => p != null && p.isAvailable)
        .map((p) => p!.priceInCents)
        .toList();

    // Sort prices and derive quartile thresholds for this fuel type only.
    final sortedPrices = List<double>.from(availablePrices)..sort();
    double quartile(double p) {
      if (sortedPrices.isEmpty) return 0;
      final idx = p * (sortedPrices.length - 1);
      final lo = sortedPrices[idx.floor()];
      final hi = sortedPrices[idx.ceil()];
      return lo + (hi - lo) * (idx - idx.floor());
    }

    final q1 = quartile(0.25);
    final q2 = quartile(0.50);
    final q3 = quartile(0.75);

    final features = stations.map((station) {
      final price = station.priceFor(fuelType);
      final isAvailable = price?.isAvailable ?? false;

      // 0 = green (cheapest), 1 = yellow, 2 = orange, 3 = red (most expensive).
      int priceCategory = 0;
      if (isAvailable) {
        final cents = price!.priceInCents;
        if (cents > q3) {
          priceCategory = 3;
        } else if (cents > q2) {
          priceCategory = 2;
        } else if (cents > q1) {
          priceCategory = 1;
        } else {
          priceCategory = 0;
        }
      }

      return {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [station.lng, station.lat],
        },
        'properties': {
          'stationId': station.id,
          'priceText': isAvailable
              ? '${price!.priceInCents.toStringAsFixed(1)}¢'
              : 'N/D',
          'priceCategory': priceCategory,
          'hasPrice': isAvailable,
          // Used by cluster aggregation to compute the min price across a
          // cluster. 9999.0 is a sentinel for stations with no price so they
          // never become the minimum of a cluster that has priced stations.
          'minPrice': isAvailable ? price!.priceInCents : 9999.0,
          // Stable key encodes both category and price so each badge variant
          // gets its own pre-rendered bitmap.
          'badgeKey': isAvailable
              ? 'badge_${priceCategory}_${price!.priceInCents.toStringAsFixed(1)}'
              : 'badge_nd',
        },
      };
    }).toList();

    return {'type': 'FeatureCollection', 'features': features};
  }
}
