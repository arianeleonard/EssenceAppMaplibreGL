import 'dart:async';

import 'package:app/access/stations/stations_repository.dart';
import 'package:app/business/stations/station.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:rxdart/rxdart.dart';

abstract interface class StationsService implements Disposable {
  factory StationsService(StationsRepository repository) = _StationsService;

  /// Stream of all stations, emitted after each successful load.
  Stream<List<Station>> get stationsStream;

  /// Timestamp of the last API response, parsed from the metadata.
  DateTime? get lastUpdated;

  /// Fetches stations from the repository and pushes them to [stationsStream].
  Future<void> loadStations();
}

final class _StationsService implements StationsService {
  final StationsRepository _repository;
  final BehaviorSubject<List<Station>> _stationsSubject = BehaviorSubject();

  @override
  DateTime? lastUpdated;

  _StationsService(this._repository) {
    loadStations();
  }

  @override
  Stream<List<Station>> get stationsStream => _stationsSubject.stream;

  @override
  Future<void> loadStations() async {
    try {
      debugPrint('[StationsService] loadStations() start');
      final data = await _repository.getStations();
      debugPrint(
        '[StationsService] fetched ${data.features.length} features from repository',
      );
      lastUpdated = DateTime.tryParse(data.metadata.generatedAt);
      final stations = List.generate(
        data.features.length,
        (i) => Station.fromFeature(i, data.features[i], lastUpdated),
      );
      debugPrint(
        '[StationsService] mapped ${stations.length} Station entities, pushing to stream',
      );
      _stationsSubject.add(stations);
    } catch (e, stack) {
      debugPrint('[StationsService] ERROR in loadStations: $e\n$stack');
      _stationsSubject.addError(e, stack);
    }
  }

  @override
  FutureOr onDispose() {
    _stationsSubject.close();
  }
}
