import 'package:json_annotation/json_annotation.dart';

part 'station_geometry_data.g.dart';

@JsonSerializable(createToJson: false)
final class StationGeometryData {
  /// GeoJSON coordinate order: [longitude, latitude].
  final List<double> coordinates;

  const StationGeometryData({required this.coordinates});

  double get longitude => coordinates[0];
  double get latitude => coordinates[1];

  factory StationGeometryData.fromJson(Map<String, dynamic> json) =>
      _$StationGeometryDataFromJson(json);
}
