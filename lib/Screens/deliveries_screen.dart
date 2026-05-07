import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider_windows/path_provider_windows.dart';
import '../db/DBResult.dart';
import '../db/env.dart';
import 'dart:math';
import '../Utils/app_theme.dart';
import 'package:excel/excel.dart' as excel;
// ── Palette ───────────────────────────────────────────────────────────────
AppTheme get _t     => themeNotifier.theme;
Color get _bg       => _t.bg;
Color get _surface  => _t.surface;
Color get _border   => _t.border;
Color get _blue     => _t.blue;
Color get _green    => _t.green;
Color get _amber    => _t.amber;
Color get _red      => _t.red;
Color get _teal     => _t.teal;
Color get _textHi   => _t.textHi;
Color get _textLo   => _t.textLo;

// ── Currency / date formatters ────────────────────────────────────────────────
final _peso = NumberFormat('#,##0.00', 'en_PH');
final _dateFmt = DateFormat('MMM dd, yyyy');
final _dtFmt   = DateFormat('MMM dd, yyyy  hh:mm a');

// ── Safe cast helpers ─────────────────────────────────────────────────────────
double _toDouble(dynamic v) {
  if (v == null) return 0.0;
  if (v is double) return v;
  if (v is int) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}

int _toInt(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is double) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

List<Map<String, dynamic>> _toList(dynamic v) =>
    (v as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];

// =============================================================================
// API Extension on DBService
// =============================================================================
extension DeliveryApi on DBService {
  Future<DBResult> fetchDeliveries({
    String poNumber   = '',
    String dateFrom   = '',
    String dateTo     = '',
    String status     = '',
    int    warehouseId = 0,
    int    page       = 1,
  }) async {
    try {
      final params = <String, String>{'view': 'list', 'page': '$page'};
      if (poNumber.isNotEmpty)    params['po_number']    = poNumber;
      if (dateFrom.isNotEmpty)    params['date_from']    = dateFrom;
      if (dateTo.isNotEmpty)      params['date_to']      = dateTo;
      if (status.isNotEmpty)      params['status']       = status;
      if (warehouseId > 0)        params['warehouse_id'] = '$warehouseId';

      final uri      = Uri.parse(ENV.DELIVERIES_URL).replace(queryParameters: params);
      final response = await http.get(uri).timeout(const Duration(seconds: 30));
      final ct       = response.headers['content-type'] ?? '';
      if (!ct.contains('application/json')) {
        return DBResult(success: false,
            message: 'Deliveries: unexpected response (HTTP ${response.statusCode}).');
      }
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return DBResult(success: decoded['success'] == true,
          message: decoded['message'] ?? '', data: decoded);
    } on http.ClientException catch (e) {
      return DBResult(success: false, message: 'Cannot reach deliveries API. (${e.message})');
    } on FormatException {
      return DBResult(success: false, message: 'Deliveries returned invalid data.');
    } catch (e) {
      return DBResult(success: false, message: 'Deliveries error: $e');
    }
  }

  Future<DBResult> fetchDeliveryDetail(int deliveryId) async {
    try {
      final uri = Uri.parse(ENV.DELIVERIES_URL)
          .replace(queryParameters: {'view': 'detail', 'delivery_id': '$deliveryId'});
      final response = await http.get(uri).timeout(const Duration(seconds: 30));
      final ct       = response.headers['content-type'] ?? '';
      if (!ct.contains('application/json')) {
        return DBResult(success: false, message: 'Detail: unexpected response.');
      }
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return DBResult(success: decoded['success'] == true,
          message: decoded['message'] ?? '', data: decoded);
    } catch (e) {
      return DBResult(success: false, message: 'Detail error: $e');
    }
  }
}

// =============================================================================
// DeliveriesScreen
// =============================================================================
class DeliveriesScreen extends StatefulWidget {
  final Map<String, dynamic>? currentUser;
  const DeliveriesScreen({super.key, this.currentUser});

  @override
  State<DeliveriesScreen> createState() => _DeliveriesScreenState();
}

class _DeliveriesScreenState extends State<DeliveriesScreen> {
  // ── State ──────────────────────────────────────────────────────────────────
  bool    _loading = true;
  String? _error;

  List<Map<String, dynamic>> _deliveries  = [];
  List<Map<String, dynamic>> _warehouses  = [];
  Map<String, dynamic>       _stats       = {};
  Map<String, dynamic>       _pagination  = {};

  // ── Filters ────────────────────────────────────────────────────────────────
  final _searchCtrl = TextEditingController();
  String? _selectedStatus;
  int?    _selectedWarehouseId;
  DateTime? _dateFrom;
  DateTime? _dateTo;
  int _page = 1;

  // ── For all-page PDF export ────────────────────────────────────────────────
  bool _exportingPdf = false;

  bool get _isWindows {
    try { return !kIsWeb && Platform.isWindows; } catch (_) { return false; }
  }

  List<Map<String, dynamic>> get _permissions {
    final rawAdmin = widget.currentUser?['admin_modules'];
    final rawAll = widget.currentUser?['permissions'];

    final raw = rawAdmin is List ? rawAdmin : rawAll;

    return (raw as List?)
        ?.map((e) => Map<String, dynamic>.from(e as Map))
        .toList() ??
        [];
  }

  bool hasPermission(String moduleName) {
    return _permissions.any((p) {
      final name = p['module_name']?.toString().trim().toUpperCase() ?? '';
      final canAccess =
          p['can_access'] == true ||
              p['can_access'] == 1 ||
              p['can_access'].toString() == '1';

      return name == moduleName.trim().toUpperCase() && canAccess;
    });
  }

  bool get canViewDeliveries =>
          hasPermission('DELIVERY_VIEW');

  bool get canExportDeliveries =>
      hasPermission('DELIVERY_EXPORT');

  static const _statuses = ['', 'RECEIVED', 'PENDING', 'CANCELLED'];

  @override
  void initState() { super.initState(); _load(); }

  @override
  void dispose() { _searchCtrl.dispose(); super.dispose(); }

  // ── Load ───────────────────────────────────────────────────────────────────
  Future<void> _load({int page = 1}) async {
    if (!canViewDeliveries) {
      setState(() {
        _loading = false;
        _error = 'You do not have permission to view deliveries.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _page = page;
    });

    final dfStr = _dateFrom != null ? DateFormat('yyyy-MM-dd').format(_dateFrom!) : '';
    final dtStr = _dateTo   != null ? DateFormat('yyyy-MM-dd').format(_dateTo!)   : '';

    final result = await DBService.instance.fetchDeliveries(
      poNumber:    _searchCtrl.text.trim(),
      dateFrom:    dfStr,
      dateTo:      dtStr,
      status:      _selectedStatus     ?? '',
      warehouseId: _selectedWarehouseId ?? 0,
      page:        page,
    );

    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success) {
        _deliveries = _toList(result.data?['deliveries']);
        _warehouses = _toList(result.data?['warehouses']);
        _stats      = Map<String, dynamic>.from(result.data?['stats'] as Map? ?? {});
        _pagination = Map<String, dynamic>.from(result.data?['pagination'] as Map? ?? {});
      } else {
        _error = result.message;
      }
    });
  }

  void _resetFilters() {
    _searchCtrl.clear();
    setState(() {
      _selectedStatus      = null;
      _selectedWarehouseId = null;
      _dateFrom = null;
      _dateTo   = null;
    });
    _load();
  }

  // ── Date picker ───────────────────────────────────────────────────────────
  Future<void> _pickDate({required bool isFrom}) async {
    final initial = isFrom ? (_dateFrom ?? DateTime.now()) : (_dateTo ?? DateTime.now());
    final picked  = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme:  ColorScheme.dark(primary: _blue),
        ),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() => isFrom ? _dateFrom = picked : _dateTo = picked);
    _load();
  }

  // ── Open delivery detail sheet ────────────────────────────────────────────
  void _openDetail(Map<String, dynamic> delivery) {
    showModalBottomSheet(
      context: context,
      backgroundColor: _surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _DeliveryDetailSheet(
        delivery:    delivery,
        currentUser: widget.currentUser,
        onPdfSaved:  (path) => _showPdfSnack(path),
      ),
    );
  }

  void _showPdfSnack(String path) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('PDF saved: $path'),
      backgroundColor: _green,
      action: SnackBarAction(
        label: 'Open',
        textColor: Colors.white,
        onPressed: () => OpenFile.open(path),
      ),
    ));
  }

  Future<void> _exportAllXlsx() async {
    if (!canExportDeliveries) return;

    try {
      final dfStr = _dateFrom != null ? DateFormat('yyyy-MM-dd').format(_dateFrom!) : '';
      final dtStr = _dateTo != null ? DateFormat('yyyy-MM-dd').format(_dateTo!) : '';
      final totalPages = (_toInt(_pagination['total_pages'])).clamp(1, 9999);

      final List<Map<String, dynamic>> all = [];

      for (int p = 1; p <= totalPages; p++) {
        final r = await DBService.instance.fetchDeliveries(
          poNumber: _searchCtrl.text.trim(),
          dateFrom: dfStr,
          dateTo: dtStr,
          status: _selectedStatus ?? '',
          warehouseId: _selectedWarehouseId ?? 0,
          page: p,
        );

        if (r.success) all.addAll(_toList(r.data?['deliveries']));
      }

      final excelFile = excel.Excel.createExcel();
      final sheet = excelFile['Deliveries'];

      sheet.appendRow([
        excel.TextCellValue
          ('PO Number'),
        excel.TextCellValue
          ('Warehouse'),
        excel.TextCellValue
          ('Received By'),
        excel.TextCellValue
          ('Delivery Date'),
        excel.TextCellValue
          ('Items'),
        excel.TextCellValue
          ('Status'),
        excel.TextCellValue
          ('Total Amount'),
      ]);

      for (final d in all) {
        sheet.appendRow([
          excel.TextCellValue
            (d['po_number']?.toString() ?? ''),
          excel.TextCellValue
            (d['warehouse_name']?.toString() ?? ''),
          excel.TextCellValue
            (d['received_by']?.toString() ?? ''),
          excel.TextCellValue
            (d['delivery_date']?.toString() ?? ''),
          excel.IntCellValue(_toInt(d['item_count'])),
          excel.TextCellValue
            (d['status']?.toString() ?? ''),
          excel.DoubleCellValue(_toDouble(d['total_amount'])),
        ]);
      }

      final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
      final reportsDir = Directory('$userProfile/Documents/PO Reports');
      if (!await reportsDir.exists()) await reportsDir.create(recursive: true);

      final stamp = DateFormat('MMMdd_yyyy_HHmm').format(DateTime.now());
      final file = File('${reportsDir.path}/PO_Report_$stamp.xlsx');

      final bytes = excelFile.save();
      if (bytes == null) throw Exception('Failed to generate XLSX.');

      await file.writeAsBytes(bytes);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('XLSX saved: ${file.path}'),
          backgroundColor: _green,
          action: SnackBarAction(
            label: 'Open',
            textColor: Colors.white,
            onPressed: () => OpenFile.open(file.path),
          ),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('XLSX export failed: $e'),
          backgroundColor: _red,
        ),
      );
    }
  }
  // ── Export ALL filtered deliveries to PDF ────────────────────────────────
  Future<void> _exportAllPdf() async {
    setState(() => _exportingPdf = true);
    try {
      final dfStr = _dateFrom != null ? DateFormat('yyyy-MM-dd').format(_dateFrom!) : '';
      final dtStr = _dateTo   != null ? DateFormat('yyyy-MM-dd').format(_dateTo!)   : '';
      final totalPages = (_toInt(_pagination['total_pages'])).clamp(1, 9999);
      final List<Map<String, dynamic>> all = [];

      for (int p = 1; p <= totalPages; p++) {
        final r = await DBService.instance.fetchDeliveries(
          poNumber:    _searchCtrl.text.trim(),
          dateFrom:    dfStr,
          dateTo:      dtStr,
          status:      _selectedStatus     ?? '',
          warehouseId: _selectedWarehouseId ?? 0,
          page:        p,
        );
        if (r.success) all.addAll(_toList(r.data?['deliveries']));
      }

      final path = await _buildSummaryPdf(all);
      _showPdfSnack(path);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('PDF export failed: $e'),
        backgroundColor: _red,
      ));
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  // ── Build summary PDF ─────────────────────────────────────────────────────
  Future<String> _buildSummaryPdf(List<Map<String, dynamic>> rows) async {
    final pdf  = pw.Document();
    final now  = DateTime.now();
    final dateLabel = _dateFrom != null && _dateTo != null
        ? '${_dateFmt.format(_dateFrom!)} – ${_dateFmt.format(_dateTo!)}'
        : _dateFrom != null ? 'From ${_dateFmt.format(_dateFrom!)}'
        : _dateTo   != null ? 'Up to ${_dateFmt.format(_dateTo!)}'
        : 'All Dates';

    final statusLabel = (_selectedStatus?.isNotEmpty == true)
        ? _selectedStatus! : 'All Statuses';

    final grandTotal = rows.fold<double>(0, (s, r) => s + _toDouble(r['total_amount']));

    // ── Colors ──────────────────────────────────────────────────────────────
    const headerBg  = PdfColor.fromInt(0xFF1A73E8);   // brand blue
    const altRow    = PdfColor.fromInt(0xFFF0F4FF);   // light blue tint
    const white     = PdfColors.white;
    const black     = PdfColors.black;
    const darkGrey  = PdfColor.fromInt(0xFF333333);
    const medGrey   = PdfColor.fromInt(0xFF777777);
    const greenAccent = PdfColor.fromInt(0xFF34A853);

    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
      header: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          // ── Top banner ──────────────────────────────────────────────────
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: const pw.BoxDecoration(
              color: headerBg,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text("Three E's Toys",
                      style: pw.TextStyle(color: white, fontSize: 18,
                          fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 2),
                  pw.Text('Incoming Deliveries Report',
                      style: pw.TextStyle(color: PdfColor.fromInt(0xFFBBD4FF), fontSize: 11)),
                ]),
                pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                  pw.Text('Generated on', style: pw.TextStyle(color: PdfColor.fromInt(0xFFBBD4FF), fontSize: 9)),
                  pw.Text(DateFormat('MMMM d, yyyy  hh:mm a').format(now),
                      style: pw.TextStyle(color: white, fontSize: 10, fontWeight: pw.FontWeight.bold)),
                ]),
              ],
            ),
          ),
          pw.SizedBox(height: 10),

          // ── Table header ─────────────────────────────────────────────────
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFF0D47A1), // darker blue for table head
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Expanded(flex: 2, child: _pdfHeaderCell('Purchase\nOrder No.')),
              pw.Expanded(flex: 2, child: _pdfHeaderCell('Warehouse /\nLocation')),
              pw.Expanded(flex: 2, child: _pdfHeaderCell('Received\nBy')),
              pw.Expanded(flex: 2, child: _pdfHeaderCell('Delivery\nDate & Time')),
              pw.Expanded(flex: 1, child: _pdfHeaderCell('No. of\nItems', align: pw.TextAlign.center)),
              pw.Expanded(flex: 2, child: _pdfHeaderCell('Total\nAmount (PHP)', align: pw.TextAlign.right)),
            ]),
          ),
        ],
      ),

      footer: (ctx) => pw.Column(children: [
        pw.Divider(color: medGrey, thickness: 0.5),
        pw.SizedBox(height: 4),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text("Three E's Toys – Confidential",
              style: pw.TextStyle(color: medGrey, fontSize: 8)),
          pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
              style: pw.TextStyle(color: medGrey, fontSize: 8)),
        ]),
      ]),

      build: (ctx) {
        if (rows.isEmpty) {
          return [
            pw.SizedBox(height: 40),
            pw.Center(
              child: pw.Text('No deliveries found for the selected filters.',
                  style: pw.TextStyle(color: medGrey, fontSize: 12)),
            ),
          ];
        }

        final List<pw.Widget> tableRows = [];
        for (int i = 0; i < rows.length; i++) {
          final d     = rows[i];
          final isAlt = i.isOdd;

          final dateStr = (d['delivery_date'] as String? ?? '');
          String formattedDate = dateStr;
          try { formattedDate = _dtFmt.format(DateTime.parse(dateStr)); } catch (_) {}

          // ── PO summary row ──────────────────────────────────────────────
          tableRows.add(pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: pw.BoxDecoration(
              color: isAlt ? altRow : white,
              border: const pw.Border(
                bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5),
              ),
            ),
            child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Expanded(flex: 2, child: pw.Text(d['po_number'] as String? ?? '-',
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromInt(0xFF1A73E8)))),
              pw.Expanded(flex: 2, child: pw.Text(d['warehouse_name'] as String? ?? '-',
                  style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
              pw.Expanded(flex: 2, child: pw.Text(d['received_by'] as String? ?? '-',
                  style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
              pw.Expanded(flex: 2, child: pw.Text(formattedDate,
                  style: const pw.TextStyle(fontSize: 8, color: medGrey))),
              pw.Expanded(flex: 1, child: pw.Text('${_toInt(d['item_count'])}',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
              pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(d['total_amount']))}',
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold,
                      color: darkGrey))),
            ]),
          ));

          // ── Item breakdown sub-table ─────────────────────────────────────
          final rawItems = _toList(d['items']);
          if (rawItems.isNotEmpty) {
            // Sub-header
            tableRows.add(pw.Container(
              margin: const pw.EdgeInsets.only(left: 16),
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF3C4A6E)),
              child: pw.Row(children: [
                pw.Expanded(flex: 2, child: pw.Text('Product Code',
                    style: pw.TextStyle(color: white, fontSize: 7, fontWeight: pw.FontWeight.bold))),
                pw.Expanded(flex: 5, child: pw.Text('Item Description',
                    style: pw.TextStyle(color: white, fontSize: 7, fontWeight: pw.FontWeight.bold))),
                pw.Expanded(flex: 1, child: pw.Text('Qty',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(color: white, fontSize: 7, fontWeight: pw.FontWeight.bold))),
                pw.Expanded(flex: 2, child: pw.Text('Unit Price',
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(color: white, fontSize: 7, fontWeight: pw.FontWeight.bold))),
                pw.Expanded(flex: 2, child: pw.Text('Subtotal (PHP)',
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(color: white, fontSize: 7, fontWeight: pw.FontWeight.bold))),
              ]),
            ));

            // Item rows
            for (int j = 0; j < rawItems.length; j++) {
              final it = rawItems[j];
              final isItemAlt = j.isOdd;
              tableRows.add(pw.Container(
                margin: const pw.EdgeInsets.only(left: 16),
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: pw.BoxDecoration(
                  color: isItemAlt
                      ? const PdfColor.fromInt(0xFFE8EDFF)
                      : const PdfColor.fromInt(0xFFF5F7FF),
                  border: const pw.Border(
                    bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFCCCCCC), width: 0.3),
                  ),
                ),
                child: pw.Row(children: [
                  pw.Expanded(flex: 2, child: pw.Text(it['product_code'] as String? ?? '-',
                      style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold,
                          color: PdfColor.fromInt(0xFF1A73E8)))),
                  pw.Expanded(flex: 5, child: pw.Text(it['item_description'] as String? ?? '-',
                      style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 1, child: pw.Text('${_toInt(it['quantity'])}',
                      textAlign: pw.TextAlign.center,
                      style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(it['unit_price']))}',
                      textAlign: pw.TextAlign.right,
                      style: const pw.TextStyle(fontSize: 8, color: medGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(it['subtotal']))}',
                      textAlign: pw.TextAlign.right,
                      style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold,
                          color: darkGrey))),
                ]),
              ));
            }

            // PO subtotal bar
            final poSubTotal = rawItems.fold<double>(0, (s, it) => s + _toDouble(it['subtotal']));
            tableRows.add(pw.Container(
              margin: const pw.EdgeInsets.only(left: 16, bottom: 6),
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF1A73E8)),
              child: pw.Row(children: [
                pw.Expanded(flex: 10, child: pw.Text('PO Subtotal',
                    style: pw.TextStyle(color: white, fontSize: 8,
                        fontWeight: pw.FontWeight.bold))),
                pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(poSubTotal)}',
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(color: white, fontSize: 8,
                        fontWeight: pw.FontWeight.bold))),
              ]),
            ));
          }
        }

        // Grand total footer
        tableRows.add(pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: const pw.BoxDecoration(
            color: PdfColor.fromInt(0xFF0D47A1),
            borderRadius: pw.BorderRadius.only(
                bottomLeft: pw.Radius.circular(4), bottomRight: pw.Radius.circular(4)),
          ),
          child: pw.Row(children: [
            pw.Expanded(flex: 2, child: pw.Text('GRAND TOTAL',
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: white))),
            pw.Expanded(flex: 2, child: pw.Text('')),
            pw.Expanded(flex: 2, child: pw.Text('')),
            pw.Expanded(flex: 2, child: pw.Text('')),
            pw.Expanded(flex: 1, child: pw.Text('${rows.length}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: white))),
            pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(grandTotal)}',
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: white))),
          ]),
        ));

        return tableRows;
      },
    ));

    final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
    final reportsDir = Directory('$userProfile/Documents/PO Reports');
    if (!await reportsDir.exists()) await reportsDir.create(recursive: true);

    String fileName;
    if (rows.length == 1) {
      final po = (rows.first['po_number'] as String? ?? 'PO').replaceAll('/', '_');
      fileName = '$po.pdf';
    } else {
      final stamp = _dateFrom != null && _dateTo != null
          ? '${DateFormat('MMMdd_yyyy').format(_dateFrom!)}-${DateFormat('MMMdd_yyyy').format(_dateTo!)}'
          : DateFormat('MMMdd_yyyy').format(now);
      fileName = 'PO_Report_$stamp.pdf';
    }

    final file = File('${reportsDir.path}/$fileName');
    await file.writeAsBytes(await pdf.save());
    return file.path;
  }

  pw.Widget _pdfChip(String label, String value, PdfColor bg, PdfColor fg) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: pw.BoxDecoration(
          color: bg,
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.RichText(text: pw.TextSpan(children: [
          pw.TextSpan(text: '$label: ',
              style: pw.TextStyle(color: PdfColor(fg.red, fg.green, fg.blue, 0.75), fontSize: 8)),
          pw.TextSpan(text: value,
              style: pw.TextStyle(color: fg, fontSize: 8, fontWeight: pw.FontWeight.bold)),
        ])),
      );

  pw.Widget _pdfHeaderCell(String text, {pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Text(text,
          textAlign: align,
          style: pw.TextStyle(
              color: PdfColors.white, fontSize: 8, fontWeight: pw.FontWeight.bold));

  // ── UI ─────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        _buildHeader(),
        _buildFilterBar(),
        Expanded(child: _buildBody()),
        if (_pagination.isNotEmpty) _buildPagination(),
      ]),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────
  Widget _buildHeader() {
    final total    = _toInt(_stats['total_deliveries']);
    final today    = _toInt(_stats['today_count']);
    final grandTot = _toDouble(_stats['grand_total']);

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
             Text('Incoming Deliveries',
                style: TextStyle(color: _textHi, fontSize: 22,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('All purchase orders received into warehouse',
                style:  TextStyle(color: _textLo, fontSize: 12)),
          ]),
          // Export all button
            if (canExportDeliveries)
              Row(
                children: [
                  _exportingPdf
                      ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _blue,
                    ),
                  )
                      : ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _blue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                    onPressed: _exportAllPdf,
                    icon: const Icon(
                      Icons.picture_as_pdf_rounded,
                      size: 16,
                    ),
                    label: const Text(
                      'Export PDF',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),

                  const SizedBox(width: 8),

                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                    onPressed: _exportAllXlsx,
                    icon: const Icon(
                      Icons.table_chart_rounded,
                      size: 16,
                    ),
                    label: const Text(
                      'Export XLSX',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
        const SizedBox(height: 16),
        // Stats chips
        if (_stats.isNotEmpty)
          Row(children: [
            _StatChip(label: 'Total Deliveries', value: '$total',
                color: _blue, icon: Icons.local_shipping_rounded),
            const SizedBox(width: 10),
            _StatChip(label: "Today's Deliveries", value: '$today',
                color: _green, icon: Icons.today_rounded),
            const SizedBox(width: 10),
            _StatChip(label: 'Grand Total Value', value: '₱${_peso.format(grandTot)}',
                color: _amber, icon: Icons.payments_rounded),
          ]),
      ]),
    ])
    );
  }

  // ── Filter bar ────────────────────────────────────────────────────────────
  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
      child: Wrap(spacing: 10, runSpacing: 8, children: [
        // Search PO
        SizedBox(
          width: _isWindows ? 240 : double.infinity,
          child: TextField(
            controller: _searchCtrl,
            onSubmitted: (_) => _load(),
            style:  TextStyle(color: _textHi, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search by PO number…',
              hintStyle:  TextStyle(color: _textLo, fontSize: 13),
              prefixIcon:  Icon(Icons.search, color: _textLo, size: 18),
              filled: true,
              fillColor: _surface,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: _inputBorder, enabledBorder: _inputBorder, focusedBorder: _focusBorder,
            ),
          ),
        ),

        // Status filter
        // _FilterDropdown<String>(
        //   value: _selectedStatus ?? '',
        //   items: const ['', 'RECEIVED', 'PENDING', 'CANCELLED'],
        //   labelOf: (s) => s.isEmpty ? 'All Statuses' : s,
        //   onChanged: (v) { setState(() => _selectedStatus = v!.isEmpty ? null : v); _load(); },
        // ),

        // Warehouse filter
        if (_warehouses.isNotEmpty)
          _FilterDropdown<int>(
            value: _selectedWarehouseId ?? 0,
            items: [0, ..._warehouses.map((w) => _toInt(w['warehouse_id']))],
            labelOf: (id) => id == 0 ? 'All Warehouses'
                : (_warehouses.firstWhere((w) => _toInt(w['warehouse_id']) == id,
                orElse: () => {})['warehouse_name'] as String? ?? 'Warehouse $id'),
            onChanged: (v) { setState(() => _selectedWarehouseId = v == 0 ? null : v); _load(); },
          ),

        // Date From
        _DateChip(
          label: _dateFrom != null ? 'From: ${_dateFmt.format(_dateFrom!)}' : 'Date From',
          active: _dateFrom != null,
          onTap: () => _pickDate(isFrom: true),
          onClear: _dateFrom != null ? () { setState(() => _dateFrom = null); _load(); } : null,
        ),

        // Date To
        _DateChip(
          label: _dateTo != null ? 'To: ${_dateFmt.format(_dateTo!)}' : 'Date To',
          active: _dateTo != null,
          onTap: () => _pickDate(isFrom: false),
          onClear: _dateTo != null ? () { setState(() => _dateTo = null); _load(); } : null,
        ),

        // Reset
        GestureDetector(
          onTap: _resetFilters,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _red.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _red.withOpacity(0.3)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
               Icon(Icons.clear_all_rounded, color: _red, size: 16),
              const SizedBox(width: 6),
               Text('Reset', style: TextStyle(color: _red, fontSize: 12)),
            ]),
          ),
        ),
      ]),
    );
  }

  // ── Body ──────────────────────────────────────────────────────────────────
  Widget _buildBody() {
    if (_loading) return  Center(child: CircularProgressIndicator(color: _blue));
    if (_error != null) return _ErrorView(message: _error!, onRetry: _load);
    if (_deliveries.isEmpty) return _EmptyView(onRefresh: _load);

    return RefreshIndicator(
      color: _blue, backgroundColor: _surface, onRefresh: _load,
      child: _isWindows
          ? _buildTable()
          : _buildCards(),
    );
  }

  // ── Windows: data table ───────────────────────────────────────────────────
  Widget _buildTable() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        decoration: BoxDecoration(
          color: _surface, borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
        ),
        child: Column(children: [
          // Table header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: _blue.withOpacity(0.15),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            ),
            child: Row(children: [
              _TableHead('Purchase Order Number', flex: 2),
              _TableHead('Warehouse / Location',  flex: 2),
              _TableHead('Received By',           flex: 2),
              _TableHead('Delivery Date & Time',  flex: 2),
              _TableHead('Items',                 flex: 1, center: true),
              _TableHead('Status',                flex: 1, center: true),
              _TableHead('Total Amount',          flex: 2, right: true),
              _TableHead('',                      flex: 1),
            ]),
          ),
          // Rows
          ..._deliveries.asMap().entries.map((entry) {
            final i = entry.key;
            final d = entry.value;
            return GestureDetector(
              onTap: () => _openDetail(d),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  color: i.isOdd ? Colors.white.withOpacity(0.02) : Colors.transparent,
                  border: Border(bottom: BorderSide(color: _border)),
                ),
                child: Row(children: [
                  Expanded(flex: 2, child: Text(
                    d['po_number'] as String? ?? '-',
                    style:  TextStyle(color: _blue, fontSize: 13, fontWeight: FontWeight.w600),
                  )),
                  Expanded(flex: 2, child: Text(
                    d['warehouse_name'] as String? ?? '-',
                    style:  TextStyle(color: _textHi, fontSize: 12),
                  )),
                  Expanded(flex: 2, child: Text(
                    d['received_by'] as String? ?? '-',
                    style:  TextStyle(color: _textHi, fontSize: 12),
                  )),
                  Expanded(flex: 2, child: Text(
                    _formatDate(d['delivery_date'] as String?),
                    style:  TextStyle(color: _textLo, fontSize: 11),
                  )),
                  Expanded(flex: 1, child: Text(
                    '${_toInt(d['item_count'])}',
                    textAlign: TextAlign.center,
                    style:  TextStyle(color: _textHi, fontSize: 12),
                  )),
                  Expanded(flex: 1, child: _StatusBadge(d['status'] as String? ?? '')),
                  Expanded(flex: 2, child: Text(
                    '₱${_peso.format(_toDouble(d['total_amount']))}',
                    textAlign: TextAlign.right,
                    style:  TextStyle(color: _textHi, fontSize: 13, fontWeight: FontWeight.w700),
                  )),
                  Expanded(flex: 1, child: Icon(
                    Icons.chevron_right_rounded, color: _textLo, size: 18,
                  )),
                ]),
              ),
            );
          }),
        ]),
      ),
    );
  }

  // ── Mobile: cards ─────────────────────────────────────────────────────────
  Widget _buildCards() {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      itemCount: _deliveries.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final d = _deliveries[i];
        return GestureDetector(
          onTap: () => _openDetail(d),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _surface, borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _border),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(d['po_number'] as String? ?? '-',
                    style:  TextStyle(color: _blue, fontSize: 15,
                        fontWeight: FontWeight.w700)),
                _StatusBadge(d['status'] as String? ?? ''),
              ]),
              const SizedBox(height: 8),
              _CardRow(icon: Icons.warehouse_rounded,
                  label: d['warehouse_name'] as String? ?? '-'),
              _CardRow(icon: Icons.person_outline_rounded,
                  label: 'Received by: ${d['received_by'] ?? '-'}'),
              _CardRow(icon: Icons.calendar_today_rounded,
                  label: _formatDate(d['delivery_date'] as String?)),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text('${_toInt(d['item_count'])} item(s)',
                    style:  TextStyle(color: _textLo, fontSize: 12)),
                Text('₱${_peso.format(_toDouble(d['total_amount']))}',
                    style:  TextStyle(color: _textHi, fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ]),
            ]),
          ),
        );
      },
    );
  }

  // ── Pagination ────────────────────────────────────────────────────────────
  Widget _buildPagination() {
    final totalPages = _toInt(_pagination['total_pages']);
    final current    = _toInt(_pagination['page']);
    final totalRows  = _toInt(_pagination['total_rows']);
    if (totalPages <= 1) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Showing page $current of $totalPages  ($totalRows records)',
            style:  TextStyle(color: _textLo, fontSize: 12)),
        Row(children: [
          _PageBtn(icon: Icons.chevron_left_rounded,
              enabled: current > 1,
              onTap: () => _load(page: current - 1)),
          const SizedBox(width: 8),
          _PageBtn(icon: Icons.chevron_right_rounded,
              enabled: current < totalPages,
              onTap: () => _load(page: current + 1)),
        ]),
      ]),
    );
  }

  String _formatDate(String? raw) {
    if (raw == null || raw.isEmpty) return '-';
    try { return _dtFmt.format(DateTime.parse(raw)); } catch (_) { return raw; }
  }

  static final _inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide:  BorderSide(color: _border),
  );
  static final _focusBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide:  BorderSide(color: _blue, width: 1.5),
  );
}

// =============================================================================
// Delivery Detail Bottom Sheet
// =============================================================================
class _DeliveryDetailSheet extends StatefulWidget {
  final Map<String, dynamic> delivery;
  final Map<String, dynamic>? currentUser;
  final void Function(String path) onPdfSaved;

  const _DeliveryDetailSheet({
    required this.delivery,
    required this.currentUser,
    required this.onPdfSaved,
  });

  @override
  State<_DeliveryDetailSheet> createState() => _DeliveryDetailSheetState();
}

class _DeliveryDetailSheetState extends State<_DeliveryDetailSheet> {
  bool   _loading = true;
  String? _error;
  Map<String, dynamic> _detail = {};
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() { super.initState(); _loadDetail(); }

  Future<void> _loadDetail() async {
    setState(() { _loading = true; _error = null; });
    final id = _toInt(widget.delivery['delivery_id']);
    final result = await DBService.instance.fetchDeliveryDetail(id);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result.success) {
        _detail = Map<String, dynamic>.from(result.data?['delivery'] as Map? ?? {});
        _items  = _toList(_detail['items']);
      } else {
        _error = result.message;
      }
    });
  }

  Future<void> _exportDetailPdf() async {
    try {
      final path = await _buildDetailPdf();
      if (mounted) widget.onPdfSaved(path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('PDF failed: $e'), backgroundColor: _red,
        ));
      }
    }
  }

  Future<String> _buildDetailPdf() async {
    final pdf = pw.Document();
    final now = DateTime.now();

    const headerBg   = PdfColor.fromInt(0xFF1A73E8);
    const altRow     = PdfColor.fromInt(0xFFF0F4FF);
    const white      = PdfColors.white;
    const darkGrey   = PdfColor.fromInt(0xFF333333);
    const medGrey    = PdfColor.fromInt(0xFF777777);
    const greenAccent= PdfColor.fromInt(0xFF34A853);

    final poNum   = _detail['po_number']      as String? ?? '-';
    final wh      = _detail['warehouse_name'] as String? ?? '-';
    final recvBy  = _detail['received_by']    as String? ?? '-';
    final status  = (_detail['status']        as String? ?? '').toUpperCase();
    final dateRaw = _detail['delivery_date']  as String? ?? '';
    String dateLabel = dateRaw;
    try { dateLabel = _dtFmt.format(DateTime.parse(dateRaw)); } catch (_) {}

    final total = _items.fold<double>(0, (s, it) => s + _toDouble(it['subtotal']));

    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
      header: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          // Banner
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: const pw.BoxDecoration(
              color: headerBg,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
            ),
            child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text("Three E's Toys",
                    style: pw.TextStyle(color: white, fontSize: 18, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 2),
                pw.Text('Delivery Receipt',
                    style: pw.TextStyle(color: PdfColor.fromInt(0xFFBBD4FF), fontSize: 11)),
              ]),
              pw.Text(poNum,
                  style: pw.TextStyle(color: white, fontSize: 20, fontWeight: pw.FontWeight.bold)),
            ]),
          ),
          pw.SizedBox(height: 12),

          // Meta info grid
          pw.Row(children: [
            _detailMeta('Warehouse / Location', wh, darkGrey),
            pw.SizedBox(width: 12),
            _detailMeta('Received By', recvBy, darkGrey),
            pw.SizedBox(width: 12),
            _detailMeta('Delivery Date & Time', dateLabel, darkGrey),
            pw.SizedBox(width: 12),
            _detailMeta('Status', status, status == 'RECEIVED' ? greenAccent : medGrey),
          ]),
          pw.SizedBox(height: 14),

          // Items table header
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFF0D47A1),
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(children: [
              pw.Expanded(flex: 1, child: _hCell('#')),
              pw.Expanded(flex: 2, child: _hCell('Product Code')),
              pw.Expanded(flex: 6, child: _hCell('Item Description')),
              pw.Expanded(flex: 1, child: _hCell('Qty', right: true)),
              pw.Expanded(flex: 2, child: _hCell('Unit Price', right: true)),
              pw.Expanded(flex: 2, child: _hCell('Subtotal', right: true)),
            ]),
          ),
        ],
      ),

      footer: (ctx) => pw.Column(children: [
        pw.Divider(color: medGrey, thickness: 0.5),
        pw.SizedBox(height: 4),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text("Three E's Toys – Delivery Receipt $poNum",
              style: pw.TextStyle(color: medGrey, fontSize: 8)),
          pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
              style: pw.TextStyle(color: medGrey, fontSize: 8)),
        ]),
      ]),

      build: (ctx) {
        final rows = <pw.Widget>[];
        for (int i = 0; i < _items.length; i++) {
          final it    = _items[i];
          final isAlt = i.isOdd;
          rows.add(pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: pw.BoxDecoration(
              color: isAlt ? altRow : white,
              border: const pw.Border(
                  bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
            ),
            child: pw.Row(children: [
              pw.Expanded(flex: 1, child: pw.Text('${i + 1}',
                  style: const pw.TextStyle(fontSize: 9, color: medGrey))),
              pw.Expanded(flex: 2, child: pw.Text(it['product_code'] as String? ?? '-',
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold,
                      color: PdfColor.fromInt(0xFF1A73E8)))),
              pw.Expanded(flex: 6, child: pw.Text(it['item_description'] as String? ?? '-',
                  style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
              pw.Expanded(flex: 1, child: pw.Text('${_toInt(it['quantity'])}',
                  textAlign: pw.TextAlign.right,
                  style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
              pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(it['unit_price']))}',
                  textAlign: pw.TextAlign.right,
                  style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
              pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(it['subtotal']))}',
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold,
                      color: darkGrey))),
            ]),
          ));
        }

        // Total row
        rows.add(pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: const pw.BoxDecoration(
            color: headerBg,
            borderRadius: pw.BorderRadius.only(
                bottomLeft: pw.Radius.circular(4), bottomRight: pw.Radius.circular(4)),
          ),
          child: pw.Row(children: [
            pw.Expanded(flex: 12, child: pw.Text('TOTAL AMOUNT',
                style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: white))),
            pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(total)}',
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: white))),
          ]),
        ));

        return rows;
      },
    ));

    final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
    final reportsDir = Directory('$userProfile/Documents/PO Reports');
    if (!await reportsDir.exists()) await reportsDir.create(recursive: true);
    final safePo = poNum.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final file = File('${reportsDir.path}/$safePo.pdf');
    await file.writeAsBytes(await pdf.save());
    return file.path;
  }

  pw.Widget _detailMeta(String label, String value, PdfColor valColor) =>
      pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(label, style: const pw.TextStyle(color: PdfColor.fromInt(0xFF999999), fontSize: 8)),
        pw.SizedBox(height: 2),
        pw.Text(value, style: pw.TextStyle(color: valColor, fontSize: 9,
            fontWeight: pw.FontWeight.bold)),
      ]));

  pw.Widget _hCell(String t, {bool right = false}) =>
      pw.Text(t, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
          style: pw.TextStyle(color: PdfColors.white, fontSize: 8, fontWeight: pw.FontWeight.bold));

  // pw.Widget _signBlock(String role, String name) =>
  //     pw.Expanded(child: pw.Column(children: [
  //       pw.SizedBox(height: 36),
  //       pw.Divider(color: PdfColor.fromInt(0xFF333333), thickness: 0.5),
  //       pw.SizedBox(height: 4),
  //       pw.Text(name.isNotEmpty ? name : '____________________',
  //           style: pw.TextStyle(color: PdfColor.fromInt(0xFF333333), fontSize: 9,
  //               fontWeight: pw.FontWeight.bold)),
  //       pw.Text(role, style: const pw.TextStyle(color: PdfColor.fromInt(0xFF777777), fontSize: 8)),
  //     ]));

  // ── UI ─────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height * 0.88;
    final poNum = widget.delivery['po_number'] as String? ?? '-';

    return SizedBox(
      height: h,
      child: Column(children: [
        // Drag handle
        const SizedBox(height: 12),
        Container(width: 40, height: 4,
            decoration: BoxDecoration(color: Colors.white24,
                borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 16),

        // Sheet header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(poNum,
                  style:  TextStyle(color: _textHi, fontSize: 20,
                      fontWeight: FontWeight.w700)),
               Text('Delivery Receipt',
                  style: TextStyle(color: _textLo, fontSize: 12)),
            ]),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _blue, foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              onPressed: _loading ? null : _exportDetailPdf,
              icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
              label: const Text('Save PDF', style: TextStyle(fontSize: 12)),
            ),
          ]),
        ),
        const SizedBox(height: 16),
         Divider(color: _border, height: 1),

        // Content
        Expanded(child: _loading
            ?  Center(child: CircularProgressIndicator(color: _blue))
            : _error != null
            ? _ErrorView(message: _error!, onRetry: _loadDetail)
            : _buildSheetBody()),
      ]),
    );
  }

  Widget _buildSheetBody() {
    final wh     = _detail['warehouse_name'] as String? ?? '-';
    final recvBy = _detail['received_by']    as String? ?? '-';
    final status = (_detail['status']        as String? ?? '').toUpperCase();
    final dateRaw= _detail['delivery_date']  as String? ?? '';
    String dateLabel = dateRaw;
    try { dateLabel = _dtFmt.format(DateTime.parse(dateRaw)); } catch (_) {}
    final total  = _items.fold<double>(0, (s, it) => s + _toDouble(it['subtotal']));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Meta cards
        Wrap(spacing: 10, runSpacing: 10, children: [
          _MetaTile(label: 'Warehouse / Location', value: wh,
              icon: Icons.warehouse_rounded, color: _blue),
          _MetaTile(label: 'Received By', value: recvBy,
              icon: Icons.person_outline_rounded, color: _green),
          _MetaTile(label: 'Delivery Date & Time', value: dateLabel,
              icon: Icons.schedule_rounded, color: _amber),
          _MetaTile(label: 'Status', value: status,
              icon: Icons.info_outline_rounded,
              color: status == 'RECEIVED' ? _green : status == 'PENDING' ? _amber : _red),
        ]),
        const SizedBox(height: 20),

        // Items table
         Text('Delivery Items',
            style: TextStyle(color: _textHi, fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),

        Container(
          decoration: BoxDecoration(
            color: _bg, borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _border),
          ),
          child: Column(children: [
            // Column headers
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: _blue.withOpacity(0.15),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
              ),
              child: Row(children: [
                _TH('Product Code',    flex: 2),
                _TH('Item Description', flex: 3),
                _TH('Qty',             flex: 1, center: true),
                _TH('Unit Price',      flex: 2, right: true),
                _TH('Subtotal',        flex: 2, right: true),
              ]),
            ),
            // Item rows
            ..._items.asMap().entries.map((e) {
              final i  = e.key;
              final it = e.value;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: i.isOdd ? Colors.white.withOpacity(0.02) : Colors.transparent,
                  border: i < _items.length - 1
                      ? Border(bottom: BorderSide(color: _border)) : null,
                ),
                child: Row(children: [
                  Expanded(flex: 2, child: Text(it['product_code'] as String? ?? '-',
                      style:  TextStyle(color: _blue, fontSize: 12,
                          fontWeight: FontWeight.w600))),
                  Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(it['item_description'] as String? ?? '-',
                        style:  TextStyle(color: _textHi, fontSize: 12)),
                    Text('${it['category'] ?? ''} · ${it['unit_of_measurement'] ?? ''}',
                        style:  TextStyle(color: _textLo, fontSize: 10)),
                  ])),
                  Expanded(flex: 1, child: Text('${_toInt(it['quantity'])}',
                      textAlign: TextAlign.center,
                      style:  TextStyle(color: _textHi, fontSize: 12))),
                  Expanded(flex: 2, child: Text('₱${_peso.format(_toDouble(it['unit_price']))}',
                      textAlign: TextAlign.right,
                      style:  TextStyle(color: _textLo, fontSize: 12))),
                  Expanded(flex: 2, child: Text('₱${_peso.format(_toDouble(it['subtotal']))}',
                      textAlign: TextAlign.right,
                      style:  TextStyle(color: _textHi, fontSize: 13,
                          fontWeight: FontWeight.w700))),
                ]),
              );
            }),
            // Total
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: _blue.withOpacity(0.12),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
                border: Border(top: BorderSide(color: _blue.withOpacity(0.3))),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                 Text('Total Delivery Amount',
                    style: TextStyle(color: _textHi, fontSize: 13,
                        fontWeight: FontWeight.w700)),
                Text('₱${_peso.format(total)}',
                    style:  TextStyle(color: _blue, fontSize: 16,
                        fontWeight: FontWeight.w800)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 20),
      ]),
    );
  }
}

// =============================================================================
// Small reusable widgets
// =============================================================================

class _StatChip extends StatelessWidget {
  final String label, value;
  final Color color;
  final IconData icon;
  const _StatChip({required this.label, required this.value,
    required this.color, required this.icon});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: color.withOpacity(0.1),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withOpacity(0.25)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: color, size: 16),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: color.withOpacity(0.75), fontSize: 10)),
        Text(value, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w700)),
      ]),
    ]),
  );
}

class _StatusBadge extends StatelessWidget {
  final String status;
  const _StatusBadge(this.status);

  @override
  Widget build(BuildContext context) {
    final color = status.toUpperCase() == 'RECEIVED'  ? _green
        : status.toUpperCase() == 'PENDING'   ? _amber
        : status.toUpperCase() == 'CANCELLED' ? _red
        : _textLo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(status.toUpperCase(),
          style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
    );
  }
}

class _FilterDropdown<T> extends StatelessWidget {
  final T value;
  final List<T> items;
  final String Function(T) labelOf;
  final void Function(T?) onChanged;
  const _FilterDropdown({required this.value, required this.items,
    required this.labelOf, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
    height: 42,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: _surface, borderRadius: BorderRadius.circular(10),
      border: Border.all(color: _border),
    ),
    child: DropdownButtonHideUnderline(child: DropdownButton<T>(
      value: value,
      dropdownColor: _surface,
      style:  TextStyle(color: _textHi, fontSize: 12),
      icon:  Icon(Icons.expand_more_rounded, color: _textLo, size: 18),
      items: items.map((it) => DropdownMenuItem<T>(
        value: it,
        child: Text(labelOf(it)),
      )).toList(),
      onChanged: onChanged,
    )),
  );
}

class _DateChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  const _DateChip({required this.label, required this.active,
    required this.onTap, this.onClear});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: active ? _blue.withOpacity(0.12) : _surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: active ? _blue.withOpacity(0.4) : _border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.calendar_today_rounded,
            color: active ? _blue : _textLo, size: 15),
        const SizedBox(width: 8),
        Text(label, style: TextStyle(
            color: active ? _blue : _textLo, fontSize: 12)),
        if (onClear != null) ...[
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onClear,
            child:  Icon(Icons.close_rounded, color: _textLo, size: 14),
          ),
        ],
      ]),
    ),
  );
}

class _TableHead extends StatelessWidget {
  final String label;
  final int flex;
  final bool center, right;
  const _TableHead(this.label, {this.flex = 1, this.center = false, this.right = false});

  @override
  Widget build(BuildContext context) => Expanded(
    flex: flex,
    child: Text(label,
        textAlign: center ? TextAlign.center : right ? TextAlign.right : TextAlign.left,
        style:  TextStyle(color: _textHi, fontSize: 11, fontWeight: FontWeight.w700)),
  );
}

class _TH extends StatelessWidget {
  final String label;
  final int flex;
  final bool center, right;
  const _TH(this.label, {this.flex = 1, this.center = false, this.right = false});

  @override
  Widget build(BuildContext context) => Expanded(
    flex: flex,
    child: Text(label,
        textAlign: center ? TextAlign.center : right ? TextAlign.right : TextAlign.left,
        style:  TextStyle(color: _textLo, fontSize: 11, fontWeight: FontWeight.w600)),
  );
}

class _CardRow extends StatelessWidget {
  final IconData icon;
  final String label;
  const _CardRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(children: [
      Icon(icon, color: _textLo, size: 13),
      const SizedBox(width: 6),
      Expanded(child: Text(label, style:  TextStyle(color: _textLo, fontSize: 12),
          overflow: TextOverflow.ellipsis)),
    ]),
  );
}

class _MetaTile extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;
  const _MetaTile({required this.label, required this.value,
    required this.icon, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    width: 200,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withOpacity(0.08),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withOpacity(0.25)),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: color.withOpacity(0.7), fontSize: 10)),
      ]),
      const SizedBox(height: 6),
      Text(value, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w700),
          overflow: TextOverflow.ellipsis),
    ]),
  );
}

class _PageBtn extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;
  const _PageBtn({required this.icon, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: enabled ? onTap : null,
    child: Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: enabled ? _blue.withOpacity(0.15) : _surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: enabled ? _blue.withOpacity(0.4) : _border),
      ),
      child: Icon(icon, color: enabled ? _blue : _textLo, size: 18),
    ),
  );
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(32),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
       Icon(Icons.cloud_off_rounded, color: _textLo, size: 48),
      const SizedBox(height: 16),
      Text(message, style:  TextStyle(color: _textLo, fontSize: 13),
          textAlign: TextAlign.center),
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

class _EmptyView extends StatelessWidget {
  final VoidCallback onRefresh;
  const _EmptyView({required this.onRefresh});

  @override
  Widget build(BuildContext context) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    Icon(Icons.local_shipping_outlined, color: _textLo.withOpacity(0.4), size: 56),
    const SizedBox(height: 16),
     Text('No deliveries found', style: TextStyle(color: _textLo, fontSize: 16)),
    const SizedBox(height: 6),
     Text('Try adjusting your filters', style: TextStyle(color: _textLo, fontSize: 13)),
    const SizedBox(height: 20),
    ElevatedButton.icon(
      style: ElevatedButton.styleFrom(backgroundColor: _blue),
      onPressed: onRefresh,
      icon: const Icon(Icons.refresh_rounded, size: 16),
      label: const Text('Refresh'),
    ),
  ]));
}