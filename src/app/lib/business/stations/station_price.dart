import 'package:app/access/stations/data/station_price_data.dart';
import 'package:app/business/stations/fuel_type.dart';

final class StationPrice {
  final FuelType fuelType;
  final double priceInCents;
  final bool isAvailable;

  const StationPrice({
    required this.fuelType,
    required this.priceInCents,
    required this.isAvailable,
  });

  /// Parses a [StationPriceData] DTO into a [StationPrice].
  /// Returns null when the [StationPriceData.gasType] does not match any known [FuelType].
  static StationPrice? fromData(StationPriceData data) {
    final fuelType = FuelType.values
        .where((f) => f.gasTypeKey == data.gasType)
        .firstOrNull;

    if (fuelType == null) return null;

    // Price format: "199.9¢" — strip the cent sign before parsing.
    // Price may be null when IsAvailable is false.
    final rawPrice = data.price;
    final priceStr = rawPrice?.replaceAll('¢', '').trim() ?? '';
    final price = double.tryParse(priceStr) ?? 0.0;

    return StationPrice(
      fuelType: fuelType,
      priceInCents: price,
      isAvailable: data.isAvailable,
    );
  }
}
