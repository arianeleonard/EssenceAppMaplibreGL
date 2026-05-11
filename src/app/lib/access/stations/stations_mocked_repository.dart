import 'dart:convert';

import 'package:app/access/stations/data/stations_geojson_data.dart';
import 'package:app/access/stations/stations_repository.dart';
import 'package:flutter/services.dart';

final class StationsMockedRepository implements StationsRepository {
  @override
  Future<StationsGeoJsonData> getStations() async {
    final jsonString = await rootBundle.loadString(
      'assets/mocks/stations_mock.json',
    );
    final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
    return StationsGeoJsonData.fromJson(decoded);
  }
}
