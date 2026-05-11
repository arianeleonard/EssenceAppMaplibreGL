import 'package:app/access/stations/data/stations_geojson_data.dart';

abstract interface class StationsRepository {
  Future<StationsGeoJsonData> getStations();
}
