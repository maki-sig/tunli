import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'search_field.dart';

class DetailSearchToggle extends StatelessWidget {
  const DetailSearchToggle({
    super.key,
    required this.expanded,
    required this.onPressed,
  });

  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: expanded ? 'Hide search' : 'Search tracks',
    onPressed: onPressed,
    icon: Icon(expanded ? Icons.close_rounded : Icons.search_rounded, size: 20),
    style: context.palette.searchActionStyle,
  );
}

enum _SortAction { toggleDescending }

class QueryActionRow<T extends Enum> extends StatelessWidget {
  const QueryActionRow({
    super.key,
    required this.keyPrefix,
    required this.searchLabel,
    required this.filterLabel,
    required this.sortLabel,
    required this.search,
    required this.onSearchChanged,
    required this.activeFilters,
    required this.onFilter,
    required this.sorts,
    required this.sort,
    required this.descending,
    required this.onSort,
  });

  final String keyPrefix, searchLabel, filterLabel, sortLabel;
  final TextEditingController search;
  final ValueChanged<String> onSearchChanged;
  final int activeFilters;
  final VoidCallback onFilter;
  final Map<T, String> sorts;
  final T sort;
  final bool descending;
  final void Function(T sort, bool descending) onSort;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: [
        Expanded(
          child: SearchField(
            key: ValueKey('$keyPrefix-search'),
            controller: search,
            label: searchLabel,
            onChanged: onSearchChanged,
          ),
        ),
        const SizedBox(width: AppSpacing.s),
        IconButton(
          key: ValueKey('$keyPrefix-filter'),
          style: palette.searchActionStyle,
          tooltip: filterLabel,
          icon: Badge(
            isLabelVisible: activeFilters > 0,
            backgroundColor: palette.primary,
            textColor: palette.background,
            label: Text('$activeFilters'),
            child: const Icon(Icons.tune_rounded, size: 21),
          ),
          onPressed: onFilter,
        ),
        const SizedBox(width: AppSpacing.xs),
        PopupMenuButton<Object>(
          key: ValueKey('$keyPrefix-sort'),
          tooltip: sortLabel,
          icon: const Icon(Icons.sort_rounded, size: 21),
          style: palette.searchActionStyle,
          padding: EdgeInsets.zero,
          popUpAnimationStyle: modalAnimation(context),
          onSelected: (choice) {
            if (choice is T) {
              onSort(choice, descending);
            } else {
              onSort(sort, !descending);
            }
          },
          itemBuilder: (_) => [
            for (final entry in sorts.entries)
              CheckedPopupMenuItem(
                value: entry.key,
                checked: sort == entry.key,
                child: Text(entry.value),
              ),
            const PopupMenuDivider(),
            CheckedPopupMenuItem(
              value: _SortAction.toggleDescending,
              checked: descending,
              child: const Text('Descending'),
            ),
          ],
        ),
      ],
    );
  }
}
