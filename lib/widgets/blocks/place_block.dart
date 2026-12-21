import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/theme/app_theme.dart';
import 'package:trip_viewer/widgets/blocks/block_common.dart';
import 'package:trip_viewer/widgets/blocks/generic_block.dart';
import 'package:trip_viewer/widgets/place_image.dart';
import 'package:trip_viewer/widgets/text_container_widget.dart';

class PlaceBlockWidget extends StatelessWidget {
  final PlaceBlock placeBlock;
  final PlaceMetadata? metadata;
  final Expense? expense;
  final bool compact;

  const PlaceBlockWidget({
    super.key,
    required this.placeBlock,
    required this.metadata,
    this.expense,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GenericBlock(
      block: placeBlock,
      accentColor: AppTheme.placeColor,
      child: compact ? _buildCompact(theme) : _buildComfortable(theme),
    );
  }

  String? get _metadataDescription =>
      metadata?.description ?? metadata?.generatedDescription;

  String get _plainText =>
      placeBlock.text?.ops.map((op) => op.insert).join().trim() ?? '';

  String? get _timeLabel {
    final start = placeBlock.startTime;
    if (start == null || start.isEmpty) return null;
    final end = placeBlock.endTime;
    return end == null || end.isEmpty ? start : '$start - $end';
  }

  Widget _buildComfortable(ThemeData theme) {
    final hasText = _plainText.isNotEmpty;
    final description = placeBlock.description;
    final metadataDescription = _metadataDescription;
    final address = placeBlock.place.formattedAddress;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (getImageUrl(placeBlock, metadata) != null)
          SizedBox(
            height: 180,
            width: double.infinity,
            child: PlaceImage(block: placeBlock, metadata: metadata),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._buildTime(theme),
              Text(
                placeBlock.place.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (metadata?.rating != null) ...[
                const SizedBox(height: 6),
                _buildRating(theme),
              ],
              // The user's own rich text wins over the plain description.
              if (hasText)
                TextContainerWidget(textContainer: placeBlock.text!)
              else if (description != null && description.isNotEmpty)
                _ExpandableText(description),
              if (metadataDescription != null && metadataDescription.isNotEmpty)
                _ExpandableText(metadataDescription),
              if (placeBlock.hotel != null) _buildHotelInfo(theme),
              if (expense != null) BlockExpenseRow(expense: expense!),
              if (address.isNotEmpty)
                BlockInfoRow(icon: Icons.location_on_outlined, label: address),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompact(ThemeData theme) {
    const imageWidth = 88.0;
    final details = _compactDetails();
    final meta = _compactMeta(theme);

    // The content drives the height and the image stretches to match it.
    return Stack(
      children: [
        PositionedDirectional(
          start: 0,
          top: 0,
          bottom: 0,
          width: imageWidth,
          child: CoverImage(url: getImageUrl(placeBlock, metadata)),
        ),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 96),
          alignment: AlignmentDirectional.centerStart,
          padding:
              const EdgeInsetsDirectional.fromSTEB(imageWidth + 12, 10, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._buildTime(theme),
              Text(
                placeBlock.place.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(children: meta),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// One line of icon + text pairs. Not scrollable, as that would steal the
  /// horizontal swipes used to move between days.
  List<InlineSpan> _compactMeta(ThemeData theme) {
    final address = placeBlock.place.formattedAddress;
    final items = <(IconData, Color, String)>[
      if (metadata?.rating != null)
        (Icons.star_rounded, Colors.amber, '${metadata!.rating}'),
      if (expense != null)
        (
          Icons.receipt_outlined,
          theme.colorScheme.onSurfaceVariant,
          expense!.amount.format(),
        ),
      if (address.isNotEmpty)
        (
          Icons.location_on_outlined,
          theme.colorScheme.onSurfaceVariant,
          address,
        ),
    ];
    return [
      for (final (index, (icon, color, label)) in items.indexed) ...[
        if (index > 0) const TextSpan(text: '   '),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(icon, size: 14, color: color),
        ),
        TextSpan(text: ' $label'),
      ],
    ];
  }

  String _compactDetails() {
    final hotel = placeBlock.hotel;
    final candidates = [
      _plainText,
      placeBlock.description?.trim() ?? '',
      _metadataDescription?.trim() ?? '',
      if (hotel != null)
        [
          if (hotel.checkIn != null) 'Check-in ${hotel.checkIn}',
          if (hotel.checkOut != null) 'Check-out ${hotel.checkOut}',
          if (hotel.confirmationNumber != null)
            'Confirmation ${hotel.confirmationNumber}',
        ].join(', '),
    ];
    return candidates.firstWhere((text) => text.isNotEmpty, orElse: () => '');
  }

  List<Widget> _buildTime(ThemeData theme) {
    final label = _timeLabel;
    if (label == null) return const [];
    return [
      Row(
        children: [
          Icon(Icons.schedule, size: 14, color: theme.colorScheme.primary),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 2),
    ];
  }

  Widget _buildRating(ThemeData theme) {
    final numRatings = metadata!.numRatings;
    return Row(
      children: [
        const Icon(Icons.star_rounded, size: 16, color: Colors.amber),
        const SizedBox(width: 4),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${metadata!.rating}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (numRatings != null)
                  TextSpan(
                    text: ' (${_formatNumber(numRatings)})',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }

  Widget _buildHotelInfo(ThemeData theme) {
    final hotel = placeBlock.hotel!;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withAlpha(100),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          const BlockInfoRow(
            icon: Icons.hotel,
            label: 'Hotel Information',
            emphasized: true,
          ),
          if (hotel.checkIn != null)
            BlockInfoRow(
              icon: Icons.login,
              label: 'Check-in',
              detail: hotel.checkIn,
            ),
          if (hotel.checkOut != null)
            BlockInfoRow(
              icon: Icons.logout,
              label: 'Check-out',
              detail: hotel.checkOut,
            ),
          if (hotel.confirmationNumber != null)
            BlockInfoRow(
              icon: Icons.confirmation_number_outlined,
              label: 'Confirmation',
              detail: hotel.confirmationNumber,
            ),
        ],
      ),
    );
  }

  String _formatNumber(int number) {
    if (number >= 1000) return '${(number / 1000).toStringAsFixed(1)}k';
    return number.toString();
  }
}

class _ExpandableText extends StatefulWidget {
  final String text;

  const _ExpandableText(this.text);

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  static const _collapsedLength = 150;

  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLong = widget.text.length > _collapsedLength;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _isExpanded || !isLong
                ? widget.text
                : '${widget.text.characters.take(_collapsedLength)}...',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (isLong)
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => setState(() => _isExpanded = !_isExpanded),
              child: Text(_isExpanded ? 'Show less' : 'Show more'),
            ),
        ],
      ),
    );
  }
}
