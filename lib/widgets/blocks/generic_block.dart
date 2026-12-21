import 'package:flutter/material.dart';
import 'package:trip_viewer/models/trip_plan.dart';
import 'package:trip_viewer/widgets/blocks/block_common.dart';

class GenericBlock extends StatelessWidget {
  final PlaceBlock block;
  final Widget child;
  final Color? accentColor;

  const GenericBlock({
    super.key,
    required this.block,
    required this.child,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final uri = placeMapsUri(block.place);
    return BlockCard(
      accentColor: accentColor,
      onTap: uri == null ? null : () => openExternally(context, uri),
      onTapHint: 'open in Maps',
      child: child,
    );
  }
}
