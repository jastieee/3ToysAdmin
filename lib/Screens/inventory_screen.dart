import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import '../db/DBResult.dart';

// ── Palette ───────────────────────────────────────────────────────────────
const _bg      = Color(0xFF0F1117);
const _surface = Color(0xFF1A1D27);
const _border  = Color(0x12FFFFFF);
const _blue    = Color(0xFF1A73E8);
const _green   = Color(0xFF34A853);
const _amber   = Color(0xFFFBBC05);
const _red     = Color(0xFFEA4335);
const _teal    = Color(0xFF00ACC1);
const _purple  = Color(0xFF9C27B0);
const _textHi  = Colors.white;
const _textLo  = Color(0x99FFFFFF);

// ─────────────────────────────────────────────────────────────────────────────
class InventoryScreen extends StatefulWidget {
  final Map<String, dynamic>? currentUser;
  const InventoryScreen({super.key, this.currentUser});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);

  bool    _loading = true;
  String? _error;

  List<Map<String, dynamic>> _warehouse   = [];
  List<Map<String, dynamic>> _store       = [];
  List<Map<String, dynamic>> _warehouses  = [];
  List<Map<String, dynamic>> _stores      = [];

  String _searchWarehouse = '';
  String _searchStore     = '';

  int? _selectedWarehouseId;
  int? _selectedStoreId;

  bool get _isWindows {
    try { return !kIsWeb && Platform.isWindows; } catch (_) { return false; }
  }

  int get _currentUserId => (widget.currentUser?['user_id'] as int?) ?? 0;

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final result = await DBService.instance.fetchInventory();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success) {
        _warehouse  = _toList(result.data?['warehouse']);
        _store      = _toList(result.data?['store']);
        _warehouses = _toList(result.data?['warehouses']);
        _stores     = _toList(result.data?['stores']);
      } else {
        _error = result.message;
      }
    });
  }

  List<Map<String, dynamic>> _toList(dynamic v) =>
      (v as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];

  // ── Filtered ──────────────────────────────────────────────────────────────
  List<Map<String, dynamic>> get _filteredWarehouse => _warehouse.where((r) {
    final q = _searchWarehouse.toLowerCase();
    if (_selectedWarehouseId != null &&
        r['warehouse_id'] != _selectedWarehouseId) return false;
    return q.isEmpty ||
        (r['product_code']     as String? ?? '').toLowerCase().contains(q) ||
        (r['item_description'] as String? ?? '').toLowerCase().contains(q);
  }).toList();

  List<Map<String, dynamic>> get _filteredStore => _store.where((r) {
    final q = _searchStore.toLowerCase();
    if (_selectedStoreId != null &&
        r['store_id'] != _selectedStoreId) return false;
    return q.isEmpty ||
        (r['product_code']     as String? ?? '').toLowerCase().contains(q) ||
        (r['item_description'] as String? ?? '').toLowerCase().contains(q);
  }).toList();

  // ── Snack ─────────────────────────────────────────────────────────────────
  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? _red : _green,
      behavior: SnackBarBehavior.floating,
    ));
  }

  // ── Open add/edit dialog ──────────────────────────────────────────────────
  Future<void> _openForm({
    required String target,
    Map<String, dynamic>? existing,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _StockFormDialog(
        target:        target,
        existing:      existing,
        warehouses:    _warehouses,
        stores:        _stores,
        currentUserId: _currentUserId,
      ),
    );
    if (ok == true) _load();
  }

  // ── Delete ────────────────────────────────────────────────────────────────
  Future<void> _confirmDelete({
    required String target,
    required Map<String, dynamic> item,
  }) async {
    final code = item['product_code'] as String;
    final desc = (item['item_description'] as String? ?? '').trim();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDialog(
        title:        'Remove Stock Entry',
        message:      'Remove "$desc" ($code) from ${target == 'warehouse' ? 'warehouse' : 'store'} inventory?',
        confirmLabel: 'Remove',
        confirmColor: _red,
      ),
    );
    if (ok != true || !mounted) return;

    final result = await DBService.instance.deleteInventoryEntry(
      target:        target,
      productCode:   code,
      warehouseId:   item['warehouse_id'] as int?,
      storeId:       item['store_id']     as int?,
      performedBy:   _currentUserId,
    );
    if (!mounted) return;

    if (result.success) {
      setState(() {
        if (target == 'warehouse') {
          _warehouse.removeWhere((r) =>
          r['product_code'] == code && r['warehouse_id'] == item['warehouse_id']);
        } else {
          _store.removeWhere((r) =>
          r['product_code'] == code && r['store_id'] == item['store_id']);
        }
      });
      _snack('Stock entry removed');
    } else {
      _snack(result.message, error: true);
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: _blue));
    if (_error != null) return _ErrorView(message: _error!, onRetry: _load);

    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        _buildHeader(),
        _buildTabBar(),
        Expanded(child: TabBarView(
          controller: _tabs,
          children: [
            _WarehouseTab(
              items:               _filteredWarehouse,
              allItems:            _warehouse,
              isWindows:           _isWindows,
              onSearch:            (v) => setState(() => _searchWarehouse = v),
              onAdd:               () => _openForm(target: 'warehouse'),
              onEdit:              (item) => _openForm(target: 'warehouse', existing: item),
              onDelete:            (item) => _confirmDelete(target: 'warehouse', item: item),
              onRefresh:           _load,
              selectedWarehouseId: _selectedWarehouseId,
              warehouses:          _warehouses,
              onWarehouseFilter:   (id) => setState(() => _selectedWarehouseId = id),
            ),
            _StoreTab(
              items:           _filteredStore,
              allItems:        _store,
              isWindows:       _isWindows,
              onSearch:        (v) => setState(() => _searchStore = v),
              onAdd:           () => _openForm(target: 'store'),
              onEdit:          (item) => _openForm(target: 'store', existing: item),
              onDelete:        (item) => _confirmDelete(target: 'store', item: item),
              onRefresh:       _load,
              selectedStoreId: _selectedStoreId,
              stores:          _stores,
              onStoreFilter:   (id) => setState(() => _selectedStoreId = id),
            ),
          ],
        )),
      ]),
    );
  }

  Widget _buildHeader() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
    child: Row(children: [
      const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Inventory',
            style: TextStyle(color: _textHi, fontSize: 24, fontWeight: FontWeight.w700)),
        SizedBox(height: 2),
        Text('Warehouse & store stock — products master required',
            style: TextStyle(color: _textLo, fontSize: 12)),
      ]),
      const Spacer(),
      IconButton(
        tooltip: 'Refresh',
        icon: const Icon(Icons.refresh_rounded, color: _textLo),
        onPressed: _load,
      ),
    ]),
  );

  Widget _buildTabBar() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
    child: Container(
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: TabBar(
        controller: _tabs,
        indicator: BoxDecoration(
          color: _blue.withOpacity(0.15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _blue.withOpacity(0.4)),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: _blue,
        unselectedLabelColor: _textLo,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        tabs: [
          Tab(child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.warehouse_rounded, size: 16),
            const SizedBox(width: 6),
            const Text('Warehouse'),
            const SizedBox(width: 6),
            _CountBadge(count: _warehouse.length, color: _teal),
          ])),
          Tab(child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.storefront_rounded, size: 16),
            const SizedBox(width: 6),
            const Text('Store'),
            const SizedBox(width: 6),
            _CountBadge(count: _store.length, color: _green),
          ])),
        ],
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Filter Chip
// ─────────────────────────────────────────────────────────────────────────────
class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color color;
  const _FilterChip({required this.label, required this.selected,
    required this.onTap, required this.color});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? color.withOpacity(0.18) : _surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: selected ? color.withOpacity(0.6) : _border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Text(label,
          style: TextStyle(
            color: selected ? color : _textLo,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          )),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Location Badge — with overflow protection
// ─────────────────────────────────────────────────────────────────────────────
class _LocationBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  const _LocationBadge({required this.label,
    required this.color, required this.icon});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withOpacity(0.08),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withOpacity(0.25)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: color, size: 11),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          label,
          style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600),
          overflow: TextOverflow.ellipsis,
          maxLines: 1,
        ),
      ),
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Warehouse Tab
// ─────────────────────────────────────────────────────────────────────────────
class _WarehouseTab extends StatelessWidget {
  final List<Map<String, dynamic>> items, allItems;
  final bool isWindows;
  final ValueChanged<String> onSearch;
  final RefreshCallback onAdd, onRefresh;
  final ValueChanged<Map<String, dynamic>> onEdit, onDelete;
  final int? selectedWarehouseId;
  final List<Map<String, dynamic>> warehouses;
  final ValueChanged<int?> onWarehouseFilter;

  const _WarehouseTab({
    required this.items,
    required this.allItems,
    required this.isWindows,
    required this.onSearch,
    required this.onAdd,
    required this.onRefresh,
    required this.onEdit,
    required this.onDelete,
    required this.onWarehouseFilter,
    this.selectedWarehouseId,
    this.warehouses = const [],
  });

  double get _totalValue => allItems.fold(0.0, (s, r) => s + ((r['total_cost'] as num?)?.toDouble() ?? 0));
  int    get _totalUnits => allItems.fold(0,   (s, r) => s + ((r['quantity']   as num?)?.toInt()   ?? 0));
  int    get _lowStock   => allItems.where((r) => ((r['quantity'] as num?)?.toInt() ?? 0) <= 10).length;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: _blue, backgroundColor: _surface, onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildControls()),
          SliverToBoxAdapter(child: _buildStats()),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          isWindows ? _buildTable() : _buildCards(),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  Widget _buildControls() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    child: Column(children: [
      Row(children: [
        Expanded(child: _SearchBar(hint: 'Search warehouse stock…', onChanged: onSearch)),
        const SizedBox(width: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: _teal,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          onPressed: onAdd,
          icon:  const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Stock'),
        ),
      ]),
      const SizedBox(height: 8),
      DropdownButtonFormField<int?>(
        value: selectedWarehouseId,
        dropdownColor: _surface,
        style: const TextStyle(color: _textHi, fontSize: 14),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.warehouse_rounded, color: _textLo, size: 18),
          hintText: 'All Warehouses',
          hintStyle: const TextStyle(color: _textLo, fontSize: 13),
          filled: true, fillColor: _surface,
          border:        OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _border)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _teal, width: 1.5)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        ),
        items: [
          const DropdownMenuItem(value: null, child: Text('All Warehouses')),
          ...warehouses.map((w) => DropdownMenuItem(
            value: w['warehouse_id'] as int,
            child: Text(w['warehouse_address'] as String? ?? ''),  // address only
          )),
        ],
        onChanged: (id) => onWarehouseFilter(id),
      ),
    ]),
  );

  Widget _buildStats() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 14, 24, 4),
    child: Wrap(spacing: 8, runSpacing: 8, children: [
      _MiniStat(label: 'SKUs',        value: '${allItems.length}', color: _teal),
      _MiniStat(label: 'Total Units', value: '$_totalUnits',       color: _blue),
      _MiniStat(label: 'Total Value', value: '₱${_totalValue.toStringAsFixed(2)}', color: _green),
      if (_lowStock > 0)
        _MiniStat(label: 'Low Stock', value: '$_lowStock', color: _red),
    ]),
  );

  Widget _buildTable() => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Container(
        decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border)),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(children: const [
              Expanded(flex: 2, child: _TH('CODE')),
              Expanded(flex: 5, child: _TH('DESCRIPTION')),
              Expanded(flex: 3, child: _TH('LOCATION')),
              Expanded(flex: 2, child: _TH('QTY')),
              Expanded(flex: 2, child: _TH('UNIT PRICE')),
              Expanded(flex: 2, child: _TH('TOTAL COST')),
              SizedBox(width: 80, child: _TH('ACTIONS')),
            ]),
          ),
          const Divider(height: 1, color: _border),
          if (items.isEmpty)
            const Padding(padding: EdgeInsets.all(32),
                child: Text('No warehouse stock found', style: TextStyle(color: _textLo)))
          else
            ...items.asMap().entries.map((e) => Column(children: [
              if (e.key > 0) const Divider(height: 1, color: _border),
              _WhTableRow(item: e.value, onEdit: () => onEdit(e.value), onDelete: () => onDelete(e.value)),
            ])),
        ]),
      ),
    ),
  );

  Widget _buildCards() => SliverList(
    delegate: SliverChildBuilderDelegate(
          (ctx, i) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: _WhCard(item: items[i], onEdit: () => onEdit(items[i]), onDelete: () => onDelete(items[i])),
      ),
      childCount: items.length,
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Store Tab
// ─────────────────────────────────────────────────────────────────────────────
class _StoreTab extends StatelessWidget {
  final List<Map<String, dynamic>> items, allItems;
  final bool isWindows;
  final ValueChanged<String> onSearch;
  final RefreshCallback onAdd, onRefresh;
  final ValueChanged<Map<String, dynamic>> onEdit, onDelete;
  final int? selectedStoreId;
  final List<Map<String, dynamic>> stores;
  final ValueChanged<int?> onStoreFilter;

  const _StoreTab({
    required this.items,
    required this.allItems,
    required this.isWindows,
    required this.onSearch,
    required this.onAdd,
    required this.onRefresh,
    required this.onEdit,
    required this.onDelete,
    required this.onStoreFilter,
    this.selectedStoreId,
    this.stores = const [],
  });

  double get _totalValue => allItems.fold(0.0, (s, r) => s + ((r['total_cost'] as num?)?.toDouble() ?? 0));
  int    get _totalUnits => allItems.fold(0,   (s, r) => s + ((r['quantity_in_stock'] as num?)?.toInt() ?? 0));
  int    get _lowStock   => allItems.where((r) => ((r['quantity_in_stock'] as num?)?.toInt() ?? 0) <= 10).length;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: _blue, backgroundColor: _surface, onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildControls()),
          SliverToBoxAdapter(child: _buildStats()),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          isWindows ? _buildTable() : _buildCards(),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  Widget _buildControls() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    child: Column(children: [
      Row(children: [
        Expanded(child: _SearchBar(hint: 'Search store stock…', onChanged: onSearch)),
        const SizedBox(width: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: _green,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          onPressed: onAdd,
          icon:  const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add Stock'),
        ),
      ]),
      const SizedBox(height: 8),
      DropdownButtonFormField<int?>(
        value: selectedStoreId,
        dropdownColor: _surface,
        style: const TextStyle(color: _textHi, fontSize: 14),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.storefront_rounded, color: _textLo, size: 18),
          hintText: 'All Stores',
          hintStyle: const TextStyle(color: _textLo, fontSize: 13),
          filled: true, fillColor: _surface,
          border:        OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _border)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _green, width: 1.5)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        ),
        items: [
          const DropdownMenuItem(value: null, child: Text('All Stores')),
          ...stores.map((s) => DropdownMenuItem(
            value: s['store_id'] as int,
            child: Text(s['store_address'] as String? ?? ''),  // address only
          )),
        ],
        onChanged: (id) => onStoreFilter(id),
      ),
    ]),
  );

  Widget _buildStats() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 14, 24, 4),
    child: Wrap(spacing: 8, runSpacing: 8, children: [
      _MiniStat(label: 'SKUs',        value: '${allItems.length}', color: _green),
      _MiniStat(label: 'Total Units', value: '$_totalUnits',       color: _blue),
      _MiniStat(label: 'Total Value', value: '₱${_totalValue.toStringAsFixed(2)}', color: _teal),
      if (_lowStock > 0)
        _MiniStat(label: 'Low Stock', value: '$_lowStock', color: _red),
    ]),
  );

  Widget _buildTable() => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Container(
        decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border)),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(children: const [
              Expanded(flex: 2, child: _TH('CODE')),
              Expanded(flex: 5, child: _TH('DESCRIPTION')),
              Expanded(flex: 3, child: _TH('LOCATION')),
              Expanded(flex: 2, child: _TH('IN STOCK')),
              Expanded(flex: 2, child: _TH('UNIT PRICE')),
              Expanded(flex: 2, child: _TH('TOTAL COST')),
              Expanded(flex: 2, child: _TH('AS OF')),
              SizedBox(width: 80, child: _TH('ACTIONS')),
            ]),
          ),
          const Divider(height: 1, color: _border),
          if (items.isEmpty)
            const Padding(padding: EdgeInsets.all(32),
                child: Text('No store stock found', style: TextStyle(color: _textLo)))
          else
            ...items.asMap().entries.map((e) => Column(children: [
              if (e.key > 0) const Divider(height: 1, color: _border),
              _StTableRow(item: e.value, onEdit: () => onEdit(e.value), onDelete: () => onDelete(e.value)),
            ])),
        ]),
      ),
    ),
  );

  Widget _buildCards() => SliverList(
    delegate: SliverChildBuilderDelegate(
          (ctx, i) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: _StCard(item: items[i], onEdit: () => onEdit(items[i]), onDelete: () => onDelete(items[i])),
      ),
      childCount: items.length,
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Warehouse table row & card
// ─────────────────────────────────────────────────────────────────────────────
class _WhTableRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onEdit, onDelete;
  const _WhTableRow({required this.item, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final qty   = (item['quantity']   as num?)?.toInt()    ?? 0;
    final price = (item['unit_price'] as num?)?.toDouble() ?? 0;
    final cost  = (item['total_cost'] as num?)?.toDouble() ?? 0;
    final isLow = qty <= 10;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Row(children: [
        Expanded(flex: 2, child: Text(item['product_code'] as String? ?? '',
            style: const TextStyle(color: _teal, fontSize: 13, fontWeight: FontWeight.w600,
                fontFamily: 'monospace'))),
        Expanded(flex: 5, child: Text((item['item_description'] as String? ?? '').trim(),
            style: const TextStyle(color: _textHi, fontSize: 13), overflow: TextOverflow.ellipsis)),
        Expanded(flex: 3, child: _LocationBadge(
          label:    item['warehouse_address']    as String? ?? '',
          color: _teal,
          icon:  Icons.warehouse_rounded,
        )),
        Expanded(flex: 2, child: Row(children: [
          if (isLow) const Icon(Icons.warning_amber_rounded, color: _amber, size: 14),
          if (isLow) const SizedBox(width: 4),
          Text('$qty', style: TextStyle(
              color: qty == 0 ? _red : isLow ? _amber : _textHi,
              fontSize: 13, fontWeight: FontWeight.w700)),
        ])),
        Expanded(flex: 2, child: Text('₱${price.toStringAsFixed(2)}',
            style: const TextStyle(color: _textLo, fontSize: 13))),
        Expanded(flex: 2, child: Text('₱${cost.toStringAsFixed(2)}',
            style: const TextStyle(color: _green, fontSize: 13, fontWeight: FontWeight.w600))),
        SizedBox(width: 80, child: Row(children: [
          _IconBtn(icon: Icons.edit_rounded,   color: _blue, tooltip: 'Edit',   onTap: onEdit),
          const SizedBox(width: 4),
          _IconBtn(icon: Icons.delete_rounded, color: _red,  tooltip: 'Remove', onTap: onDelete),
        ])),
      ]),
    );
  }
}

class _WhCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onEdit, onDelete;
  const _WhCard({required this.item, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final qty   = (item['quantity']   as num?)?.toInt()    ?? 0;
    final price = (item['unit_price'] as num?)?.toDouble() ?? 0;
    final cost  = (item['total_cost'] as num?)?.toDouble() ?? 0;
    final isLow = qty <= 10;
    final code  = item['product_code'] as String? ?? '';
    final desc  = (item['item_description'] as String? ?? '').trim();

    return Container(
      margin: const EdgeInsets.only(bottom: 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface, borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isLow ? _amber.withOpacity(0.4) : _border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _CodeBadge(code, _teal),
          const Spacer(),
          if (isLow) Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: _amber.withOpacity(0.12),
                borderRadius: BorderRadius.circular(6), border: Border.all(color: _amber.withOpacity(0.4))),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.warning_amber_rounded, color: _amber, size: 12),
              SizedBox(width: 4),
              Text('Low', style: TextStyle(color: _amber, fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
          _IconBtn(icon: Icons.edit_rounded,   color: _blue, tooltip: 'Edit',   onTap: onEdit),
          const SizedBox(width: 4),
          _IconBtn(icon: Icons.delete_rounded, color: _red,  tooltip: 'Remove', onTap: onDelete),
        ]),
        const SizedBox(height: 8),
        Text(desc, style: const TextStyle(color: _textHi, fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        _LocationBadge(
          label:    item['warehouse_address'] as String? ?? '',
          color: _teal,
          icon:  Icons.warehouse_rounded,
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _InfoTile(label: 'Qty in WH', value: '$qty units',
              valueColor: qty == 0 ? _red : isLow ? _amber : _textHi)),
          const SizedBox(width: 8),
          Expanded(child: _InfoTile(label: 'Unit Price', value: '₱${price.toStringAsFixed(2)}')),
          const SizedBox(width: 8),
          Expanded(child: _InfoTile(label: 'Total Cost', value: '₱${cost.toStringAsFixed(2)}',
              valueColor: _green)),
        ]),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Store table row & card
// ─────────────────────────────────────────────────────────────────────────────
class _StTableRow extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onEdit, onDelete;
  const _StTableRow({required this.item, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final qty   = (item['quantity_in_stock'] as num?)?.toInt()    ?? 0;
    final price = (item['unit_price']         as num?)?.toDouble() ?? 0;
    final cost  = (item['total_cost']          as num?)?.toDouble() ?? 0;
    final asOf  = (item['as_of_date'] as String? ?? '').substring(0, 10);
    final isLow = qty <= 10;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Row(children: [
        Expanded(flex: 2, child: Text(item['product_code'] as String? ?? '',
            style: const TextStyle(color: _green, fontSize: 13, fontWeight: FontWeight.w600,
                fontFamily: 'monospace'))),
        Expanded(flex: 5, child: Text((item['item_description'] as String? ?? '').trim(),
            style: const TextStyle(color: _textHi, fontSize: 13), overflow: TextOverflow.ellipsis)),
        Expanded(flex: 3, child: _LocationBadge(
          label:    item['store_address'] as String? ?? '',
          color: _green,
          icon:  Icons.storefront_rounded,
        )),
        Expanded(flex: 2, child: Row(children: [
          if (isLow) const Icon(Icons.warning_amber_rounded, color: _amber, size: 14),
          if (isLow) const SizedBox(width: 4),
          Text('$qty', style: TextStyle(
              color: qty == 0 ? _red : isLow ? _amber : _textHi,
              fontSize: 13, fontWeight: FontWeight.w700)),
        ])),
        Expanded(flex: 2, child: Text('₱${price.toStringAsFixed(2)}',
            style: const TextStyle(color: _textLo, fontSize: 13))),
        Expanded(flex: 2, child: Text('₱${cost.toStringAsFixed(2)}',
            style: const TextStyle(color: _teal, fontSize: 13, fontWeight: FontWeight.w600))),
        Expanded(flex: 2, child: Text(asOf,
            style: const TextStyle(color: _textLo, fontSize: 12))),
        SizedBox(width: 80, child: Row(children: [
          _IconBtn(icon: Icons.edit_rounded,   color: _blue, tooltip: 'Edit',   onTap: onEdit),
          const SizedBox(width: 4),
          _IconBtn(icon: Icons.delete_rounded, color: _red,  tooltip: 'Remove', onTap: onDelete),
        ])),
      ]),
    );
  }
}

class _StCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onEdit, onDelete;
  const _StCard({required this.item, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final qty   = (item['quantity_in_stock'] as num?)?.toInt()    ?? 0;
    final price = (item['unit_price']         as num?)?.toDouble() ?? 0;
    final cost  = (item['total_cost']          as num?)?.toDouble() ?? 0;
    final asOf  = (item['as_of_date'] as String? ?? '').substring(0, 10);
    final isLow = qty <= 10;
    final code  = item['product_code']      as String? ?? '';
    final desc  = (item['item_description'] as String? ?? '').trim();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface, borderRadius: BorderRadius.circular(14),
        border: Border.all(color: isLow ? _amber.withOpacity(0.4) : _border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _CodeBadge(code, _green),
          const Spacer(),
          if (isLow) Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: _amber.withOpacity(0.12),
                borderRadius: BorderRadius.circular(6), border: Border.all(color: _amber.withOpacity(0.4))),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.warning_amber_rounded, color: _amber, size: 12),
              SizedBox(width: 4),
              Text('Low', style: TextStyle(color: _amber, fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
          _IconBtn(icon: Icons.edit_rounded,   color: _blue, tooltip: 'Edit',   onTap: onEdit),
          const SizedBox(width: 4),
          _IconBtn(icon: Icons.delete_rounded, color: _red,  tooltip: 'Remove', onTap: onDelete),
        ]),
        const SizedBox(height: 8),
        Text(desc, style: const TextStyle(color: _textHi, fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        _LocationBadge(
          label:    item['store_address']    as String? ?? '',
          color: _green,
          icon:  Icons.storefront_rounded,
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _InfoTile(label: 'In Stock', value: '$qty units',
              valueColor: qty == 0 ? _red : isLow ? _amber : _textHi)),
          const SizedBox(width: 8),
          Expanded(child: _InfoTile(label: 'Unit Price', value: '₱${price.toStringAsFixed(2)}')),
          const SizedBox(width: 8),
          Expanded(child: _InfoTile(label: 'As of', value: asOf, valueColor: _textLo)),
        ]),
        const SizedBox(height: 8),
        _InfoTile(label: 'Total Cost', value: '₱${cost.toStringAsFixed(2)}', valueColor: _teal),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Stock Add / Edit Dialog
// ─────────────────────────────────────────────────────────────────────────────
class _StockFormDialog extends StatefulWidget {
  final String                     target;
  final Map<String, dynamic>?      existing;
  final List<Map<String, dynamic>> warehouses, stores;
  final int                        currentUserId;

  const _StockFormDialog({
    required this.target,
    this.existing,
    required this.warehouses,
    required this.stores,
    required this.currentUserId,
  });

  @override
  State<_StockFormDialog> createState() => _StockFormDialogState();
}

class _StockFormDialogState extends State<_StockFormDialog> {
  final _formKey  = GlobalKey<FormState>();
  late final _codeCtrl  = TextEditingController(
      text: widget.existing?['product_code'] as String? ?? '');
  late final _qtyCtrl   = TextEditingController(
      text: widget.target == 'warehouse'
          ? '${(widget.existing?['quantity']          as num?)?.toInt() ?? ''}'
          : '${(widget.existing?['quantity_in_stock'] as num?)?.toInt() ?? ''}');
  late final _priceCtrl = TextEditingController(
      text: widget.existing != null
          ? (widget.existing!['unit_price'] as num?)?.toStringAsFixed(2) ?? ''
          : '');

  int     _warehouseId = 1;
  int     _storeId     = 1;
  bool    _saving      = false;
  String? _error;

  bool get _isEdit => widget.existing != null;
  bool get _isWH   => widget.target == 'warehouse';

  @override
  void initState() {
    super.initState();
    if (widget.warehouses.isNotEmpty) _warehouseId = (widget.warehouses.first['warehouse_id'] as int?) ?? 1;
    if (widget.stores.isNotEmpty)     _storeId     = (widget.stores.first['store_id']         as int?) ?? 1;
    if (_isEdit) {
      _warehouseId = (widget.existing?['warehouse_id'] as int?) ?? _warehouseId;
      _storeId     = (widget.existing?['store_id']     as int?) ?? _storeId;
    }
  }

  @override
  void dispose() {
    _codeCtrl.dispose(); _qtyCtrl.dispose(); _priceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _saving = true; _error = null; });

    final code  = _codeCtrl.text.trim().toUpperCase();
    final qty   = int.tryParse(_qtyCtrl.text.trim())     ?? 0;
    final price = double.tryParse(_priceCtrl.text.trim()) ?? 0;

    DBResult result;
    if (_isEdit) {
      result = await DBService.instance.updateInventoryEntry(
        target:      widget.target,
        productCode: code,
        quantity:    qty,
        unitPrice:   price,
        warehouseId: _isWH ? _warehouseId : null,
        storeId:     _isWH ? null : _storeId,
        performedBy: widget.currentUserId,
      );
    } else {
      result = await DBService.instance.addInventoryEntry(
        target:      widget.target,
        productCode: code,
        quantity:    qty,
        unitPrice:   price,
        warehouseId: _isWH ? _warehouseId : null,
        storeId:     _isWH ? null : _storeId,
        performedBy: widget.currentUserId,
      );
    }

    if (!mounted) return;
    if (result.success) {
      Navigator.of(context).pop(true);
    } else {
      setState(() { _saving = false; _error = result.message; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final accentColor   = _isWH ? _teal : _green;
    final locationLabel = _isWH ? 'Warehouse' : 'Store';

    return Dialog(
      backgroundColor: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: _formKey,
              child: Column(mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(width: 36, height: 36,
                        decoration: BoxDecoration(
                          color: accentColor.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: accentColor.withOpacity(0.4)),
                        ),
                        child: Icon(_isWH ? Icons.warehouse_rounded : Icons.storefront_rounded,
                            color: accentColor, size: 18),
                      ),
                      const SizedBox(width: 12),
                      Text('${_isEdit ? 'Edit' : 'Add'} $locationLabel Stock',
                          style: const TextStyle(color: _textHi, fontSize: 17, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: _textLo),
                        onPressed: () => Navigator.of(context).pop(false),
                      ),
                    ]),

                    if (!_isEdit) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: _blue.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _blue.withOpacity(0.25)),
                        ),
                        child: const Row(children: [
                          Icon(Icons.info_outline_rounded, color: _blue, size: 16),
                          SizedBox(width: 8),
                          Expanded(child: Text(
                            'Product must exist in the Product Master before it can be added to inventory.',
                            style: TextStyle(color: _blue, fontSize: 12),
                          )),
                        ]),
                      ),
                    ],

                    const SizedBox(height: 20),

                    _Label('$locationLabel'),
                    const SizedBox(height: 6),
                    _isWH
                        ? _dropdown<int>(
                      value: _warehouseId,
                      items: widget.warehouses.map((w) => DropdownMenuItem(
                        value: w['warehouse_id'] as int,
                        child: Text(w['warehouse_name'] as String),
                      )).toList(),
                      onChanged: (v) => setState(() => _warehouseId = v!),
                    )
                        : _dropdown<int>(
                      value: _storeId,
                      items: widget.stores.map((s) => DropdownMenuItem(
                        value: s['store_id'] as int,
                        child: Text(s['store_name'] as String),
                      )).toList(),
                      onChanged: (v) => setState(() => _storeId = v!),
                    ),

                    const SizedBox(height: 16),

                    const _Label('Product Code *'),
                    const SizedBox(height: 6),
                    _Field(
                      controller: _codeCtrl,
                      hint:      'e.g. 20001',
                      icon:      Icons.qr_code_rounded,
                      readOnly:  _isEdit,
                      keyType:   TextInputType.text,
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),

                    const SizedBox(height: 16),

                    Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const _Label('Quantity *'),
                        const SizedBox(height: 6),
                        _Field(
                          controller: _qtyCtrl,
                          hint:    '0',
                          icon:    Icons.numbers_rounded,
                          keyType: TextInputType.number,
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) return 'Required';
                            if (int.tryParse(v.trim()) == null) return 'Must be a whole number';
                            if (int.parse(v.trim()) < 0)        return 'Cannot be negative';
                            return null;
                          },
                        ),
                      ])),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const _Label('Unit Price (₱) *'),
                        const SizedBox(height: 6),
                        _Field(
                          controller: _priceCtrl,
                          hint:    '0.00',
                          icon:    Icons.attach_money_rounded,
                          keyType: const TextInputType.numberWithOptions(decimal: true),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) return 'Required';
                            if (double.tryParse(v.trim()) == null) return 'Invalid price';
                            if (double.parse(v.trim()) < 0)        return 'Cannot be negative';
                            return null;
                          },
                        ),
                      ])),
                    ]),

                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: _red.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _red.withOpacity(0.3))),
                        child: Row(children: [
                          const Icon(Icons.error_outline, color: _red, size: 16),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_error!, style: const TextStyle(color: _red, fontSize: 13))),
                        ]),
                      ),
                    ],

                    const SizedBox(height: 24),

                    Row(children: [
                      Expanded(child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: _border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 14)),
                        onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                        child: const Text('Cancel', style: TextStyle(color: _textLo)),
                      )),
                      const SizedBox(width: 12),
                      Expanded(child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: accentColor,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 14)),
                        onPressed: _saving ? null : _submit,
                        child: _saving
                            ? const SizedBox(width: 18, height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : Text(_isEdit ? 'Save Changes' : 'Add Stock',
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                      )),
                    ]),
                  ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dropdown<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) =>
      DropdownButtonFormField<T>(
        value: value,
        items: items,
        onChanged: onChanged,
        dropdownColor: _surface,
        style: const TextStyle(color: _textHi, fontSize: 14),
        decoration: InputDecoration(
          filled: true, fillColor: Colors.white.withOpacity(0.04),
          border:        OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _border)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: _blue, width: 1.5)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared small widgets
// ─────────────────────────────────────────────────────────────────────────────
class _CountBadge extends StatelessWidget {
  final int count; final Color color;
  const _CountBadge({required this.count, required this.color});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(10)),
    child: Text('$count', style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
  );
}

class _CodeBadge extends StatelessWidget {
  final String code; final Color color;
  const _CodeBadge(this.code, this.color);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6), border: Border.all(color: color.withOpacity(0.35))),
    child: Text(code, style: TextStyle(color: color, fontSize: 12,
        fontWeight: FontWeight.w700, fontFamily: 'monospace')),
  );
}

class _CatBadge extends StatelessWidget {
  final String label;
  const _CatBadge(this.label);
  @override
  Widget build(BuildContext context) {
    if (label.isEmpty) return const Text('—', style: TextStyle(color: _textLo, fontSize: 12));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: _amber.withOpacity(0.10),
          borderRadius: BorderRadius.circular(5), border: Border.all(color: _amber.withOpacity(0.3))),
      child: Text(label, style: const TextStyle(color: _amber, fontSize: 11, fontWeight: FontWeight.w500),
          overflow: TextOverflow.ellipsis),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final String label, value; final Color? valueColor;
  const _InfoTile({required this.label, required this.value, this.valueColor});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _border)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(color: _textLo, fontSize: 10)),
      const SizedBox(height: 2),
      Text(value, style: TextStyle(
          color: valueColor ?? _textHi, fontSize: 13, fontWeight: FontWeight.w700),
          overflow: TextOverflow.ellipsis),
    ]),
  );
}

class _MiniStat extends StatelessWidget {
  final String label, value; final Color color;
  const _MiniStat({required this.label, required this.value, required this.color});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Text(value, style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(color: _textLo, fontSize: 12)),
    ]),
  );
}

class _SearchBar extends StatelessWidget {
  final String hint; final ValueChanged<String> onChanged;
  const _SearchBar({required this.hint, required this.onChanged});
  @override
  Widget build(BuildContext context) => TextField(
    style: const TextStyle(color: _textHi, fontSize: 14),
    decoration: InputDecoration(
      hintText: hint, hintStyle: const TextStyle(color: _textLo, fontSize: 13),
      prefixIcon: const Icon(Icons.search_rounded, color: _textLo, size: 20),
      filled: true, fillColor: _surface,
      border:        OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _blue, width: 1.5)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    onChanged: onChanged,
  );
}

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String hint; final IconData icon;
  final bool readOnly;
  final TextInputType keyType;
  final String? Function(String?)? validator;

  const _Field({
    required this.controller, required this.hint, required this.icon,
    this.readOnly = false,
    this.keyType = TextInputType.text,
    this.validator,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller, readOnly: readOnly, validator: validator,
    keyboardType: keyType,
    style: TextStyle(color: readOnly ? _textLo : _textHi, fontSize: 14),
    decoration: InputDecoration(
      hintText: hint, hintStyle: const TextStyle(color: _textLo, fontSize: 13),
      prefixIcon: Icon(icon, color: _textLo, size: 18),
      filled: true, fillColor: readOnly ? Colors.white.withOpacity(0.02) : Colors.white.withOpacity(0.04),
      border:        OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _blue, width: 1.5)),
      errorBorder:   OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _red)),
      errorStyle:    const TextStyle(color: _red, fontSize: 11),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    ),
  );
}

class _TH extends StatelessWidget {
  final String text;
  const _TH(this.text);
  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(color: _textLo, fontSize: 11,
          fontWeight: FontWeight.w600, letterSpacing: 0.5));
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);
  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(color: _textLo, fontSize: 12, fontWeight: FontWeight.w500));
}

class _IconBtn extends StatelessWidget {
  final IconData icon; final Color color; final String tooltip; final VoidCallback onTap;
  const _IconBtn({required this.icon, required this.color, required this.tooltip, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8),
        child: Padding(padding: const EdgeInsets.all(6),
            child: Icon(icon, color: color, size: 18))),
  );
}

class _ConfirmDialog extends StatelessWidget {
  final String title, message, confirmLabel; final Color confirmColor;
  const _ConfirmDialog({required this.title, required this.message,
    required this.confirmLabel, required this.confirmColor});
  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: _surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    title: Text(title, style: const TextStyle(color: _textHi, fontWeight: FontWeight.w700)),
    content: Text(message, style: const TextStyle(color: _textLo, fontSize: 13)),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel', style: TextStyle(color: _textLo))),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: confirmColor,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(confirmLabel),
      ),
    ],
  );
}

class _ErrorView extends StatelessWidget {
  final String message; final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(32),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.cloud_off_rounded, color: _textLo, size: 48),
      const SizedBox(height: 16),
      Text(message, style: const TextStyle(color: _textLo, fontSize: 13), textAlign: TextAlign.center),
      const SizedBox(height: 20),
      ElevatedButton.icon(
        style: ElevatedButton.styleFrom(backgroundColor: _blue),
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded, size: 16),
        label: const Text('Retry'),
      ),
    ]),
  ));
}