import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/theme/app_theme.dart';
import 'package:trip_viewer/widgets/blocks/block_common.dart';

enum TransitType { bus, train, other }

class TransitBlockWidget extends StatefulWidget {
  final TransitBlock transitBlock;
  final bool initiallyExpanded;
  final TransitType transitType;
  final Expense? expense;

  const TransitBlockWidget({
    super.key,
    required this.transitBlock,
    required this.transitType,
    this.initiallyExpanded = true,
    this.expense,
  });

  @override
  State<TransitBlockWidget> createState() => _TransitBlockWidgetState();
}

class _TransitBlockWidgetState extends State<TransitBlockWidget> {
  late bool _isExpanded = widget.initiallyExpanded;

  void _toggleExpanded() => setState(() => _isExpanded = !_isExpanded);

  IconData get _icon => switch (widget.transitType) {
        TransitType.bus => Icons.directions_bus,
        TransitType.train => Icons.train,
        TransitType.other => Icons.directions_transit,
      };

  @override
  Widget build(BuildContext context) {
    final transit = widget.transitBlock;

    return BlockCard(
      accentColor: AppTheme.transitColor,
      expanded: _isExpanded,
      onTap: _toggleExpanded,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            BlockRoute(
              icon: _icon,
              accentColor: AppTheme.transitColor,
              label: transit.carrier,
              depart: _StationName(
                stop: transit.depart,
                textAlign: TextAlign.start,
              ),
              arrive: _StationName(
                stop: transit.arrive,
                textAlign: TextAlign.end,
              ),
            ),
            BlockDetails(
              expanded: _isExpanded,
              builder: () => [
                ..._stopDetails(
                  Icons.departure_board,
                  'Departure in Maps',
                  transit.depart,
                ),
                ..._stopDetails(
                  Icons.pin_drop_outlined,
                  'Arrival in Maps',
                  transit.arrive,
                ),
                if (transit.confirmationNumber != null)
                  BlockInfoRow(
                    icon: Icons.confirmation_number_outlined,
                    label: 'Confirmation',
                    detail: transit.confirmationNumber,
                  ),
                if (widget.expense != null)
                  BlockExpenseRow(expense: widget.expense!),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _stopDetails(
    IconData icon,
    String mapsLabel,
    DepartArrivePlace stop,
  ) {
    final place = stop.place;
    final mapsUri = placeMapsUri(place);
    return [
      BlockInfoRow(
        icon: icon,
        label: place.formattedAddress.isNotEmpty
            ? place.formattedAddress
            : place.name,
        detail: formatBlockDate(stop.date),
      ),
      if (mapsUri != null)
        TextButton.icon(
          onPressed: () => openExternally(context, mapsUri),
          icon: const Icon(Icons.map_outlined, size: 18),
          label: Text(mapsLabel),
        ),
    ];
  }
}

class _StationName extends StatelessWidget {
  final DepartArrivePlace stop;
  final TextAlign textAlign;

  const _StationName({required this.stop, required this.textAlign});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = stop.time;
    return Column(
      crossAxisAlignment: textAlign == TextAlign.start
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          stop.place.name,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          textAlign: textAlign,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (time != null) ...[
          const SizedBox(height: 2),
          Text(
            formatBlockTime(time),
            textAlign: textAlign,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
