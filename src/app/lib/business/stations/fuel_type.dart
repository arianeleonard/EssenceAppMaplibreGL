enum FuelType {
  regular,
  superFuel,
  diesel;

  /// Matches the French string value in the API's `GasType` field.
  String get gasTypeKey => switch (this) {
    FuelType.regular => 'Régulier',
    FuelType.superFuel => 'Super',
    FuelType.diesel => 'Diesel',
  };

  String get displayLabel => switch (this) {
    FuelType.regular => 'Régulier',
    FuelType.superFuel => 'Super',
    FuelType.diesel => 'Diesel',
  };
}
