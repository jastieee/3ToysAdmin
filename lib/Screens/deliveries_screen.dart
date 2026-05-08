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

String _cleanItemName(dynamic value) {
  var text = value?.toString() ?? '-';

  text = text
      .replaceAll('️', '')
      .replaceAll('–', '-')
      .replaceAll('—', '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // Cut marketing text after dash, even if no space:
  // "FITA Crackers 600g- Mas Pinasarap" -> "FITA Crackers 600g"
  text = text.replaceFirst(RegExp(r'\s*-\s+.*$'), '').trim();

  final cutPatterns = [
    RegExp(r'\s+!\s*.*$'),
    RegExp(r'\s+is the\s+.*$', caseSensitive: false),
    RegExp(r'\s+perfect for\s+.*$', caseSensitive: false),
    RegExp(r'\s+great for\s+.*$', caseSensitive: false),
    RegExp(r'\s+ideal for\s+.*$', caseSensitive: false),
    RegExp(r'\s+by\s+.*$', caseSensitive: false),
  ];

  for (final pattern in cutPatterns) {
    text = text.replaceFirst(pattern, '').trim();
  }

  return text;
}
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

      if (all.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No data to export.'), backgroundColor: _red),
        );
        return;
      }

      final excelFile = excel.Excel.createExcel();
      excelFile.rename('Sheet1', 'Deliveries');
      final sheet = excelFile['Deliveries'];

      // ── Column widths ──────────────────────────────────────────────
      sheet.setColumnWidth(0, 20); // PO Number
      sheet.setColumnWidth(1, 28); // Warehouse
      sheet.setColumnWidth(2, 22); // Received By
      sheet.setColumnWidth(3, 26); // Delivery Date
      sheet.setColumnWidth(4, 14); // No. of Items
      sheet.setColumnWidth(5, 14); // Status
      sheet.setColumnWidth(6, 22); // Total Amount

      // ── Styles ────────────────────────────────────────────────────
      final titleStyle = excel.CellStyle(
        bold: true,
        fontSize: 16,
        fontColorHex: excel.ExcelColor.fromHexString('#1F3864'),
        horizontalAlign: excel.HorizontalAlign.Center,
        verticalAlign: excel.VerticalAlign.Center,
      );

      final subtitleStyle = excel.CellStyle(
        fontSize: 11,
        fontColorHex: excel.ExcelColor.fromHexString('#44546A'),
        horizontalAlign: excel.HorizontalAlign.Center,
        verticalAlign: excel.VerticalAlign.Center,
      );

      final metaStyle = excel.CellStyle(
        fontSize: 9,
        fontColorHex: excel.ExcelColor.fromHexString('#808080'),
        horizontalAlign: excel.HorizontalAlign.Center,
        verticalAlign: excel.VerticalAlign.Center,
      );

      final headerStyle = excel.CellStyle(
        bold: true,
        fontSize: 11,
        fontColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        backgroundColorHex: excel.ExcelColor.fromHexString('#1F3864'),
        horizontalAlign: excel.HorizontalAlign.Center,
        verticalAlign: excel.VerticalAlign.Center,
        textWrapping: excel.TextWrapping.WrapText,
        leftBorder: excel.Border(
          borderStyle: excel.BorderStyle.Thin,
          borderColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        ),
        rightBorder: excel.Border(
          borderStyle: excel.BorderStyle.Thin,
          borderColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        ),
      );

      final rowStyleNormal = excel.CellStyle(
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        horizontalAlign: excel.HorizontalAlign.Left,
        verticalAlign: excel.VerticalAlign.Center,
        bottomBorder: excel.Border(
          borderStyle: excel.BorderStyle.Hair,
          borderColorHex: excel.ExcelColor.fromHexString('#B8CCE4'),
        ),
      );

      final rowStyleAlt = excel.CellStyle(
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#DCE6F1'),
        horizontalAlign: excel.HorizontalAlign.Left,
        verticalAlign: excel.VerticalAlign.Center,
        bottomBorder: excel.Border(
          borderStyle: excel.BorderStyle.Hair,
          borderColorHex: excel.ExcelColor.fromHexString('#B8CCE4'),
        ),
      );

      final numStyleNormal = excel.CellStyle(
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        horizontalAlign: excel.HorizontalAlign.Right,
        verticalAlign: excel.VerticalAlign.Center,
        bottomBorder: excel.Border(
          borderStyle: excel.BorderStyle.Hair,
          borderColorHex: excel.ExcelColor.fromHexString('#B8CCE4'),
        ),
      );

      final numStyleAlt = excel.CellStyle(
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#DCE6F1'),
        horizontalAlign: excel.HorizontalAlign.Right,
        verticalAlign: excel.VerticalAlign.Center,
        bottomBorder: excel.Border(
          borderStyle: excel.BorderStyle.Hair,
          borderColorHex: excel.ExcelColor.fromHexString('#B8CCE4'),
        ),
      );

      final centerStyleNormal = excel.CellStyle(
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        horizontalAlign: excel.HorizontalAlign.Center,
        verticalAlign: excel.VerticalAlign.Center,
        bottomBorder: excel.Border(
          borderStyle: excel.BorderStyle.Hair,
          borderColorHex: excel.ExcelColor.fromHexString('#B8CCE4'),
        ),
      );

      final centerStyleAlt = excel.CellStyle(
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#DCE6F1'),
        horizontalAlign: excel.HorizontalAlign.Center,
        verticalAlign: excel.VerticalAlign.Center,
        bottomBorder: excel.Border(
          borderStyle: excel.BorderStyle.Hair,
          borderColorHex: excel.ExcelColor.fromHexString('#B8CCE4'),
        ),
      );

      final totalLabelStyle = excel.CellStyle(
        bold: true,
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#1F3864'),
        fontColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        horizontalAlign: excel.HorizontalAlign.Left,
        verticalAlign: excel.VerticalAlign.Center,
      );

      final totalValueStyle = excel.CellStyle(
        bold: true,
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#1F3864'),
        fontColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        horizontalAlign: excel.HorizontalAlign.Right,
        verticalAlign: excel.VerticalAlign.Center,
      );

      final totalCenterStyle = excel.CellStyle(
        bold: true,
        fontSize: 10,
        backgroundColorHex: excel.ExcelColor.fromHexString('#1F3864'),
        fontColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
        horizontalAlign: excel.HorizontalAlign.Center,
        verticalAlign: excel.VerticalAlign.Center,
      );

      // ── Title block ───────────────────────────────────────────────

      // Row 0 — Company name (merge A1:G1)
      sheet.merge(
        excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        excel.CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: 0),
      );
      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
        ..value = excel.TextCellValue("THREE E'S TOYS")
        ..cellStyle = titleStyle;
      sheet.setRowHeight(0, 30);

      // Row 1 — Report subtitle (merge A2:G2)
      sheet.merge(
        excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
        excel.CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: 1),
      );
      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1))
        ..value = excel.TextCellValue('Incoming Deliveries Report')
        ..cellStyle = subtitleStyle;
      sheet.setRowHeight(1, 22);

      // Row 2 — Generated on (merge A3:G3)
      sheet.merge(
        excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2),
        excel.CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: 2),
      );
      final genOn = DateFormat('MMMM d, yyyy  hh:mm a').format(DateTime.now());
      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2))
        ..value = excel.TextCellValue('Generated on: $genOn')
        ..cellStyle = metaStyle;
      sheet.setRowHeight(2, 18);

      // Row 3 — blank spacer
      sheet.setRowHeight(3, 10);

      // ── Header row (row 4) ────────────────────────────────────────
      const headers = [
        'Purchase Order No.',
        'Warehouse / Location',
        'Received By',
        'Delivery Date & Time',
        'No. of Items',
        'Status',
        'Total Amount (PHP)',
      ];

      for (int i = 0; i < headers.length; i++) {
        sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 4))
          ..value = excel.TextCellValue(headers[i])
          ..cellStyle = headerStyle;
      }
      sheet.setRowHeight(4, 36);

      // ── Data rows (starting row 5) ────────────────────────────────
      double grandTotal = 0;

      for (int idx = 0; idx < all.length; idx++) {
        final d = all[idx];
        final isAlt = idx.isOdd;
        final rowIdx = idx + 5;
        final rs = isAlt ? rowStyleAlt : rowStyleNormal;
        final ns = isAlt ? numStyleAlt : numStyleNormal;
        final cs = isAlt ? centerStyleAlt : centerStyleNormal;

        final dateStr = d['delivery_date']?.toString() ?? '';
        String formattedDate = dateStr;
        try {
          formattedDate = _dtFmt.format(DateTime.parse(dateStr));
        } catch (_) {}

        final amount = _toDouble(d['total_amount']);
        grandTotal += amount;

        // Text columns
        final textCols = [
          d['po_number']?.toString() ?? '',
          d['warehouse_name']?.toString() ?? '',
          d['received_by']?.toString() ?? '',
          formattedDate,
        ];

        for (int c = 0; c < textCols.length; c++) {
          sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: rowIdx))
            ..value = excel.TextCellValue(textCols[c])
            ..cellStyle = rs;
        }

        // No. of Items — centered
        sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIdx))
          ..value = excel.IntCellValue(_toInt(d['item_count']))
          ..cellStyle = cs;

        // Status — centered
        sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: rowIdx))
          ..value = excel.TextCellValue(d['status']?.toString() ?? '')
          ..cellStyle = cs;

        // Total Amount — right aligned
        sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: rowIdx))
          ..value = excel.DoubleCellValue(amount)
          ..cellStyle = ns;

        sheet.setRowHeight(rowIdx, 20);
      }

      // ── Grand total row ───────────────────────────────────────────
      final totalRowIdx = all.length + 5;

      // Merge columns 0–3 for "GRAND TOTAL" label
      sheet.merge(
        excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totalRowIdx),
        excel.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: totalRowIdx),
      );
      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totalRowIdx))
        ..value = excel.TextCellValue('GRAND TOTAL')
        ..cellStyle = totalLabelStyle;

      // No. of deliveries — centered
      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: totalRowIdx))
        ..value = excel.IntCellValue(all.length)
        ..cellStyle = totalCenterStyle;

      // Blank status cell
      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: totalRowIdx))
        ..value = excel.TextCellValue('')
        ..cellStyle = totalLabelStyle;

      // Grand total amount
      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: totalRowIdx))
        ..value = excel.DoubleCellValue(grandTotal)
        ..cellStyle = totalValueStyle;

      sheet.setRowHeight(totalRowIdx, 24);

      // ── Save ──────────────────────────────────────────────────────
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
          content: Text('Excel saved (${all.length} rows): ${file.path}'),
          backgroundColor: _green,
          action: SnackBarAction(
            label: 'Open',
            textColor: Colors.white,
            onPressed: () => OpenFile.open(file.path),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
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
    final pdf = pw.Document();
    final now = DateTime.now();

    final grandTotal =
    rows.fold<double>(0, (s, r) => s + _toDouble(r['total_amount']));

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),

        build: (ctx) {
          final widgets = <pw.Widget>[];

          // OUTER BORDER
          widgets.add(
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                  // HEADER
                // REPLACE the entire header pw.Row(...) with this:
                pw.Center(
                  child: pw.Column(
                    children: [
                      pw.Text(
                        "THREE E'S TOYS",
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                          fontSize: 24,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.black,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Incoming Deliveries Report',
                        textAlign: pw.TextAlign.center,
                        style: const pw.TextStyle(
                          fontSize: 14,
                          color: PdfColors.black,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.Align(
                  alignment: pw.Alignment.topRight,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('Generated on', style: const pw.TextStyle(fontSize: 9)),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        DateFormat('MMMM d, yyyy  hh:mm a').format(now),
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                    ],
                  ),
                ),

                  pw.SizedBox(height: 24),

                  // TABLE
                  pw.Table(
                    border: pw.TableBorder.all(
                      color: PdfColors.black,
                      width: 0.7,
                    ),
                    columnWidths: const {
                      0: pw.FlexColumnWidth(1.6),
                      1: pw.FlexColumnWidth(2.2),
                      2: pw.FlexColumnWidth(1.8),
                      3: pw.FlexColumnWidth(2.5),
                      4: pw.FlexColumnWidth(1.1),
                      5: pw.FlexColumnWidth(1.8),
                    },
                    children: [
                      pw.TableRow(
                        children: [
                          _pdfHeaderCell('Purchase\nOrder No.'),
                          _pdfHeaderCell('Warehouse /\nLocation'),
                          _pdfHeaderCell('Received\nBy'),
                          _pdfHeaderCell('Delivery\nDate & Time'),
                          _pdfHeaderCell('No. of\nItems',
                              align: pw.TextAlign.center),
                          _pdfHeaderCell('Total\nAmount (PHP)',
                              align: pw.TextAlign.right),
                        ],
                      ),

                      ...rows.map((d) {
                        final dateStr = d['delivery_date']?.toString() ?? '';
                        String formattedDate = dateStr;

                        try {
                          formattedDate =
                              _dtFmt.format(DateTime.parse(dateStr));
                        } catch (_) {}

                        return pw.TableRow(
                          children: [
                            _pdfBodyCell(d['po_number']?.toString() ?? '-'),
                            _pdfBodyCell(d['warehouse_name']?.toString() ?? '-'),
                            _pdfBodyCell(d['received_by']?.toString() ?? '-'),
                            _pdfBodyCell(formattedDate),
                            _pdfBodyCell(
                              '${_toInt(d['item_count'])}',
                              align: pw.TextAlign.center,
                            ),
                            _pdfBodyCell(
                              'PHP ${_peso.format(_toDouble(d['total_amount']))}',
                              align: pw.TextAlign.right,
                            ),
                          ],
                        );
                      }),

                    ],  // ← closes pw.Table's children
                  ),    // ← closes pw.Table

                      pw.Container(
                        decoration: pw.BoxDecoration(
                          border: pw.Border(
                            left: const pw.BorderSide(color: PdfColors.black, width: 0.7),
                            right: const pw.BorderSide(color: PdfColors.black, width: 0.7),
                            bottom: const pw.BorderSide(color: PdfColors.black, width: 0.7),
                          ),
                        ),
                        child: pw.Row(
                          children: [
                            // Merged cell spanning columns 0-3
                            pw.Expanded(
                              flex: 1 + 2 + 2 + 3, // sum of flex values: 1.6+2.2+1.8+2.5 → use int approximation
                              child: pw.Container(
                                padding: const pw.EdgeInsets.all(8),
                                child: pw.Text(
                                  'GRAND TOTAL',
                                  style: pw.TextStyle(
                                    fontSize: 9,
                                    fontWeight: pw.FontWeight.bold,
                                    color: PdfColors.black,
                                  ),
                                ),
                              ),
                            ),
                            // Right border before "No. of Items"
                            pw.Container(width: 0.7, color: PdfColors.black),
                            // No. of Items cell
                            pw.Expanded(
                              flex: 1, // matches column 4 flex 1.1
                              child: pw.Container(
                                padding: const pw.EdgeInsets.all(8),
                                child: pw.Text(
                                  '${rows.length}',
                                  textAlign: pw.TextAlign.center,
                                  style: pw.TextStyle(
                                    fontSize: 9,
                                    fontWeight: pw.FontWeight.bold,
                                    color: PdfColors.black,
                                  ),
                                ),
                              ),
                            ),
                            // Right border before "Total Amount"
                            pw.Container(width: 0.7, color: PdfColors.black),
                            // Total Amount cell
                            pw.Expanded(
                              flex: 2, // matches column 5 flex 1.8
                              child: pw.Container(
                                padding: const pw.EdgeInsets.all(8),
                                child: pw.Text(
                                  'PHP ${_peso.format(grandTotal)}',
                                  textAlign: pw.TextAlign.right,
                                  style: pw.TextStyle(
                                    fontSize: 9,
                                    fontWeight: pw.FontWeight.bold,
                                    color: PdfColors.black,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          );

          return widgets;
        },
      ),
    );

    final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
    final reportsDir = Directory('$userProfile/Documents/PO Reports');

    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }

    String fileName;
    if (rows.length == 1) {
      final po = (rows.first['po_number'] as String? ?? 'PO')
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      fileName = '$po.pdf';
    } else {
      final stamp = DateFormat('MMMdd_yyyy').format(now);
      fileName = 'PO_Report_$stamp.pdf';
    }

    final file = File('${reportsDir.path}/$fileName');
    await file.writeAsBytes(await pdf.save());

    return file.path;
  }
  pw.Widget _pdfBodyCell(
      String text, {
        pw.TextAlign align = pw.TextAlign.left,
        bool bold = false,
      }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 9,
          color: PdfColors.black,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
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

// Fix 1: _pdfHeaderCell needs a Container with black background and padding
  pw.Widget _pdfHeaderCell(String text, {pw.TextAlign align = pw.TextAlign.left}) =>
      pw.Container(
        color: PdfColors.black,
        padding: const pw.EdgeInsets.all(8),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(
            color: PdfColors.white,
            fontSize: 8,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      );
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
                      'Export EXCEL',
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
          content: Text('PDF failed: $e'),
          backgroundColor: _red,
        ));
      }
    }
  }

  Future<void> _exportDetailXlsx() async {
    try {
      final path = await _buildDetailXlsx();
      if (mounted) widget.onPdfSaved(path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Excel failed: $e'),
          backgroundColor: _red,
        ));
      }
    }
  }

  Future<String> _buildDetailPdf() async {
    final pdf = pw.Document();
    final now = DateTime.now();

    final poNum = _detail['po_number'] as String? ?? '-';
    final wh = _detail['warehouse_name'] as String? ?? '-';
    final recvBy = _detail['received_by'] as String? ?? '-';
    final status = (_detail['status'] as String? ?? '').toUpperCase();
    final dateRaw = _detail['delivery_date'] as String? ?? '';

    String dateLabel = dateRaw;
    try {
      dateLabel = _dtFmt.format(DateTime.parse(dateRaw));
    } catch (_) {}

    final total = _items.fold<double>(
      0,
          (s, it) => s + _toDouble(it['subtotal']),
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => [
          pw.Center(
            child: pw.Column(
              children: [
                pw.Text(
                  "THREE E'S TOYS",
                  style: pw.TextStyle(
                    fontSize: 24,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.black,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Delivery Receipt',
                  style: const pw.TextStyle(
                    fontSize: 14,
                    color: PdfColors.black,
                  ),
                ),
              ],
            ),
          ),

          pw.Align(
            alignment: pw.Alignment.topRight,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text('Generated on', style: const pw.TextStyle(fontSize: 9)),
                pw.SizedBox(height: 3),
                pw.Text(
                  DateFormat('MMMM d, yyyy  hh:mm a').format(now),
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ],
            ),
          ),

          pw.SizedBox(height: 20),

          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.4),
              1: pw.FlexColumnWidth(3),
              2: pw.FlexColumnWidth(1.4),
              3: pw.FlexColumnWidth(3),
            },
            children: [
              pw.TableRow(children: [
                _detailLabelCell('PO Number'),
                _detailValueCell(poNum),
                _detailLabelCell('Status'),
                _detailValueCell(status),
              ]),
              pw.TableRow(children: [
                _detailLabelCell('Warehouse'),
                _detailValueCell(wh),
                _detailLabelCell('Received By'),
                _detailValueCell(recvBy),
              ]),
              pw.TableRow(children: [
                _detailLabelCell('Delivery Date'),
                _detailValueCell(dateLabel),
                _detailLabelCell('Total Items'),
                _detailValueCell('${_items.length}'),
              ]),
            ],
          ),


          pw.SizedBox(height: 18),

          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
            columnWidths: const {
              0: pw.FlexColumnWidth(0.7),
              1: pw.FlexColumnWidth(1.8),
              2: pw.FlexColumnWidth(4.2),
              3: pw.FlexColumnWidth(1),
              4: pw.FlexColumnWidth(1.5),
              5: pw.FlexColumnWidth(1.6),
            },
            children: [
              pw.TableRow(children: [
                _pdfHeaderCell('#', align: pw.TextAlign.center),
                _pdfHeaderCell('Product Code'),
                _pdfHeaderCell('Item Description'),
                _pdfHeaderCell('Qty', align: pw.TextAlign.right),
                _pdfHeaderCell('Unit Price', align: pw.TextAlign.right),
                _pdfHeaderCell('Subtotal', align: pw.TextAlign.right),
              ]),
              ..._items.asMap().entries.map((entry) {
                final i = entry.key;
                final it = entry.value;

                return pw.TableRow(children: [
                  _pdfBodyCell('${i + 1}', align: pw.TextAlign.center),
                  _pdfBodyCell(it['product_code']?.toString() ?? '-'),
                  _pdfBodyCell(_cleanItemName(it['item_description'])),
                  _pdfBodyCell(
                    '${_toInt(it['quantity'])}',
                    align: pw.TextAlign.right,
                  ),
                  _pdfBodyCell(
                    'PHP ${_peso.format(_toDouble(it['unit_price']))}',
                    align: pw.TextAlign.right,
                  ),
                  _pdfBodyCell(
                    'PHP ${_peso.format(_toDouble(it['subtotal']))}',
                    align: pw.TextAlign.right,
                  ),
                ]);
              }),
            ],
          ),


          pw.Container(
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                left: pw.BorderSide(color: PdfColors.black, width: 0.7),
                right: pw.BorderSide(color: PdfColors.black, width: 0.7),
                bottom: pw.BorderSide(color: PdfColors.black, width: 0.7),
              ),
            ),
            child: pw.Row(
              children: [
                pw.Expanded(
                  flex: 10,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(8),
                    child: pw.Text(
                      'TOTAL AMOUNT',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                pw.Container(width: 0.7, height: 30, color: PdfColors.black),
                pw.Expanded(
                  flex: 2,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(8),
                    child: pw.Text(
                      'PHP ${_peso.format(total)}',
                      textAlign: pw.TextAlign.right,
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );


    final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
    final reportsDir = Directory('$userProfile/Documents/PO Reports');
    if (!await reportsDir.exists()) await reportsDir.create(recursive: true);

    final safePo = poNum.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final file = File('${reportsDir.path}/$safePo.pdf');

    await file.writeAsBytes(await pdf.save());
    return file.path;


  }

  Future<String> _buildDetailXlsx() async {
    final excelFile = excel.Excel.createExcel();
    excelFile.rename('Sheet1', 'Delivery Receipt');
    final sheet = excelFile['Delivery Receipt'];

    final now = DateTime.now();

    final poNum = _detail['po_number'] as String? ?? '-';
    final wh = _detail['warehouse_name'] as String? ?? '-';
    final recvBy = _detail['received_by'] as String? ?? '-';
    final status = (_detail['status'] as String? ?? '').toUpperCase();
    final dateRaw = _detail['delivery_date'] as String? ?? '';

    String dateLabel = dateRaw;
    try {
      dateLabel = _dtFmt.format(DateTime.parse(dateRaw));
    } catch (_) {}

    final total = _items.fold<double>(
      0,
          (s, it) => s + _toDouble(it['subtotal']),
    );

    sheet.setColumnWidth(0, 8);
    sheet.setColumnWidth(1, 22);
    sheet.setColumnWidth(2, 42);
    sheet.setColumnWidth(3, 12);
    sheet.setColumnWidth(4, 18);
    sheet.setColumnWidth(5, 20);

    final titleStyle = excel.CellStyle(
      bold: true,
      fontSize: 16,
      fontColorHex: excel.ExcelColor.fromHexString('#1F3864'),
      horizontalAlign: excel.HorizontalAlign.Center,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final subtitleStyle = excel.CellStyle(
      fontSize: 11,
      fontColorHex: excel.ExcelColor.fromHexString('#44546A'),
      horizontalAlign: excel.HorizontalAlign.Center,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final metaStyle = excel.CellStyle(
      fontSize: 9,
      fontColorHex: excel.ExcelColor.fromHexString('#808080'),
      horizontalAlign: excel.HorizontalAlign.Center,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final headerStyle = excel.CellStyle(
      bold: true,
      fontSize: 10,
      fontColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
      backgroundColorHex: excel.ExcelColor.fromHexString('#1F3864'),
      horizontalAlign: excel.HorizontalAlign.Center,
      verticalAlign: excel.VerticalAlign.Center,
      textWrapping: excel.TextWrapping.WrapText,
    );

    final rowStyle = excel.CellStyle(
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
      horizontalAlign: excel.HorizontalAlign.Left,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final rowAltStyle = excel.CellStyle(
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#DCE6F1'),
      horizontalAlign: excel.HorizontalAlign.Left,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final centerStyle = excel.CellStyle(
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
      horizontalAlign: excel.HorizontalAlign.Center,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final centerAltStyle = excel.CellStyle(
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#DCE6F1'),
      horizontalAlign: excel.HorizontalAlign.Center,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final rightStyle = excel.CellStyle(
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
      horizontalAlign: excel.HorizontalAlign.Right,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final rightAltStyle = excel.CellStyle(
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#DCE6F1'),
      horizontalAlign: excel.HorizontalAlign.Right,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final totalLabelStyle = excel.CellStyle(
      bold: true,
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#1F3864'),
      fontColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
      horizontalAlign: excel.HorizontalAlign.Left,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final totalCenterStyle = excel.CellStyle(
      bold: true,
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#1F3864'),
      fontColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
      horizontalAlign: excel.HorizontalAlign.Center,
      verticalAlign: excel.VerticalAlign.Center,
    );

    final totalValueStyle = excel.CellStyle(
      bold: true,
      fontSize: 10,
      backgroundColorHex: excel.ExcelColor.fromHexString('#1F3864'),
      fontColorHex: excel.ExcelColor.fromHexString('#FFFFFF'),
      horizontalAlign: excel.HorizontalAlign.Right,
      verticalAlign: excel.VerticalAlign.Center,
    );

    sheet.merge(
      excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      excel.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: 0),
    );
    sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
      ..value = excel.TextCellValue("THREE E'S TOYS")
      ..cellStyle = titleStyle;
    sheet.setRowHeight(0, 28);

    sheet.merge(
      excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
      excel.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: 1),
    );
    sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1))
      ..value = excel.TextCellValue('Incoming Deliveries Report')
      ..cellStyle = subtitleStyle;
    sheet.setRowHeight(1, 20);

    sheet.merge(
      excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2),
      excel.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: 2),
    );
    sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 2))
      ..value = excel.TextCellValue(
        'Generated on: ${DateFormat('MMMM d, yyyy  hh:mm a').format(now)}',
      )
      ..cellStyle = metaStyle;
    sheet.setRowHeight(2, 18);

    sheet.setRowHeight(3, 8);

    const headers = [
      '#',
      'Product Code',
      'Item Description',
      'Qty',
      'Unit Price',
      'Subtotal (PHP)',
    ];

    for (int i = 0; i < headers.length; i++) {
      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 4))
        ..value = excel.TextCellValue(headers[i])
        ..cellStyle = headerStyle;
    }
    sheet.setRowHeight(4, 34);

    for (int i = 0; i < _items.length; i++) {
      final it = _items[i];
      final row = i + 5;
      final isAlt = i.isOdd;

      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
        ..value = excel.IntCellValue(i + 1)
        ..cellStyle = isAlt ? centerAltStyle : centerStyle;

      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
        ..value = excel.TextCellValue(it['product_code']?.toString() ?? '-')
        ..cellStyle = isAlt ? rowAltStyle : rowStyle;

      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: row))
        ..value = excel.TextCellValue(_cleanItemName(it['item_description']))
        ..cellStyle = isAlt ? rowAltStyle : rowStyle;

      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: row))
        ..value = excel.DoubleCellValue(_toDouble(it['quantity']))
        ..cellStyle = isAlt ? centerAltStyle : centerStyle;

      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: row))
        ..value = excel.DoubleCellValue(_toDouble(it['unit_price']))
        ..cellStyle = isAlt ? rightAltStyle : rightStyle;

      sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: row))
        ..value = excel.DoubleCellValue(_toDouble(it['subtotal']))
        ..cellStyle = isAlt ? rightAltStyle : rightStyle;

      sheet.setRowHeight(row, 20);
    }

    final totalRow = _items.length + 5;

    sheet.merge(
      excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totalRow),
      excel.CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: totalRow),
    );

    sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: totalRow))
      ..value = excel.TextCellValue('TOTAL AMOUNT')
      ..cellStyle = totalLabelStyle;

    sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: totalRow))
      ..value = excel.IntCellValue(_items.length)
      ..cellStyle = totalCenterStyle;

    sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: totalRow))
      ..value = excel.TextCellValue('')
      ..cellStyle = totalLabelStyle;

    sheet.cell(excel.CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: totalRow))
      ..value = excel.DoubleCellValue(total)
      ..cellStyle = totalValueStyle;

    sheet.setRowHeight(totalRow, 24);

    final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
    final reportsDir = Directory('$userProfile/Documents/PO Reports');
    if (!await reportsDir.exists()) await reportsDir.create(recursive: true);

    final safePo = poNum.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final file = File('${reportsDir.path}/$safePo.xlsx');

    final bytes = excelFile.save();
    if (bytes == null) throw Exception('Failed to generate Excel.');

    await file.writeAsBytes(bytes);
    return file.path;
  }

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
            Row(
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _blue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  onPressed: _loading ? null : _exportDetailPdf,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                  label: const Text('Save PDF', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  onPressed: _loading ? null : _exportDetailXlsx,
                  icon: const Icon(Icons.table_chart_rounded, size: 15),
                  label: const Text('Save Excel', style: TextStyle(fontSize: 12)),
                ),
              ],
            )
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
                    Text(_cleanItemName(it['item_description']),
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
  pw.Widget _detailLabelCell(String text) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(7),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.black,
        ),
      ),
    );
  }

  pw.Widget _detailValueCell(String text) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(7),
      child: pw.Text(
        text,
        style: const pw.TextStyle(
          fontSize: 8,
          color: PdfColors.black,
        ),
      ),
    );
  }

  pw.Widget _pdfBodyCell(
      String text, {
        pw.TextAlign align = pw.TextAlign.left,
        bool bold = false,
      }) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(8),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 9,
          color: PdfColors.black,
          fontWeight: bold
              ? pw.FontWeight.bold
              : pw.FontWeight.normal,
        ),
      ),
    );
  }

  pw.Widget _pdfHeaderCell(
      String text, {
        pw.TextAlign align = pw.TextAlign.left,
      }) {
    return pw.Container(
      color: PdfColors.black,
      padding: const pw.EdgeInsets.all(8),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          color: PdfColors.white,
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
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