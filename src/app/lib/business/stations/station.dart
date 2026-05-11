import 'package:app/access/stations/data/station_feature_data.dart';
import 'package:app/business/stations/fuel_type.dart';
import 'package:app/business/stations/station_price.dart';
import 'package:equatable/equatable.dart';

final class Station extends Equatable {
  final int id;
  final String name;
  final String? brand;
  final String address;
  final String postalCode;
  final String region;
  final double lat;
  final double lng;
  final List<StationPrice> prices;
  final DateTime? lastUpdated;

  const Station({
    required this.id,
    required this.name,
    this.brand,
    required this.address,
    required this.postalCode,
    required this.region,
    required this.lat,
    required this.lng,
    required this.prices,
    required this.lastUpdated,
  });

  /// Returns the price for the given [fuelType], or null if not present.
  StationPrice? priceFor(FuelType fuelType) =>
      prices.where((p) => p.fuelType == fuelType).firstOrNull;

  factory Station.fromFeature(
    int index,
    StationFeatureData feature,
    DateTime? lastUpdated,
  ) {
    final prices = feature.properties.prices
        .map((p) => StationPrice.fromData(p))
        .whereType<StationPrice>()
        .toList();

    return Station(
      id: index,
      name: feature.properties.name,
      brand: feature.properties.brand,
      address: feature.properties.address,
      postalCode: feature.properties.postalCode,
      region: feature.properties.region,
      lat: feature.geometry.latitude,
      lng: feature.geometry.longitude,
      prices: prices,
      lastUpdated: lastUpdated,
    );
  }

  @override
  List<Object?> get props => [id];
}
