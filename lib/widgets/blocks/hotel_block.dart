import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/theme/app_theme.dart';
import 'package:trip_viewer/widgets/blocks/block_common.dart';

class HotelBlockWidget extends StatefulWidget {
  final PlaceBlock placeBlock;
  final PlaceMetadata? metadata;
  final bool initiallyExpanded;
  final Expense? expense;

  const HotelBlockWidget({
    super.key,
    required this.placeBlock,
    required this.metadata,
    this.initiallyExpanded = true,
    this.expense,
  });

  @override
  State<HotelBlockWidget> createState() => _HotelBlockWidgetState();
}

class _HotelBlockWidgetState extends State<HotelBlockWidget> {
  late bool _isExpanded = widget.initiallyExpanded;

  void _toggleExpanded() => setState(() => _isExpanded = !_isExpanded);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppTheme.accent(AppTheme.hotelColor, theme.brightness);
    final place = widget.placeBlock.place;
    final hotel = widget.placeBlock.hotel;
    final checkIn = hotel?.checkIn;
    final checkOut = hotel?.checkOut;
    final description =
        widget.metadata?.description ?? widget.metadata?.generatedDescription;
    final mapsUri = placeMapsUri(place);
    final openMaps =
        mapsUri == null ? null : () => openExternally(context, mapsUri);

    return BlockCard(
      accentColor: AppTheme.hotelColor,
      expanded: _isExpanded,
      onTap: _toggleExpanded,
      onLongPress: openMaps,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent.withAlpha(30),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.hotel, color: accent, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        place.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (checkIn != null && checkOut != null)
                        Text(
                          '${formatShortDate(checkIn)} - ${formatShortDate(checkOut)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  _isExpanded ? Icons.expand_less : Icons.expand_more,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
            BlockDetails(
              expanded: _isExpanded,
              builder: () => [
                if (description != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      description,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (place.formattedAddress.isNotEmpty)
                  BlockInfoRow(
                    icon: Icons.location_on_outlined,
                    label: place.formattedAddress,
                  ),
                if (hotel?.confirmationNumber != null)
                  BlockInfoRow(
                    icon: Icons.confirmation_number_outlined,
                    label: 'Confirmation',
                    detail: hotel!.confirmationNumber,
                  ),
                if (widget.expense != null)
                  BlockExpenseRow(expense: widget.expense!),
                if (openMaps != null) ...[
                  const SizedBox(height: 4),
                  TextButton.icon(
                    onPressed: openMaps,
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('Open in Maps'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
