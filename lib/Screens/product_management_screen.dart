import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import '../db/DBResult.dart';

// ── Palette (matches existing app palette) ────────────────────────────────
const _bg      = Color(0xFF0F1117);
const _surface = Color(0xFF1A1D27);
const _border  = Color(0x12FFFFFF);
const _blue    = Color(0xFF1A73E8);
const _green   = Color(0xFF34A853);
const _amber   = Color(0xFFFBBC05);
const _red     = Color(0xFFEA4335);
const _teal    = Color(0xFF00ACC1);
const _textHi  = Colors.white;
const _textLo  = Color(0x99FFFFFF);

// ─────────────────────────────────────────────────────────────────────────────
class ProductManagementScreen extends StatefulWidget {
  final Map<String, dynamic>? currentUser;
  const ProductManagementScreen({super.key, this.currentUser});

  @override
  State<ProductManagementScreen> createState() => _ProductManagementScreenState();
}

class _ProductManagementScreenState extends State<ProductManagementScreen> {
  bool    _loading = true;
  String? _error;

  List<Map<String, dynamic>> _products   = [];
  List<String>               _categories = [];

  String _searchQuery    = '';
  String _categoryFilter = 'all';

  bool get _isWindows {
    try { return !kIsWeb && Platform.isWindows; } catch (_) { return false; }
  }

  int get _currentUserId => (widget.currentUser?['user_id'] as int?) ?? 0;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final result = await DBService.instance.fetchProducts();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success) {
        _products   = _toList(result.data?['products']);
        _categories = _toStrList(result.data?['categories']);
      } else {
        _error = result.message;
      }
    });
  }

  List<Map<String, dynamic>> _toList(dynamic v) =>
      (v as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];

  List<String> _toStrList(dynamic v) =>
      (v as List?)?.map((e) => e.toString()).toList() ?? [];

  // ── Filtered list ─────────────────────────────────────────────────────────
  List<Map<String, dynamic>> get _filtered => _products.where((p) {
    final cat        = (p['category'] as String? ?? '').toLowerCase();
    final matchCat   = _categoryFilter == 'all' || cat == _categoryFilter.toLowerCase();
    final q          = _searchQuery.toLowerCase();
    final matchQuery = q.isEmpty ||
        (p['product_code']     as String? ?? '').toLowerCase().contains(q) ||
        (p['item_description'] as String? ?? '').toLowerCase().contains(q) ||
        cat.contains(q);
    return matchCat && matchQuery;
  }).toList();

  // ── Delete ────────────────────────────────────────────────────────────────
  Future<void> _confirmDelete(Map<String, dynamic> product) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ConfirmDialog(
        title:         'Delete Product',
        message:       'Remove "${product['item_description']}" (${product['product_code']}) permanently? '
            'This will fail if the product has existing stock records.',
        confirmLabel:  'Delete',
        confirmColor:  _red,
      ),
    );
    if (ok != true || !mounted) return;

    final result = await DBService.instance.deleteProduct(
      productCode: product['product_code'] as String,
      performedBy: _currentUserId,
    );
    if (!mounted) return;

    if (result.success) {
      setState(() => _products.removeWhere((p) => p['product_code'] == product['product_code']));
      _snack('Product deleted');
    } else {
      _snack(result.message, error: true);
    }
  }

  // ── Create / Edit ─────────────────────────────────────────────────────────
  Future<void> _openForm({Map<String, dynamic>? existing}) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ProductFormDialog(
        existing:      existing,
        categories:    _categories,
        currentUserId: _currentUserId,
      ),
    );
    if (ok == true) _load();
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:         Text(msg),
      backgroundColor: error ? _red : _green,
      behavior:        SnackBarBehavior.floating,
    ));
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: _blue));
    if (_error != null) return _ErrorView(message: _error!, onRetry: _load);

    return Scaffold(
      backgroundColor: _bg,
      body: RefreshIndicator(
        color: _blue, backgroundColor: _surface, onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _buildHeader()),
            SliverToBoxAdapter(child: _buildFilters()),
            SliverToBoxAdapter(child: _buildStats()),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            _isWindows ? _buildTable() : _buildCards(),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────
  Widget _buildHeader() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
    child: Row(children: [
      const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Product Master',
            style: TextStyle(color: _textHi, fontSize: 24, fontWeight: FontWeight.w700)),
        SizedBox(height: 2),
        Text('Register products available for warehouse & store',
            style: TextStyle(color: _textLo, fontSize: 12)),
      ]),
      const Spacer(),
      IconButton(
        tooltip: 'Refresh',
        icon: const Icon(Icons.refresh_rounded, color: _textLo),
        onPressed: _load,
      ),
      const SizedBox(width: 8),
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: _blue,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: () => _openForm(),
        icon:  const Icon(Icons.add_rounded, size: 18),
        label: const Text('New Product'),
      ),
    ]),
  );

  // ── Filters ───────────────────────────────────────────────────────────────
  Widget _buildFilters() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _SearchBar(onChanged: (v) => setState(() => _searchQuery = v)),
      const SizedBox(height: 12),
      _CategoryChips(
        categories: _categories,
        selected:   _categoryFilter,
        onChanged:  (v) => setState(() => _categoryFilter = v),
      ),
    ]),
  );

  // ── Stats ─────────────────────────────────────────────────────────────────
  Widget _buildStats() {
    final total    = _products.length;
    final filtered = _filtered.length;
    final withCat  = _products.where((p) => (p['category'] as String? ?? '').isNotEmpty).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        _MiniStat(label: 'Total Products', value: '$total',    color: _blue),
        _MiniStat(label: 'Showing',        value: '$filtered', color: _teal),
        _MiniStat(label: 'Categorised',    value: '$withCat',  color: _green),
        _MiniStat(label: 'Categories',     value: '${_categories.length}', color: _amber),
      ]),
    );
  }

  // ── Windows Table View ────────────────────────────────────────────────────
  Widget _buildTable() {
    final list = _filtered;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        child: Container(
          decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border),
          ),
          child: Column(children: [
            // Header row
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(children: const [
                Expanded(flex: 2, child: _TH('PRODUCT CODE')),
                Expanded(flex: 5, child: _TH('DESCRIPTION')),
                Expanded(flex: 2, child: _TH('CATEGORY')),
                Expanded(flex: 2, child: _TH('UOM')),
                Expanded(flex: 2, child: _TH('WH STOCK')),
                Expanded(flex: 2, child: _TH('STORE STOCK')),
                SizedBox(width: 80, child: _TH('ACTIONS')),
              ]),
            ),
            const Divider(height: 1, color: _border),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text('No products found', style: const TextStyle(color: _textLo)),
              )
            else
              ...list.asMap().entries.map((e) {
                final idx  = e.key;
                final prod = e.value;
                return Column(children: [
                  if (idx > 0) const Divider(height: 1, color: _border),
                  _TableRow(
                    product: prod,
                    onEdit:   () => _openForm(existing: prod),
                    onDelete: () => _confirmDelete(prod),
                  ),
                ]);
              }),
          ]),
        ),
      ),
    );
  }

  // ── Android Card View ─────────────────────────────────────────────────────
  Widget _buildCards() {
    final list = _filtered;
    if (list.isEmpty) {
      return SliverFillRemaining(
        child: Center(child: Text('No products found', style: const TextStyle(color: _textLo))),
      );
    }
    return SliverList(
      delegate: SliverChildBuilderDelegate(
            (context, index) {
          final prod = list[index];
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _ProductCard(
              product:  prod,
              onEdit:   () => _openForm(existing: prod),
              onDelete: () => _confirmDelete(prod),
            ),
          );
        },
        childCount: list.length,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Windows table row
// ─────────────────────────────────────────────────────────────────────────────
class _TableRow extends StatelessWidget {
  final Map<String, dynamic> product;
  final VoidCallback onEdit, onDelete;
  const _TableRow({required this.product, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final whStock    = product['warehouse_stock'] as int? ?? 0;
    final storeStock = product['store_stock']     as int? ?? 0;
    final cat        = (product['category'] as String? ?? '').trim();
    final uom        = (product['unit_of_measurement'] as String? ?? '').trim();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(children: [
        Expanded(flex: 2, child: Text(product['product_code'] as String? ?? '',
            style: const TextStyle(color: _teal, fontSize: 13, fontWeight: FontWeight.w600,
                fontFamily: 'monospace'))),
        Expanded(flex: 5, child: Text((product['item_description'] as String? ?? '').trim(),
            style: const TextStyle(color: _textHi, fontSize: 13),
            overflow: TextOverflow.ellipsis)),
        Expanded(flex: 2, child: cat.isNotEmpty
            ? _CategoryBadge(cat)
            : Text('—', style: const TextStyle(color: _textLo, fontSize: 12))),
        Expanded(flex: 2, child: Text(uom.isNotEmpty ? uom : '—',
            style: const TextStyle(color: _textLo, fontSize: 12))),
        Expanded(flex: 2, child: _StockChip(value: whStock,    label: 'WH')),
        Expanded(flex: 2, child: _StockChip(value: storeStock, label: 'ST')),
        SizedBox(width: 80, child: Row(children: [
          _IconBtn(icon: Icons.edit_rounded,   color: _blue, tooltip: 'Edit',   onTap: onEdit),
          const SizedBox(width: 4),
          _IconBtn(icon: Icons.delete_rounded, color: _red,  tooltip: 'Delete', onTap: onDelete),
        ])),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Android product card
// ─────────────────────────────────────────────────────────────────────────────
class _ProductCard extends StatelessWidget {
  final Map<String, dynamic> product;
  final VoidCallback onEdit, onDelete;
  const _ProductCard({required this.product, required this.onEdit, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final code       = product['product_code']        as String? ?? '';
    final desc       = (product['item_description']   as String? ?? '').trim();
    final cat        = (product['category']            as String? ?? '').trim();
    final uom        = (product['unit_of_measurement'] as String? ?? '').trim();
    final whStock    = product['warehouse_stock']      as int? ?? 0;
    final storeStock = product['store_stock']          as int? ?? 0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Top row: code + actions
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: _teal.withOpacity(0.12),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _teal.withOpacity(0.35)),
            ),
            child: Text(code,
                style: const TextStyle(color: _teal, fontSize: 12, fontWeight: FontWeight.w700,
                    fontFamily: 'monospace')),
          ),
          const Spacer(),
          _IconBtn(icon: Icons.edit_rounded,   color: _blue, tooltip: 'Edit',   onTap: onEdit),
          const SizedBox(width: 4),
          _IconBtn(icon: Icons.delete_rounded, color: _red,  tooltip: 'Delete', onTap: onDelete),
        ]),
        const SizedBox(height: 8),

        // Description
        Text(desc,
            style: const TextStyle(color: _textHi, fontSize: 14, fontWeight: FontWeight.w600)),
        const SizedBox(height: 10),

        // Category + UOM badges
        Wrap(spacing: 6, runSpacing: 4, children: [
          if (cat.isNotEmpty) _CategoryBadge(cat),
          if (uom.isNotEmpty) _UomBadge(uom),
        ]),
        const SizedBox(height: 12),

        // Stock info
        Row(children: [
          Expanded(child: _StockInfo(label: 'Warehouse', value: whStock)),
          const SizedBox(width: 12),
          Expanded(child: _StockInfo(label: 'Store',     value: storeStock)),
        ]),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Product Form Dialog (create & edit)
// ─────────────────────────────────────────────────────────────────────────────
class _ProductFormDialog extends StatefulWidget {
  final Map<String, dynamic>? existing;
  final List<String>           categories;
  final int                    currentUserId;

  const _ProductFormDialog({
    this.existing,
    required this.categories,
    required this.currentUserId,
  });

  @override
  State<_ProductFormDialog> createState() => _ProductFormDialogState();
}

class _ProductFormDialogState extends State<_ProductFormDialog> {
  final _formKey        = GlobalKey<FormState>();
  late final _codeCtrl  = TextEditingController(text: widget.existing?['product_code']        as String? ?? '');
  late final _descCtrl  = TextEditingController(text: (widget.existing?['item_description']   as String? ?? '').trim());
  late final _uomCtrl   = TextEditingController(text: (widget.existing?['unit_of_measurement'] as String? ?? '').trim());
  late final _catCtrl   = TextEditingController(text: (widget.existing?['category']            as String? ?? '').trim());

  bool    _saving = false;
  String? _error;

  bool get _isEdit => widget.existing != null;

  @override
  void dispose() {
    _codeCtrl.dispose(); _descCtrl.dispose();
    _uomCtrl.dispose();  _catCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _saving = true; _error = null; });

    DBResult result;
    if (_isEdit) {
      result = await DBService.instance.updateProduct(
        productCode:       _codeCtrl.text.trim().toUpperCase(),
        description:       _descCtrl.text.trim(),
        uom:               _uomCtrl.text.trim(),
        category:          _catCtrl.text.trim(),
        performedBy:       widget.currentUserId,
      );
    } else {
      result = await DBService.instance.createProduct(
        productCode:  _codeCtrl.text.trim().toUpperCase(),
        description:  _descCtrl.text.trim(),
        uom:          _uomCtrl.text.trim(),
        category:     _catCtrl.text.trim(),
        performedBy:  widget.currentUserId,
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
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Title
                Row(children: [
                  Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                      color: _blue.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _blue.withOpacity(0.4)),
                    ),
                    child: const Icon(Icons.inventory_2_rounded, color: _blue, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Text(_isEdit ? 'Edit Product' : 'New Product',
                      style: const TextStyle(color: _textHi, fontSize: 18, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: _textLo),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ]),
                const SizedBox(height: 24),

                // Product Code
                _Label('Product Code *'),
                const SizedBox(height: 6),
                _Field(
                  controller: _codeCtrl,
                  hint:        'e.g. 20001',
                  icon:        Icons.qr_code_rounded,
                  readOnly:    _isEdit,
                  validator:   (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 16),

                // Description
                _Label('Item Description *'),
                const SizedBox(height: 6),
                _Field(
                  controller: _descCtrl,
                  hint:        'e.g. 555 SARDINES Green 155GRMS',
                  icon:        Icons.label_outline_rounded,
                  validator:   (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 16),

                // UOM + Category in a row on wide screens
                Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const _Label('Unit of Measurement'),
                    const SizedBox(height: 6),
                    _Field(
                      controller: _uomCtrl,
                      hint:        'e.g. PCS, KG, CTN',
                      icon:        Icons.straighten_rounded,
                    ),
                  ])),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const _Label('Category'),
                    const SizedBox(height: 6),
                    // Autocomplete from existing categories
                    Autocomplete<String>(
                      initialValue: TextEditingValue(text: _catCtrl.text),
                      optionsBuilder: (v) {
                        if (v.text.isEmpty) return widget.categories;
                        return widget.categories.where(
                                (c) => c.toLowerCase().contains(v.text.toLowerCase()));
                      },
                      onSelected: (s) => _catCtrl.text = s,
                      fieldViewBuilder: (ctx, ctrl, focus, submit) {
                        // sync autocomplete controller with our controller
                        ctrl.text = _catCtrl.text;
                        ctrl.addListener(() => _catCtrl.text = ctrl.text);
                        return TextFormField(
                          controller: ctrl,
                          focusNode:  focus,
                          style: const TextStyle(color: _textHi, fontSize: 14),
                          decoration: InputDecoration(
                            hintText:  'e.g. Canned Goods',
                            hintStyle: const TextStyle(color: _textLo, fontSize: 13),
                            prefixIcon: const Icon(Icons.category_outlined, color: _textLo, size: 18),
                            filled:    true,
                            fillColor: Colors.white.withOpacity(0.04),
                            border:         OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                                borderSide: const BorderSide(color: _border)),
                            enabledBorder:  OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                                borderSide: const BorderSide(color: _border)),
                            focusedBorder:  OutlineInputBorder(borderRadius: BorderRadius.circular(10),
                                borderSide: const BorderSide(color: _blue, width: 1.5)),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                          ),
                        );
                      },
                      optionsViewBuilder: (ctx, onSel, options) => Align(
                        alignment: Alignment.topLeft,
                        child: Material(
                          color: _surface,
                          elevation: 4,
                          borderRadius: BorderRadius.circular(10),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 160, maxWidth: 200),
                            child: ListView(padding: EdgeInsets.zero,
                              children: options.map((o) => ListTile(
                                dense: true,
                                title: Text(o, style: const TextStyle(color: _textHi, fontSize: 13)),
                                onTap: () => onSel(o),
                              )).toList(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ])),
                ]),

                // Error
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _red.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _red.withOpacity(0.3)),
                    ),
                    child: Row(children: [
                      const Icon(Icons.error_outline, color: _red, size: 16),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_error!, style: const TextStyle(color: _red, fontSize: 13))),
                    ]),
                  ),
                ],

                const SizedBox(height: 28),

                // Action buttons
                Row(children: [
                  Expanded(child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: _border),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    child: const Text('Cancel', style: TextStyle(color: _textLo)),
                  )),
                  const SizedBox(width: 12),
                  Expanded(child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _blue,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _saving ? null : _submit,
                    child: _saving
                        ? const SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(_isEdit ? 'Save Changes' : 'Create Product',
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
}

// ─────────────────────────────────────────────────────────────────────────────
// Reusable small widgets
// ─────────────────────────────────────────────────────────────────────────────

class _CategoryBadge extends StatelessWidget {
  final String label;
  const _CategoryBadge(this.label);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: _amber.withOpacity(0.12),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: _amber.withOpacity(0.35)),
    ),
    child: Text(label, style: const TextStyle(color: _amber, fontSize: 11, fontWeight: FontWeight.w600)),
  );
}

class _UomBadge extends StatelessWidget {
  final String label;
  const _UomBadge(this.label);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: _teal.withOpacity(0.12),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: _teal.withOpacity(0.35)),
    ),
    child: Text(label, style: const TextStyle(color: _teal, fontSize: 11, fontWeight: FontWeight.w500)),
  );
}

class _StockChip extends StatelessWidget {
  final int value; final String label;
  const _StockChip({required this.value, required this.label});
  @override
  Widget build(BuildContext context) {
    final color = value == 0 ? _textLo : _green;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.circle, size: 7, color: color),
      const SizedBox(width: 4),
      Text('$value', style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w600)),
    ]);
  }
}

class _StockInfo extends StatelessWidget {
  final String label; final int value;
  const _StockInfo({required this.label, required this.value});
  @override
  Widget build(BuildContext context) {
    final color = value == 0 ? _textLo : _green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: _textLo, fontSize: 11)),
        const SizedBox(height: 2),
        Text('$value units', style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w700)),
      ]),
    );
  }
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
  final ValueChanged<String> onChanged;
  const _SearchBar({required this.onChanged});
  @override
  Widget build(BuildContext context) => TextField(
    style: const TextStyle(color: _textHi, fontSize: 14),
    decoration: InputDecoration(
      hintText:  'Search code or description…',
      hintStyle: const TextStyle(color: _textLo, fontSize: 13),
      prefixIcon: const Icon(Icons.search_rounded, color: _textLo, size: 20),
      filled:    true, fillColor: _surface,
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

class _CategoryChips extends StatelessWidget {
  final List<String>     categories;
  final String           selected;
  final ValueChanged<String> onChanged;
  const _CategoryChips({required this.categories, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) => Wrap(spacing: 6, runSpacing: 6, children: [
    FilterChip(
      label:         const Text('All'),
      selected:      selected == 'all',
      selectedColor: _blue.withOpacity(0.2),
      labelStyle:    TextStyle(color: selected == 'all' ? _blue : _textLo, fontSize: 12,
          fontWeight: selected == 'all' ? FontWeight.w600 : FontWeight.normal),
      backgroundColor: _surface,
      side:          BorderSide(color: selected == 'all' ? _blue.withOpacity(0.5) : _border),
      onSelected:    (_) => onChanged('all'),
    ),
    ...categories.map((c) {
      final sel = selected.toLowerCase() == c.toLowerCase();
      return FilterChip(
        label:         Text(c),
        selected:      sel,
        selectedColor: _amber.withOpacity(0.2),
        labelStyle:    TextStyle(color: sel ? _amber : _textLo, fontSize: 12,
            fontWeight: sel ? FontWeight.w600 : FontWeight.normal),
        backgroundColor: _surface,
        side:          BorderSide(color: sel ? _amber.withOpacity(0.5) : _border),
        onSelected:    (_) => onChanged(c.toLowerCase()),
      );
    }),
  ]);
}

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String hint; final IconData icon;
  final bool readOnly;
  final String? Function(String?)? validator;

  const _Field({
    required this.controller, required this.hint, required this.icon,
    this.readOnly = false, this.validator,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    readOnly:   readOnly,
    validator:  validator,
    style:      TextStyle(color: readOnly ? _textLo : _textHi, fontSize: 14),
    decoration: InputDecoration(
      hintText:   hint,
      hintStyle:  const TextStyle(color: _textLo, fontSize: 13),
      prefixIcon: Icon(icon, color: _textLo, size: 18),
      filled:     true,
      fillColor:  readOnly ? Colors.white.withOpacity(0.02) : Colors.white.withOpacity(0.04),
      border:        OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _blue, width: 1.5)),
      errorBorder:   OutlineInputBorder(borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: _red)),
      errorStyle:     const TextStyle(color: _red, fontSize: 11),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    ),
  );
}

class _TH extends StatelessWidget {
  final String text;
  const _TH(this.text);
  @override
  Widget build(BuildContext context) => Text(text,
      style: const TextStyle(color: _textLo, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.5));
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