import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trip_viewer/models/trip_plan.dart';

class PackingItem {
  final String id;
  final String name;
  final String category;
  bool packed;

  PackingItem({
    required this.id,
    required this.name,
    required this.category,
    this.packed = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'packed': packed,
      };

  factory PackingItem.fromJson(Map<String, dynamic> json) => PackingItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        category: json['category'] as String? ?? 'Other',
        packed: json['packed'] as bool? ?? false,
      );
}

const _allCategories = 'All';
const _categoryIcons = {
  'Essentials': Icons.star,
  'Clothing': Icons.checkroom,
  'Toiletries': Icons.bathroom,
  'Electronics': Icons.devices,
  'Documents': Icons.description,
  'Other': Icons.category,
};

class PackingListPage extends StatefulWidget {
  final TripPlan tripPlan;
  final String? tripId;

  const PackingListPage({super.key, required this.tripPlan, this.tripId});

  @override
  State<PackingListPage> createState() => _PackingListPageState();
}

class _PackingListPageState extends State<PackingListPage> {
  final List<PackingItem> _items = [];
  bool _isLoading = true;
  String _selectedCategory = _allCategories;
  int _lastId = 0;
  bool _isSaving = false;
  bool _hasUnsavedChanges = false;

  late final String _storageKey =
      'packing_list_${widget.tripId ?? widget.tripPlan.title.replaceAll(' ', '_')}';

  @override
  void initState() {
    super.initState();
    unawaited(_loadItems());
  }

  Future<void> _loadItems() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_storageKey);
      if (stored == null) {
        _addDefaultItems();
      } else {
        final ids = <String>{};
        for (final json in (jsonDecode(stored) as List).whereType<Map>()) {
          final item = PackingItem.fromJson(Map<String, dynamic>.from(json));
          // Older versions could store several items under the same id.
          _items.add(
            item.id.isNotEmpty && ids.add(item.id)
                ? item
                : PackingItem(
                    id: _generateId(),
                    name: item.name,
                    category: item.category,
                    packed: item.packed,
                  ),
          );
        }
      }
    } catch (e) {
      log('Error loading packing list: $e');
      _showMessage('Could not load the packing list');
    }
    if (mounted) setState(() => _isLoading = false);
  }

  void _addDefaultItems() {
    for (final (name, category) in const [
      ('Passport', 'Documents'),
      ('Phone Charger', 'Electronics'),
      ('Toothbrush', 'Toiletries'),
      ('Medications', 'Essentials'),
    ]) {
      _items
          .add(PackingItem(id: _generateId(), name: name, category: category));
    }
    unawaited(_saveItems());
  }

  /// Saves the latest state. Changes made during a write are merged into a
  /// single follow-up write, which completes even if the page is closed.
  Future<void> _saveItems() async {
    _hasUnsavedChanges = true;
    if (_isSaving) return;
    _isSaving = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      while (_hasUnsavedChanges) {
        _hasUnsavedChanges = false;
        if (!await prefs.setString(_storageKey, jsonEncode(_items))) {
          throw StateError('Write rejected');
        }
      }
    } catch (e) {
      log('Error saving packing list: $e');
      _showMessage('Could not save the packing list');
    } finally {
      _isSaving = false;
    }
  }

  void _change(VoidCallback change) {
    setState(change);
    unawaited(_saveItems());
  }

  void _showMessage(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), action: action, persist: false),
      );
  }

  String _generateId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    _lastId = now > _lastId ? now : _lastId + 1;
    return '$_lastId';
  }

  void _deleteItem(PackingItem item) {
    final index = _items.indexOf(item);
    if (index == -1) return;
    _change(() => _items.removeAt(index));
    _showMessage(
      '${item.name} removed',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          if (!mounted) return;
          _change(() => _items.insert(index.clamp(0, _items.length), item));
        },
      ),
    );
  }

  Future<void> _showAddItemDialog() async {
    final result = await showDialog<({String name, String category})>(
      context: context,
      builder: (context) => _AddItemDialog(
        initialCategory:
            _selectedCategory == _allCategories ? 'Other' : _selectedCategory,
      ),
    );
    if (result == null || !mounted) return;
    _change(
      () => _items.add(
        PackingItem(
          id: _generateId(),
          name: result.name,
          category: result.category,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Packing list')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildList(context),
      floatingActionButton: _isLoading
          ? null
          : FloatingActionButton(
              onPressed: _showAddItemDialog,
              tooltip: 'Add item',
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _buildList(BuildContext context) {
    final toPack = <PackingItem>[];
    final packed = <PackingItem>[];
    for (final item in _items) {
      if (_selectedCategory == _allCategories ||
          item.category == _selectedCategory) {
        (item.packed ? packed : toPack).add(item);
      }
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _buildProgress(context)),
        SliverToBoxAdapter(child: _buildCategoryFilter()),
        if (toPack.isEmpty && packed.isEmpty)
          SliverToBoxAdapter(child: _buildEmpty(context)),
        ..._buildSection(context, 'To pack', toPack),
        ..._buildSection(context, 'Packed', packed),
        // Keeps the last item clear of the add button.
        const SliverPadding(padding: EdgeInsets.only(bottom: 88)),
      ],
    );
  }

  Widget _buildProgress(BuildContext context) {
    final theme = Theme.of(context);
    final packedCount = _items.where((item) => item.packed).length;
    final isDone = _items.isNotEmpty && packedCount == _items.length;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.tripPlan.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isDone
                  ? 'All packed, ready to go!'
                  : '$packedCount of ${_items.length} packed',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: _items.isEmpty ? 0 : packedCount / _items.length,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              semanticsLabel: 'Packing progress',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryFilter() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        spacing: 8,
        children: [
          for (final category in [_allCategories, ..._categoryIcons.keys])
            ChoiceChip(
              label: Text(category),
              selected: category == _selectedCategory,
              onSelected: (_) => setState(() => _selectedCategory = category),
            ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          Icon(
            Icons.backpack_outlined,
            size: 56,
            color: theme.colorScheme.primary.withAlpha(80),
          ),
          const SizedBox(height: 12),
          Text(
            _selectedCategory == _allCategories
                ? 'Your packing list is empty'
                : 'Nothing in ${_selectedCategory.toLowerCase()} yet',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: _showAddItemDialog,
            icon: const Icon(Icons.add),
            label: const Text('Add item'),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSection(
    BuildContext context,
    String title,
    List<PackingItem> items,
  ) {
    if (items.isEmpty) return const [];
    final theme = Theme.of(context);
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Semantics(
            header: true,
            child: Text(
              '$title (${items.length})',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
      SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, index) => _buildItem(theme, items[index]),
      ),
    ];
  }

  Widget _buildItem(ThemeData theme, PackingItem item) {
    final colors = theme.colorScheme;
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: colors.errorContainer,
        child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
      ),
      onDismissed: (_) => _deleteItem(item),
      child: CheckboxListTile(
        value: item.packed,
        onChanged: (value) => _change(() => item.packed = value ?? false),
        title: Text(
          item.name,
          style: item.packed
              ? TextStyle(
                  decoration: TextDecoration.lineThrough,
                  color: colors.onSurfaceVariant,
                )
              : null,
        ),
        subtitle: Text(item.category),
        secondary: CircleAvatar(
          backgroundColor: colors.secondaryContainer,
          foregroundColor: colors.onSecondaryContainer,
          child: Icon(_categoryIcons[item.category] ?? Icons.category),
        ),
      ),
    );
  }
}

class _AddItemDialog extends StatefulWidget {
  final String initialCategory;

  const _AddItemDialog({required this.initialCategory});

  @override
  State<_AddItemDialog> createState() => _AddItemDialogState();
}

class _AddItemDialogState extends State<_AddItemDialog> {
  final _nameController = TextEditingController();
  late String _category = widget.initialCategory;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop((name: name, category: _category));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Add item'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Item name'),
            textCapitalization: TextCapitalization.sentences,
            autofocus: true,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              for (final category in _categoryIcons.keys)
                DropdownMenuItem(value: category, child: Text(category)),
            ],
            onChanged: (value) => _category = value ?? _category,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder(
          valueListenable: _nameController,
          builder: (context, value, _) => FilledButton(
            onPressed: value.text.trim().isEmpty ? null : _submit,
            child: const Text('Add'),
          ),
        ),
      ],
    );
  }
}
