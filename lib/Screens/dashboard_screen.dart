import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:fl_chart/fl_chart.dart';
import 'package:three_e_toys/Screens/deliveries_screen.dart';
import '../db/DBResult.dart';
import 'user_management_screen.dart';
import 'product_management_screen.dart';
import 'inventory_screen.dart';
import 'reports_screen.dart';
import '../Utils/app_theme.dart';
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

// Safe numeric helpers — handles int, double, or String from PHP JSON
double _toDouble(dynamic v) {
  if (v == null) return 0.0;
  if (v is double) return v;
  if (v is int)    return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}

int _toInt(dynamic v) {
  if (v == null) return 0;
  if (v is int)    return v;
  if (v is double) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

bool _sidebarOpen = false;

// ── Safe list helper ──────────────────────────────────────────────────────
List<Map<String, dynamic>> _toList(dynamic v) =>
    (v as List?)?.map((e) => Map<String, dynamic>.from(e as Map)).toList() ?? [];

// Settings removed — replaced with Users
const _destinations = [
  (icon: Icons.dashboard_rounded,    label: 'Dashboard'),
  (icon: Icons.inventory_2_rounded,  label: 'Products'),
  (icon: Icons.inventory_2_sharp,    label: 'Inventory'),
  (icon: Icons.receipt_long_rounded, label: 'Deliveries'),
  (icon: Icons.report_outlined, label: 'Reports'),
  (icon: Icons.people_rounded,       label: 'Users'),

];

// ─────────────────────────────────────────────────────────────────────────────
class DashboardScreen extends StatefulWidget {
  final Map<String, dynamic>? user;
  const DashboardScreen({super.key, this.user});
  @override State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _selectedIndex = 0;

  bool get _isWindows {
    try { return !kIsWeb && Platform.isWindows; } catch (_) { return false; }
  }

  String get _initials {
    final name = widget.user?['full_name'] as String? ?? 'User';
    final parts = name.trim().split(' ');
    return (parts.length >= 2)
        ? '${parts[0][0]}${parts[1][0]}'.toUpperCase()
        : name.isNotEmpty ? name[0].toUpperCase() : 'U';
  }

  Widget _screen() => switch (_selectedIndex) {
    0 => _DashboardTab(user: widget.user),
    1 => ProductManagementScreen(currentUser: widget.user),
    2 => InventoryScreen(currentUser: widget.user),
    3 => DeliveriesScreen(currentUser: widget.user),
    4 => ReportsScreen(currentUser: widget.user),
    _ => UserManagementScreen(currentUser: widget.user),
  };

  @override
  Widget build(BuildContext context) =>
      _isWindows ? _windowsLayout() : _androidLayout();


  Widget _windowsLayout() => Scaffold(
    backgroundColor: _bg,
    body: Row(children: [
      // Animated sidebar
      AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        width: _sidebarOpen ? 220 : 60,
        color: _surface,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Toggle button
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 32, 10, 24),
            child: Row(children: [
              IconButton(
                icon: Icon(
                  _sidebarOpen ? Icons.menu_open_rounded : Icons.menu_rounded,
                  color: _textHi,
                ),
                onPressed: () => setState(() => _sidebarOpen = !_sidebarOpen),
              ),
              if (_sidebarOpen) ...[
                const SizedBox(width: 8),
                 Expanded(child: Text("Three E's",
                  style: TextStyle(color: _textHi, fontWeight: FontWeight.w700, fontSize: 15),
                  overflow: TextOverflow.ellipsis,
                )),
              ],
            ]),
          ),
          // Nav items
          ...List.generate(_destinations.length, (i) => _SidebarItem(
            icon: _destinations[i].icon,
            label: _destinations[i].label,
            selected: _selectedIndex == i,
            showLabel: _sidebarOpen,         // ← pass this new param
            onTap: () => setState(() => _selectedIndex = i),
          )),
          const Spacer(),
// Theme toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: ValueListenableBuilder<bool>(
              valueListenable: themeNotifier,
              builder: (_, isDark, __) => GestureDetector(
                onTap: () => setState(() => themeNotifier.toggle()),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 0, vertical: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(children: [
                    Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                        color: _textLo, size: 20),
                    if (_sidebarOpen) ...[
                      const SizedBox(width: 12),
                      Text(isDark ? 'Light Mode' : 'Dark Mode',
                          style: TextStyle(color: _textLo, fontSize: 14)),
                    ],
                  ]),
                ),
              ),
            ),
          ),
          if (_sidebarOpen)
            _userTile()
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 16, left: 10),
              child: CircleAvatar(
                backgroundColor: _blue.withOpacity(0.15),
                radius: 18,
                child: Text(_initials,
                    style: TextStyle(color: _blue, fontSize: 13, fontWeight: FontWeight.bold)),
              ),
            ),
          const SizedBox(height: 16),
        ]),
      ),
      Expanded(child: _screen()),
    ]),
  );

  Widget _androidLayout() => Scaffold(
    backgroundColor: _bg,
    appBar: AppBar(
      backgroundColor: _surface, elevation: 0,
      title:  Row(children: [
        Icon(Icons.storefront_rounded, color: _blue, size: 22),
        SizedBox(width: 10),
        Text("Three E's", style: TextStyle(color: _textHi, fontWeight: FontWeight.w700, fontSize: 16)),
      ]),
      actions: [Padding(
        padding: const EdgeInsets.only(right: 12),
        child: CircleAvatar(
          backgroundColor: _blue.withOpacity(0.15), radius: 18,
          child: Text(_initials, style:  TextStyle(color: _blue, fontSize: 13, fontWeight: FontWeight.bold)),
        ),
      )],
    ),
    body: _screen(),
    bottomNavigationBar: NavigationBar(
      backgroundColor: _surface,
      indicatorColor: _blue.withOpacity(0.2),
      selectedIndex: _selectedIndex,
      onDestinationSelected: (i) => setState(() => _selectedIndex = i),
      destinations: _destinations.map((d) => NavigationDestination(
        icon: Icon(d.icon, color: _textLo),
        selectedIcon: Icon(d.icon, color: _blue),
        label: d.label,
      )).toList(),
    ),
  );

  Widget _userTile() {
    final name  = widget.user?['full_name'] as String? ?? 'User';
    final email = widget.user?['email']     as String? ?? '';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _border)),
      child: Row(children: [
        CircleAvatar(backgroundColor: _blue.withOpacity(0.15), radius: 18,
            child: Text(_initials, style:  TextStyle(color: _blue, fontSize: 13, fontWeight: FontWeight.bold))),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(name, style:  TextStyle(color: _textHi, fontSize: 13, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis),
          if (email.isNotEmpty)
            Text(email, style:  TextStyle(color: _textLo, fontSize: 11), overflow: TextOverflow.ellipsis),
        ])),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dashboard Tab
// ─────────────────────────────────────────────────────────────────────────────
class _DashboardTab extends StatefulWidget {
  final Map<String, dynamic>? user;
  const _DashboardTab({this.user});
  @override State<_DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<_DashboardTab> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = {};

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final result = await DBService.instance.fetchDashboard();
    if (mounted) {
      setState(() {
        _loading = false;
        if (result.success) {
          _data = result.data ?? {};
        } else {
          _error = result.message;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return  Center(child: CircularProgressIndicator(color: _blue));
    if (_error != null) return _ErrorView(message: _error!, onRetry: _load);

    List<Map<String, dynamic>> _asList(String key) =>
        (_data[key] as List?)
            ?.map((e) => Map<String, dynamic>.from(e as Map))
            .toList() ?? [];

    final summary        = Map<String, dynamic>.from(_data['summary'] as Map? ?? {});
    final weeklySales    = _asList('weekly_sales');
    final salesByProduct = _asList('sales_by_product');
    final recentTrx      = _asList('recent_transactions');
    final storeLowStock  = _asList('store_low_stock');
    final warehouseLowStock = _asList('warehouse_low_stock');

    return RefreshIndicator(
      color: _blue, backgroundColor: _surface,
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
             Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Dashboard',
                  style: TextStyle(color: _textHi, fontSize: 24, fontWeight: FontWeight.w700)),
              SizedBox(height: 2),
              Text('Pull to refresh', style: TextStyle(color: _textLo, fontSize: 12)),
            ]),
            IconButton(
              icon:  Icon(Icons.refresh_rounded, color: _textLo),
              onPressed: _load,
            ),
          ]),
          const SizedBox(height: 20),
          _SummaryCards(summary: summary),
          const SizedBox(height: 20),
          _buildChartsRow(context, weeklySales, salesByProduct),
          const SizedBox(height: 20),
          _buildBottomRow(context, recentTrx, storeLowStock, warehouseLowStock),
        ]),
      ),
    );
  }

  Widget _buildChartsRow(BuildContext ctx, List<Map<String,dynamic>> weekly, List<Map<String,dynamic>> byProduct) {
    final isWide = MediaQuery.of(ctx).size.width > 700;
    if (isWide) return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(flex: 3, child: _SalesChart(weeklyData: weekly)),
      const SizedBox(width: 16),
      Expanded(flex: 2, child: _ProductPieChart(data: byProduct)),
    ]);
    return Column(children: [
      _SalesChart(weeklyData: weekly),
      const SizedBox(height: 16),
      _ProductPieChart(data: byProduct),
    ]);
  }

  Widget _buildBottomRow(BuildContext ctx, List<Map<String,dynamic>> trx,
      List<Map<String,dynamic>> storeLow, List<Map<String,dynamic>> warehouseLow) {
    final isWide = MediaQuery.of(ctx).size.width > 700;
    if (isWide) return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(flex: 3, child: _RecentOrders(data: trx)),
      const SizedBox(width: 16),
      Expanded(flex: 2, child: Column(children: [
        _LowStockAlerts(title: 'Store Low Stock', data: storeLow),
        const SizedBox(height: 16),
        _LowStockAlerts(title: 'Warehouse Low Stock', data: warehouseLow),
      ])),
    ]);
    return Column(children: [
      _RecentOrders(data: trx),
      const SizedBox(height: 16),
      _LowStockAlerts(title: 'Store Low Stock', data: storeLow),
      const SizedBox(height: 16),
      _LowStockAlerts(title: 'Warehouse Low Stock', data: warehouseLow),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Summary Cards
// ─────────────────────────────────────────────────────────────────────────────
class _SummaryCards extends StatelessWidget {
  final Map<String, dynamic> summary;
  const _SummaryCards({required this.summary});

  @override
  Widget build(BuildContext context) {
    final todaySales       = _toDouble(summary['today_sales']);
    final todayOrders      = _toInt(summary['today_orders']);
    final storeStock       = _toInt(summary['store_stock']);
    final warehouseStock   = _toInt(summary['warehouse_stock']);
    final storeLow         = _toInt(summary['store_low_stock_count']);
    final warehouseLow     = _toInt(summary['warehouse_low_stock_count']);
    final totalLow         = storeLow + warehouseLow;
    final storeProducts    = _toInt(summary['store_products']);

    final stats = [
      (label: "Today's Sales",    value: '₱${todaySales.toStringAsFixed(2)}',
      sub: '$todayOrders transactions', color: _green, icon: Icons.trending_up_rounded),
      (label: 'Transactions',     value: '$todayOrders',
      sub: 'Total today',              color: _blue,  icon: Icons.receipt_long_rounded),
      (label: 'Store Stock',      value: '$storeStock units',
      sub: '$storeProducts products',  color: _amber, icon: Icons.storefront_rounded),
      (label: 'Warehouse Stock',  value: '$warehouseStock units',
      sub: '${_toInt(summary["warehouse_products"])} products', color: _amber, icon: Icons.inventory_2_rounded),
      (label: 'Low Stock Alerts', value: '$totalLow',
      sub: '$storeLow store · $warehouseLow wh.', color: _red, icon: Icons.warning_amber_rounded),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final crossCount = constraints.maxWidth > 900 ? 5
          : constraints.maxWidth > 600 ? 3 : 2;
      return GridView.count(
        crossAxisCount: crossCount, shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12, mainAxisSpacing: 12,
        childAspectRatio: 1.6,
        children: stats.map((s) => _StatCard(
          label: s.label, value: s.value, sub: s.sub, color: s.color, icon: s.icon,
        )).toList(),
      );
    });
  }
}

class _StatCard extends StatelessWidget {
  final String label, value, sub;
  final Color color;
  final IconData icon;
  const _StatCard({required this.label, required this.value, required this.sub,
    required this.color, required this.icon});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Expanded(child: Text(label,
                style:  TextStyle(color: _textLo, fontSize: 12, fontWeight: FontWeight.w500))),
            Container(padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
                child: Icon(icon, color: color, size: 16)),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style:  TextStyle(color: _textHi, fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(color: color, fontSize: 11)),
          ]),
        ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Sales Line Chart
// ─────────────────────────────────────────────────────────────────────────────
class _SalesChart extends StatelessWidget {
  final List<Map<String, dynamic>> weeklyData;
  const _SalesChart({required this.weeklyData});

  @override
  Widget build(BuildContext context) {
    if (weeklyData.isEmpty) {
      return _Card(title: 'Weekly Sales', child:
       SizedBox(height: 180, child: Center(
          child: Text('No sales data yet', style: TextStyle(color: _textLo)))));
    }

    final spots  = List.generate(weeklyData.length,
            (i) => FlSpot(i.toDouble(), _toDouble(weeklyData[i]['total'])));
    final labels = weeklyData.map((d) => (d['day'] as String?) ?? '').toList();
    final maxY   = spots.map((s) => s.y).reduce((a, b) => a > b ? a : b);
    final sumY   = spots.map((s) => s.y).reduce((a, b) => a + b);

    return _Card(
      title: 'Weekly Sales',
      subtitle: 'Last ${weeklyData.length} days  •  ₱${sumY.toStringAsFixed(2)} total',
      child: SizedBox(height: 180, child: LineChart(LineChartData(
        minY: 0, maxY: maxY * 1.2,
        gridData: FlGridData(show: true, drawVerticalLine: false,
            getDrawingHorizontalLine: (_) => FlLine(color: Colors.white10, strokeWidth: 1)),
        titlesData: FlTitlesData(
          leftTitles:   AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:  AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:    AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(sideTitles: SideTitles(
            showTitles: true, reservedSize: 22,
            getTitlesWidget: (v, _) {
              final i = v.toInt();
              if (i < 0 || i >= labels.length) return const SizedBox();
              return Text(labels[i], style:  TextStyle(color: _textLo, fontSize: 10));
            },
          )),
        ),
        borderData: FlBorderData(show: false),
        lineBarsData: [LineChartBarData(
          spots: spots, isCurved: true, color: _blue, barWidth: 2.5,
          dotData: FlDotData(show: true, getDotPainter: (_, __, ___, i) => FlDotCirclePainter(
            radius: i == spots.length - 1 ? 5 : 3,
            color: i == spots.length - 1 ? _blue : _surface,
            strokeWidth: 2, strokeColor: _blue,
          )),
          belowBarData: BarAreaData(show: true, gradient: LinearGradient(
            colors: [_blue.withOpacity(0.25), _blue.withOpacity(0)],
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
          )),
        )],
      ))),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Product Pie Chart
// ─────────────────────────────────────────────────────────────────────────────
class _ProductPieChart extends StatelessWidget {
  final List<Map<String, dynamic>> data;
  const _ProductPieChart({required this.data});
  static  List<Color> _colors = [_blue, _green, _amber, _red, Color(0xFF9C27B0)];

  String _shortName(String desc) {
    final clean = desc.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length > 18 ? '${clean.substring(0, 16)}…' : clean;
  }

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
      return _Card(title: 'Top Products', child:
       SizedBox(height: 180, child: Center(
          child: Text('No data yet', style: TextStyle(color: _textLo)))));
    }

    final total = data.fold<double>(0, (s, d) => s + _toDouble(d['total']));

    return _Card(
      title: 'Top Products', subtitle: 'By revenue',
      child: SizedBox(height: 180, child: Row(children: [
        Expanded(child: PieChart(PieChartData(
          sectionsSpace: 2, centerSpaceRadius: 34,
          sections: List.generate(data.length, (i) {
            final pct = total > 0 ? _toDouble(data[i]['total']) / total * 100 : 0.0;
            return PieChartSectionData(
              color: _colors[i % _colors.length],
              value: pct, radius: 46,
              title: '${pct.toStringAsFixed(0)}%',
              titleStyle: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
            );
          }),
        ))),
        const SizedBox(width: 10),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: List.generate(data.length, (i) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Container(width: 9, height: 9,
                  decoration: BoxDecoration(color: _colors[i % _colors.length], shape: BoxShape.circle)),
              const SizedBox(width: 5),
              Text(_shortName((data[i]['item_description'] as String?) ?? ''),
                  style:  TextStyle(color: _textLo, fontSize: 10)),
            ]),
          )),
        ),
      ])),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Recent Transactions
// ─────────────────────────────────────────────────────────────────────────────
class _RecentOrders extends StatelessWidget {
  final List<Map<String, dynamic>> data;
  const _RecentOrders({required this.data});

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
      return _Card(title: 'Recent Transactions', child:
       Center(child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('No transactions yet', style: TextStyle(color: _textLo)))));
    }

    return _Card(
      title: 'Recent Transactions', subtitle: 'Latest ${data.length}',
      child: Column(children: data.map((t) {
        final trxNo    = (t['transaction_no'] as String?) ?? '-';
        final amount   = _toDouble(t['total_amount']).toStringAsFixed(2);
        final customer = (t['customer_code']  as String?) ?? 'WALK-IN';
        final items    = _toInt(t['items_count']);
        final dateStr  = (t['created_at']     as String?) ?? '';
        final time     = dateStr.length >= 19 ? dateStr.substring(11, 16) : '';

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Expanded(flex: 2, child: Text(trxNo,
                style:  TextStyle(color: _blue, fontSize: 11, fontWeight: FontWeight.w600))),
            Expanded(flex: 2, child: Text(customer,
                style:  TextStyle(color: _textHi, fontSize: 11))),
            Expanded(flex: 1, child: Text('$items items',
                style:  TextStyle(color: _textLo, fontSize: 10))),
            Expanded(flex: 2, child: Text('₱$amount',
                style:  TextStyle(color: _textHi, fontSize: 12, fontWeight: FontWeight.w700),
                textAlign: TextAlign.right)),
            const SizedBox(width: 8),
            Text(time, style:  TextStyle(color: _textLo, fontSize: 10)),
          ]),
        );
      }).toList()),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Low Stock Alerts (used for both store + warehouse)
// ─────────────────────────────────────────────────────────────────────────────
class _LowStockAlerts extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> data;
  const _LowStockAlerts({required this.title, required this.data});

  String _shortName(String s) {
    final clean = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length > 22 ? '${clean.substring(0, 20)}…' : clean;
  }

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
      return _Card(
        title: title, titleAccentColor: _green,
        child:  Padding(
          padding: EdgeInsets.all(8),
          child: Row(children: [
            Icon(Icons.check_circle_rounded, color: _green, size: 18),
            SizedBox(width: 8),
            Text('All items well stocked!', style: TextStyle(color: _green, fontSize: 13)),
          ]),
        ),
      );
    }

    const threshold = 10;
    return _Card(
      title: title,
      subtitle: '${data.length} item(s) need restocking',
      titleAccentColor: _amber,
      child: Column(children: data.map((item) {
        final name = _shortName((item['item_description'] as String?) ?? '');
        final qty  = _toInt(item['quantity']);
        final pct  = (qty / threshold).clamp(0.0, 1.0);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Expanded(child: Text(name,
                  style:  TextStyle(color: _textHi, fontSize: 12),
                  overflow: TextOverflow.ellipsis)),
              Text('$qty / $threshold',
                  style: TextStyle(
                      color: qty == 0 ? _red : _amber,
                      fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 4),
            ClipRRect(borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: pct, minHeight: 5, backgroundColor: Colors.white10,
                  color: qty == 0 ? _red : _amber,
                )),
          ]),
        );
      }).toList()),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Quick Actions
// ─────────────────────────────────────────────────────────────────────────────
class _QuickActions extends StatelessWidget {
  const _QuickActions();
  static  List<({Color color, IconData icon, String label})> _actions = [
    (label: 'New Order',    icon: Icons.add_shopping_cart_rounded, color: _blue),
    (label: 'Add Item',     icon: Icons.add_box_rounded,           color: _green),
    (label: 'View Reports', icon: Icons.bar_chart_rounded,         color: _amber),
    (label: 'Manage Users', icon: Icons.people_rounded,            color: _red),
  ];

  @override
  Widget build(BuildContext context) => _Card(
    title: 'Quick Actions',
    child: LayoutBuilder(builder: (ctx, constraints) {
      final count = constraints.maxWidth > 500 ? 4 : 2;
      return GridView.count(
        crossAxisCount: count, shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 2.2,
        children: _actions.map((a) => GestureDetector(
          onTap: () {},
          child: Container(
            decoration: BoxDecoration(
              color: a.color.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: a.color.withOpacity(0.25)),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(a.icon, color: a.color, size: 18),
              const SizedBox(width: 8),
              Text(a.label, style: TextStyle(color: a.color, fontSize: 13, fontWeight: FontWeight.w600)),
            ]),
          ),
        )).toList(),
      );
    }),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Reusable card shell
// ─────────────────────────────────────────────────────────────────────────────
class _Card extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Color? titleAccentColor;
  final Widget child;
  const _Card({required this.title, this.subtitle, this.titleAccentColor, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        if (titleAccentColor != null) ...[
          Icon(Icons.warning_amber_rounded, color: titleAccentColor, size: 16),
          const SizedBox(width: 6),
        ],
        Text(title, style: TextStyle(
            color: titleAccentColor ?? _textHi, fontSize: 15, fontWeight: FontWeight.w700)),
      ]),
      if (subtitle != null) ...[
        const SizedBox(height: 2),
        Text(subtitle!, style:  TextStyle(color: _textLo, fontSize: 12)),
      ],
      const SizedBox(height: 16),
      child,
    ]),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Sidebar item
// ─────────────────────────────────────────────────────────────────────────────
class _SidebarItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool showLabel;   // ← add this
  final VoidCallback onTap;

  const _SidebarItem({
    required this.icon, required this.label,
    required this.selected, required this.onTap,
    this.showLabel = true,   // ← default true
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      decoration: BoxDecoration(
        color: selected ? _blue.withOpacity(0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: selected ? _blue.withOpacity(0.3) : Colors.transparent),
      ),
      child: Row(children: [
        Icon(icon, color: selected ? _blue : _textLo, size: 20),
        if (showLabel) ...[
          const SizedBox(width: 12),
          Text(label, style: TextStyle(
            color: selected ? _blue : _textLo,
            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
            fontSize: 14,
          )),
        ],
      ]),
    ),
  );
}
// ─────────────────────────────────────────────────────────────────────────────
// Error view
// ─────────────────────────────────────────────────────────────────────────────
class _ErrorView extends StatelessWidget {
  final String message; final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(32),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
       Icon(Icons.cloud_off_rounded, color: _textLo, size: 48),
      const SizedBox(height: 16),
      Text(message, style:  TextStyle(color: _textLo, fontSize: 13), textAlign: TextAlign.center),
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

// ─────────────────────────────────────────────────────────────────────────────
// Placeholder tabs
// ─────────────────────────────────────────────────────────────────────────────
class _PlaceholderTab extends StatelessWidget {
  final String title;
  const _PlaceholderTab({required this.title});
  @override
  Widget build(BuildContext context) => Center(child: Column(
      mainAxisSize: MainAxisSize.min, children: [
     Icon(Icons.construction_rounded, color: _textLo, size: 48),
    const SizedBox(height: 12),
    Text('$title screen coming soon', style:  TextStyle(color: _textLo, fontSize: 16)),
  ]));
}