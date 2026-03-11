import 'package:flutter/material.dart';
import 'package:medigo_shop/main.dart';
import 'package:intl/intl.dart';

class SalesStatisticsPage extends StatefulWidget {
  const SalesStatisticsPage({super.key});

  @override
  State<SalesStatisticsPage> createState() => _SalesStatisticsPageState();
}

class _SalesStatisticsPageState extends State<SalesStatisticsPage> {
  String _filter = 'Today'; // Today, Week, Month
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
      
      // Calculate Date Range
      final now = DateTime.now();
      DateTime startDate;
      
      if (_filter == 'Today') {
        startDate = DateTime(now.year, now.month, now.day);
      } else if (_filter == 'Week') {
        startDate = now.subtract(const Duration(days: 7));
      } else {
        startDate = now.subtract(const Duration(days: 30));
      }

      // Fetch Orders
      final orders = await supabase
          .from('orders')
          .select('id, total_amount, created_at')
          .eq('shop_id', shop['id'])
          .neq('status', 'Cancelled') // Only valid orders
          .gte('created_at', startDate.toIso8601String());

      double revenue = 0;
      List<int> orderIds = [];
      
      for (var o in orders) {
        revenue += (o['total_amount'] as num).toDouble();
        orderIds.add(o['id']);
      }

      // Fetch Top Products (if any orders exist)
      Map<String, int> productCounts = {};
      if (orderIds.isNotEmpty) {
        final items = await supabase
            .from('order_items')
            .select('product_name, quantity')
            .inFilter('order_id', orderIds);
            
        for (var item in items) {
          final name = item['product_name'] as String;
          final qty = item['quantity'] as int;
          productCounts[name] = (productCounts[name] ?? 0) + qty;
        }
      }

      // Sort Products
      final sortedProducts = productCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value)); // Descending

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
    return Scaffold(
      appBar: AppBar(title: const Text("Sales Analytics")),
      body: Column(
        children: [
          // Filter Tabs
          Container(
            padding: const EdgeInsets.all(16),
            color: Colors.white,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: ['Today', 'Week', 'Month'].map((f) {
                final isSelected = _filter == f;
                return ChoiceChip(
                  label: Text(f),
                  selected: isSelected,
                  selectedColor: Colors.blue.shade100,
                  onSelected: (val) {
                    if (val) {
                      setState(() => _filter = f);
                      _fetchStats();
                    }
                  },
                );
              }).toList(),
            ),
          ),

          if (_isLoading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Overview Cards
                  Row(
                    children: [
                      _buildStatCard("Revenue", "₹${_totalRevenue.toStringAsFixed(0)}", Colors.green, Icons.attach_money),
                      const SizedBox(width: 16),
                      _buildStatCard("Orders", "$_totalOrders", Colors.blue, Icons.shopping_bag),
                    ],
                  ),
                  const SizedBox(height: 24),
                  
                  // Top Products Section
                  const Text("Top Selling Medicines", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  
                  if (_topProducts.isEmpty)
                    const Padding(padding: EdgeInsets.all(20), child: Center(child: Text("No sales data for this period.")))
                  else
                    ..._topProducts.map((p) => Card(
                      child: ListTile(
                        leading: CircleAvatar(backgroundColor: Colors.orange.shade50, child: const Icon(Icons.medication, color: Colors.orange)),
                        title: Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                        trailing: Text("${p['count']} Sold", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                      ),
                    )),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStatCard(String title, String value, Color color, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(16)),
        child: Column(
          children: [
            Icon(icon, color: color, size: 30),
            const SizedBox(height: 8),
            Text(value, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: color)),
            Text(title, style: TextStyle(color: color.withOpacity(0.8), fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}