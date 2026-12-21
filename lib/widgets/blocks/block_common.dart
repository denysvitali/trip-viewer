import 'dart:developer';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/theme/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

final _dayFormat = DateFormat('E, MMM d');
final _shortDayFormat = DateFormat('MMM d');
final _timeFormat = DateFormat('HH:mm');

/// Formatters fall back to the raw provider value, which may be malformed.
String formatBlockDate(String date) => _format(_dayFormat, date, date);

String formatShortDate(String date) => _format(_shortDayFormat, date, date);

String formatBlockTime(String time) =>
    _format(_timeFormat, '2024-01-01T$time', time);

String _format(DateFormat format, String value, String fallback) {
  final parsed = DateTime.tryParse(value);
  return parsed == null ? fallback : format.format(parsed);
}

Uri? placeMapsUri(GooglePlace place) {
  final url = place.url;
  if (url != null && url.isNotEmpty) {
    final uri = Uri.tryParse(url);
    if (uri != null) return uri;
  }

  final location = place.geometry?.location;
  final query = place.name.isNotEmpty
      ? place.name
      : place.formattedAddress.isNotEmpty
          ? place.formattedAddress
          : location != null
              ? '${location.lat},${location.lng}'
              : '';
  if (query.isEmpty) return null;

  return Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': query,
    if (place.placeId.isNotEmpty) 'query_place_id': place.placeId,
  });
}

Future<void> openExternally(BuildContext context, Uri uri) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var opened = false;
  try {
    opened = await launchUrl(
      uri,
      webOnlyWindowName: '_blank',
      mode: LaunchMode.externalApplication,
    );
  } catch (e) {
    log('Unable to launch URL', error: e);
  }
  if (!opened && (messenger?.mounted ?? false)) {
    messenger!.showSnackBar(
      const SnackBar(content: Text('Could not open the link')),
    );
  }
}

/// Card with a colored leading edge, shared by all the block types.
class BlockCard extends StatelessWidget {
  final Color? accentColor;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? onTapHint;

  /// Set for cards that expand on tap, null otherwise.
  final bool? expanded;
  final Widget child;

  const BlockCard({
    super.key,
    required this.child,
    this.accentColor,
    this.onTap,
    this.onLongPress,
    this.onTapHint,
    this.expanded,
  });

  @override
  Widget build(BuildContext context) {
    final accent = accentColor;
    Widget content = child;
    if (accent != null) {
      // A stack lets the edge match the content without an intrinsic pass.
      content = Stack(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: SizedBox(width: double.infinity, child: child),
          ),
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: ColoredBox(
              color: AppTheme.accent(accent, Theme.of(context).brightness),
            ),
          ),
        ],
      );
    }

    if (onTap != null || onLongPress != null) {
      content = Semantics(
        button: true,
        expanded: expanded,
        onTapHint: onTapHint,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: content,
        ),
      );
    }
    return Card(clipBehavior: Clip.antiAlias, child: content);
  }
}

/// Details shown below a block's header. They're only built while expanded.
class BlockDetails extends StatelessWidget {
  final bool expanded;
  final List<Widget> Function() builder;

  const BlockDetails({
    super.key,
    required this.expanded,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: double.infinity,
        child: expanded
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 4),
                  ...builder(),
                ],
              )
            : null,
      ),
    );
  }
}

/// Icon + label, with an optional trailing detail that wraps when needed.
class BlockInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? detail;
  final bool emphasized;

  const BlockInfoRow({
    super.key,
    required this.icon,
    required this.label,
    this.detail,
    this.emphasized = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 2,
              children: [
                Text(
                  label,
                  style: emphasized
                      ? style?.copyWith(fontWeight: FontWeight.w600)
                      : style,
                ),
                if (detail != null)
                  Text(detail!, style: style?.copyWith(color: muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class BlockExpenseRow extends StatelessWidget {
  final Expense expense;

  const BlockExpenseRow({super.key, required this.expense});

  @override
  Widget build(BuildContext context) => BlockInfoRow(
        icon: Icons.receipt_outlined,
        label: expense.amount.format(),
        emphasized: true,
      );
}

/// Departure → arrival summary used by flights and transit.
class BlockRoute extends StatelessWidget {
  final Widget depart;
  final Widget arrive;
  final IconData icon;
  final Color accentColor;
  final String? label;

  const BlockRoute({
    super.key,
    required this.depart,
    required this.arrive,
    required this.icon,
    required this.accentColor,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = AppTheme.accent(accentColor, theme.brightness);
    final line = Expanded(child: Divider(color: accent.withAlpha(100)));
    return Column(
      children: [
        if (label != null && label!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              label!,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        Row(
          children: [
            Expanded(flex: 3, child: depart),
            Expanded(
              flex: 2,
              child: Row(
                children: [
                  line,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(icon, size: 18, color: accent),
                  ),
                  line,
                ],
              ),
            ),
            Expanded(flex: 3, child: arrive),
          ],
        ),
      ],
    );
  }
}
