import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:excel/excel.dart' as excel;

import '../db/env.dart';
import '../Utils/app_theme.dart';

final _peso = NumberFormat('#,##0.00', 'en_PH');
final _dateFmt = DateFormat('MMM dd, yyyy');
final _fileFmt = DateFormat('MMMdd_yyyy');

int _page = 1;
int _limit = 10;
final List<int> _limitOptions = [10, 20, 50, 100];

double _toDouble(dynamic v) {
  if (v == null) return 0.0;
  if (v is double) return v;
  if (v is int) return v.toDouble();
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}

int _toInt(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is double) return v.toInt();
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

List<Map<String, dynamic>> _toList(dynamic v) =>
    (v as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ??
        [];

bool get _isWindows {
  try {
    return !kIsWeb && Platform.isWindows;
  } catch (_) {
    return false;
  }
}

enum ReportType {
  dailySales,
  salesPerClerk,
  transfer,
  refund,
  disposal,
  lowStock,
}

extension ReportTypeExt on ReportType {
  String get label => switch (this) {
    ReportType.dailySales => 'Daily Sales Report',
    ReportType.salesPerClerk => 'Sales Per Clerk',
    ReportType.transfer => 'Warehouse Transfer Report',
    ReportType.refund => 'Refund Report',
    ReportType.disposal => 'Disposal Report',
    ReportType.lowStock => 'Low Stock Alert',
  };

  String get apiKey => switch (this) {
    ReportType.dailySales => 'daily_sales',
    ReportType.salesPerClerk => 'sales_per_clerk',
    ReportType.transfer => 'transfer',
    ReportType.refund => 'refund',
    ReportType.disposal => 'disposal',
    ReportType.lowStock => 'low_stock',
  };

  IconData get icon => switch (this) {
    ReportType.dailySales => Icons.bar_chart_rounded,
    ReportType.salesPerClerk => Icons.people_rounded,
    ReportType.transfer => Icons.swap_horiz_rounded,
    ReportType.refund => Icons.assignment_return_rounded,
    ReportType.disposal => Icons.delete_sweep_rounded,
    ReportType.lowStock => Icons.warning_amber_rounded,
  };

  Color get color => switch (this) {
    ReportType.dailySales => AppColors.blue,
    ReportType.salesPerClerk => AppColors.green,
    ReportType.transfer => AppColors.purple,
    ReportType.refund => AppColors.amber,
    ReportType.disposal => AppColors.orange,
    ReportType.lowStock => AppColors.red,
  };
}

Future<Map<String, dynamic>> _fetchReport(
    ReportType type, {
      String dateFrom = '',
      String dateTo = '',
      int storeId = 0,
      int warehouseId = 0,
      int threshold = 10,
      int page = 1,
      int limit = 10,
    }) async {
  final params = <String, String>{
    'report': type.apiKey,
    'page': '$page',
    'limit': '$limit',
  };

  if (dateFrom.isNotEmpty) params['date_from'] = dateFrom;
  if (dateTo.isNotEmpty) params['date_to'] = dateTo;
  if (storeId > 0) params['store_id'] = '$storeId';
  if (warehouseId > 0) params['warehouse_id'] = '$warehouseId';
  if (type == ReportType.lowStock) params['threshold'] = '$threshold';

  final uri =
  Uri.parse('${ENV.API_BASE_URL}/reports.php').replace(queryParameters: params);

  final response = await http.get(uri).timeout(const Duration(seconds: 30));
  return jsonDecode(response.body) as Map<String, dynamic>;
}

class ReportsScreen extends StatefulWidget {
  final Map<String, dynamic>? currentUser;

  const ReportsScreen({super.key, this.currentUser});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  ReportType _selected = ReportType.dailySales;
  bool _loading = false;
  String? _error;
  Map<String, dynamic> _data = {};

  DateTime? _dateFrom;
  DateTime? _dateTo;
  int? _storeId;
  int? _warehouseId;
  int _threshold = 10;

  List<Map<String, dynamic>> _stores = [];
  List<Map<String, dynamic>> _warehouses = [];

  bool _exportingPdf = false;

  @override
  void initState() {
    super.initState();

    final allowed = _allowedReports;

    if (allowed.isNotEmpty) {
      _selected = allowed.first;
      _load();
    } else {
      _loading = false;
      _error = 'You do not have permission to view reports.';
    }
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

  String _permissionForReport(ReportType type) {
    switch (type) {
      case ReportType.dailySales:
        return 'REPORT_DAILY_SALES';
      case ReportType.salesPerClerk:
        return 'REPORT_SALES_PER_CLERK';
      case ReportType.transfer:
        return 'REPORT_WAREHOUSE_TRANSFER';
      case ReportType.refund:
        return 'REPORT_REFUND';
      case ReportType.disposal:
        return 'REPORT_DISPOSAL';
      case ReportType.lowStock:
        return 'REPORT_LOW_STOCK';
    }
  }

  bool get canViewReportsModule => hasPermission('REPORT_VIEW');

  bool canViewReport(ReportType type) {
    return hasPermission(_permissionForReport(type));
  }

  List<ReportType> get _allowedReports {
    return ReportType.values.where(canViewReport).toList();
  }

  bool get canExportReports {
    return hasPermission('REPORT_EXPORT');
  }

  Future<void> _load() async {
    if (!canViewReport(_selected)) {
      setState(() {
        _loading = false;
        _error = 'You do not have permission to view this report.';
        _data = {};
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final dfStr =
      _dateFrom != null ? DateFormat('yyyy-MM-dd').format(_dateFrom!) : '';
      final dtStr =
      _dateTo != null ? DateFormat('yyyy-MM-dd').format(_dateTo!) : '';

      final result = await _fetchReport(
        _selected,
        dateFrom: dfStr,
        dateTo: dtStr,
        storeId: _storeId ?? 0,
        warehouseId: _warehouseId ?? 0,
        threshold: _threshold,
        page: _page,
        limit: _limit,
      );

      if (!mounted) return;

      setState(() {
        _loading = false;

        if (result['success'] == true) {
          _data = result;
          if (result['stores'] != null) _stores = _toList(result['stores']);
          if (result['warehouses'] != null) {
            _warehouses = _toList(result['warehouses']);
          }
        } else {
          _error = result['message'] ?? 'Unknown error';
          _data = result;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Error: $e';
      });
    }
  }

  void _selectReport(ReportType type) {
    setState(() {
      _selected = type;
      _storeId = null;
      _warehouseId = null;
      _data = {};
      _page = 1;
    });
    _load();
  }

  Future<void> _pickDate({required bool isFrom, required AppTheme t}) async {
    final initial =
    isFrom ? (_dateFrom ?? DateTime.now()) : (_dateTo ?? DateTime.now());

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      builder: (ctx, child) => Theme(
        data: themeNotifier.isDark
            ? ThemeData.dark().copyWith(
          colorScheme: ColorScheme.dark(primary: t.blue),
        )
            : ThemeData.light().copyWith(
          colorScheme: ColorScheme.light(primary: t.blue),
        ),
        child: child!,
      ),
    );

    if (picked == null) return;

    setState(() => isFrom ? _dateFrom = picked : _dateTo = picked);
    _load();
  }

  void _showPdfSnack(String path) {
    final t = themeNotifier.theme;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('PDF saved: $path'),
        backgroundColor: t.green,
        action: SnackBarAction(
          label: 'Open',
          textColor: Colors.white,
          onPressed: () => OpenFile.open(path),
        ),
      ),
    );
  }

  Future<void> _exportXlsx() async {
    try {
      final rows = _toList(
        _selected == ReportType.lowStock ? _data['all'] : _data['rows'],
      );

      final book = excel.Excel.createExcel();
      final sheet = book['Report'];

      sheet.appendRow([
        excel.TextCellValue("Three E's Toys"),
      ]);

      sheet.appendRow([
        excel.TextCellValue(_selected.label),
      ]);

      sheet.appendRow([
        excel.TextCellValue('Generated'),
        excel.TextCellValue(DateFormat('MMMM d, yyyy hh:mm a').format(DateTime.now())),
      ]);

      sheet.appendRow([]);

      switch (_selected) {
        case ReportType.dailySales:
          sheet.appendRow([
            excel.TextCellValue('Date'),
            excel.TextCellValue('Transactions'),
            excel.TextCellValue('Customers'),
            excel.TextCellValue('Gross'),
            excel.TextCellValue('Refunds'),
            excel.TextCellValue('Net Sales'),
          ]);

          for (final r in rows) {
            sheet.appendRow([
              excel.TextCellValue(r['sale_date']?.toString() ?? '-'),
              excel.IntCellValue(_toInt(r['transaction_count'])),
              excel.IntCellValue(_toInt(r['unique_customers'])),
              excel.DoubleCellValue(_toDouble(r['gross_sales'])),
              excel.DoubleCellValue(_toDouble(r['refunds'])),
              excel.DoubleCellValue(_toDouble(r['net_sales'])),
            ]);
          }
          break;

        case ReportType.salesPerClerk:
          sheet.appendRow([
            excel.TextCellValue('Clerk Name'),
            excel.TextCellValue('Transactions'),
            excel.TextCellValue('Gross'),
            excel.TextCellValue('Refunds'),
            excel.TextCellValue('Net Sales'),
          ]);

          for (final r in rows) {
            sheet.appendRow([
              excel.TextCellValue(r['full_name']?.toString() ?? '-'),
              excel.IntCellValue(_toInt(r['transaction_count'])),
              excel.DoubleCellValue(_toDouble(r['gross_sales'])),
              excel.DoubleCellValue(_toDouble(r['refunds'])),
              excel.DoubleCellValue(_toDouble(r['net_sales'])),
            ]);
          }
          break;

        case ReportType.transfer:
          sheet.appendRow([
            excel.TextCellValue('Transfer No.'),
            excel.TextCellValue('Date'),
            excel.TextCellValue('Warehouse'),
            excel.TextCellValue('Store'),
            excel.TextCellValue('By'),
            excel.TextCellValue('Value'),
          ]);

          for (final r in rows) {
            sheet.appendRow([
              excel.TextCellValue(r['transfer_no']?.toString() ?? '-'),
              excel.TextCellValue(_formatDateStr(r['transfer_date']?.toString())),
              excel.TextCellValue(r['warehouse_name']?.toString() ?? '-'),
              excel.TextCellValue(r['store_name']?.toString() ?? '-'),
              excel.TextCellValue(r['transferred_by']?.toString() ?? '-'),
              excel.DoubleCellValue(_toDouble(r['total_value'])),
            ]);
          }
          break;

        case ReportType.refund:
          sheet.appendRow([
            excel.TextCellValue('Refund ID'),
            excel.TextCellValue('Txn No.'),
            excel.TextCellValue('Type'),
            excel.TextCellValue('Store'),
            excel.TextCellValue('Original Cashier'),
            excel.TextCellValue('Processed By'),
            excel.TextCellValue('Amount'),
          ]);

          for (final r in rows) {
            sheet.appendRow([
              excel.IntCellValue(_toInt(r['refund_id'])),
              excel.TextCellValue(r['transaction_no']?.toString() ?? '-'),
              excel.TextCellValue(r['refund_type']?.toString() ?? '-'),
              excel.TextCellValue(r['store_name']?.toString() ?? '-'),
              excel.TextCellValue(r['original_cashier']?.toString() ?? '-'),
              excel.TextCellValue(r['processed_by']?.toString() ?? '-'),
              excel.DoubleCellValue(_toDouble(r['total_amount'])),
            ]);
          }
          break;

        case ReportType.disposal:
          sheet.appendRow([
            excel.TextCellValue('Date'),
            excel.TextCellValue('Warehouse'),
            excel.TextCellValue('Reason'),
            excel.TextCellValue('Disposed By'),
            excel.TextCellValue('Items'),
            excel.TextCellValue('Total Loss'),
          ]);

          for (final r in rows) {
            sheet.appendRow([
              excel.TextCellValue(_formatDateStr(r['disposal_date']?.toString())),
              excel.TextCellValue(r['warehouse_name']?.toString() ?? '-'),
              excel.TextCellValue(r['reason']?.toString() ?? '-'),
              excel.TextCellValue(r['disposed_by']?.toString() ?? '-'),
              excel.IntCellValue(_toInt(r['item_count'])),
              excel.DoubleCellValue(_toDouble(r['total_loss'])),
            ]);
          }
          break;

        case ReportType.lowStock:
          sheet.appendRow([
            excel.TextCellValue('Source'),
            excel.TextCellValue('Location'),
            excel.TextCellValue('Code'),
            excel.TextCellValue('Description'),
            excel.TextCellValue('Qty'),
            excel.TextCellValue('Unit Price'),
          ]);

          for (final r in rows) {
            sheet.appendRow([
              excel.TextCellValue(r['source']?.toString() ?? '-'),
              excel.TextCellValue(r['location_name']?.toString() ?? '-'),
              excel.TextCellValue(r['product_code']?.toString() ?? '-'),
              excel.TextCellValue(r['item_description']?.toString() ?? '-'),
              excel.IntCellValue(_toInt(r['quantity'])),
              excel.DoubleCellValue(_toDouble(r['unit_price'])),
            ]);
          }
          break;
      }

      final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
      final reportsDir = Directory('$userProfile/Documents/PO Reports');

      if (!await reportsDir.exists()) {
        await reportsDir.create(recursive: true);
      }

      final fileName = '${_selected.apiKey}_${_fileFmt.format(DateTime.now())}.xlsx';
      final file = File('${reportsDir.path}/$fileName');

      final bytes = book.save();
      if (bytes == null) throw Exception('Failed to generate XLSX file.');

      await file.writeAsBytes(bytes);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('XLSX saved: ${file.path}'),
          backgroundColor: themeNotifier.theme.green,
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
          content: Text('XLSX failed: $e'),
          backgroundColor: themeNotifier.theme.red,
        ),
      );
    }
  }

  Future<void> _exportPdf() async {
    setState(() => _exportingPdf = true);

    try {
      final path = await _buildPdf();
      _showPdfSnack(path);
    } catch (e) {
      final t = themeNotifier.theme;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('PDF failed: $e'),
          backgroundColor: t.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<String> _buildPdf() async {
    final pdf = pw.Document();
    final now = DateTime.now();

    const headerBg = PdfColors.white;
    const white = PdfColors.black;
    const dark = PdfColors.black;
    const gray = PdfColor.fromInt(0xFF555555);
    const alt = PdfColor.fromInt(0xFFF7F7F7);

    String dateLabel = 'All Dates';
    if (_dateFrom != null && _dateTo != null) {
      dateLabel = '${_dateFmt.format(_dateFrom!)} - ${_dateFmt.format(_dateTo!)}';
    } else if (_dateFrom != null) {
      dateLabel = 'From ${_dateFmt.format(_dateFrom!)}';
    } else if (_dateTo != null) {
      dateLabel = 'Up to ${_dateFmt.format(_dateTo!)}';
    }

    pw.Widget hCell(String text, {bool right = false, bool center = false}) {
      return pw.Text(
        text,
        textAlign:
        right ? pw.TextAlign.right : center ? pw.TextAlign.center : pw.TextAlign.left,
        style: pw.TextStyle(
          color: PdfColors.black,
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
        ),
      );
    }

    pw.Widget banner() {
      return pw.Container(
        padding: const pw.EdgeInsets.only(bottom: 10),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            bottom: pw.BorderSide(
              color: PdfColors.black,
              width: 1,
            ),
          ),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  "THREE E'S TOYS",
                  style: pw.TextStyle(
                    color: PdfColors.black,
                    fontSize: 16,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Text(
                  _selected.label.toUpperCase(),
                  style: pw.TextStyle(
                    color: PdfColors.black,
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'Period: $dateLabel',
                  style: const pw.TextStyle(
                    color: PdfColors.black,
                    fontSize: 9,
                  ),
                ),
                pw.Text(
                  'Generated: ${DateFormat('MMMM d, yyyy hh:mm a').format(now)}',
                  style: const pw.TextStyle(
                    color: PdfColors.black,
                    fontSize: 9,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    pw.Widget footer(pw.Context ctx) {
      return pw.Column(
        children: [
          pw.Divider(color: gray, thickness: 0.5),
          pw.SizedBox(height: 4),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                "Three E's Toys - ${_selected.label}",
                style: const pw.TextStyle(color: gray, fontSize: 8),
              ),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: const pw.TextStyle(color: gray, fontSize: 8),
              ),
            ],
          ),
        ],
      );
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 32),
        header: (_) => pw.Column(children: [banner(), pw.SizedBox(height: 12)]),
        footer: footer,
        build: (_) {
          switch (_selected) {
            case ReportType.dailySales:
              return _buildDailySalesPdf(hCell, white, dark, alt);
            case ReportType.salesPerClerk:
              return _buildClerkSalesPdf(hCell, white, dark, alt);
            case ReportType.transfer:
              return _buildTransferPdf(hCell, white, dark, alt);
            case ReportType.refund:
              return _buildRefundPdf(hCell, white, dark, alt);
            case ReportType.disposal:
              return _buildDisposalPdf(hCell, white, dark, alt);
            case ReportType.lowStock:
              return _buildLowStockPdf(hCell, white, dark, alt);
          }
        },
      ),
    );

    final userProfile = Platform.environment['USERPROFILE'] ?? 'C:/Users/Default';
    final reportsDir = Directory('$userProfile/Documents/PO Reports');

    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }

    final fileName = '${_selected.apiKey}_${_fileFmt.format(DateTime.now())}.pdf';
    final file = File('${reportsDir.path}/$fileName');

    await file.writeAsBytes(await pdf.save());
    return file.path;
  }

  List<pw.Widget> _buildDailySalesPdf(
      pw.Widget Function(String, {bool right, bool center}) hCell,
      PdfColor white,
      PdfColor dark,
      PdfColor alt,
      ) {
    final rows = _toList(_data['rows']);
    final summary = Map<String, dynamic>.from(_data['summary'] as Map? ?? {});
    final gross = _toDouble(summary['grand_gross_sales']);
    final refunds = _toDouble(summary['grand_refunds']);
    final net = _toDouble(summary['grand_net_sales']);

    final widgets = <pw.Widget>[
      _pdfSummaryRow([
        ['Gross Sales', 'PHP ${_peso.format(gross)}'],
        ['Refunds', 'PHP ${_peso.format(refunds)}'],
        ['Net Sales', 'PHP ${_peso.format(net)}'],
      ]),
      pw.SizedBox(height: 12),
      _pdfHeaderRow(
        hCell,
        ['Date', 'Transactions', 'Customers', 'Gross', 'Refunds', 'Net Sales'],
        [2, 1, 1, 2, 2, 2],
      ),
    ];

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      widgets.add(
        _pdfDataRow(
          [
            r['sale_date'] as String? ?? '-',
            '${_toInt(r['transaction_count'])}',
            '${_toInt(r['unique_customers'])}',
            'PHP ${_peso.format(_toDouble(r['gross_sales']))}',
            'PHP ${_peso.format(_toDouble(r['refunds']))}',
            'PHP ${_peso.format(_toDouble(r['net_sales']))}',
          ],
          [2, 1, 1, 2, 2, 2],
          i,
          dark,
          alt,
        ),
      );
    }

    return widgets;
  }

  List<pw.Widget> _buildClerkSalesPdf(
      pw.Widget Function(String, {bool right, bool center}) hCell,
      PdfColor white,
      PdfColor dark,
      PdfColor alt,
      ) {
    final rows = _toList(_data['rows']);
    final gross = _toDouble(_data['grand_gross_total']);
    final refunds = _toDouble(_data['grand_refunds']);
    final net = _toDouble(_data['grand_net_total']);

    final widgets = <pw.Widget>[
      _pdfSummaryRow([
        ['Gross Sales', 'PHP ${_peso.format(gross)}'],
        ['Refunds', 'PHP ${_peso.format(refunds)}'],
        ['Net Sales', 'PHP ${_peso.format(net)}'],
      ]),
      pw.SizedBox(height: 12),
      _pdfHeaderRow(
        hCell,
        ['Clerk Name', 'Transactions', 'Gross', 'Refunds', 'Net Sales'],
        [3, 1, 2, 2, 2],
      ),
    ];

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      widgets.add(
        _pdfDataRow(
          [
            r['full_name'] as String? ?? '-',
            '${_toInt(r['transaction_count'])}',
            'PHP ${_peso.format(_toDouble(r['gross_sales']))}',
            'PHP ${_peso.format(_toDouble(r['refunds']))}',
            'PHP ${_peso.format(_toDouble(r['net_sales']))}',
          ],
          [3, 1, 2, 2, 2],
          i,
          dark,
          alt,
        ),
      );
    }

    return widgets;
  }

  List<pw.Widget> _buildTransferPdf(
      pw.Widget Function(String, {bool right, bool center}) hCell,
      PdfColor white,
      PdfColor dark,
      PdfColor alt,
      ) {
    final rows = _toList(_data['rows']);

    final widgets = <pw.Widget>[
      _pdfHeaderRow(
        hCell,
        ['Transfer No.', 'Date', 'Warehouse', 'Store', 'By', 'Value'],
        [2, 2, 2, 2, 2, 2],
      ),
    ];

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      widgets.add(
        _pdfDataRow(
          [
            r['transfer_no'] as String? ?? '-',
            _formatDateStr(r['transfer_date'] as String?),
            r['warehouse_name'] as String? ?? '-',
            r['store_name'] as String? ?? '-',
            r['transferred_by'] as String? ?? '-',
            'PHP ${_peso.format(_toDouble(r['total_value']))}',
          ],
          [2, 2, 2, 2, 2, 2],
          i,
          dark,
          alt,
        ),
      );
    }

    return widgets;
  }

  List<pw.Widget> _buildRefundPdf(
      pw.Widget Function(String, {bool right, bool center}) hCell,
      PdfColor white,
      PdfColor dark,
      PdfColor alt,
      ) {
    final rows = _toList(_data['rows']);
    final total = _toDouble(_data['summary']?['total_refunded']);

    final widgets = <pw.Widget>[
      _pdfSummaryRow([
        ['Total Refunded', 'PHP ${_peso.format(total)}'],
      ]),
      pw.SizedBox(height: 12),
      _pdfHeaderRow(
        hCell,
        ['#', 'Txn No.', 'Type', 'Store', 'Original Cashier', 'Processed By', 'Amount'],
        [1, 2, 1, 2, 2, 2, 2],
      ),
    ];

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      widgets.add(
        _pdfDataRow(
          [
            '#${_toInt(r['refund_id'])}',
            r['transaction_no'] as String? ?? '-',
            r['refund_type'] as String? ?? '-',
            r['store_name'] as String? ?? '-',
            r['original_cashier'] as String? ?? '-',
            r['processed_by'] as String? ?? '-',
            'PHP ${_peso.format(_toDouble(r['total_amount']))}',
          ],
          [1, 2, 1, 2, 2, 2, 2],
          i,
          dark,
          alt,
        ),
      );
    }

    return widgets;
  }

  List<pw.Widget> _buildDisposalPdf(
      pw.Widget Function(String, {bool right, bool center}) hCell,
      PdfColor white,
      PdfColor dark,
      PdfColor alt,
      ) {
    final rows = _toList(_data['rows']);
    final total = _toDouble(_data['summary']?['total_loss']);

    final widgets = <pw.Widget>[
      _pdfSummaryRow([
        ['Total Loss', 'PHP ${_peso.format(total)}'],
      ]),
      pw.SizedBox(height: 12),
      _pdfHeaderRow(
        hCell,
        ['Date', 'Warehouse', 'Reason', 'Disposed By', 'Items', 'Total Loss'],
        [2, 2, 3, 2, 1, 2],
      ),
    ];

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      widgets.add(
        _pdfDataRow(
          [
            _formatDateStr(r['disposal_date'] as String?),
            r['warehouse_name'] as String? ?? '-',
            r['reason'] as String? ?? '-',
            r['disposed_by'] as String? ?? '-',
            '${_toInt(r['item_count'])}',
            'PHP ${_peso.format(_toDouble(r['total_loss']))}',
          ],
          [2, 2, 3, 2, 1, 2],
          i,
          dark,
          alt,
        ),
      );
    }

    return widgets;
  }

  List<pw.Widget> _buildLowStockPdf(
      pw.Widget Function(String, {bool right, bool center}) hCell,
      PdfColor white,
      PdfColor dark,
      PdfColor alt,
      ) {
    final rows = _toList(_data['all']);

    final widgets = <pw.Widget>[
      _pdfHeaderRow(
        hCell,
        ['Source', 'Location', 'Code', 'Description', 'Qty', 'Unit Price'],
        [1, 2, 2, 4, 1, 2],
      ),
    ];

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      widgets.add(
        _pdfDataRow(
          [
            r['source'] as String? ?? '-',
            r['location_name'] as String? ?? '-',
            r['product_code'] as String? ?? '-',
            r['item_description'] as String? ?? '-',
            '${_toInt(r['quantity'])}',
            'PHP ${_peso.format(_toDouble(r['unit_price']))}',
          ],
          [1, 2, 2, 4, 1, 2],
          i,
          dark,
          alt,
        ),
      );
    }

    return widgets;
  }

  pw.Widget _pdfSummaryRow(List<List<String>> items) {
    return pw.Row(
      children: items.map((e) {
        return pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.only(right: 8),
            padding: const pw.EdgeInsets.all(10),
            decoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFF4F4F4),
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  e[0],
                  style: const pw.TextStyle(
                    color: PdfColor.fromInt(0xFF777777),
                    fontSize: 8,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  e[1],
                  style: pw.TextStyle(
                    color: PdfColor.fromInt(0xFFEFEFEF),
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  pw.Widget _pdfHeaderRow(
      pw.Widget Function(String, {bool right, bool center}) hCell,
      List<String> headers,
      List<int> flexes,
      ) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: const pw.BoxDecoration(
        color: PdfColor.fromInt(0xFF2E3192),
        borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
      ),
      child: pw.Row(
        children: List.generate(
          headers.length,
              (i) => pw.Expanded(
            flex: flexes[i],
            child: hCell(headers[i]),
          ),
        ),
      ),
    );
  }

  pw.Widget _pdfDataRow(
      List<String> cells,
      List<int> flexes,
      int index,
      PdfColor dark,
      PdfColor alt,
      ) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: pw.BoxDecoration(
        color: index.isOdd ? alt : PdfColors.white,
        border: const pw.Border(
          bottom: pw.BorderSide(color: PdfColor.fromInt(0xFFDDDDDD), width: 0.5),
        ),
      ),
      child: pw.Row(
        children: List.generate(
          cells.length,
              (i) => pw.Expanded(
            flex: flexes[i],
            child: pw.Text(
              cells[i],
              style: pw.TextStyle(fontSize: 8, color: dark),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: themeNotifier,
      builder: (_, __, ___) {
        final t = themeNotifier.theme;

        return Scaffold(
          backgroundColor: t.bg,
          body: Row(
            children: [
              _buildSidebar(t),
              Expanded(
                child: Column(
                  children: [
                    _buildTopBar(t),
                    _buildFilterBar(t),
                    Expanded(child: _buildContent(t)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSidebar(AppTheme t) {
    return Container(
      width: _isWindows ? 220 : 64,
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(right: BorderSide(color: t.border)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 20),
          if (_isWindows)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Reports',
                style: TextStyle(
                  color: t.textLo,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ..._allowedReports.map(
                (type) => _SidebarItem(
              type: type,
              selected: _selected == type,
              compact: !_isWindows,
              onTap: () => _selectReport(type),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(AppTheme t) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _selected.label,
                style: TextStyle(
                  color: t.textHi,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                "Three E's Toys — Generated ${DateFormat('MMMM d, yyyy').format(DateTime.now())}",
                style: TextStyle(color: t.textLo, fontSize: 12),
              ),
            ],
          ),

          if (canExportReports)
            Row(
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: t.textHi,
                    foregroundColor: t.bg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  onPressed: _exportingPdf ? null : _exportPdf,
                  icon: _exportingPdf
                      ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: t.bg,
                    ),
                  )
                      : const Icon(Icons.picture_as_pdf_rounded, size: 16),
                  label: const Text('PDF', style: TextStyle(fontSize: 13)),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: t.green,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  onPressed: _exportXlsx,
                  icon: const Icon(Icons.table_chart_rounded, size: 16),
                  label: const Text('XLSX', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(AppTheme t) {
    final showDates = true;
    final showStore = [
      ReportType.dailySales,
      ReportType.salesPerClerk,
      ReportType.refund,
    ].contains(_selected);

    final showWarehouse = [
      ReportType.transfer,
      ReportType.disposal,
    ].contains(_selected);

    final showThreshold = _selected == ReportType.lowStock;

    return Container(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          if (showDates) ...[
            _DateChip(
              t: t,
              label: _dateFrom != null
                  ? 'From: ${_dateFmt.format(_dateFrom!)}'
                  : 'Date From',
              active: _dateFrom != null,
              onTap: () => _pickDate(isFrom: true, t: t),
              onClear: _dateFrom != null
                  ? () {
                setState(() => _dateFrom = null);
                _load();
              }
                  : null,
            ),
            _DateChip(
              t: t,
              label: _dateTo != null
                  ? 'To: ${_dateFmt.format(_dateTo!)}'
                  : 'Date To',
              active: _dateTo != null,
              onTap: () => _pickDate(isFrom: false, t: t),
              onClear: _dateTo != null
                  ? () {
                setState(() => _dateTo = null);
                _load();
              }
                  : null,
            ),
          ],
          if (showStore && _stores.isNotEmpty)
            _FilterDropdown<int>(
              t: t,
              value: _storeId ?? 0,
              items: [0, ..._stores.map((s) => _toInt(s['store_id']))],
              labelOf: (id) {
                if (id == 0) return 'All Stores';
                final store = _stores.firstWhere(
                      (s) => _toInt(s['store_id']) == id,
                  orElse: () => {},
                );
                final name = store['store_name'] as String? ?? 'Store $id';
                final address = store['address'] as String? ?? '';
                return address.isNotEmpty ? '$name – $address' : name;
              },
              onChanged: (v) {
                setState(() => _storeId = v == 0 ? null : v);
                _load();
              },
            ),
          if (showWarehouse && _warehouses.isNotEmpty)
            _FilterDropdown<int>(
              t: t,
              value: _warehouseId ?? 0,
              items: [
                0,
                ..._warehouses.map((w) => _toInt(w['warehouse_id'])),
              ],
              labelOf: (id) {
                if (id == 0) return 'All Warehouses';
                final wh = _warehouses.firstWhere(
                      (w) => _toInt(w['warehouse_id']) == id,
                  orElse: () => {},
                );
                return wh['warehouse_name'] as String? ?? 'Warehouse $id';
              },
              onChanged: (v) {
                setState(() => _warehouseId = v == 0 ? null : v);
                _load();
              },
            ),
          if (showThreshold)
            _ThresholdChip(
              t: t,
              value: _threshold,
              onChanged: (v) {
                setState(() => _threshold = v);
                _load();
              },
            ),
          GestureDetector(
            onTap: () {
              setState(() {
                _dateFrom = null;
                _dateTo = null;
                _storeId = null;
                _warehouseId = null;
              });
              _load();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: t.red.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: t.red.withOpacity(0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.clear_all_rounded, color: t.red, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    'Reset',
                    style: TextStyle(color: t.red, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(AppTheme t) {
    if (_loading) {
      return Center(child: CircularProgressIndicator(color: t.blue));
    }

    if (_error != null && _data.isEmpty) {
      return _ErrorView(message: _error!, onRetry: _load);
    }

    return RefreshIndicator(
      color: t.blue,
      backgroundColor: t.surface,
      onRefresh: _load,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildReportBody(),
            const SizedBox(height: 12),
            _ReportPagination(
              page: _page,
              limit: _limit,
              total: _toInt(_data['total']),
              limitOptions: _limitOptions,
              onPageChanged: (p) {
                setState(() => _page = p);
                _load();
              },
              onLimitChanged: (l) {
                setState(() {
                  _limit = l;
                  _page = 1;
                });
                _load();
              },
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildReportBody() {
    switch (_selected) {
      case ReportType.dailySales:
        return _DailySalesView(data: _data);
      case ReportType.salesPerClerk:
        return _SalesPerClerkView(data: _data);
      case ReportType.transfer:
        return _TransferView(data: _data);
      case ReportType.refund:
        return _RefundView(data: _data);
      case ReportType.disposal:
        return _DisposalView(data: _data);
      case ReportType.lowStock:
        return _LowStockView(data: _data, threshold: _threshold);
    }
  }
}

class _DailySalesView extends StatelessWidget {
  final Map<String, dynamic> data;

  const _DailySalesView({required this.data});

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;
    final rows = _toList(data['rows']);
    final top = _toList(data['top_products']);
    final summary = Map<String, dynamic>.from(data['summary'] as Map? ?? {});

    final grossTotal = _toDouble(summary['grand_gross_sales']);
    final refundTotal = _toDouble(summary['grand_refunds']);
    final netTotal = _toDouble(summary['grand_net_sales']);
    final grandT = _toInt(summary['grand_transactions']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _SummaryCard(
              label: 'Total Days',
              value: '${rows.length}',
              color: t.blue,
              icon: Icons.calendar_today_rounded,
            ),
            _SummaryCard(
              label: 'Transactions',
              value: '$grandT',
              color: t.green,
              icon: Icons.receipt_long_rounded,
            ),
            _SummaryCard(
              label: 'Gross Sales',
              value: '₱${_peso.format(grossTotal)}',
              color: t.amber,
              icon: Icons.payments_rounded,
            ),
            _SummaryCard(
              label: 'Refunds',
              value: '₱${_peso.format(refundTotal)}',
              color: t.red,
              icon: Icons.money_off_rounded,
            ),
            _SummaryCard(
              label: 'Net Sales',
              value: '₱${_peso.format(netTotal)}',
              color: t.green,
              icon: Icons.trending_up_rounded,
            ),
          ],
        ),
        const SizedBox(height: 20),
        _TableContainer(
          t: t,
          headers: const [
            'Date',
            'Transactions',
            'Customers',
            'Gross',
            'Refunds',
            'Net Sales',
          ],
          flexes: const [2, 1, 1, 2, 2, 2],
          aligns: const [
            TextAlign.left,
            TextAlign.center,
            TextAlign.center,
            TextAlign.right,
            TextAlign.right,
            TextAlign.right,
          ],
          rows: rows.map((r) {
            return [
              r['sale_date'] as String? ?? '-',
              '${_toInt(r['transaction_count'])}',
              '${_toInt(r['unique_customers'])}',
              '₱${_peso.format(_toDouble(r['gross_sales']))}',
              '₱${_peso.format(_toDouble(r['refunds']))}',
              '₱${_peso.format(_toDouble(r['net_sales']))}',
            ];
          }).toList(),
          valueAligns: const [
            TextAlign.left,
            TextAlign.center,
            TextAlign.center,
            TextAlign.right,
            TextAlign.right,
            TextAlign.right,
          ],
          accentColumn: 0,
          accentColor: t.blue,
        ),
        if (top.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text(
            'Top 10 Products',
            style: TextStyle(
              color: t.textHi,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          _TableContainer(
            t: t,
            headers: const ['Code', 'Item Name', 'Qty Sold', 'Revenue'],
            flexes: const [1, 3, 1, 2],
            aligns: const [
              TextAlign.left,
              TextAlign.left,
              TextAlign.center,
              TextAlign.right,
            ],
            rows: top.map((item) {
              return [
                item['product_code'] as String? ?? '-',
                item['item_name'] as String? ?? '-',
                '${_toDouble(item['total_qty']).toStringAsFixed(0)}',
                '₱${_peso.format(_toDouble(item['total_revenue']))}',
              ];
            }).toList(),
            valueAligns: const [
              TextAlign.left,
              TextAlign.left,
              TextAlign.center,
              TextAlign.right,
            ],
            accentColumn: 0,
            accentColor: t.blue,
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

class _SalesPerClerkView extends StatelessWidget {
  final Map<String, dynamic> data;

  const _SalesPerClerkView({required this.data});

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;
    final rows = _toList(data['rows']);

    final grossTotal = _toDouble(data['grand_gross_total']);
    final refundTotal = _toDouble(data['grand_refunds']);
    final netTotal = _toDouble(data['grand_net_total']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _SummaryCard(
              label: 'Clerks Active',
              value: '${rows.length}',
              color: t.green,
              icon: Icons.badge_rounded,
            ),
            _SummaryCard(
              label: 'Gross Sales',
              value: '₱${_peso.format(grossTotal)}',
              color: t.blue,
              icon: Icons.payments_rounded,
            ),
            _SummaryCard(
              label: 'Refunds',
              value: '₱${_peso.format(refundTotal)}',
              color: t.red,
              icon: Icons.money_off_rounded,
            ),
            _SummaryCard(
              label: 'Net Sales',
              value: '₱${_peso.format(netTotal)}',
              color: t.green,
              icon: Icons.trending_up_rounded,
            ),
          ],
        ),
        const SizedBox(height: 20),
        _TableContainer(
          t: t,
          headers: const [
            'Clerk Name',
            'Transactions',
            'Gross',
            'Refunds',
            'Net Sales',
          ],
          flexes: const [3, 1, 2, 2, 2],
          aligns: const [
            TextAlign.left,
            TextAlign.center,
            TextAlign.right,
            TextAlign.right,
            TextAlign.right,
          ],
          rows: rows.map((r) {
            return [
              r['full_name'] as String? ?? '-',
              '${_toInt(r['transaction_count'])}',
              '₱${_peso.format(_toDouble(r['gross_sales']))}',
              '₱${_peso.format(_toDouble(r['refunds']))}',
              '₱${_peso.format(_toDouble(r['net_sales']))}',
            ];
          }).toList(),
          valueAligns: const [
            TextAlign.left,
            TextAlign.center,
            TextAlign.right,
            TextAlign.right,
            TextAlign.right,
          ],
          accentColumn: 0,
          accentColor: t.green,
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _TransferView extends StatelessWidget {
  final Map<String, dynamic> data;

  const _TransferView({required this.data});

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;
    final rows = _toList(data['rows']);
    final grand = _toDouble(data['grand_total']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _SummaryCard(
              label: 'Transfers',
              value: '${rows.length}',
              color: t.purple,
              icon: Icons.swap_horiz_rounded,
            ),
            _SummaryCard(
              label: 'Total Value',
              value: '₱${_peso.format(grand)}',
              color: t.blue,
              icon: Icons.payments_rounded,
            ),
          ],
        ),
        const SizedBox(height: 20),
        ...rows.map((r) {
          final items = _toList(r['items']);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                margin: const EdgeInsets.only(bottom: 2),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(12)),
                  border: Border.all(color: t.purple.withOpacity(0.3)),
                ),
                child: Row(
                  children: [
                    Text(
                      r['transfer_no'] as String? ?? '-',
                      style: TextStyle(
                        color: t.purple,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 12),
                    _StatusBadge(
                      r['status'] as String? ?? '',
                      color: t.purple,
                    ),
                    const Spacer(),
                    Text(
                      '₱${_peso.format(_toDouble(r['total_value']))}',
                      style: TextStyle(
                        color: t.textHi,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: t.bg,
                  border: Border.all(color: t.purple.withOpacity(0.15)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warehouse_rounded, size: 13, color: t.textLo),
                    const SizedBox(width: 6),
                    Text(
                      r['warehouse_name'] as String? ?? '-',
                      style: TextStyle(color: t.textLo, fontSize: 12),
                    ),
                    const SizedBox(width: 16),
                    Icon(Icons.arrow_forward_rounded,
                        size: 13, color: t.purple),
                    const SizedBox(width: 6),
                    Icon(Icons.store_rounded, size: 13, color: t.textLo),
                    const SizedBox(width: 4),
                    Text(
                      r['store_name'] as String? ?? '-',
                      style: TextStyle(color: t.textLo, fontSize: 12),
                    ),
                    const Spacer(),
                    Text(
                      _formatDateStr(r['transfer_date'] as String?),
                      style: TextStyle(color: t.textLo, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (items.isNotEmpty)
                Container(
                  decoration: BoxDecoration(
                    color: t.bg.withOpacity(0.5),
                    border: Border.all(color: t.purple.withOpacity(0.15)),
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(12),
                    ),
                  ),
                  child: Column(
                    children: items.asMap().entries.map((e) {
                      final it = e.value;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: e.key.isOdd
                              ? Colors.white.withOpacity(0.02)
                              : Colors.transparent,
                          border: e.key < items.length - 1
                              ? Border(bottom: BorderSide(color: t.border))
                              : null,
                        ),
                        child: Row(
                          children: [
                            Text(
                              it['product_code'] as String? ?? '-',
                              style: TextStyle(
                                color: t.purple,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                it['item_description'] as String? ?? '-',
                                style: TextStyle(
                                  color: t.textHi,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Text(
                              '${_toDouble(it['quantity']).toStringAsFixed(0)} units',
                              style: TextStyle(
                                color: t.textLo,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Text(
                              '₱${_peso.format(_toDouble(it['subtotal']))}',
                              style: TextStyle(
                                color: t.textHi,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              const SizedBox(height: 12),
            ],
          );
        }),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _RefundView extends StatelessWidget {
  final Map<String, dynamic> data;

  const _RefundView({required this.data});

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;

    if (data['success'] == false) {
      return _NotReadyView(
        message: data['message'] ?? 'Refunds table not set up yet.',
        sql: 'refunds + refund_items',
      );
    }

    final rows = _toList(data['rows']);
    final total = _toDouble(data['summary']?['total_refunded']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _SummaryCard(
              label: 'Refunds',
              value: '${rows.length}',
              color: t.amber,
              icon: Icons.assignment_return_rounded,
            ),
            _SummaryCard(
              label: 'Total Refunded',
              value: '₱${_peso.format(total)}',
              color: t.red,
              icon: Icons.money_off_rounded,
            ),
          ],
        ),
        const SizedBox(height: 20),
        _TableContainer(
          t: t,
          headers: const [
            '#',
            'Txn No.',
            'Type',
            'Store',
            'Original Cashier',
            'Processed By',
            'Amount',
          ],
          flexes: const [1, 2, 1, 2, 2, 2, 2],
          aligns: const [
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.right,
          ],
          rows: rows.map((r) {
            return [
              '#${_toInt(r['refund_id'])}',
              r['transaction_no'] as String? ?? '-',
              r['refund_type'] as String? ?? '-',
              r['store_name'] as String? ?? '-',
              r['original_cashier'] as String? ?? '-',
              r['processed_by'] as String? ?? '-',
              '₱${_peso.format(_toDouble(r['total_amount']))}',
            ];
          }).toList(),
          valueAligns: const [
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.right,
          ],
          accentColor: t.amber,
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _DisposalView extends StatelessWidget {
  final Map<String, dynamic> data;

  const _DisposalView({required this.data});

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;

    if (data['success'] == false) {
      return _NotReadyView(
        message: data['message'] ?? 'Disposals table not set up yet.',
        sql: 'disposals + disposal_items',
      );
    }

    final rows = _toList(data['rows']);
    final total = _toDouble(data['summary']?['total_loss']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _SummaryCard(
              label: 'Disposals',
              value: '${rows.length}',
              color: t.orange,
              icon: Icons.delete_sweep_rounded,
            ),
            _SummaryCard(
              label: 'Total Loss',
              value: '₱${_peso.format(total)}',
              color: t.red,
              icon: Icons.trending_down_rounded,
            ),
          ],
        ),
        const SizedBox(height: 20),
        _TableContainer(
          t: t,
          headers: const [
            'Date',
            'Warehouse',
            'Reason',
            'Disposed By',
            'Items',
            'Total Loss',
          ],
          flexes: const [2, 2, 3, 2, 1, 2],
          aligns: const [
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.center,
            TextAlign.right,
          ],
          rows: rows.map((r) {
            return [
              _formatDateStr(r['disposal_date'] as String?),
              r['warehouse_name'] as String? ?? '-',
              r['reason'] as String? ?? '-',
              r['disposed_by'] as String? ?? '-',
              '${_toInt(r['item_count'])}',
              '₱${_peso.format(_toDouble(r['total_loss']))}',
            ];
          }).toList(),
          valueAligns: const [
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.left,
            TextAlign.center,
            TextAlign.right,
          ],
          accentColor: t.orange,
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _LowStockView extends StatelessWidget {
  final Map<String, dynamic> data;
  final int threshold;

  const _LowStockView({
    required this.data,
    required this.threshold,
  });

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;
    final all = _toList(data['all']);
    final counts = Map<String, dynamic>.from(data['counts'] as Map? ?? {});

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _SummaryCard(
              label: 'Warehouse',
              value: '${_toInt(counts['warehouse'])} items',
              color: t.blue,
              icon: Icons.warehouse_rounded,
            ),
            _SummaryCard(
              label: 'Store',
              value: '${_toInt(counts['store'])} items',
              color: t.green,
              icon: Icons.store_rounded,
            ),
            _SummaryCard(
              label: 'Total Alerts',
              value: '${_toInt(counts['total'])}',
              color: t.red,
              icon: Icons.warning_amber_rounded,
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          'Items at or below $threshold units',
          style: TextStyle(
            color: t.red.withOpacity(0.8),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 10),
        ...all.map((r) {
          final qty = _toInt(r['quantity']);
          final pct = (qty / threshold).clamp(0.0, 1.0);

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: t.red.withOpacity(qty == 0 ? 0.5 : 0.2),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: t.red.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.red.withOpacity(0.3)),
                  ),
                  child: Center(
                    child: Text(
                      '$qty',
                      style: TextStyle(
                        color: qty == 0 ? t.red : t.amber,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            r['product_code'] as String? ?? '-',
                            style: TextStyle(
                              color: t.blue,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _StatusBadge(
                            r['source'] as String? ?? '',
                            color: r['source'] == 'Warehouse'
                                ? t.blue
                                : t.green,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        r['item_description'] as String? ?? '-',
                        style: TextStyle(
                          color: t.textHi,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        r['location_name'] as String? ?? '-',
                        style: TextStyle(
                          color: t.textLo,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: pct,
                          minHeight: 4,
                          backgroundColor: t.red.withOpacity(0.15),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            qty == 0 ? t.red : t.amber,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Text(
                  '₱${_peso.format(_toDouble(r['unit_price']))}',
                  style: TextStyle(color: t.textLo, fontSize: 12),
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _NotReadyView extends StatelessWidget {
  final String message;
  final String sql;

  const _NotReadyView({
    required this.message,
    required this.sql,
  });

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;

    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.amber.withOpacity(0.3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.construction_rounded, color: t.amber, size: 22),
              const SizedBox(width: 10),
              Text(
                'Tables Not Yet Created',
                style: TextStyle(
                  color: t.amber,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            message,
            style: TextStyle(color: t.textLo, fontSize: 13),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: t.bg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Required tables: $sql',
              style: TextStyle(
                color: t.textHi,
                fontSize: 12,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  final ReportType type;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.type,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;
    final c = type.color;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 0 : 12,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: selected ? c.withOpacity(0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: selected ? Border.all(color: c.withOpacity(0.35)) : null,
        ),
        child: compact
            ? Center(
          child: Icon(
            type.icon,
            color: selected ? c : t.textLo,
            size: 20,
          ),
        )
            : Row(
          children: [
            Icon(
              type.icon,
              color: selected ? c : t.textLo,
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                type.label,
                style: TextStyle(
                  color: selected ? c : t.textLo,
                  fontSize: 12,
                  fontWeight:
                  selected ? FontWeight.w700 : FontWeight.normal,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData icon;

  const _SummaryCard({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: color.withOpacity(0.75),
                  fontSize: 10,
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  color: color,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;
  final Color color;

  const _StatusBadge(
      this.status, {
        this.color = AppColors.blue,
      });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        status.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _TableContainer extends StatelessWidget {
  final AppTheme t;
  final List<String> headers;
  final List<int> flexes;
  final List<TextAlign> aligns;
  final List<TextAlign> valueAligns;
  final List<List<String>> rows;
  final int? accentColumn;
  final Color accentColor;

  const _TableContainer({
    required this.t,
    required this.headers,
    required this.flexes,
    required this.aligns,
    required this.valueAligns,
    required this.rows,
    this.accentColumn = 0,
    this.accentColor = AppColors.blue,
  });

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: t.border),
        ),
        child: Center(
          child: Text(
            'No data found for the selected filters.',
            style: TextStyle(color: t.textLo, fontSize: 13),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: t.blue.withOpacity(0.12),
              borderRadius:
              const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              children: List.generate(
                headers.length,
                    (i) => Expanded(
                  flex: flexes[i],
                  child: Text(
                    headers[i],
                    textAlign: aligns[i],
                    style: TextStyle(
                      color: t.textHi,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
          ...rows.asMap().entries.map((entry) {
            final i = entry.key;
            final row = entry.value;

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: i.isOdd ? Colors.white.withOpacity(0.02) : Colors.transparent,
                border: i < rows.length - 1
                    ? Border(bottom: BorderSide(color: t.border))
                    : null,
              ),
              child: Row(
                children: List.generate(
                  row.length,
                      (j) => Expanded(
                    flex: flexes[j],
                    child: Text(
                      row[j],
                      textAlign: valueAligns[j],
                      style: TextStyle(
                        color: j == accentColumn ? accentColor : t.textHi,
                        fontSize: 12,
                        fontWeight: j == accentColumn
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _FilterDropdown<T> extends StatelessWidget {
  final T value;
  final List<T> items;
  final String Function(T) labelOf;
  final void Function(T?) onChanged;
  final AppTheme t;

  const _FilterDropdown({
    required this.t,
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          dropdownColor: t.surface,
          style: TextStyle(color: t.textHi, fontSize: 12),
          icon: Icon(Icons.expand_more_rounded, color: t.textLo, size: 18),
          items: items
              .map(
                (it) => DropdownMenuItem<T>(
              value: it,
              child: Text(labelOf(it)),
            ),
          )
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _DateChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final AppTheme t;

  const _DateChip({
    required this.t,
    required this.label,
    required this.active,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? t.blue.withOpacity(0.12) : t.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active ? t.blue.withOpacity(0.4) : t.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_today_rounded,
              color: active ? t.blue : t.textLo,
              size: 15,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: active ? t.blue : t.textLo,
                fontSize: 12,
              ),
            ),
            if (onClear != null) ...[
              const SizedBox(width: 6),
              GestureDetector(
                onTap: onClear,
                child: Icon(
                  Icons.close_rounded,
                  color: t.textLo,
                  size: 14,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ThresholdChip extends StatelessWidget {
  final AppTheme t;
  final int value;
  final void Function(int) onChanged;

  const _ThresholdChip({
    required this.t,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: t.red.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.red.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.warning_amber_rounded, color: t.red, size: 15),
          const SizedBox(width: 8),
          Text(
            'Threshold:',
            style: TextStyle(color: t.textLo, fontSize: 12),
          ),
          const SizedBox(width: 8),
          DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: value,
              dropdownColor: t.surface,
              style: TextStyle(
                color: t.red,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
              icon: Icon(
                Icons.expand_more_rounded,
                color: t.textLo,
                size: 16,
              ),
              items: [5, 10, 15, 20, 25, 50]
                  .map(
                    (v) => DropdownMenuItem(
                  value: v,
                  child: Text('$v'),
                ),
              )
                  .toList(),
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ],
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
    final t = themeNotifier.theme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, color: t.textLo, size: 48),
            const SizedBox(height: 16),
            Text(
              message,
              style: TextStyle(color: t.textLo, fontSize: 13),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: t.blue),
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

String _formatDateStr(String? raw) {
  if (raw == null || raw.isEmpty) return '-';

  try {
    return _dateFmt.format(DateTime.parse(raw));
  } catch (_) {
    return raw;
  }
}

class _ReportPagination extends StatelessWidget {
  final int page;
  final int limit;
  final int total;
  final List<int> limitOptions;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int> onLimitChanged;

  const _ReportPagination({
    required this.page,
    required this.limit,
    required this.total,
    required this.limitOptions,
    required this.onPageChanged,
    required this.onLimitChanged,
  });

  @override
  Widget build(BuildContext context) {
    final t = themeNotifier.theme;
    final totalPages = total <= 0 ? 1 : (total / limit).ceil();

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          'Total: $total',
          style: TextStyle(color: t.textHi, fontSize: 13),
        ),
        const SizedBox(width: 12),
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: t.border),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: limit,
              dropdownColor: t.surface,
              style: TextStyle(color: t.textHi, fontSize: 13),
              items: limitOptions
                  .map(
                    (v) => DropdownMenuItem(
                  value: v,
                  child: Text('$v'),
                ),
              )
                  .toList(),
              onChanged: (v) {
                if (v != null) onLimitChanged(v);
              },
            ),
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          onPressed: page > 1 ? () => onPageChanged(page - 1) : null,
          icon: Icon(Icons.chevron_left_rounded, color: t.textHi),
        ),
        Text(
          '$page / $totalPages',
          style: TextStyle(
            color: t.textHi,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        IconButton(
          onPressed: page < totalPages ? () => onPageChanged(page + 1) : null,
          icon: Icon(Icons.chevron_right_rounded, color: t.textHi),
        ),
      ],
    );
  }
}