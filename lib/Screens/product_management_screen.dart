import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import '../db/DBResult.dart';
import '../Utils/app_theme.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import 'dart:convert';
import '../DB/env.dart';

// ── Palette ───────────────────────────────────────────────────────────────
AppTheme get _t => themeNotifier.theme;
Color get _bg => _t.bg;
Color get _surface => _t.surface;
Color get _border => _t.border;
Color get _blue => _t.blue;
Color get _green => _t.green;
Color get _amber => _t.amber;
Color get _red => _t.red;
Color get _teal => _t.teal;
Color get _textHi => _t.textHi;
Color get _textLo => _t.textLo;

class ProductManagementScreen extends StatefulWidget {
  final Map<String, dynamic>? currentUser;
  const ProductManagementScreen({super.key, this.currentUser});

  @override
  State<ProductManagementScreen> createState() => _ProductManagementScreenState();
}

class _ProductManagementScreenState extends State<ProductManagementScreen> {
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _pendingItems = [];
  List<String> _categories = [];

  bool _pendingLoading = false;
  int _tabIndex = 0;

  String _searchQuery = '';

  int _itemsPerPage = 10;
  int _currentPage = 1;

  final List<int> _pageSizeOptions = [10, 20, 50, 100];

  bool get _isWindows {
    try {
      return !kIsWeb && Platform.isWindows;
    } catch (_) {
      return false;
    }
  }

  int get _currentUserId => _toInt(widget.currentUser?['user_id']);

  @override
  void initState() {
    super.initState();
    _load();
    _loadPending();
  }

  // ── Safe converters ─────────────────────────────────────────────────────
  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  String _toStr(dynamic v) => v?.toString() ?? '';

  List<Map<String, dynamic>> _toList(dynamic v) =>
      (v as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ??
          [];

  List<String> _toStrList(dynamic v) =>
      (v as List?)?.map((e) => e.toString()).toList() ?? [];

  // ── Loaders ─────────────────────────────────────────────────────────────
  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final result = await DBService.instance.fetchProducts();

    if (!mounted) return;

    setState(() {
      _loading = false;
      if (result.success) {
        _products = _toList(result.data?['products']);
        _categories = _toStrList(result.data?['categories']);
        _currentPage = 1;
      } else {
        _error = result.message;
      }
    });
  }

  Future<void> _loadPending() async {
    setState(() => _pendingLoading = true);
    try {
      final res = await http.post(
        Uri.parse(ENV.PENDING_ITEMS_URL),
        body: {'action': 'fetch'},
      );
      final data = jsonDecode(res.body);

      if (!mounted) return;

      setState(() {
        _pendingLoading = false;
        if (data['success'] == true) {
          _pendingItems = List<Map<String, dynamic>>.from(data['items']);
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _pendingLoading = false);
    }
  }

  // ── Filters + paging ────────────────────────────────────────────────────
  List<Map<String, dynamic>> get _filtered {
    final q = _searchQuery.trim().toLowerCase();

    return _products.where((p) {
      if (q.isEmpty) return true;
      return _toStr(p['product_code']).toLowerCase().contains(q) ||
          _toStr(p['item_description']).toLowerCase().contains(q);
    }).toList();
  }

  int get _totalPages {
    final total = _filtered.length;
    if (total == 0) return 1;
    return (total / _itemsPerPage).ceil();
  }

  List<Map<String, dynamic>> get _pagedProducts {
    final list = _filtered;
    final start = (_currentPage - 1) * _itemsPerPage;
    if (start >= list.length) return [];
    final end = (start + _itemsPerPage).clamp(0, list.length);
    return list.sublist(start, end);
  }

  void _goToPage(int page) {
    final safePage = page.clamp(1, _totalPages);
    setState(() => _currentPage = safePage);
  }

  List<dynamic> _visiblePageItems() {
    final total = _totalPages;
    final current = _currentPage;

    if (total <= 7) {
      return List<int>.generate(total, (i) => i + 1);
    }

    final items = <dynamic>[];

    items.add(1);

    if (current > 3) {
      items.add('...');
    }

    final start = current <= 3 ? 2 : current - 1;
    final end = current >= total - 2 ? total - 1 : current + 1;

    for (int i = start; i <= end; i++) {
      if (i > 1 && i < total) {
        items.add(i);
      }
    }

    if (current < total - 2) {
      items.add('...');
    }

    items.add(total);

    return items;
  }

  void _onSearchChanged(String value) {
    setState(() {
      _searchQuery = value;
      _currentPage = 1;
    });
  }

  // ── Actions ──────────────────────────────────────────────────────────────
  Future<void> _confirmDelete(Map<String, dynamic> product) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) =>
          _ConfirmDialog(
            title: 'Delete Product',
            message:
            'Remove "${_toStr(product['item_description'])}" (${_toStr(
                product['product_code'])}) permanently? '
                'This will fail if the product has existing stock records.',
            confirmLabel: 'Delete',
            confirmColor: _red,
          ),
    );

    if (ok != true || !mounted) return;

    final result = await DBService.instance.deleteProduct(
      productCode: _toStr(product['product_code']),
      performedBy: _currentUserId,
    );

    if (!mounted) return;

    if (result.success) {
      setState(() {
        _products.removeWhere((p) =>
        _toStr(p['product_code']) == _toStr(product['product_code']));
        if (_currentPage > _totalPages) _currentPage = _totalPages;
      });
      _snack('Product deleted');
    } else {
      _snack(result.message, error: true);
    }
  }

  Future<void> _openForm({Map<String, dynamic>? existing}) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ProductFormDialog(
            existing: existing,
            categories: _categories,
            currentUserId: _currentUserId,
          ),
    );

    if (ok == true) _load();
  }

  Future<void> _openUnitsForm(Map<String, dynamic> product) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ProductUnitsDialog(
        product: product,
        currentUserId: _currentUserId,
      ),
    );

    if (ok == true) _load();
  }

  Future<void> _importProductsToStore() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx'],
      withData: kIsWeb,
    );
    if (result == null || result.files.isEmpty) return;

    try {
      final res = await http.get(Uri.parse(ENV.STORES_WAREHOUSES_URL));
      final data = jsonDecode(res.body);

      if (data['success'] != true) {
        _snack('Failed to load stores/warehouses', error: true);
        return;
      }

      final stores = List<Map<String, dynamic>>.from(data['stores']);
      final warehouses = List<Map<String, dynamic>>.from(data['warehouses']);

      if (!mounted) return;

      final selection = await showDialog<Map<String, int>>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _ImportDestinationDialog(
              stores: stores,
              warehouses: warehouses,
            ),
      );

      if (selection == null) return;

      final storeId = selection['store_id']!;
      final warehouseId = selection['warehouse_id']!;

      final file = result.files.single;
      final request = http.MultipartRequest(
        'POST',
        Uri.parse(ENV.IMPORT_STORE_INVENTORY_URL),
      );

      request.fields['store_id'] = '$storeId';
      request.fields['warehouse_id'] = '$warehouseId';

      if (kIsWeb) {
        final bytes = file.bytes;
        if (bytes == null) {
          _snack('Unable to read file.', error: true);
          return;
        }
        request.files.add(
            http.MultipartFile.fromBytes('file', bytes, filename: file.name));
      } else {
        final path = file.path;
        if (path == null || path.isEmpty) {
          _snack('Invalid file.', error: true);
          return;
        }
        request.files.add(await http.MultipartFile.fromPath('file', path));
      }

      final streamed = await request.send();
      final response = await http.Response.fromStream(streamed);
      final respData = jsonDecode(response.body);

      if (response.statusCode == 200 && respData['success'] == true) {
        final inserted = _toInt(respData['inserted']);
        final errors = (respData['errors'] as List?) ?? [];

        if (errors.isEmpty) {
          _snack('Import successful: $inserted item(s) uploaded.');
        } else {
          _snack('Imported $inserted item(s) with ${errors.length} issue(s).');
        }

        await _load();
        await _loadPending();

        if (errors.isNotEmpty && mounted) {
          showDialog(
            context: context,
            builder: (_) =>
                AlertDialog(
                  backgroundColor: _surface,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  title: Text(
                    'Import Result',
                    style: TextStyle(
                        color: _textHi, fontWeight: FontWeight.w700),
                  ),
                  content: SizedBox(
                    width: 420,
                    child: SingleChildScrollView(
                      child: Text(
                        errors.join('\n'),
                        style: TextStyle(color: _textLo, fontSize: 13),
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text('Close', style: TextStyle(color: _blue)),
                    ),
                  ],
                ),
          );
        }
      } else {
        _snack(respData['message'] ?? 'Import failed.', error: true);
      }
    } catch (e) {
      _snack('Import failed: $e', error: true);
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? _red : _green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ── UI ───────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Center(child: CircularProgressIndicator(color: _blue));
    }
    if (_error != null) {
      return _ErrorView(message: _error!, onRetry: _load);
    }

    return Scaffold(
      backgroundColor: _bg,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Product Master',
                      style: TextStyle(
                        color: _textHi,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Register products available for warehouse & store',
                      style: TextStyle(color: _textLo, fontSize: 12),
                    ),
                  ],
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Refresh',
                  icon: Icon(Icons.refresh_rounded, color: _textLo),
                  onPressed: () {
                    _load();
                    _loadPending();
                  },
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.orange,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _importProductsToStore,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: const Text('Import'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _blue,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => _openForm(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New Product'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Row(
              children: [
                _Tab(
                  label: 'Products',
                  index: 0,
                  current: _tabIndex,
                  onTap: (i) => setState(() => _tabIndex = i),
                ),
                const SizedBox(width: 8),
                _Tab(
                  label: 'Pending Items',
                  index: 1,
                  current: _tabIndex,
                  onTap: (i) => setState(() => _tabIndex = i),
                  badge: _pendingItems.length,
                ),
              ],
            ),
          ),
          Expanded(
            child: _tabIndex == 0 ? _buildProductsTab() : _buildPendingTab(),
          ),
        ],
      ),
    );
  }

  Widget _buildProductsTab() =>
      RefreshIndicator(
        color: _blue,
        backgroundColor: _surface,
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _buildFilters()),
            SliverToBoxAdapter(child: _buildStats()),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            _isWindows ? _buildTable() : _buildCards(),
            SliverToBoxAdapter(child: _buildPagination()),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      );

  Widget _buildPendingTab() {
    if (_pendingLoading) {
      return Center(child: CircularProgressIndicator(color: _blue));
    }

    if (_pendingItems.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline_rounded, color: _green, size: 48),
            const SizedBox(height: 12),
            Text(
              'No pending items',
              style: TextStyle(color: _textLo, fontSize: 14),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: _blue,
      backgroundColor: _surface,
      onRefresh: _loadPending,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        itemCount: _pendingItems.length,
        itemBuilder: (context, index) {
          final item = _pendingItems[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _PendingItemCard(
              item: item,
              onAssigned: () {
                _load();
                _loadPending();
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildFilters() =>
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SearchBar(onChanged: _onSearchChanged),
          ],
        ),
      );

  Widget _buildStats() {
    final total = _products.length;
    final filtered = _filtered.length;
    final showing = _pagedProducts.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _MiniStat(label: 'Total Products', value: '$total', color: _blue),
          _MiniStat(label: 'Filtered', value: '$filtered', color: _teal),
          _MiniStat(label: 'Showing',
              value: '$showing / $_itemsPerPage',
              color: _amber),
          _MiniStat(label: 'Page',
              value: '$_currentPage / $_totalPages',
              color: _green),
        ],
      ),
    );
  }

  Widget _buildTable() {
    final list = _pagedProducts;

    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: Container(
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 14),
                child: Row(
                  children: const [
                    Expanded(flex: 2, child: _TH('PRODUCT CODE')),
                    Expanded(flex: 5, child: _TH('DESCRIPTION')),
                    Expanded(flex: 2, child: _TH('UNIT PRICE')),
                    Expanded(flex: 3, child: _TH('UOM')),
                    Expanded(flex: 2, child: _TH('WH STOCK')),
                    Expanded(flex: 2, child: _TH('STORE STOCK')),
                    SizedBox(width: 118, child: _TH('ACTIONS')),
                  ],
                ),
              ),
              Divider(height: 1, color: _border),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    'No products found',
                    style: TextStyle(color: _textLo),
                  ),
                )
              else
                ...list
                    .asMap()
                    .entries
                    .map((e) {
                  final idx = e.key;
                  final prod = e.value;
                  return Column(
                    children: [
                      if (idx > 0) Divider(height: 1, color: _border),
                      _TableRow(
                        product: prod,
                        onEdit: () => _openForm(existing: prod),
                        onUnits: () => _openUnitsForm(prod),
                        onDelete: () => _confirmDelete(prod),
                      ),
                    ],
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCards() {
    final list = _pagedProducts;

    if (list.isEmpty) {
      return SliverFillRemaining(
        child: Center(
          child: Text(
            'No products found',
            style: TextStyle(color: _textLo),
          ),
        ),
      );
    }

    return SliverList(
      delegate: SliverChildBuilderDelegate(
            (context, index) {
          final prod = list[index];
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _ProductCard(
              product: prod,
              onEdit: () => _openForm(existing: prod),
              onUnits: () => _openUnitsForm(prod),
              onDelete: () => _confirmDelete(prod),
            ),
          );
        },
        childCount: list.length,
      ),
    );
  }

  Widget _buildPagination() {
    if (_filtered.isEmpty) return const SizedBox.shrink();

    final items = _visiblePageItems();

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text(
            'Total: ${_filtered.length}',
            style: TextStyle(color: _textHi, fontSize: 14),
          ),
          const SizedBox(width: 16),

          // page size dropdown
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _border),
            ),
            child: DropdownButton<int>(
              value: _itemsPerPage,
              underline: const SizedBox(),
              dropdownColor: _surface,
              icon: Icon(Icons.keyboard_arrow_down_rounded, color: _textLo),
              style: TextStyle(color: _textHi, fontSize: 14),
              items: _pageSizeOptions.map((size) {
                return DropdownMenuItem<int>(
                  value: size,
                  child: Text('$size'),
                );
              }).toList(),
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _itemsPerPage = value;
                  _currentPage = 1;
                });
              },
            ),
          ),

          const SizedBox(width: 16),

          _PageNavButton(
            label: '<',
            enabled: _currentPage > 1,
            onTap: () => _goToPage(_currentPage - 1),
          ),
          const SizedBox(width: 6),

          ...items.map((item) {
            if (item == '...') {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '...',
                  style: TextStyle(color: _textLo, fontSize: 14),
                ),
              );
            }

            final page = item as int;
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _PageTab(
                label: '$page',
                active: page == _currentPage,
                onTap: () => _goToPage(page),
              ),
            );
          }),

          _PageNavButton(
            label: '>',
            enabled: _currentPage < _totalPages,
            onTap: () => _goToPage(_currentPage + 1),
          ),
        ],
      ),
    );
  }
}

class _PageNavButton extends StatelessWidget {
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _PageNavButton({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: enabled ? onTap : null,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: enabled ? _surface : _surface.withOpacity(0.5),
          shape: BoxShape.circle,
          border: Border.all(color: _border),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: enabled ? _textHi : _textLo,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
// ── Table row ──────────────────────────────────────────────────────────────
class _TableRow extends StatelessWidget {
  final Map<String, dynamic> product;
  final VoidCallback onEdit, onUnits, onDelete;

  const _TableRow({
    required this.product,
    required this.onEdit,
    required this.onUnits,
    required this.onDelete,
  });

  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  String _toStr(dynamic v) => v?.toString() ?? '';

  @override
  Widget build(BuildContext context) {
    final whStock = _toInt(product['warehouse_stock']);
    final storeStock = _toInt(product['store_stock']);
    final unitPrice = _toDouble(product['unit_price']);
    final unitsSummary = _toStr(product['units_summary']).trim();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              _toStr(product['product_code']),
              style: TextStyle(
                color: _teal,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
              ),
            ),
          ),
          Expanded(
            flex: 5,
            child: Text(
              _toStr(product['item_description']).trim(),
              style: TextStyle(color: _textHi, fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              '₱${unitPrice.toStringAsFixed(2)}',
              style: TextStyle(
                color: _amber,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              unitsSummary.isEmpty ? 'PCS = 1 PCS' : unitsSummary,
              style: TextStyle(color: _textLo, fontSize: 12, fontWeight: FontWeight.w500),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(flex: 2, child: _StockChip(value: whStock, label: 'WH')),
          Expanded(flex: 2, child: _StockChip(value: storeStock, label: 'ST')),
          SizedBox(
            width: 118,
            child: Row(
              children: [
                _IconBtn(
                  icon: Icons.straighten_rounded,
                  color: _green,
                  tooltip: 'Manage UOM',
                  onTap: onUnits,
                ),
                const SizedBox(width: 4),
                _IconBtn(
                  icon: Icons.edit_rounded,
                  color: _blue,
                  tooltip: 'Edit',
                  onTap: onEdit,
                ),
                const SizedBox(width: 4),
                _IconBtn(
                  icon: Icons.delete_rounded,
                  color: _red,
                  tooltip: 'Delete',
                  onTap: onDelete,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ImportDestinationDialog extends StatefulWidget {
  final List<Map<String, dynamic>> stores;
  final List<Map<String, dynamic>> warehouses;

  const _ImportDestinationDialog({
    required this.stores,
    required this.warehouses,
  });

  @override
  State<_ImportDestinationDialog> createState() => _ImportDestinationDialogState();
}

class _ImportDestinationDialogState extends State<_ImportDestinationDialog> {
  int? _selectedStoreId;
  int? _selectedWarehouseId;

  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  @override
  void initState() {
    super.initState();
    if (widget.stores.isNotEmpty) {
      _selectedStoreId = _toInt(widget.stores.first['store_id']);
    }
    if (widget.warehouses.isNotEmpty) {
      _selectedWarehouseId = _toInt(widget.warehouses.first['warehouse_id']);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Colors.orange.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.orange.withOpacity(0.4)),
                    ),
                    child: const Icon(Icons.upload_file_rounded, color: Colors.orange, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Import Destination',
                    style: TextStyle(color: _textHi, fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: _textLo),
                    onPressed: () => Navigator.of(context).pop(null),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Choose where to import store and warehouse stocks.',
                style: TextStyle(color: _textLo, fontSize: 13),
              ),
              const SizedBox(height: 24),
              _Label('Store'),
              const SizedBox(height: 6),
              _Dropdown(
                value: _selectedStoreId,
                items: widget.stores
                    .map(
                      (s) => DropdownMenuItem<int>(
                    value: _toInt(s['store_id']),
                    child: Text(
                      s['store_name'].toString(),
                      style: TextStyle(color: _textHi, fontSize: 14),
                    ),
                  ),
                )
                    .toList(),
                onChanged: (v) => setState(() => _selectedStoreId = v),
                icon: Icons.store_rounded,
              ),
              const SizedBox(height: 16),
              _Label('Warehouse'),
              const SizedBox(height: 6),
              _Dropdown(
                value: _selectedWarehouseId,
                items: widget.warehouses
                    .map(
                      (w) => DropdownMenuItem<int>(
                    value: _toInt(w['warehouse_id']),
                    child: Text(
                      w['warehouse_name'].toString(),
                      style: TextStyle(color: _textHi, fontSize: 14),
                    ),
                  ),
                )
                    .toList(),
                onChanged: (v) => setState(() => _selectedWarehouseId = v),
                icon: Icons.warehouse_rounded,
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: _border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () => Navigator.of(context).pop(null),
                      child: Text('Cancel', style: TextStyle(color: _textLo)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.orange,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _selectedStoreId == null || _selectedWarehouseId == null
                          ? null
                          : () {
                        Navigator.of(context).pop({
                          'store_id': _selectedStoreId!,
                          'warehouse_id': _selectedWarehouseId!,
                        });
                      },
                      child: const Text(
                        'Proceed',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dropdown extends StatelessWidget {
  final int? value;
  final List<DropdownMenuItem<int>> items;
  final ValueChanged<int?> onChanged;
  final IconData icon;

  const _Dropdown({
    required this.value,
    required this.items,
    required this.onChanged,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int>(
      value: value,
      items: items,
      onChanged: onChanged,
      dropdownColor: _surface,
      icon: Icon(Icons.keyboard_arrow_down_rounded, color: _textLo),
      decoration: InputDecoration(
        prefixIcon: Icon(icon, color: _textLo, size: 18),
        filled: true,
        fillColor: Colors.white.withOpacity(0.04),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _blue, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final Map<String, dynamic> product;
  final VoidCallback onEdit, onUnits, onDelete;

  const _ProductCard({
    required this.product,
    required this.onEdit,
    required this.onUnits,
    required this.onDelete,
  });

  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  String _toStr(dynamic v) => v?.toString() ?? '';

  @override
  Widget build(BuildContext context) {
    final code = _toStr(product['product_code']);
    final desc = _toStr(product['item_description']).trim();
    final unitPrice = _toDouble(product['unit_price']);
    final whStock = _toInt(product['warehouse_stock']);
    final storeStock = _toInt(product['store_stock']);
    final unitsSummary = _toStr(product['units_summary']).trim();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _teal.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: _teal.withOpacity(0.35)),
                ),
                child: Text(
                  code,
                  style: TextStyle(
                    color: _teal,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const Spacer(),
              _IconBtn(
                icon: Icons.straighten_rounded,
                color: _green,
                tooltip: 'Manage UOM',
                onTap: onUnits,
              ),
              const SizedBox(width: 4),
              _IconBtn(
                icon: Icons.edit_rounded,
                color: _blue,
                tooltip: 'Edit',
                onTap: onEdit,
              ),
              const SizedBox(width: 4),
              _IconBtn(
                icon: Icons.delete_rounded,
                color: _red,
                tooltip: 'Delete',
                onTap: onDelete,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            desc,
            style: TextStyle(color: _textHi, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Text(
            '₱${unitPrice.toStringAsFixed(2)}',
            style: TextStyle(color: _amber, fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _border),
            ),
            child: Text(
              'UOM: ${unitsSummary.isEmpty ? 'PCS = 1 PCS' : unitsSummary}',
              style: TextStyle(color: _textLo, fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _StockInfo(label: 'Warehouse', value: whStock)),
              const SizedBox(width: 12),
              Expanded(child: _StockInfo(label: 'Store', value: storeStock)),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProductFormDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final List<String> categories;
  final int currentUserId;

  const _ProductFormDialog({
    this.existing,
    required this.categories,
    required this.currentUserId,
  });

  @override
  State<_ProductFormDialog> createState() => _ProductFormDialogState();
}

class _ProductFormDialogState extends State<_ProductFormDialog> {
  final _formKey = GlobalKey<FormState>();

  String _toStr(dynamic v) => v?.toString() ?? '';

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  late final _codeCtrl = TextEditingController(text: _toStr(widget.existing?['product_code']));
  late final _descCtrl = TextEditingController(text: _toStr(widget.existing?['item_description']).trim());
  late final _priceCtrl = TextEditingController(
    text: _toDouble(widget.existing?['unit_price']).toStringAsFixed(2),
  );

  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.existing != null;
  late final String _originalCode = _toStr(widget.existing?['product_code']);

  @override
  void dispose() {
    _codeCtrl.dispose();
    _descCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    DBResult result;
    if (_isEdit) {
      result = await DBService.instance.updateProduct(
        productCode: _originalCode,
        newProductCode: _codeCtrl.text.trim().toUpperCase(),
        description: _descCtrl.text.trim(),
        unitPrice: double.tryParse(_priceCtrl.text.trim()) ?? 0.0,
        performedBy: widget.currentUserId,
      );
    } else {
      result = await DBService.instance.createProduct(
        productCode: _codeCtrl.text.trim().toUpperCase(),
        description: _descCtrl.text.trim(),
        unitPrice: double.tryParse(_priceCtrl.text.trim()) ?? 0.0,
        performedBy: widget.currentUserId,
      );
    }

    if (!mounted) return;

    if (result.success) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _saving = false;
        _error = result.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: _blue.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _blue.withOpacity(0.4)),
                        ),
                        child: Icon(Icons.inventory_2_rounded, color: _blue, size: 18),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _isEdit ? 'Edit Product' : 'New Product',
                        style: TextStyle(color: _textHi, fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: _textLo),
                        onPressed: () => Navigator.of(context).pop(false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  _Label('Product Code *'),
                  const SizedBox(height: 6),
                  _Field(
                    controller: _codeCtrl,
                    hint: 'e.g. 20001',
                    icon: Icons.qr_code_rounded,
                    readOnly: false,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 16),
                  _Label('Item Description *'),
                  const SizedBox(height: 6),
                  _Field(
                    controller: _descCtrl,
                    hint: 'e.g. 555 SARDINES Green 155GRMS',
                    icon: Icons.label_outline_rounded,
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 16),
                  _Label('Unit Price *'),
                  const SizedBox(height: 6),
                  _Field(
                    controller: _priceCtrl,
                    hint: '0.00',
                    icon: Icons.price_change_outlined,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Required';
                      if (double.tryParse(v.trim()) == null) return 'Enter a valid number';
                      return null;
                    },
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _red.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _red.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline, color: _red, size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _error!,
                              style: TextStyle(color: _red, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: _border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                          child: Text('Cancel', style: TextStyle(color: _textLo)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _blue,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: _saving ? null : _submit,
                          child: _saving
                              ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                              : Text(
                            _isEdit ? 'Save Changes' : 'Create Product',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class _ProductUnitDraft {
  final TextEditingController unitNameCtrl;
  final TextEditingController barcodeCtrl;
  final TextEditingController conversionCtrl;
  bool isBase;

  _ProductUnitDraft({
    required String unitName,
    required String barcode,
    required double conversionQty,
    required this.isBase,
  })  : unitNameCtrl = TextEditingController(text: unitName),
        barcodeCtrl = TextEditingController(text: barcode),
        conversionCtrl = TextEditingController(text: conversionQty.toStringAsFixed(conversionQty == conversionQty.roundToDouble() ? 0 : 4));

  void dispose() {
    unitNameCtrl.dispose();
    barcodeCtrl.dispose();
    conversionCtrl.dispose();
  }

  Map<String, dynamic> toJson() => {
    'unit_name': unitNameCtrl.text.trim().toUpperCase(),
    'barcode': barcodeCtrl.text.trim(),
    'conversion_qty': double.tryParse(conversionCtrl.text.trim()) ?? 0,
    'is_base': isBase ? 1 : 0,
  };
}

class _ProductUnitsDialog extends StatefulWidget {
  final Map<String, dynamic> product;
  final int currentUserId;

  const _ProductUnitsDialog({
    required this.product,
    required this.currentUserId,
  });

  @override
  State<_ProductUnitsDialog> createState() => _ProductUnitsDialogState();
}

class _ProductUnitsDialogState extends State<_ProductUnitsDialog> {
  final _formKey = GlobalKey<FormState>();
  final List<_ProductUnitDraft> _units = [];

  bool _loading = true;
  bool _saving = false;
  String? _error;

  String _toStr(dynamic v) => v?.toString() ?? '';

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  String get _productCode => _toStr(widget.product['product_code']).toUpperCase();
  String get _description => _toStr(widget.product['item_description']).trim();

  @override
  void initState() {
    super.initState();
    _loadUnits();
  }

  @override
  void dispose() {
    for (final unit in _units) {
      unit.dispose();
    }
    super.dispose();
  }

  Future<void> _loadUnits() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final result = await DBService.instance.fetchProductUnits(productCode: _productCode);

    if (!mounted) return;

    if (!result.success) {
      setState(() {
        _loading = false;
        _error = result.message;
      });
      return;
    }

    final list = (result.data?['units'] as List?) ?? [];
    for (final old in _units) {
      old.dispose();
    }
    _units.clear();

    for (final item in list) {
      final map = Map<String, dynamic>.from(item as Map);
      _units.add(_ProductUnitDraft(
        unitName: _toStr(map['unit_name']).toUpperCase(),
        barcode: _toStr(map['barcode']),
        conversionQty: _toDouble(map['conversion_qty']) <= 0 ? 1 : _toDouble(map['conversion_qty']),
        isBase: _toStr(map['is_base']) == '1' || map['is_base'] == 1,
      ));
    }

    if (_units.isEmpty) {
      _units.add(_ProductUnitDraft(unitName: 'PCS', barcode: '', conversionQty: 1, isBase: true));
    }

    final hasBase = _units.any((u) => u.isBase);
    if (!hasBase) {
      _units.insert(0, _ProductUnitDraft(unitName: 'PCS', barcode: '', conversionQty: 1, isBase: true));
    }

    setState(() => _loading = false);
  }

  void _addBoxUnit() {
    setState(() {
      _units.add(_ProductUnitDraft(unitName: 'BOX', barcode: '', conversionQty: 1, isBase: false));
    });
  }

  void _removeUnit(int index) {
    if (_units[index].isBase) return;
    setState(() {
      final removed = _units.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final names = <String>{};
    for (final unit in _units) {
      final name = unit.unitNameCtrl.text.trim().toUpperCase();
      if (names.contains(name)) {
        setState(() => _error = 'Duplicate unit name: $name');
        return;
      }
      names.add(name);
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final result = await DBService.instance.saveProductUnits(
      productCode: _productCode,
      units: _units.map((u) => u.toJson()).toList(),
      performedBy: widget.currentUserId,
    );

    if (!mounted) return;

    if (result.success) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _saving = false;
        _error = result.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: _green.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _green.withOpacity(0.4)),
                        ),
                        child: Icon(Icons.straighten_rounded, color: _green, size: 18),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Manage UOM', style: TextStyle(color: _textHi, fontSize: 18, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text('$_productCode — $_description', style: TextStyle(color: _textLo, fontSize: 12), overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: _textLo),
                        onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _blue.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _blue.withOpacity(0.20)),
                    ),
                    child: Text(
                      'Rule: inventory is always saved as PCS. Example: 3 BOX × 72 = 216 PCS.',
                      style: TextStyle(color: _textLo, fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_loading)
                    const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                  else ...[
                    Row(
                      children: [
                        Expanded(flex: 2, child: _Label('Unit')),
                        const SizedBox(width: 10),
                        Expanded(flex: 3, child: _Label('Barcode (optional)')),
                        const SizedBox(width: 10),
                        Expanded(flex: 2, child: _Label('PCS Equivalent')),
                        const SizedBox(width: 42),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ..._units.asMap().entries.map((entry) {
                      final index = entry.key;
                      final unit = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: _Field(
                                controller: unit.unitNameCtrl,
                                hint: 'PCS / BOX',
                                icon: Icons.category_rounded,
                                readOnly: unit.isBase,
                                validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 3,
                              child: _Field(
                                controller: unit.barcodeCtrl,
                                hint: 'Optional barcode',
                                icon: Icons.qr_code_rounded,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: _Field(
                                controller: unit.conversionCtrl,
                                hint: '1',
                                icon: Icons.calculate_rounded,
                                readOnly: unit.isBase,
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) return 'Required';
                                  final n = double.tryParse(v.trim());
                                  if (n == null || n <= 0) return 'Invalid';
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            SizedBox(
                              width: 32,
                              child: unit.isBase
                                  ? Icon(Icons.lock_rounded, color: _textLo, size: 18)
                                  : _IconBtn(
                                icon: Icons.close_rounded,
                                color: _red,
                                tooltip: 'Remove',
                                onTap: () => _removeUnit(index),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 4),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: _border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      ),
                      onPressed: _saving ? null : _addBoxUnit,
                      icon: Icon(Icons.add_rounded, color: _green, size: 18),
                      label: Text('Add Unit / BOX', style: TextStyle(color: _green, fontWeight: FontWeight.w600)),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _red.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _red.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline, color: _red, size: 16),
                          const SizedBox(width: 8),
                          Expanded(child: Text(_error!, style: TextStyle(color: _red, fontSize: 13))),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: _border),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                          child: Text('Cancel', style: TextStyle(color: _textLo)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: _green,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: (_saving || _loading) ? null : _save,
                          child: _saving
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Text('Save UOM', style: TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StockChip extends StatelessWidget {
  final int value;
  final String label;

  const _StockChip({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    final color = value == 0 ? _textLo : _green;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 7, color: color),
        const SizedBox(width: 4),
        Text(
          '$value',
          style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _StockInfo extends StatelessWidget {
  final String label;
  final int value;

  const _StockInfo({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final color = value == 0 ? _textLo : _green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: _textLo, fontSize: 11)),
          const SizedBox(height: 2),
          Text(
            '$value units',
            style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: _textLo, fontSize: 12)),
        ],
      ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  final ValueChanged<String> onChanged;

  const _SearchBar({required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return TextField(
      style: TextStyle(color: _textHi, fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Search code or description…',
        hintStyle: TextStyle(color: _textLo, fontSize: 13),
        prefixIcon: Icon(Icons.search_rounded, color: _textLo, size: 20),
        filled: true,
        fillColor: _surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _blue, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      onChanged: onChanged,
    );
  }
}

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool readOnly;
  final String? Function(String?)? validator;

  const _Field({
    required this.controller,
    required this.hint,
    required this.icon,
    this.readOnly = false,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      readOnly: readOnly,
      validator: validator,
      style: TextStyle(color: readOnly ? _textLo : _textHi, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: _textLo, fontSize: 13),
        prefixIcon: Icon(icon, color: _textLo, size: 18),
        filled: true,
        fillColor: readOnly ? Colors.white.withOpacity(0.02) : Colors.white.withOpacity(0.04),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _blue, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _red),
        ),
        errorStyle: TextStyle(color: _red, fontSize: 11),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      ),
    );
  }
}

class _TH extends StatelessWidget {
  final String text;
  const _TH(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: _textLo,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.5,
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(color: _textLo, fontSize: 12, fontWeight: FontWeight.w500),
    );
  }
}

class _IconBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  const _IconBtn({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, color: color, size: 18),
        ),
      ),
    );
  }
}

class _ConfirmDialog extends StatelessWidget {
  final String title, message, confirmLabel;
  final Color confirmColor;

  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.confirmColor,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text(
        title,
        style: TextStyle(color: _textHi, fontWeight: FontWeight.w700),
      ),
      content: Text(
        message,
        style: TextStyle(color: _textLo, fontSize: 13),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('Cancel', style: TextStyle(color: _textLo)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: confirmColor,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}

class _Tab extends StatelessWidget {
  final String label;
  final int index, current, badge;
  final ValueChanged<int> onTap;

  const _Tab({
    required this.label,
    required this.index,
    required this.current,
    required this.onTap,
    this.badge = 0,
  });

  @override
  Widget build(BuildContext context) {
    final active = index == current;
    return GestureDetector(
      onTap: () => onTap(index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: active ? _blue.withOpacity(0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? _blue.withOpacity(0.5) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: active ? _blue : _textLo,
                fontSize: 13,
                fontWeight: active ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
            if (badge > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _red,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$badge',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PageTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _PageTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: active ? _blue : _surface,
          shape: BoxShape.circle,
          border: Border.all(color: active ? _blue : _border),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : _textHi,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _PendingItemCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onAssigned;

  const _PendingItemCard({
    required this.item,
    required this.onAssigned,
  });

  int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  String _toStr(dynamic v) => v?.toString() ?? '';

  @override
  Widget build(BuildContext context) {
    final desc = _toStr(item['item_description']).trim();
    final price = _toDouble(item['unit_price']);
    final storeQty = _toInt(item['store_qty']);
    final whQty = _toInt(item['warehouse_qty']);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _amber.withOpacity(0.4)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: _amber.withOpacity(0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(Icons.warning_amber_rounded, color: _amber, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  desc.isEmpty ? '(No description)' : desc,
                  style: TextStyle(color: _textHi, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      '₱${price.toStringAsFixed(2)}',
                      style: TextStyle(color: _amber, fontSize: 12),
                    ),
                    const SizedBox(width: 12),
                    Text('WH: $whQty', style: TextStyle(color: _textLo, fontSize: 12)),
                    const SizedBox(width: 12),
                    Text('Store: $storeQty', style: TextStyle(color: _textLo, fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _blue,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => _AssignCodeDialog(item: item),
              );
              if (ok == true) onAssigned();
            },
            child: const Text('Assign Code', style: TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

class _AssignCodeDialog extends StatefulWidget {
  final Map<String, dynamic> item;
  const _AssignCodeDialog({required this.item});

  @override
  State<_AssignCodeDialog> createState() => _AssignCodeDialogState();
}

class _AssignCodeDialogState extends State<_AssignCodeDialog> {
  final _codeCtrl = TextEditingController();
  bool _saving = false;
  bool _generating = false;
  String? _error;

  String _toStr(dynamic v) => v?.toString() ?? '';

  double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _generateCode() async {
    setState(() => _generating = true);
    try {
      final res = await http.post(
        Uri.parse(ENV.PENDING_ITEMS_URL),
        body: {'action': 'generate_code'},
      );
      final data = jsonDecode(res.body);
      if (data['success'] == true) {
        _codeCtrl.text = data['code'];
      } else {
        setState(() => _error = data['message']);
      }
    } catch (_) {
      setState(() => _error = 'Failed to generate code');
    } finally {
      setState(() => _generating = false);
    }
  }

  Future<void> _assign() async {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Product code is required');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final res = await http.post(
        Uri.parse(ENV.PENDING_ITEMS_URL),
        body: {
          'action': 'assign',
          'pending_id': _toStr(widget.item['pending_id']),
          'product_code': code,
          'description': _toStr(widget.item['item_description']),
          'price': _toStr(widget.item['unit_price']),
          'store_qty': _toStr(widget.item['store_qty']),
          'warehouse_qty': _toStr(widget.item['warehouse_qty']),
          'store_id': _toStr(widget.item['store_id']),
          'warehouse_id': _toStr(widget.item['warehouse_id']),
        },
      );

      final data = jsonDecode(res.body);
      if (!mounted) return;

      if (data['success'] == true) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _saving = false;
          _error = data['message'];
        });
      }
    } catch (e) {
      setState(() {
        _saving = false;
        _error = 'Failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final desc = _toStr(widget.item['item_description']).trim();
    final price = _toDouble(widget.item['unit_price']);

    return Dialog(
      backgroundColor: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: _amber.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _amber.withOpacity(0.4)),
                    ),
                    child: Icon(Icons.qr_code_rounded, color: _amber, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Assign Product Code',
                    style: TextStyle(color: _textHi, fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: _textLo),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      desc.isEmpty ? '(No description)' : desc,
                      style: TextStyle(color: _textHi, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '₱${price.toStringAsFixed(2)}',
                      style: TextStyle(color: _amber, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _Label('Product Code *'),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _codeCtrl,
                      style: TextStyle(color: _textHi, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Type or generate a code',
                        hintStyle: TextStyle(color: _textLo, fontSize: 13),
                        prefixIcon: Icon(Icons.qr_code_rounded, color: _textLo, size: 18),
                        filled: true,
                        fillColor: Colors.white.withOpacity(0.04),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: _border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: _border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: _blue, width: 1.5),
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _teal,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                    ),
                    onPressed: _generating ? null : _generateCode,
                    child: _generating
                        ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                        : const Text('Generate', style: TextStyle(fontSize: 13)),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _red.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _red.withOpacity(0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: _red, size: 15),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(color: _red, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: _border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                      child: Text('Cancel', style: TextStyle(color: _textLo)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _blue,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _saving ? null : _assign,
                      child: _saving
                          ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                          : const Text(
                        'Assign & Import',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, color: _textLo, size: 48),
            const SizedBox(height: 16),
            Text(
              message,
              style: TextStyle(color: _textLo, fontSize: 13),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: _blue),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}