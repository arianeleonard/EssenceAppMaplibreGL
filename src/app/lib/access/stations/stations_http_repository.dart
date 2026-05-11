import 'dart:convert';
import 'dart:io';

import 'package:app/access/stations/data/stations_geojson_data.dart';
import 'package:app/access/stations/stations_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

final class StationsHttpRepository implements StationsRepository {
  static const String _url =
      'https://regieessencequebec.ca/stations.geojson.gz';

  final Dio _dio;

  StationsHttpRepository(this._dio);

  @override
  Future<StationsGeoJsonData> getStations() async {
    final response = await _dio.get<List<int>>(
      _url,
      options: Options(responseType: ResponseType.bytes),
    );

    final bytes = response.data!;
    // Dart's HttpClient may transparently decompress Content-Encoding:gzip.
    // Only run GZip decode if the gzip magic bytes (0x1F 0x8B) are present.
    final decompressedBytes =
        (bytes.length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B)
        ? GZipCodec().decode(bytes)
        : bytes;
    final jsonString = utf8.decode(decompressedBytes);

    final decoded = await compute<String, dynamic>(
      (source) => jsonDecode(source),
      jsonString,
    );

    return StationsGeoJsonData.fromJson(decoded as Map<String, dynamic>);
  }
}
