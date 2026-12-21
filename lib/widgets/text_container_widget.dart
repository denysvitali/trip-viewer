import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:url_launcher/url_launcher.dart';

class TextContainerWidget extends StatefulWidget {
  final TextContainer textContainer;

  const TextContainerWidget({super.key, required this.textContainer});

  @override
  State<TextContainerWidget> createState() => _TextContainerWidgetState();
}

typedef _Segment = ({
  String text,
  bool bold,
  bool italic,
  TapGestureRecognizer? link,
});

class _TextContainerWidgetState extends State<TextContainerWidget> {
  List<_Segment> _segments = const [];

  @override
  void initState() {
    super.initState();
    _segments = _buildSegments();
  }

  @override
  void didUpdateWidget(TextContainerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.textContainer, widget.textContainer)) {
      _disposeRecognizers();
      _segments = _buildSegments();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final segment in _segments) {
      segment.link?.dispose();
    }
  }

  List<_Segment> _buildSegments() {
    return [
      for (final op in _trimOuterWhitespace(widget.textContainer.ops))
        if (op.insert.isNotEmpty) _segmentFor(op),
    ];
  }

  _Segment _segmentFor(TextOps op) {
    final attributes = op.attributes;
    final attrs = attributes is Map ? attributes : const {};
    final link = attrs['link'];
    return (
      text: op.insert,
      bold: attrs['bold'] == true,
      italic: attrs['italic'] == true,
      link: link is String && link.isNotEmpty
          ? (TapGestureRecognizer()..onTap = () => _openLink(link))
          : null,
    );
  }

  Future<void> _openLink(String link) async {
    var opened = false;
    try {
      final uri = Uri.tryParse(link);
      opened = uri != null && await launchUrl(uri);
    } catch (_) {
      // Reported below, like any other link that can't be opened.
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open link: $link')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_segments.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final linkColor = theme.colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text.rich(
        TextSpan(
          children: [
            for (final segment in _segments)
              TextSpan(
                text: segment.text,
                recognizer: segment.link,
                style: TextStyle(
                  fontWeight: segment.bold ? FontWeight.bold : null,
                  fontStyle: segment.italic ? FontStyle.italic : null,
                  color: segment.link != null ? linkColor : null,
                  decoration:
                      segment.link != null ? TextDecoration.underline : null,
                  decorationColor: segment.link != null ? linkColor : null,
                ),
              ),
          ],
        ),
        style: theme.textTheme.bodyMedium,
      ),
    );
  }

  List<TextOps> _trimOuterWhitespace(List<TextOps> ops) {
    final plainText = ops.map((op) => op.insert).join();
    final start = plainText.indexOf(RegExp(r'\S'));
    if (start == -1) return const [];

    final end = plainText.lastIndexOf(RegExp(r'\S')) + 1;
    var cursor = 0;
    final trimmed = <TextOps>[];

    for (final op in ops) {
      final opStart = cursor;
      final opEnd = cursor + op.insert.length;
      cursor = opEnd;

      final keepStart = start.clamp(opStart, opEnd).toInt() - opStart;
      final keepEnd = end.clamp(opStart, opEnd).toInt() - opStart;
      if (keepStart >= keepEnd) continue;

      trimmed.add(
        TextOps(
          insert: op.insert.substring(keepStart, keepEnd),
          attributes: op.attributes,
        ),
      );
    }

    return trimmed;
  }
}
