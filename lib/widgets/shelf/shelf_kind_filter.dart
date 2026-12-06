import 'package:material_ui/material_ui.dart';

import '../home/home_chip.dart';

/// Shared type chips for the bookshelf and its cached-content list.
class ShelfKindFilter extends StatelessWidget {
  const ShelfKindFilter({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final String? selected;
  final ValueChanged<String?> onChanged;

  static const labels = <String?, String>{
    null: '全部',
    'book': '小说',
    'manga': '漫画',
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final kinds = labels.entries.toList();
      const gap = 6.0;
      const padding = 9.0;
      final labelWidth = MediaQuery.textScalerOf(context).scale(13) * 2;
      final minimum = (labelWidth + padding * 2).clamp(
        HomeChip.minTapTarget,
        double.infinity,
      );
      final available = constraints.maxWidth;
      final capacity = ((available + gap) / (minimum + gap)).floor().clamp(
        1,
        kinds.length,
      );
      final rows = (kinds.length / capacity).ceil();
      final columns = (kinds.length / rows).ceil();
      final width = ((available - gap * (columns - 1)) / columns)
          .floorToDouble()
          .clamp(0.0, rows == 1 ? minimum + 12 : available);
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final kind in kinds)
            SizedBox(
              width: width,
              child: HomeChip(
                key: Key('library-shelf-kind-${kind.key ?? 'all'}'),
                label: kind.value,
                horizontalPadding: padding,
                selected: selected == kind.key,
                onTap: () => onChanged(kind.key),
              ),
            ),
        ],
      );
    },
  );
}
