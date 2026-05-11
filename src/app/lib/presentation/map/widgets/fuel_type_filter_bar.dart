import 'package:app/business/stations/fuel_type.dart';
import 'package:flutter/material.dart';

class FuelTypeFilterBar extends StatelessWidget {
  const FuelTypeFilterBar({
    super.key,
    required this.selectedFuelType,
    required this.onFuelTypeSelected,
  });

  final FuelType selectedFuelType;
  final void Function(FuelType) onFuelTypeSelected;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.15),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: FuelType.values.map((fuelType) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                label: Text(fuelType.displayLabel),
                selected: fuelType == selectedFuelType,
                onSelected: (_) => onFuelTypeSelected(fuelType),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}
