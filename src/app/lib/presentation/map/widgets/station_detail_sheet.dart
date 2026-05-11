import 'package:app/business/stations/fuel_type.dart';
import 'package:app/business/stations/station.dart';
import 'package:flutter/material.dart';

class StationDetailSheet extends StatelessWidget {
  const StationDetailSheet({
    super.key,
    required this.station,
    required this.lastUpdated,
  });

  final Station station;
  final DateTime? lastUpdated;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.45,
      minChildSize: 0.25,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: Column(
            children: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey[300],
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  children: [
                    Text(
                      station.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    if (station.brand != null)
                      Text(
                        station.brand!,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Colors.grey[600],
                        ),
                      ),
                    const SizedBox(height: 12),
                    _InfoRow(
                      icon: Icons.location_on_outlined,
                      text: '${station.address}, ${station.postalCode}',
                    ),
                    const SizedBox(height: 4),
                    _InfoRow(icon: Icons.map_outlined, text: station.region),
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 4),
                    ...FuelType.values.map((fuelType) {
                      final price = station.priceFor(fuelType);
                      final isAvailable = price?.isAvailable == true;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(fuelType.displayLabel),
                            Text(
                              isAvailable
                                  ? '${price!.priceInCents.toStringAsFixed(1)}¢/L'
                                  : 'N/D',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: isAvailable
                                    ? Colors.black87
                                    : Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const Divider(),
                    if (lastUpdated != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Mis à jour : ${_formatDateTime(lastUpdated!)}',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: Colors.grey),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    const months = [
      'jan',
      'fév',
      'mar',
      'avr',
      'mai',
      'jun',
      'jul',
      'aoû',
      'sep',
      'oct',
      'nov',
      'déc',
    ];
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.day} ${months[local.month - 1]} ${local.year}, $hour:$minute';
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey),
        const SizedBox(width: 6),
        Expanded(child: Text(text)),
      ],
    );
  }
}
