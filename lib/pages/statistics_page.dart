import 'package:flutter/material.dart';
import 'package:medigo_shop/main.dart';
import 'package:intl/intl.dart';

class StatisticsPage extends StatefulWidget {
  const StatisticsPage({super.key});

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Store Statistics", style: TextStyle(fontWeight: FontWeight.bold)),
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          labelColor: Theme.of(context).primaryColor,
          unselectedLabelColor: Colors.grey,
          indicatorWeight: 3,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold),
          tabs: const [
            Tab(text: "Overview"),
            Tab(text: "Sold History"),
            Tab(text: "Current Stock"),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          OverviewTab(),
          SoldHistoryTab(),
          CurrentStockTab(),
        ],
      ),
    );
  }
}

// --- TAB 1: OVERVIEW ---
class OverviewTab extends StatefulWidget {
  const OverviewTab({super.key});
  @override
  State<OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<OverviewTab> {
  String _filter = 'Today';
  bool _isLoading = true;
  double _totalRevenue = 0;
  int _totalOrders = 0;
  List<Map<String, dynamic>> _topProducts = [];

  @override
  void initState() {
    super.initState();
    _fetchStats();
  }

  Future<void> _fetchStats() async {
    setState(() => _isLoading = true);
    final user = supabase.auth.currentUser;
    if (user == null) return;

    try {
      final shop = await supabase.from('shops').select('id').eq('owner_id', user.id).single();
      
      final now = DateTime.now();
      DateTime startDate;
      
      if (_filter == 'Today') startDate = DateTime(now.year, now.month, now.day);
      else if (_filter == 'Week') startDate = now.subtract(const Duration(days: 7));
      else startDate = DateTime(now.year, now.month, 1);

      final orders = await supabase
          .from('orders')
          .select('id, total_amount')
          .eq('shop_id', shop['id'])
          .neq('status', 'Cancelled')
          .gte('created_at', startDate.toIso8601String());

      double revenue = 0;
      List<int> orderIds = [];
      for (var o in orders) {
        revenue += (o['total_amount'] as num).toDouble();
        orderIds.add(o['id']);
      }

      Map<String, int> productCounts = {};
      if (orderIds.isNotEmpty) {
        final items = await supabase.from('order_items').select('product_name, quantity').inFilter('order_id', orderIds);
        for (var item in items) {
          final name = item['product_name'] as String;
          final qty = item['quantity'] as int;
          productCounts[name] = (productCounts[name] ?? 0) + qty;
        }
      }

      final sortedProducts = productCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

      if (mounted) {
        setState(() {
          _totalRevenue = revenue;
          _totalOrders = orders.length;
          _topProducts = sortedProducts.take(5).map((e) => {'name': e.key, 'count': e.value}).toList();
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: ['Today', 'Week', 'Month'].map((f) {
            final isSelected = _filter == f;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ChoiceChip(
                label: Text(f),
                selected: isSelected,
                selectedColor: Colors.blue.shade100,
                onSelected: (val) { if (val) { setState(() => _filter = f); _fetchStats(); } },
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: _buildStatCard("Revenue", "₹${_totalRevenue.toStringAsFixed(0)}", Colors.green, Icons.currency_rupee)),
            const SizedBox(width: 12),
            Expanded(child: _buildStatCard("Orders", "$_totalOrders", Colors.blue, Icons.shopping_cart)),
          ],
        ),
        const SizedBox(height: 24),
        const Text("Top Selling Items", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        if (_topProducts.isEmpty)
          const Padding(padding: EdgeInsets.all(20), child: Center(child: Text("No sales data found.")))
        else
          ..._topProducts.map((p) => Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: CircleAvatar(backgroundColor: Colors.orange.shade50, child: Text("${p['count']}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange))),
              title: Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: const Text("Units Sold"),
            ),
          )),
      ],
    );
  }

  Widget _buildStatCard(String title, String value, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: 8),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color)),
          Text(title, style: TextStyle(color: color.withOpacity(0.8), fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

// --- TAB 2: SOLD HISTORY (FutureBuilder for Stability) ---
class SoldHistoryTab extends StatefulWidget {
  const SoldHistoryTab({super.key});
  @override
  State<SoldHistoryTab> createState() => _SoldHistoryTabState();
}

class _SoldHistoryTabState extends State<SoldHistoryTab> {
  Future<List<Map<String, dynamic>>>? _historyFuture;

  @override
  void initState() {
    super.initState();
    _historyFuture = _fetchSoldItems();
  }

  Future<List<Map<String, dynamic>>> _fetchSoldItems() async {
    final user = supabase.auth.currentUser;
    if (user == null) return [];
    try {
      final shop = await supabase.from('shops').select('id').eq('owner_id', user.id).single();
      final data = await supabase
          .from('order_items')
          .select('*, orders!inner(shop_id, created_at)') 
          .eq('orders.shop_id', shop['id'])
          .order('id', ascending: false)
          .limit(50);
      return List<Map<String, dynamic>>.from(data);
    } catch (e) { return []; }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _historyFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        final items = snapshot.data ?? [];
        if (items.isEmpty) return const Center(child: Text("No items sold yet."));

        return RefreshIndicator(
          onRefresh: () async { setState(() => _historyFuture = _fetchSoldItems()); },
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(),
            itemBuilder: (ctx, i) {
              final item = items[i];
              final dateStr = item['orders']?['created_at'];
              final date = dateStr != null ? DateFormat('MMM d, h:mm a').format(DateTime.parse(dateStr).toLocal()) : 'Unknown';
              return ListTile(
                leading: CircleAvatar(backgroundColor: Colors.green.shade50, child: const Icon(Icons.check, color: Colors.green, size: 20)),
                title: Text(item['product_name'] ?? 'Unknown', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(date),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [Text("Qty: ${item['quantity']}", style: const TextStyle(fontWeight: FontWeight.bold)), Text("₹${item['price']}", style: const TextStyle(color: Colors.green, fontSize: 12))]),
              );
            },
          ),
        );
      },
    );
  }
}

// --- TAB 3: CURRENT STOCK (LIVE STREAM) ---
class CurrentStockTab extends StatefulWidget {
  const CurrentStockTab({super.key});
  @override
  State<CurrentStockTab> createState() => _CurrentStockTabState();
}

class _CurrentStockTabState extends State<CurrentStockTab> {
  @override
  Widget build(BuildContext context) {
    final user = supabase.auth.currentUser;
    if (user == null) return const SizedBox();

    return FutureBuilder(
      future: supabase.from('shops').select('id').eq('owner_id', user.id).single(),
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final shopId = snap.data!['id'];

        return StreamBuilder(
          // LIVE STREAM from DB
          stream: supabase.from('shop_products').stream(primaryKey: ['id']).eq('shop_id', shopId).order('name'),
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final products = snapshot.data!;
            if (products.isEmpty) return const Center(child: Text("Inventory is empty."));

            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: products.length,
              itemBuilder: (ctx, i) {
                final p = products[i];
                final stock = p['stock_quantity'] ?? 0;
                final isLow = stock < 10;

                return Card(
                  elevation: 0,
                  color: isLow ? Colors.red.shade50 : Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: Colors.grey.shade200)),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text("Price: ₹${p['price']}"),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: isLow ? Colors.red : Colors.green, borderRadius: BorderRadius.circular(12)),
                      child: Text("Stock: $stock", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}