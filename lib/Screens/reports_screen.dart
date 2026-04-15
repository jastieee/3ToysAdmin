import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../db/DBResult.dart';
import '../db/env.dart';
import '../Utils/app_theme.dart';

// ── Palette ───────────────────────────────────────────────────────────────────
// const _bg      = Color(0xFF0F1117);
// const _surface = Color(0xFF1A1D27);
// const _border  = Color(0x12FFFFFF);
// const _blue    = Color(0xFF1A73E8);
// const _green   = Color(0xFF34A853);
// const _amber   = Color(0xFFFBBC05);
// const _red     = Color(0xFFEA4335);
// const _purple  = Color(0xFF9C27B0);
// const _cyan    = Color(0xFF00BCD4);
// const _orange  = Color(0xFFFF5722);
// const _textHi  = Colors.white;
// const _textLo  = Color(0x99FFFFFF);

final _peso   = NumberFormat('#,##0.00', 'en_PH');
final _dateFmt = DateFormat('MMM dd, yyyy');
final _dtFmt   = DateFormat('MMM dd, yyyy hh:mm a');
final _fileFmt = DateFormat('MMMdd_yyyy');

double  _toDouble(dynamic v) { if (v == null) return 0.0; if (v is double) return v; if (v is int) return v.toDouble(); if (v is String) return double.tryParse(v) ?? 0.0; return 0.0; }
int     _toInt(dynamic v)    { if (v == null) return 0; if (v is int) return v; if (v is double) return v.toInt(); if (v is String) return int.tryParse(v) ?? 0; return 0; }
List<Map<String, dynamic>> _toList(dynamic v) => (v as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];

bool get _isWindows { try { return !kIsWeb && Platform.isWindows; } catch (_) { return false; } }

// ── Report Types ──────────────────────────────────────────────────────────────
enum ReportType {
  dailySales,
  salesPerClerk,
  inventorySummary,
  transfer,
  refund,
  disposal,
  lowStock,
}

extension ReportTypeExt on ReportType {
  String get label => switch (this) {
    ReportType.dailySales        => 'Daily Sales Report',
    ReportType.salesPerClerk     => 'Sales Per Clerk',
    ReportType.inventorySummary  => 'Inventory Summary',
    ReportType.transfer          => 'Warehouse Transfer Report',
    ReportType.refund            => 'Refund Report',
    ReportType.disposal          => 'Disposal Report',
    ReportType.lowStock          => 'Low Stock Alert',
  };
  String get apiKey => switch (this) {
    ReportType.dailySales        => 'daily_sales',
    ReportType.salesPerClerk     => 'sales_per_clerk',
    ReportType.inventorySummary  => 'inventory_summary',
    ReportType.transfer          => 'transfer',
    ReportType.refund            => 'refund',
    ReportType.disposal          => 'disposal',
    ReportType.lowStock          => 'low_stock',
  };
  IconData get icon => switch (this) {
    ReportType.dailySales        => Icons.bar_chart_rounded,
    ReportType.salesPerClerk     => Icons.people_rounded,
    ReportType.inventorySummary  => Icons.inventory_2_rounded,
    ReportType.transfer          => Icons.swap_horiz_rounded,
    ReportType.refund            => Icons.assignment_return_rounded,
    ReportType.disposal          => Icons.delete_sweep_rounded,
    ReportType.lowStock          => Icons.warning_amber_rounded,
  };
  Color get color => switch (this) {
    ReportType.dailySales        => AppColors.blue,
    ReportType.salesPerClerk     => AppColors.green,
    ReportType.inventorySummary  => AppColors.cyan,
    ReportType.transfer          => AppColors.purple,
    ReportType.refund            => AppColors.amber,
    ReportType.disposal          => AppColors.orange,
    ReportType.lowStock          => AppColors.red,
  };
}

// ── API ───────────────────────────────────────────────────────────────────────
Future<Map<String, dynamic>> _fetchReport(ReportType type, {
  String dateFrom = '', String dateTo = '', int storeId = 0,
  int warehouseId = 0, int threshold = 10,
}) async {
  final params = <String, String>{'report': type.apiKey};
  if (dateFrom.isNotEmpty)  params['date_from']    = dateFrom;
  if (dateTo.isNotEmpty)    params['date_to']       = dateTo;
  if (storeId > 0)          params['store_id']      = '$storeId';
  if (warehouseId > 0)      params['warehouse_id']  = '$warehouseId';
  if (type == ReportType.lowStock) params['threshold'] = '$threshold';

  final uri      = Uri.parse('${ENV.API_BASE_URL}/reports.php').replace(queryParameters: params);
  final response = await http.get(uri).timeout(const Duration(seconds: 30));
  final decoded  = jsonDecode(response.body) as Map<String, dynamic>;
  return decoded;
}

// =============================================================================
// MAIN SCREEN
// =============================================================================
class ReportsScreen extends StatefulWidget {
  final Map<String, dynamic>? currentUser;
  const ReportsScreen({super.key, this.currentUser});
  @override State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  ReportType _selected = ReportType.dailySales;
  bool       _loading  = false;
  String?    _error;
  Map<String, dynamic> _data = {};

  // Filters
  DateTime? _dateFrom;
  DateTime? _dateTo;
  int?      _storeId;
  int?      _warehouseId;
  int       _threshold = 10;

  // Dropdown options (loaded with each report)
  List<Map<String, dynamic>> _stores     = [];
  List<Map<String, dynamic>> _warehouses = [];

  bool _exportingPdf = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final dfStr = _dateFrom != null ? DateFormat('yyyy-MM-dd').format(_dateFrom!) : '';
      final dtStr = _dateTo   != null ? DateFormat('yyyy-MM-dd').format(_dateTo!)   : '';
      final result = await _fetchReport(
        _selected,
        dateFrom:    dfStr,
        dateTo:      dtStr,
        storeId:     _storeId     ?? 0,
        warehouseId: _warehouseId ?? 0,
        threshold:   _threshold,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (result['success'] == true) {
          _data = result;
          if (result['stores']     != null) _stores     = _toList(result['stores']);
          if (result['warehouses'] != null) _warehouses = _toList(result['warehouses']);
        } else {
          _error = result['message'] ?? 'Unknown error';
          _data  = result; // still store for "table not found" case
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = 'Error: $e'; });
    }
  }

  void _selectReport(ReportType t) {
    setState(() { _selected = t; _storeId = null; _warehouseId = null; _data = {}; });
    _load();
  }

  Future<void> _pickDate({required bool isFrom, required AppTheme t}) async {
    final initial = isFrom ? (_dateFrom ?? DateTime.now()) : (_dateTo ?? DateTime.now());
    final picked  = await showDatePicker(
      context: context, initialDate: initial,
      firstDate: DateTime(2020), lastDate: DateTime(2030),
      builder: (ctx, child) => Theme(
        data: themeNotifier.isDark
            ? ThemeData.dark().copyWith(
            colorScheme: ColorScheme.dark(primary: t.blue))
            : ThemeData.light().copyWith(
            colorScheme: ColorScheme.light(primary: t.blue)),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() => isFrom ? _dateFrom = picked : _dateTo = picked);
    _load();
  }

  void _showPdfSnack(String path) {
    final t = themeNotifier.theme;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('PDF saved: $path'),
      backgroundColor: t.green,
      action: SnackBarAction(
        label: 'Open',
        textColor: Colors.white,
        onPressed: () => OpenFile.open(path),
      ),
    ));
  }

  Future<void> _exportPdf() async {
    setState(() => _exportingPdf = true);
    try {
      final path = await _buildPdf();
      _showPdfSnack(path);
    } catch (e) {
      final t = themeNotifier.theme;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('PDF failed: $e'),
        backgroundColor: t.red,
      ));
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  // ── PDF builder ──────────────────────────────────────────────────────────
  Future<String> _buildPdf() async {
    final pdf = pw.Document();
    final now = DateTime.now();

    const hBg      = PdfColor.fromInt(0xFF1A73E8);
    const white    = PdfColors.white;
    const darkGrey = PdfColor.fromInt(0xFF333333);
    const medGrey  = PdfColor.fromInt(0xFF777777);
    const altRow   = PdfColor.fromInt(0xFFF0F4FF);

    String dateLabel = 'All Dates';
    if (_dateFrom != null && _dateTo != null)
      dateLabel = '${_dateFmt.format(_dateFrom!)} – ${_dateFmt.format(_dateTo!)}';
    else if (_dateFrom != null) dateLabel = 'From ${_dateFmt.format(_dateFrom!)}';
    else if (_dateTo   != null) dateLabel = 'Up to ${_dateFmt.format(_dateTo!)}';

    pw.Widget hCell(String t, {bool right = false, bool center = false}) =>
        pw.Text(t,
            textAlign: right ? pw.TextAlign.right : center ? pw.TextAlign.center : pw.TextAlign.left,
            style: pw.TextStyle(color: white, fontSize: 8, fontWeight: pw.FontWeight.bold));

    pw.Widget banner() => pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: const pw.BoxDecoration(color: hBg, borderRadius: pw.BorderRadius.all(pw.Radius.circular(8))),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text("Three E's Toys", style: pw.TextStyle(color: white, fontSize: 18, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 2),
          pw.Text(_selected.label, style: pw.TextStyle(color: PdfColor.fromInt(0xFFBBD4FF), fontSize: 11)),
        ]),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          pw.Text('Period: $dateLabel', style: pw.TextStyle(color: PdfColor.fromInt(0xFFBBD4FF), fontSize: 9)),
          pw.Text(DateFormat('MMMM d, yyyy  hh:mm a').format(now),
              style: pw.TextStyle(color: white, fontSize: 9, fontWeight: pw.FontWeight.bold)),
        ]),
      ]),
    );

    pw.Widget footer(pw.Context ctx) => pw.Column(children: [
      pw.Divider(color: medGrey, thickness: 0.5),
      pw.SizedBox(height: 4),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text("Three E's Toys – ${_selected.label}", style: pw.TextStyle(color: medGrey, fontSize: 8)),
        pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: pw.TextStyle(color: medGrey, fontSize: 8)),
      ]),
    ]);

    // ── Build content based on report type ──────────────────────────────
    switch (_selected) {
    // ── Daily Sales ──────────────────────────────────────────────────
      case ReportType.dailySales:
        final rows   = _toList(_data['rows']);
        final top    = _toList(_data['top_products']);
        final grand  = _toDouble(_data['summary']?['grand_sales']);
        final grandT = _toInt(_data['summary']?['grand_transactions']);

        pdf.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
          header: (ctx) => pw.Column(children: [
            banner(), pw.SizedBox(height: 10),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0D47A1), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
              child: pw.Row(children: [
                pw.Expanded(flex: 2, child: hCell('Date')),
                pw.Expanded(flex: 2, child: hCell('Transactions', center: true)),
                pw.Expanded(flex: 2, child: hCell('Customers', center: true)),
                pw.Expanded(flex: 2, child: hCell('Gross Sales (PHP)', right: true)),
              ]),
            ),
          ]),
          footer: (ctx) => footer(ctx),
          build: (ctx) {
            final List<pw.Widget> widgets = [];
            for (int i = 0; i < rows.length; i++) {
              final r = rows[i];
              widgets.add(pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: pw.BoxDecoration(
                  color: i.isOdd ? altRow : white,
                  border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
                ),
                child: pw.Row(children: [
                  pw.Expanded(flex: 2, child: pw.Text(r['sale_date'] as String? ?? '-', style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('${_toInt(r['transaction_count'])}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('${_toInt(r['unique_customers'])}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['gross_sales']))}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: darkGrey))),
                ]),
              ));
            }
            // Grand total
            widgets.add(pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: const pw.BoxDecoration(color: hBg, borderRadius: pw.BorderRadius.only(bottomLeft: pw.Radius.circular(4), bottomRight: pw.Radius.circular(4))),
              child: pw.Row(children: [
                pw.Expanded(flex: 2, child: pw.Text('GRAND TOTAL', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: white))),
                pw.Expanded(flex: 2, child: pw.Text('$grandT', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: white))),
                pw.Expanded(flex: 2, child: pw.Text('')),
                pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(grand)}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: white))),
              ]),
            ));

            if (top.isNotEmpty) {
              widgets.add(pw.SizedBox(height: 20));
              widgets.add(pw.Text('Top Selling Products', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFF1A73E8))));
              widgets.add(pw.SizedBox(height: 6));
              widgets.add(pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0D47A1), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
                child: pw.Row(children: [
                  pw.Expanded(flex: 2, child: hCell('Product Code')),
                  pw.Expanded(flex: 4, child: hCell('Item')),
                  pw.Expanded(flex: 1, child: hCell('Qty', center: true)),
                  pw.Expanded(flex: 2, child: hCell('Revenue (PHP)', right: true)),
                ]),
              ));
              for (int i = 0; i < top.length; i++) {
                final t = top[i];
                widgets.add(pw.Container(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: pw.BoxDecoration(
                    color: i.isOdd ? altRow : white,
                    border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
                  ),
                  child: pw.Row(children: [
                    pw.Expanded(flex: 2, child: pw.Text(t['product_code'] as String? ?? '-', style: pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xFF1A73E8), fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(flex: 4, child: pw.Text(t['item_name'] as String? ?? '-', style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                    pw.Expanded(flex: 1, child: pw.Text('${_toDouble(t['total_qty']).toStringAsFixed(0)}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                    pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(t['total_revenue']))}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: darkGrey))),
                  ]),
                ));
              }
            }
            return widgets;
          },
        ));
        break;

    // ── Sales Per Clerk ──────────────────────────────────────────────
      case ReportType.salesPerClerk:
        final rows  = _toList(_data['rows']);
        final grand = _toDouble(_data['grand_total']);
        pdf.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
          header: (ctx) => pw.Column(children: [
            banner(), pw.SizedBox(height: 10),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0D47A1), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
              child: pw.Row(children: [
                pw.Expanded(flex: 3, child: hCell('Clerk Name')),
                pw.Expanded(flex: 2, child: hCell('Transactions', center: true)),
                pw.Expanded(flex: 2, child: hCell('Avg Sale (PHP)', right: true)),
                pw.Expanded(flex: 2, child: hCell('Gross Sales (PHP)', right: true)),
              ]),
            ),
          ]),
          footer: (ctx) => footer(ctx),
          build: (ctx) {
            final List<pw.Widget> widgets = [];
            for (int i = 0; i < rows.length; i++) {
              final r = rows[i];
              widgets.add(pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: pw.BoxDecoration(
                  color: i.isOdd ? altRow : white,
                  border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
                ),
                child: pw.Row(children: [
                  pw.Expanded(flex: 3, child: pw.Text(r['full_name'] as String? ?? '-', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('${_toInt(r['transaction_count'])}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['avg_sale']))}', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 9, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['gross_sales']))}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: darkGrey))),
                ]),
              ));
            }
            widgets.add(pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: const pw.BoxDecoration(color: hBg, borderRadius: pw.BorderRadius.only(bottomLeft: pw.Radius.circular(4), bottomRight: pw.Radius.circular(4))),
              child: pw.Row(children: [
                pw.Expanded(flex: 7, child: pw.Text('GRAND TOTAL', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: white))),
                pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(grand)}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: white))),
              ]),
            ));
            return widgets;
          },
        ));
        break;

    // ── Inventory Summary ────────────────────────────────────────────
      case ReportType.inventorySummary:
        final wh  = _toList(_data['warehouse']);
        final st  = _toList(_data['store']);
        final sum = Map<String, dynamic>.from(_data['summary'] as Map? ?? {});
        pdf.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
          header: (ctx) => pw.Column(children: [banner(), pw.SizedBox(height: 10)]),
          footer: (ctx) => footer(ctx),
          build: (ctx) {
            final List<pw.Widget> widgets = [];
            // Summary chips
            widgets.add(pw.Row(children: [
              _pdfSummaryBox('Warehouse Value', 'PHP ${_peso.format(_toDouble(sum['warehouse_total_cost']))}', PdfColor.fromInt(0xFF1A73E8), white),
              pw.SizedBox(width: 8),
              _pdfSummaryBox('Store Value', 'PHP ${_peso.format(_toDouble(sum['store_total_cost']))}', PdfColor.fromInt(0xFF34A853), white),
              pw.SizedBox(width: 8),
              _pdfSummaryBox('Combined Value', 'PHP ${_peso.format(_toDouble(sum['combined_value']))}', PdfColor.fromInt(0xFF0D47A1), white),
            ]));
            widgets.add(pw.SizedBox(height: 16));

            // Warehouse table
            widgets.add(pw.Text('Warehouse Inventory', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFF1A73E8))));
            widgets.add(pw.SizedBox(height: 6));
            widgets.add(pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF0D47A1), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
              child: pw.Row(children: [
                pw.Expanded(flex: 2, child: hCell('Product Code')),
                pw.Expanded(flex: 4, child: hCell('Description')),
                pw.Expanded(flex: 2, child: hCell('Warehouse')),
                pw.Expanded(flex: 1, child: hCell('Qty', center: true)),
                pw.Expanded(flex: 2, child: hCell('Unit Price', right: true)),
                pw.Expanded(flex: 2, child: hCell('Total Cost (PHP)', right: true)),
              ]),
            ));
            for (int i = 0; i < wh.length; i++) {
              final r = wh[i];
              widgets.add(pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: i.isOdd ? altRow : white,
                  border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
                ),
                child: pw.Row(children: [
                  pw.Expanded(flex: 2, child: pw.Text(r['product_code'] as String? ?? '-', style: pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xFF1A73E8), fontWeight: pw.FontWeight.bold))),
                  pw.Expanded(flex: 4, child: pw.Text(r['item_description'] as String? ?? '-', style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text(r['warehouse_name'] as String? ?? '-', style: const pw.TextStyle(fontSize: 8, color: medGrey))),
                  pw.Expanded(flex: 1, child: pw.Text('${_toInt(r['quantity'])}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['unit_price']))}', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 8, color: medGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['total_cost']))}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: darkGrey))),
                ]),
              ));
            }

            widgets.add(pw.SizedBox(height: 20));
            // Store table
            widgets.add(pw.Text('Store Inventory', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFF34A853))));
            widgets.add(pw.SizedBox(height: 6));
            widgets.add(pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF1B5E20), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
              child: pw.Row(children: [
                pw.Expanded(flex: 2, child: hCell('Product Code')),
                pw.Expanded(flex: 4, child: hCell('Description')),
                pw.Expanded(flex: 2, child: hCell('Store')),
                pw.Expanded(flex: 1, child: hCell('Qty', center: true)),
                pw.Expanded(flex: 2, child: hCell('Unit Price', right: true)),
                pw.Expanded(flex: 2, child: hCell('Total Cost (PHP)', right: true)),
              ]),
            ));
            for (int i = 0; i < st.length; i++) {
              final r = st[i];
              widgets.add(pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: i.isOdd ? const PdfColor.fromInt(0xFFEDF7EE) : white,
                  border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
                ),
                child: pw.Row(children: [
                  pw.Expanded(flex: 2, child: pw.Text(r['product_code'] as String? ?? '-', style: pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xFF34A853), fontWeight: pw.FontWeight.bold))),
                  pw.Expanded(flex: 4, child: pw.Text(r['item_description'] as String? ?? '-', style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text(r['store_name'] as String? ?? '-', style: const pw.TextStyle(fontSize: 8, color: medGrey))),
                  pw.Expanded(flex: 1, child: pw.Text('${_toInt(r['quantity_in_stock'])}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['unit_price']))}', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 8, color: medGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['total_cost']))}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: darkGrey))),
                ]),
              ));
            }
            return widgets;
          },
        ));
        break;

    // ── Transfer ─────────────────────────────────────────────────────
      case ReportType.transfer:
        final rows  = _toList(_data['rows']);
        final grand = _toDouble(_data['grand_total']);
        pdf.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
          header: (ctx) => pw.Column(children: [
            banner(), pw.SizedBox(height: 10),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF6A1B9A), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
              child: pw.Row(children: [
                pw.Expanded(flex: 2, child: hCell('Transfer No.')),
                pw.Expanded(flex: 2, child: hCell('Date')),
                pw.Expanded(flex: 2, child: hCell('From Warehouse')),
                pw.Expanded(flex: 2, child: hCell('To Store')),
                pw.Expanded(flex: 2, child: hCell('Transferred By')),
                pw.Expanded(flex: 1, child: hCell('Items', center: true)),
                pw.Expanded(flex: 2, child: hCell('Value (PHP)', right: true)),
              ]),
            ),
          ]),
          footer: (ctx) => footer(ctx),
          build: (ctx) {
            final List<pw.Widget> widgets = [];
            for (int i = 0; i < rows.length; i++) {
              final r = rows[i];
              final items = _toList(r['items']);
              widgets.add(pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: pw.BoxDecoration(
                  color: i.isOdd ? const PdfColor.fromInt(0xFFF5EEF8) : white,
                  border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
                ),
                child: pw.Row(children: [
                  pw.Expanded(flex: 2, child: pw.Text(r['transfer_no'] as String? ?? '-', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFF9C27B0)))),
                  pw.Expanded(flex: 2, child: pw.Text((r['transfer_date'] as String? ?? '').split(' ').first, style: const pw.TextStyle(fontSize: 8, color: medGrey))),
                  pw.Expanded(flex: 2, child: pw.Text(r['warehouse_name'] as String? ?? '-', style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text(r['store_name'] as String? ?? '-', style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text(r['transferred_by'] as String? ?? '-', style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 1, child: pw.Text('${_toInt(r['item_count'])}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 8, color: darkGrey))),
                  pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['total_value']))}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: darkGrey))),
                ]),
              ));
              // Item sub-rows
              for (final it in items) {
                widgets.add(pw.Container(
                  margin: const pw.EdgeInsets.only(left: 12),
                  padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: const pw.BoxDecoration(
                    color: PdfColor.fromInt(0xFFF5EEF8),
                    border: pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFCCCCCC), width: 0.3)),
                  ),
                  child: pw.Row(children: [
                    pw.Expanded(flex: 2, child: pw.Text(it['product_code'] as String? ?? '-', style: pw.TextStyle(fontSize: 7, color: PdfColor.fromInt(0xFF9C27B0), fontWeight: pw.FontWeight.bold))),
                    pw.Expanded(flex: 6, child: pw.Text(it['item_description'] as String? ?? '-', style: const pw.TextStyle(fontSize: 7, color: darkGrey))),
                    pw.Expanded(flex: 1, child: pw.Text('${_toDouble(it['quantity']).toStringAsFixed(0)}', textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 7, color: darkGrey))),
                    pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(it['subtotal']))}', textAlign: pw.TextAlign.right, style: const pw.TextStyle(fontSize: 7, color: darkGrey))),
                  ]),
                ));
              }
            }
            widgets.add(pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF6A1B9A), borderRadius: pw.BorderRadius.only(bottomLeft: pw.Radius.circular(4), bottomRight: pw.Radius.circular(4))),
              child: pw.Row(children: [
                pw.Expanded(flex: 11, child: pw.Text('GRAND TOTAL', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: white))),
                pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(grand)}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: white))),
              ]),
            ));
            return widgets;
          },
        ));
        break;

    // ── Refund / Disposal / Low Stock — simple table ──────────────────
      default:
        pdf.addPage(pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
          header: (ctx) => pw.Column(children: [banner(), pw.SizedBox(height: 10)]),
          footer: (ctx) => footer(ctx),
          build: (ctx) => [_buildDefaultPdfContent(_selected, _data, hCell, white, darkGrey, medGrey, altRow)],
        ));
    }

    final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
    final reportsDir  = Directory('$userProfile/Documents/PO Reports');
    if (!await reportsDir.exists()) await reportsDir.create(recursive: true);
    final fileName = '${_selected.apiKey}_${_fileFmt.format(DateTime.now())}.pdf';
    final file     = File('${reportsDir.path}/$fileName');
    await file.writeAsBytes(await pdf.save());
    return file.path;
  }

  pw.Widget _buildDefaultPdfContent(
      ReportType type, Map<String, dynamic> data,
      pw.Widget Function(String, {bool right, bool center}) hCell,
      PdfColor white, PdfColor darkGrey, PdfColor medGrey, PdfColor altRow,
      ) {
    const hBg = PdfColor.fromInt(0xFF1A73E8);
    final widgets = <pw.Widget>[];

    if (type == ReportType.lowStock) {
      final all  = _toList(data['all']);
      final threshold = _toInt(data['threshold']);
      widgets.add(pw.Text('Items at or below $threshold units', style: pw.TextStyle(fontSize: 10, color: PdfColor.fromInt(0xFFEA4335))));
      widgets.add(pw.SizedBox(height: 8));
      widgets.add(pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFB71C1C), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
        child: pw.Row(children: [
          pw.Expanded(flex: 1, child: hCell('Source')),
          pw.Expanded(flex: 2, child: hCell('Location')),
          pw.Expanded(flex: 2, child: hCell('Product Code')),
          pw.Expanded(flex: 4, child: hCell('Description')),
          pw.Expanded(flex: 1, child: hCell('Qty', center: true)),
          pw.Expanded(flex: 2, child: hCell('Unit Price', right: true)),
        ]),
      ));
      for (int i = 0; i < all.length; i++) {
        final r = all[i];
        widgets.add(pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: pw.BoxDecoration(
            color: i.isOdd ? const PdfColor.fromInt(0xFFFFF3F3) : white,
            border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
          ),
          child: pw.Row(children: [
            pw.Expanded(flex: 1, child: pw.Text(r['source'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: medGrey))),
            pw.Expanded(flex: 2, child: pw.Text(r['location_name'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 2, child: pw.Text(r['product_code'] as String? ?? '-', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFFEA4335)))),
            pw.Expanded(flex: 4, child: pw.Text(r['item_description'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 1, child: pw.Text('${_toInt(r['quantity'])}', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFFEA4335)))),
            pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['unit_price']))}', textAlign: pw.TextAlign.right, style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
          ]),
        ));
      }
    } else if (type == ReportType.refund) {
      final rows   = _toList(data['rows']);
      final total  = _toDouble(data['summary']?['total_refunded']);
      widgets.add(pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFE65100), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
        child: pw.Row(children: [
          pw.Expanded(flex: 2, child: hCell('Refund ID')),
          pw.Expanded(flex: 2, child: hCell('Txn No.')),
          pw.Expanded(flex: 2, child: hCell('Store')),
          pw.Expanded(flex: 3, child: hCell('Reason')),
          pw.Expanded(flex: 2, child: hCell('Processed By')),
          pw.Expanded(flex: 2, child: hCell('Amount (PHP)', right: true)),
        ]),
      ));
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        widgets.add(pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: pw.BoxDecoration(
            color: i.isOdd ? const PdfColor.fromInt(0xFFFFF8F0) : white,
            border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
          ),
          child: pw.Row(children: [
            pw.Expanded(flex: 2, child: pw.Text('#${_toInt(r['refund_id'])}', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFFE65100)))),
            pw.Expanded(flex: 2, child: pw.Text(r['transaction_no'] as String? ?? '-', style: pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 2, child: pw.Text(r['store_name'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: medGrey))),
            pw.Expanded(flex: 3, child: pw.Text(r['reason'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 2, child: pw.Text(r['processed_by'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['total_amount']))}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: darkGrey))),
          ]),
        ));
      }
      widgets.add(pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFE65100), borderRadius: pw.BorderRadius.only(bottomLeft: pw.Radius.circular(4), bottomRight: pw.Radius.circular(4))),
        child: pw.Row(children: [
          pw.Expanded(flex: 11, child: pw.Text('TOTAL REFUNDED', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: white))),
          pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(total)}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: white))),
        ]),
      ));
    } else {
      // Disposal
      final rows  = _toList(data['rows']);
      final total = _toDouble(data['summary']?['total_loss']);
      widgets.add(pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF4E342E), borderRadius: pw.BorderRadius.all(pw.Radius.circular(4))),
        child: pw.Row(children: [
          pw.Expanded(flex: 2, child: hCell('Date')),
          pw.Expanded(flex: 2, child: hCell('Warehouse')),
          pw.Expanded(flex: 3, child: hCell('Reason')),
          pw.Expanded(flex: 2, child: hCell('Disposed By')),
          pw.Expanded(flex: 1, child: hCell('Items', center: true)),
          pw.Expanded(flex: 2, child: hCell('Total Loss (PHP)', right: true)),
        ]),
      ));
      for (int i = 0; i < rows.length; i++) {
        final r = rows[i];
        widgets.add(pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: pw.BoxDecoration(
            color: i.isOdd ? const PdfColor.fromInt(0xFFFBF0EE) : white,
            border: const pw.Border(bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5)),
          ),
          child: pw.Row(children: [
            pw.Expanded(flex: 2, child: pw.Text((r['disposal_date'] as String? ?? '').split(' ').first, style:  pw.TextStyle(fontSize: 8, color: medGrey))),
            pw.Expanded(flex: 2, child: pw.Text(r['warehouse_name'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 3, child: pw.Text(r['reason'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 2, child: pw.Text(r['disposed_by'] as String? ?? '-', style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 1, child: pw.Text('${_toInt(r['item_count'])}', textAlign: pw.TextAlign.center, style:  pw.TextStyle(fontSize: 8, color: darkGrey))),
            pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(_toDouble(r['total_loss']))}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColor.fromInt(0xFFFF5722)))),
          ]),
        ));
      }
      widgets.add(pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF4E342E), borderRadius: pw.BorderRadius.only(bottomLeft: pw.Radius.circular(4), bottomRight: pw.Radius.circular(4))),
        child: pw.Row(children: [
          pw.Expanded(flex: 10, child: pw.Text('TOTAL LOSS', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: white))),
          pw.Expanded(flex: 2, child: pw.Text('PHP ${_peso.format(total)}', textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: white))),
        ]),
      ));
    }
    return pw.Column(children: widgets);
  }

  pw.Widget _pdfSummaryBox(String label, String value, PdfColor bg, PdfColor fg) =>
      pw.Expanded(child: pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: pw.BoxDecoration(color: bg, borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6))),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(label, style: pw.TextStyle(color: PdfColor(fg.red, fg.green, fg.blue, 0.7), fontSize: 8)),
          pw.SizedBox(height: 4),
          pw.Text(value, style: pw.TextStyle(color: fg, fontSize: 10, fontWeight: pw.FontWeight.bold)),
        ]),
      ));

  // ── UI ────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: themeNotifier,
      builder: (_, __, ___) {
        final t = themeNotifier.theme;
        return Scaffold(
          backgroundColor: t.bg,
          body: Row(children: [
            _buildSidebar(t),
            Expanded(child: Column(children: [
              _buildTopBar(t),
              _buildFilterBar(t),
              Expanded(child: _buildContent(t)),
            ])),
          ]),
        );
      },
    );
  }

  // ── Sidebar ───────────────────────────────────────────────────────────────
  Widget _buildSidebar(AppTheme t) => Container(
    width: _isWindows ? 220 : 64,
    decoration: BoxDecoration(
      color: t.surface, border: Border(right: BorderSide(color: t.border)),
    ),
    child: Column(children: [
      const SizedBox(height: 20),
      if (_isWindows) Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text('Reports', style: TextStyle(color: t.textLo, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.2)),
      ),
      ...ReportType.values.map((type) => _SidebarItem(   // <-- renamed to 'type'
        type: type,
        selected: _selected == type,
        compact: !_isWindows,
        onTap: () => _selectReport(type),
      )),
    ]),
  );

  // ── Top bar ───────────────────────────────────────────────────────────────
  Widget _buildTopBar(AppTheme t) => Container(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_selected.label, style:  TextStyle(color: t.textHi, fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text("Three E's Toys — Generated ${DateFormat('MMMM d, yyyy').format(DateTime.now())}",
            style:  TextStyle(color: t.textLo, fontSize: 12)),
      ]),
      _exportingPdf
          ?  SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: t.blue))
          : ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: t.blue, foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        ),
        onPressed: _exportPdf,
        icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
        label: const Text('Export PDF', style: TextStyle(fontSize: 13)),
      ),
    ]),
  );

  // ── Filter bar ────────────────────────────────────────────────────────────
  Widget _buildFilterBar(AppTheme t) {
    final showDates     = _selected != ReportType.inventorySummary;
    final showStore     = [ReportType.dailySales, ReportType.salesPerClerk, ReportType.refund].contains(_selected);
    final showWarehouse = [ReportType.transfer, ReportType.disposal].contains(_selected);
    final showThreshold = _selected == ReportType.lowStock;

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
      child: Wrap(spacing: 10, runSpacing: 8, children: [
        if (showDates) ...[
          _DateChip(
            t: t,
            label: _dateFrom != null ? 'From: ${_dateFmt.format(_dateFrom!)}' : 'Date From',
            active: _dateFrom != null,
            onTap: () => _pickDate(isFrom: true, t: t),
            onClear: _dateFrom != null ? () { setState(() => _dateFrom = null); _load(); } : null,
          ),
          _DateChip(
            t: t,
            label: _dateTo != null ? 'To: ${_dateFmt.format(_dateTo!)}' : 'Date To',
            active: _dateTo != null,
            onTap: () => _pickDate(isFrom: false, t: t),
            onClear: _dateTo != null ? () { setState(() => _dateTo = null); _load(); } : null,
          ),
        ],
        if (showStore && _stores.isNotEmpty)
          _FilterDropdown<int>(
            t: t,
            value: _storeId ?? 0,
            items: [0, ..._stores.map((s) => _toInt(s['store_id']))],
            labelOf: (id) {
              if (id == 0) return 'All Stores';
              final store = _stores.firstWhere((s) => _toInt(s['store_id']) == id, orElse: () => {});
              final name    = store['store_name'] as String? ?? 'Store $id';
              final address = store['address']    as String? ?? '';
              return address.isNotEmpty ? '$name – $address' : name;
            },            onChanged: (v) { setState(() => _storeId = v == 0 ? null : v); _load(); },
          ),
        if (showWarehouse && _warehouses.isNotEmpty)
          _FilterDropdown<int>(
            t: t,
            value: _warehouseId ?? 0,
            items: [0, ..._warehouses.map((w) => _toInt(w['warehouse_id']))],
            labelOf: (id) => id == 0 ? 'All Warehouses' : (_warehouses.firstWhere((w) => _toInt(w['warehouse_id']) == id, orElse: () => {})['warehouse_name'] as String? ?? 'Warehouse $id'),
            onChanged: (v) { setState(() => _warehouseId = v == 0 ? null : v); _load(); },
          ),
        if (showThreshold)
          _ThresholdChip(
            t: t,
            value: _threshold,
            onChanged: (v) { setState(() => _threshold = v); _load(); },
          ),
        if (showDates || showStore || showWarehouse)
          GestureDetector(
            onTap: () {
              setState(() { _dateFrom = null; _dateTo = null; _storeId = null; _warehouseId = null; });
              _load();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: t.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: t.red.withOpacity(0.3)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.clear_all_rounded, color: t.red, size: 16),
                const SizedBox(width: 6),
                Text('Reset', style: TextStyle(color: t.red, fontSize: 12)),
              ]),
            ),
          ),
      ]),
    );
  }

  // ── Content ───────────────────────────────────────────────────────────────
  Widget _buildContent(AppTheme t) {
    if (_loading) return  Center(child: CircularProgressIndicator(color: t.blue));
    if (_error != null && _data.isEmpty) return _ErrorView(message: _error!, onRetry: _load);

    return RefreshIndicator(
      color: t.blue, backgroundColor: t.surface, onRefresh: _load,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        physics: const AlwaysScrollableScrollPhysics(),
        child: _buildReportBody(),
      ),
    );
  }

  Widget _buildReportBody() {
    switch (_selected) {
      case ReportType.dailySales:        return _DailySalesView(data: _data);
      case ReportType.salesPerClerk:     return _SalesPerClerkView(data: _data);
      case ReportType.inventorySummary:  return _InventorySummaryView(data: _data);
      case ReportType.transfer:          return _TransferView(data: _data);
      case ReportType.refund:            return _RefundView(data: _data);
      case ReportType.disposal:          return _DisposalView(data: _data);
      case ReportType.lowStock:          return _LowStockView(data: _data, threshold: _threshold);
    }
  }
}

// =============================================================================
// REPORT BODY WIDGETS
// =============================================================================

class _DailySalesView extends StatelessWidget {
  final t = themeNotifier.theme;
  final Map<String, dynamic> data;
   _DailySalesView({required this.data});
  @override Widget build(BuildContext context) {
    final rows    = _toList(data['rows']);
    final top     = _toList(data['top_products']);
    final grand   = _toDouble(data['summary']?['grand_sales']);
    final grandT  = _toInt(data['summary']?['grand_transactions']);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _SummaryCard(label: 'Total Days', value: '${rows.length}', color: t.blue, icon: Icons.calendar_today_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Transactions', value: '$grandT', color: t.green, icon: Icons.receipt_long_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Gross Sales', value: '₱${_peso.format(grand)}', color: t.amber, icon: Icons.payments_rounded),
      ]),
      const SizedBox(height: 20),
      _TableContainer(
        t: themeNotifier.theme,   // ADD
        headers: const ['Date', 'Transactions', 'Customers', 'Gross Sales'],
        flexes: const [2, 1, 1, 2],
        aligns: const [TextAlign.left, TextAlign.center, TextAlign.center, TextAlign.right],
        rows: rows.map((r) => [
          r['sale_date'] as String? ?? '-',
          '${_toInt(r['transaction_count'])}',
          '${_toInt(r['unique_customers'])}',
          '₱${_peso.format(_toDouble(r['gross_sales']))}',
        ]).toList(),
        valueAligns: const [TextAlign.left, TextAlign.center, TextAlign.center, TextAlign.right],
      ),
      if (top.isNotEmpty) ...[
        const SizedBox(height: 24),
         Text('Top 10 Products', style: TextStyle(color: t.textHi, fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        _TableContainer(
          t: themeNotifier.theme,   // ADD
          headers: const ['Code', 'Item Name', 'Qty Sold', 'Revenue'],
          flexes: const [1, 3, 1, 2],
          aligns: const [TextAlign.left, TextAlign.left, TextAlign.center, TextAlign.right],
          rows: top.map((t) => [
            t['product_code'] as String? ?? '-',
            t['item_name'] as String? ?? '-',
            '${_toDouble(t['total_qty']).toStringAsFixed(0)}',
            '₱${_peso.format(_toDouble(t['total_revenue']))}',
          ]).toList(),
          valueAligns: const [TextAlign.left, TextAlign.left, TextAlign.center, TextAlign.right],
          accentColumn: 0,
        ),
      ],
      const SizedBox(height: 24),
    ]);
  }
}

class _SalesPerClerkView extends StatelessWidget {
  final t = themeNotifier.theme;
  final Map<String, dynamic> data;
   _SalesPerClerkView({required this.data});
  @override Widget build(BuildContext context) {
    final rows  = _toList(data['rows']);
    final grand = _toDouble(data['grand_total']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _SummaryCard(label: 'Clerks Active', value: '${rows.length}', color: t.green, icon: Icons.badge_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Total Sales', value: '₱${_peso.format(grand)}', color: t.blue, icon: Icons.payments_rounded),
      ]),
      const SizedBox(height: 20),
      _TableContainer(
        t: themeNotifier.theme,   // ADD
        headers: const ['Clerk Name', 'Transactions', 'Avg Sale', 'Gross Sales'],
        flexes: const [3, 1, 2, 2],
        aligns: const [TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.right],
        rows: rows.map((r) => [
          r['full_name'] as String? ?? '-',
          '${_toInt(r['transaction_count'])}',
          '₱${_peso.format(_toDouble(r['avg_sale']))}',
          '₱${_peso.format(_toDouble(r['gross_sales']))}',
        ]).toList(),
        valueAligns: const [TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.right],
      ),
      const SizedBox(height: 24),
    ]);
  }
}

class _InventorySummaryView extends StatelessWidget {
  final t = themeNotifier.theme;
  final Map<String, dynamic> data;
   _InventorySummaryView({required this.data});
  @override Widget build(BuildContext context) {
    final wh  = _toList(data['warehouse']);
    final st  = _toList(data['store']);
    final sum = Map<String, dynamic>.from(data['summary'] as Map? ?? {});
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _SummaryCard(label: 'Warehouse Value', value: '₱${_peso.format(_toDouble(sum['warehouse_total_cost']))}', color: t.blue,  icon: Icons.warehouse_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Store Value',     value: '₱${_peso.format(_toDouble(sum['store_total_cost']))}',     color: t.green, icon: Icons.store_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Combined Value',  value: '₱${_peso.format(_toDouble(sum['combined_value']))}',       color: t.amber, icon: Icons.account_balance_wallet_rounded),
      ]),
      const SizedBox(height: 20),
       Text('Warehouse Stock', style: TextStyle(color: t.textHi, fontSize: 15, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      _TableContainer(
        t: themeNotifier.theme,   // ADD
        headers: const ['Code', 'Description', 'Warehouse', 'Qty', 'Unit Price', 'Total Cost'],
        flexes: const [1, 3, 2, 1, 2, 2],
        aligns: const [TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.right],
        rows: wh.map((r) => [
          r['product_code'] as String? ?? '-',
          r['item_description'] as String? ?? '-',
          r['warehouse_name'] as String? ?? '-',
          '${_toInt(r['quantity'])}',
          '₱${_peso.format(_toDouble(r['unit_price']))}',
          '₱${_peso.format(_toDouble(r['total_cost']))}',
        ]).toList(),
        valueAligns: const [TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.right],
        accentColumn: 0,
      ),
      const SizedBox(height: 24),
       Text('Store Stock', style: TextStyle(color: t.textHi, fontSize: 15, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      _TableContainer(
        t: themeNotifier.theme,   // ADD
        headers: const ['Code', 'Description', 'Store', 'Qty', 'Unit Price', 'Total Cost'],
        flexes: const [1, 3, 2, 1, 2, 2],
        aligns: const [TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.right],
        rows: st.map((r) => [
          r['product_code'] as String? ?? '-',
          r['item_description'] as String? ?? '-',
          r['store_name'] as String? ?? '-',
          '${_toInt(r['quantity_in_stock'])}',
          '₱${_peso.format(_toDouble(r['unit_price']))}',
          '₱${_peso.format(_toDouble(r['total_cost']))}',
        ]).toList(),
        valueAligns: const [TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.center, TextAlign.right, TextAlign.right],
        accentColumn: 0, accentColor: t.green,
      ),
      const SizedBox(height: 24),
    ]);
  }
}

class _TransferView extends StatelessWidget {
  final t = themeNotifier.theme;
  final Map<String, dynamic> data;
   _TransferView({required this.data});
  @override Widget build(BuildContext context) {
    final rows  = _toList(data['rows']);
    final grand = _toDouble(data['grand_total']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _SummaryCard(label: 'Transfers', value: '${rows.length}', color: t.purple, icon: Icons.swap_horiz_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Total Value', value: '₱${_peso.format(grand)}', color: t.blue, icon: Icons.payments_rounded),
      ]),
      const SizedBox(height: 20),
      ...rows.asMap().entries.map((entry) {
        final i = entry.key; final r = entry.value;
        final items = _toList(r['items']);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            margin: const EdgeInsets.only(bottom: 2),
            decoration: BoxDecoration(
              color: t.surface, borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
              border: Border.all(color: t.purple.withOpacity(0.3)),
            ),
            child: Row(children: [
              Text(r['transfer_no'] as String? ?? '-', style:  TextStyle(color: t.purple, fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(width: 12),
              _StatusBadge(r['status'] as String? ?? '', color: t.purple),
              const Spacer(),
              Text('₱${_peso.format(_toDouble(r['total_value']))}', style:  TextStyle(color: t.textHi, fontSize: 15, fontWeight: FontWeight.w700)),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: t.bg, border: Border.all(color: t.purple.withOpacity(0.15)),
            ),
            child: Row(children: [
              Icon(Icons.warehouse_rounded, size: 13, color: t.textLo),
              const SizedBox(width: 6),
              Text(r['warehouse_name'] as String? ?? '-', style:  TextStyle(color: t.textLo, fontSize: 12)),
              const SizedBox(width: 16),
              Icon(Icons.arrow_forward_rounded, size: 13, color: t.purple),
              const SizedBox(width: 6),
              Icon(Icons.store_rounded, size: 13, color: t.textLo),
              const SizedBox(width: 4),
              Text(r['store_name'] as String? ?? '-', style:  TextStyle(color: t.textLo, fontSize: 12)),
              const Spacer(),
              Icon(Icons.person_outline_rounded, size: 13, color: t.textLo),
              const SizedBox(width: 4),
              Text(r['transferred_by'] as String? ?? '-', style:  TextStyle(color: t.textLo, fontSize: 12)),
              const SizedBox(width: 16),
              Icon(Icons.calendar_today_rounded, size: 13, color: t.textLo),
              const SizedBox(width: 4),
              Text(_formatDateStr(r['transfer_date'] as String?), style:  TextStyle(color: t.textLo, fontSize: 11)),
            ]),
          ),
          if (items.isNotEmpty) Container(
            decoration: BoxDecoration(
              color: t.bg.withOpacity(0.5),
              border: Border.all(color: t.purple.withOpacity(0.15)),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
            ),
            child: Column(children: items.asMap().entries.map((e) {
              final it = e.value;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                decoration: BoxDecoration(
                  color: e.key.isOdd ? Colors.white.withOpacity(0.02) : Colors.transparent,
                  border: e.key < items.length - 1 ? Border(bottom: BorderSide(color: t.border)) : null,
                ),
                child: Row(children: [
                  Text(it['product_code'] as String? ?? '-', style:  TextStyle(color: t.purple, fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(it['item_description'] as String? ?? '-', style:  TextStyle(color: t.textHi, fontSize: 12))),
                  Text('${_toDouble(it['quantity']).toStringAsFixed(0)} units', style:  TextStyle(color: t.textLo, fontSize: 11)),
                  const SizedBox(width: 16),
                  Text('₱${_peso.format(_toDouble(it['subtotal']))}', style:  TextStyle(color: t.textHi, fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              );
            }).toList()),
          ),
          const SizedBox(height: 12),
        ]);
      }),
      const SizedBox(height: 16),
    ]);
  }
}

class _RefundView extends StatelessWidget {
  final t = themeNotifier.theme;
  final Map<String, dynamic> data;
   _RefundView({required this.data});
  @override Widget build(BuildContext context) {
    if (data['success'] == false) {
      return _NotReadyView(message: data['message'] ?? 'Refunds table not set up yet.', sql: 'refunds + refund_items');
    }
    final rows  = _toList(data['rows']);
    final total = _toDouble(data['summary']?['total_refunded']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _SummaryCard(label: 'Refunds', value: '${rows.length}', color: t.amber, icon: Icons.assignment_return_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Total Refunded', value: '₱${_peso.format(total)}', color: t.red, icon: Icons.money_off_rounded),
      ]),
      const SizedBox(height: 20),
      _TableContainer(
        t: themeNotifier.theme,   // ADD
        headers: const ['#', 'Txn No.', 'Store', 'Reason', 'Processed By', 'Amount'],
        flexes: const [1, 2, 2, 3, 2, 2],
        aligns: const [TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.right],
        rows: rows.map((r) => [
          '#${_toInt(r['refund_id'])}',
          r['transaction_no'] as String? ?? '-',
          r['store_name'] as String? ?? '-',
          r['reason'] as String? ?? '-',
          r['processed_by'] as String? ?? '-',
          '₱${_peso.format(_toDouble(r['total_amount']))}',
        ]).toList(),
        valueAligns: const [TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.right],
        accentColor: t.amber,
      ),
      const SizedBox(height: 24),
    ]);
  }
}

class _DisposalView extends StatelessWidget {
  final t = themeNotifier.theme;
  final Map<String, dynamic> data;
   _DisposalView({required this.data});
  @override Widget build(BuildContext context) {
    if (data['success'] == false) {
      return _NotReadyView(message: data['message'] ?? 'Disposals table not set up yet.', sql: 'disposals + disposal_items');
    }
    final rows  = _toList(data['rows']);
    final total = _toDouble(data['summary']?['total_loss']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _SummaryCard(label: 'Disposals', value: '${rows.length}', color: t.orange, icon: Icons.delete_sweep_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Total Loss', value: '₱${_peso.format(total)}', color: t.red, icon: Icons.trending_down_rounded),
      ]),
      const SizedBox(height: 20),
      _TableContainer(
        t: themeNotifier.theme,   // ADD
        headers: const ['Date', 'Warehouse', 'Reason', 'Disposed By', 'Items', 'Total Loss'],
        flexes: const [2, 2, 3, 2, 1, 2],
        aligns: const [TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.center, TextAlign.right],
        rows: rows.map((r) => [
          _formatDateStr(r['disposal_date'] as String?),
          r['warehouse_name'] as String? ?? '-',
          r['reason'] as String? ?? '-',
          r['disposed_by'] as String? ?? '-',
          '${_toInt(r['item_count'])}',
          '₱${_peso.format(_toDouble(r['total_loss']))}',
        ]).toList(),
        valueAligns: const [TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.left, TextAlign.center, TextAlign.right],
        accentColor: t.orange,
      ),
      const SizedBox(height: 24),
    ]);
  }
}

class _LowStockView extends StatelessWidget {
  final t = themeNotifier.theme;
  final Map<String, dynamic> data;
  final int threshold;
   _LowStockView({required this.data, required this.threshold});
  @override Widget build(BuildContext context) {
    final all    = _toList(data['all']);
    final counts = Map<String, dynamic>.from(data['counts'] as Map? ?? {});
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _SummaryCard(label: 'Warehouse', value: '${_toInt(counts['warehouse'])} items', color: t.blue, icon: Icons.warehouse_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Store', value: '${_toInt(counts['store'])} items', color: t.green, icon: Icons.store_rounded),
        const SizedBox(width: 10),
        _SummaryCard(label: 'Total Alerts', value: '${_toInt(counts['total'])}', color: t.red, icon: Icons.warning_amber_rounded),
      ]),
      const SizedBox(height: 20),
      Text('Items at or below $threshold units', style: TextStyle(color: t.red.withOpacity(0.8), fontSize: 13)),
      const SizedBox(height: 10),
      ...all.asMap().entries.map((entry) {
        final r = entry.value;
        final qty = _toInt(r['quantity']);
        final pct = (qty / threshold).clamp(0.0, 1.0);
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.surface, borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.red.withOpacity(qty == 0 ? 0.5 : 0.2)),
          ),
          child: Row(children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(color: t.red.withOpacity(0.1), borderRadius: BorderRadius.circular(10), border: Border.all(color: t.red.withOpacity(0.3))),
              child: Center(child: Text('$qty', style: TextStyle(color: qty == 0 ? t.red : t.amber, fontSize: 16, fontWeight: FontWeight.w800))),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(r['product_code'] as String? ?? '-', style:  TextStyle(color: t.blue, fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                _StatusBadge(r['source'] as String? ?? '', color: r['source'] == 'Warehouse' ? t.blue : t.green),
              ]),
              const SizedBox(height: 2),
              Text(r['item_description'] as String? ?? '-', style:  TextStyle(color: t.textHi, fontSize: 13)),
              const SizedBox(height: 2),
              Text(r['location_name'] as String? ?? '-', style:  TextStyle(color: t.textLo, fontSize: 11)),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: pct, minHeight: 4,
                  backgroundColor: t.red.withOpacity(0.15),
                  valueColor: AlwaysStoppedAnimation<Color>(qty == 0 ? t.red : t.amber),

                ),
              ),
            ])),
            const SizedBox(width: 14),
            Text('₱${_peso.format(_toDouble(r['unit_price']))}', style:  TextStyle(color: t.textLo, fontSize: 12)),
          ]),
        );
      }),
      const SizedBox(height: 24),
    ]);
  }
}

// ── "Table Not Ready" placeholder ─────────────────────────────────────────────
class _NotReadyView extends StatelessWidget {
  final t = themeNotifier.theme;
  final String message, sql;
   _NotReadyView({required this.message, required this.sql});
  @override Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(32),
    decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: t.amber.withOpacity(0.3))),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.construction_rounded, color: t.amber, size: 22),
        const SizedBox(width: 10),
         Text('Tables Not Yet Created', style: TextStyle(color: t.amber, fontSize: 16, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 12),
      Text(message, style:  TextStyle(color: t.textLo, fontSize: 13)),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(8)),
        child: Text('Run the SQL at the bottom of reports.php\nto create the $sql tables in your database.', style:  TextStyle(color: t.textHi, fontSize: 12, fontFamily: 'monospace')),
      ),
    ]),
  );
}

// =============================================================================
// REUSABLE SMALL WIDGETS
// =============================================================================

class _SidebarItem extends StatelessWidget {
  final ReportType type;
  final bool selected, compact;
  final VoidCallback onTap;
  const _SidebarItem({required this.type, required this.selected, required this.compact, required this.onTap});

  @override Widget build(BuildContext context) {
    final t = themeNotifier.theme;

    final c = type.color;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? c.withOpacity(0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: selected ? Border.all(color: c.withOpacity(0.35)) : null,
        ),
        child: compact
            ? Center(child: Icon(type.icon, color: selected ? c : t.textLo, size: 20))
            : Row(children: [
          Icon(type.icon, color: selected ? c : t.textLo, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(type.label, style: TextStyle(color: selected ? c : t.textLo, fontSize: 12, fontWeight: selected ? FontWeight.w700 : FontWeight.normal), overflow: TextOverflow.ellipsis)),
        ]),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String label, value;
  final Color color;
  final IconData icon;
  const _SummaryCard({required this.label, required this.value, required this.color, required this.icon});
  @override Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withOpacity(0.25))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: color, size: 16),
      const SizedBox(width: 10),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: color.withOpacity(0.75), fontSize: 10)),
        Text(value, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w700)),
      ]),
    ]),
  );
}

class _StatusBadge extends StatelessWidget {
  final String status;
  final Color color;
  const _StatusBadge(this.status, {this.color = AppColors.blue});
  @override Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(6), border: Border.all(color: color.withOpacity(0.4))),
    child: Text(status.toUpperCase(), style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w700)),
  );
}

class _TableContainer extends StatelessWidget {
  final AppTheme t;                          // ADD
  final List<String>  headers;
  final List<int>     flexes;
  final List<TextAlign> aligns, valueAligns;
  final List<List<String>> rows;
  final int? accentColumn;
  final Color accentColor;

  const _TableContainer({                    // CONSTRUCTOR goes here, NOT inside build
    required this.t,
    required this.headers, required this.flexes,
    required this.aligns,  required this.valueAligns,
    required this.rows,    this.accentColumn = 0,
    this.accentColor = AppColors.blue,
  });

  @override Widget build(BuildContext context) {
    if (rows.isEmpty) return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: t.border)),
      child: Center(child: Text('No data found for the selected filters.', style: TextStyle(color: t.textLo, fontSize: 13))),
    );
    return Container(
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: t.border)),
      child: Column(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(color: t.blue.withOpacity(0.12), borderRadius: const BorderRadius.vertical(top: Radius.circular(12))),
          child: Row(children: List.generate(headers.length, (i) => Expanded(flex: flexes[i], child: Text(headers[i], textAlign: aligns[i], style: TextStyle(color: t.textHi, fontSize: 11, fontWeight: FontWeight.w700))))),
        ),
        ...rows.asMap().entries.map((entry) {
          final i = entry.key; final row = entry.value;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: i.isOdd ? Colors.white.withOpacity(0.02) : Colors.transparent,
              border: i < rows.length - 1 ? Border(bottom: BorderSide(color: t.border)) : null,
            ),
            child: Row(children: List.generate(row.length, (j) => Expanded(
              flex: flexes[j],
              child: Text(row[j], textAlign: valueAligns[j],
                  style: TextStyle(
                    color: j == accentColumn ? accentColor : t.textHi,
                    fontSize: 12,
                    fontWeight: j == accentColumn ? FontWeight.w600 : FontWeight.normal,
                  )),
            ))),
          );
        }),
      ]),
    );
  }
}

class _FilterDropdown<T> extends StatelessWidget {
  final T value; final List<T> items;
  final String Function(T) labelOf; final void Function(T?) onChanged;
  final AppTheme t;
  const _FilterDropdown({required this.t, required this.value, required this.items, required this.labelOf, required this.onChanged});
  @override Widget build(BuildContext context) => Container(
    height: 42, padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: t.border)),
    child: DropdownButtonHideUnderline(child: DropdownButton<T>(
      value: value, dropdownColor: t.surface,
      style: TextStyle(color: t.textHi, fontSize: 12),
      icon: Icon(Icons.expand_more_rounded, color: t.textLo, size: 18),
      items: items.map((it) => DropdownMenuItem<T>(value: it, child: Text(labelOf(it)))).toList(),
      onChanged: onChanged,
    )),
  );
}

class _DateChip extends StatelessWidget {
  final String label; final bool active;
  final VoidCallback onTap; final VoidCallback? onClear;
  final AppTheme t;
  const _DateChip({required this.t, required this.label, required this.active, required this.onTap, this.onClear});
  @override Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 42, padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: active ? t.blue.withOpacity(0.12) : t.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: active ? t.blue.withOpacity(0.4) : t.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.calendar_today_rounded, color: active ? t.blue : t.textLo, size: 15),
        const SizedBox(width: 8),
        Text(label, style: TextStyle(color: active ? t.blue : t.textLo, fontSize: 12)),
        if (onClear != null) ...[
          const SizedBox(width: 6),
          GestureDetector(onTap: onClear, child: Icon(Icons.close_rounded, color: t.textLo, size: 14)),
        ],
      ]),
    ),
  );
}

class _ThresholdChip extends StatelessWidget {
  final AppTheme t;              // ADD
  final int value;
  final void Function(int) onChanged;
  const _ThresholdChip({required this.t, required this.value, required this.onChanged});  // ADD t, make const

  @override Widget build(BuildContext context) => Container(
    height: 42, padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(color: t.red.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: t.red.withOpacity(0.3))),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.warning_amber_rounded, color: t.red, size: 15),
      const SizedBox(width: 8),
      Text('Threshold:', style: TextStyle(color: t.textLo, fontSize: 12)),
      const SizedBox(width: 8),
      DropdownButtonHideUnderline(child: DropdownButton<int>(
        value: value, dropdownColor: t.surface,
        style: TextStyle(color: t.red, fontSize: 12, fontWeight: FontWeight.w700),
        icon: Icon(Icons.expand_more_rounded, color: t.textLo, size: 16),
        items: [5, 10, 15, 20, 25, 50].map((v) => DropdownMenuItem(value: v, child: Text('$v'))).toList(),
        onChanged: (v) { if (v != null) onChanged(v); },
      )),
    ]),
  );
}

class _ErrorView extends StatelessWidget {
  final t = themeNotifier.theme;
  final String message; final VoidCallback onRetry;
   _ErrorView({required this.message, required this.onRetry});
  @override Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(32),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
       Icon(Icons.cloud_off_rounded, color: t.textLo, size: 48),
      const SizedBox(height: 16),
      Text(message, style:  TextStyle(color: t.textLo, fontSize: 13), textAlign: TextAlign.center),
      const SizedBox(height: 20),
      ElevatedButton.icon(
        style: ElevatedButton.styleFrom(backgroundColor: t.blue),
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded, size: 16),
        label: const Text('Retry'),
      ),
    ]),
  ));
}

String _formatDateStr(String? raw) {
  if (raw == null || raw.isEmpty) return '-';
  try { return _dateFmt.format(DateTime.parse(raw)); } catch (_) { return raw; }
}