import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/theme/app_theme.dart';
import 'package:trip_viewer/widgets/blocks/block_common.dart';
import 'package:trip_viewer/widgets/text_container_widget.dart';

class NoteBlockWidget extends StatelessWidget {
  final NoteBlock block;
  const NoteBlockWidget({super.key, required this.block});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return BlockCard(
      accentColor: AppTheme.noteColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.sticky_note_2_outlined,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Note',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            TextContainerWidget(textContainer: block.text),
          ],
        ),
      ),
    );
  }
}
