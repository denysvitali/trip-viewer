import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/theme/app_theme.dart';
import 'package:trip_viewer/widgets/blocks/block_common.dart';

class FlightBlockWidget extends StatefulWidget {
  final FlightBlock flightBlock;
  final bool initiallyExpanded;
  final Expense? expense;

  const FlightBlockWidget({
    super.key,
    required this.flightBlock,
    this.initiallyExpanded = true,
    this.expense,
  });

  @override
  State<FlightBlockWidget> createState() => _FlightBlockWidgetState();
}

class _FlightBlockWidgetState extends State<FlightBlockWidget> {
  late bool _isExpanded = widget.initiallyExpanded;

  void _toggleExpanded() => setState(() => _isExpanded = !_isExpanded);

  void _openFlightInfo() {
    final flightNumber = widget.flightBlock.flightInfo.flightNumber;
    openExternally(
      context,
      Uri.https('www.flightaware.com', '/live/flight/$flightNumber/'),
    );
  }

  /// Local calendar days between departure and arrival, e.g. for "+1".
  int get _dayOffset {
    final depart = DateTime.tryParse(widget.flightBlock.depart.date);
    final arrive = DateTime.tryParse(widget.flightBlock.arrive.date);
    if (depart == null || arrive == null) return 0;
    return DateTime.utc(arrive.year, arrive.month, arrive.day)
        .difference(DateTime.utc(depart.year, depart.month, depart.day))
        .inDays;
  }

  @override
  Widget build(BuildContext context) {
    final flight = widget.flightBlock;
    final offset = _dayOffset;
    final arriveTime = formatBlockTime(flight.arrive.time);

    return BlockCard(
      accentColor: AppTheme.flightColor,
      expanded: _isExpanded,
      onTap: _toggleExpanded,
      onLongPress: _openFlightInfo,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            BlockRoute(
              icon: Icons.flight,
              accentColor: AppTheme.flightColor,
              label: flight.flightInfo.displayName,
              depart: _AirportCode(
                code: flight.depart.airport.iata,
                time: formatBlockTime(flight.depart.time),
                alignment: Alignment.centerLeft,
              ),
              arrive: _AirportCode(
                code: flight.arrive.airport.iata,
                time: offset > 0 ? '$arriveTime +$offset' : arriveTime,
                alignment: Alignment.centerRight,
              ),
            ),
            BlockDetails(
              expanded: _isExpanded,
              builder: () => [
                BlockInfoRow(
                  icon: Icons.flight_takeoff,
                  label: flight.depart.airport.name,
                  detail: formatBlockDate(flight.depart.date),
                ),
                BlockInfoRow(
                  icon: Icons.flight_land,
                  label: flight.arrive.airport.name,
                  detail: formatBlockDate(flight.arrive.date),
                ),
                if (flight.confirmationNumber != null)
                  BlockInfoRow(
                    icon: Icons.confirmation_number_outlined,
                    label: 'Confirmation',
                    detail: flight.confirmationNumber,
                  ),
                if (widget.expense != null)
                  BlockExpenseRow(expense: widget.expense!),
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: _openFlightInfo,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Track flight'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AirportCode extends StatelessWidget {
  final String code;
  final String time;
  final Alignment alignment;

  const _AirportCode({
    required this.code,
    required this.time,
    required this.alignment,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Codes and times are short: shrink them rather than breaking them up.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Column(
        crossAxisAlignment: alignment == Alignment.centerLeft
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          Text(
            code,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            time,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
