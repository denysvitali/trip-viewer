import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:trip_viewer/models/trip_plan.dart';

IconData sectionIcon(String heading) {
  final h = heading.toLowerCase();
  if (h.contains('flight')) return Icons.flight;
  if (h.contains('hotel') || h.contains('lodging')) return Icons.hotel;
  if (h.contains('transit')) return Icons.directions_transit;
  if (h.contains('suggestion')) return Icons.lightbulb_outline;
  if (h.contains('place') || h.contains('visit')) return Icons.explore;
  return Icons.list;
}

/// Horizontal page selector: one pill per undated section, then one per day.
/// Keeps the selected pill centred.
class CalendarStrip extends StatefulWidget {
  final List<Section> unscheduledSections;
  final List<DateTime> dates;
  final ValueListenable<int> selectedIndex;
  final ValueChanged<int> onSelected;

  const CalendarStrip({
    super.key,
    required this.unscheduledSections,
    required this.dates,
    required this.selectedIndex,
    required this.onSelected,
  });

  static const _maxTextScale = 1.6;

  /// Height needed for the current text size.
  static double heightOf(BuildContext context) =>
      20 +
      MediaQuery.textScalerOf(context)
          .clamp(maxScaleFactor: _maxTextScale)
          .scale(40);

  @override
  State<CalendarStrip> createState() => _CalendarStripState();
}

class _CalendarStripState extends State<CalendarStrip> {
  static const _edgePadding = 12.0;
  // Item extents, including the 4px gap on both sides.
  static const _sectionExtent = 84.0;
  static const _dayExtent = 56.0;

  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.selectedIndex.addListener(_centerSelected);
    _centerAfterLayout();
  }

  @override
  void didUpdateWidget(CalendarStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      oldWidget.selectedIndex.removeListener(_centerSelected);
      widget.selectedIndex.addListener(_centerSelected);
    }
    if (!listEquals(oldWidget.dates, widget.dates) ||
        oldWidget.unscheduledSections.length !=
            widget.unscheduledSections.length) {
      _centerAfterLayout();
    }
  }

  @override
  void dispose() {
    widget.selectedIndex.removeListener(_centerSelected);
    _controller.dispose();
    super.dispose();
  }

  double _extentOf(int index) =>
      index < widget.unscheduledSections.length ? _sectionExtent : _dayExtent;

  void _centerAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _centerSelected(animate: false);
    });
  }

  void _centerSelected({bool animate = true}) {
    if (!_controller.hasClients) return;
    final index = widget.selectedIndex.value;
    final sections = math.min(index, widget.unscheduledSections.length);
    final position = _controller.position;
    final offset = (_edgePadding +
            sections * _sectionExtent +
            (index - sections) * _dayExtent +
            _extentOf(index) / 2 -
            position.viewportDimension / 2)
        .clamp(0.0, position.maxScrollExtent);
    if (animate) {
      _controller.animateTo(
        offset,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    } else {
      _controller.jumpTo(offset);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sections = widget.unscheduledSections;
    final count = sections.length + widget.dates.length;

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: CalendarStrip._maxTextScale,
      child: SizedBox(
        height: CalendarStrip.heightOf(context),
        child: ValueListenableBuilder<int>(
          valueListenable: widget.selectedIndex,
          builder: (context, selected, _) => ListView.builder(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: _edgePadding),
            itemCount: count,
            itemExtentBuilder: (index, _) =>
                index < count ? _extentOf(index) : null,
            itemBuilder: (context, index) {
              void onTap() => widget.onSelected(index);
              return index < sections.length
                  ? _SectionPill(
                      heading: sections[index].heading,
                      isSelected: index == selected,
                      onTap: onTap,
                    )
                  : _DayPill(
                      date: widget.dates[index - sections.length],
                      isSelected: index == selected,
                      onTap: onTap,
                    );
            },
          ),
        ),
      ),
    );
  }
}

class _SectionPill extends StatelessWidget {
  final String heading;
  final bool isSelected;
  final VoidCallback onTap;

  const _SectionPill({
    required this.heading,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = heading.isEmpty ? 'Unscheduled' : heading;
    final foreground =
        isSelected ? colors.onSecondaryContainer : colors.onSurfaceVariant;

    return _Pill(
      label: label,
      isSelected: isSelected,
      onTap: onTap,
      color: isSelected ? colors.secondaryContainer : Colors.transparent,
      borderColor: isSelected ? colors.secondary : colors.outlineVariant,
      children: [
        Icon(sectionIcon(heading), size: 18, color: foreground),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: foreground,
              fontSize: 10,
            ),
          ),
        ),
      ],
    );
  }
}

class _DayPill extends StatelessWidget {
  final DateTime date;
  final bool isSelected;
  final VoidCallback onTap;

  const _DayPill({
    required this.date,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isToday = DateUtils.isSameDay(date, DateTime.now());
    final fullDate = DateFormat('EEEE, MMMM d').format(date);

    return _Pill(
      label: isToday ? '$fullDate, today' : fullDate,
      isSelected: isSelected,
      onTap: onTap,
      color: isSelected
          ? colors.primary
          : isToday
              ? colors.primaryContainer.withAlpha(100)
              : Colors.transparent,
      borderColor: isToday && !isSelected ? colors.primary : null,
      children: [
        Text(
          DateFormat('E').format(date).substring(0, 2).toUpperCase(),
          maxLines: 1,
          softWrap: false,
          style: theme.textTheme.labelSmall?.copyWith(
            color: isSelected ? colors.onPrimary : colors.onSurfaceVariant,
            fontSize: 10,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          date.day.toString(),
          maxLines: 1,
          softWrap: false,
          style: theme.textTheme.titleMedium?.copyWith(
            color: isSelected ? colors.onPrimary : colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  static final _radius = BorderRadius.circular(12);

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color color;
  final Color? borderColor;
  final List<Widget> children;

  const _Pill({
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.color,
    required this.borderColor,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Semantics(
        label: label,
        button: true,
        selected: isSelected,
        onTap: onTap,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: color,
              borderRadius: _radius,
              border: Border.all(color: borderColor ?? Colors.transparent),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: _radius,
                onTap: onTap,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: children,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
