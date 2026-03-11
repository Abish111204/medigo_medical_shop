import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:medigo_shop/main.dart';
import 'package:medigo_shop/pages/order_details_page.dart';
import 'package:medigo_shop/services/audit_service.dart';

class OrdersPage extends StatefulWidget {
  const OrdersPage({super.key});

  @override
  State<OrdersPage> createState() => _OrdersPageState();
}

class _OrdersPageState extends State<OrdersPage> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int? _shopId;
  bool _isLoading = true;
  String _searchQuery = '';

  List<Map<String, dynamic>> _localOrders = [];
  StreamSubscription? _orderSubscription;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _initShopAndStream();
  }

  @override
  void dispose() {
    _orderSubscription?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _initShopAndStream() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;

    try {
      final shop = await supabase.from('shops').select('id').eq('owner_id', user.id).single();
      _shopId = shop['id'];

      _orderSubscription = supabase
          .from('orders')
          .stream(primaryKey: ['id'])
          .eq('shop_id', _shopId!)
          .order('created_at', ascending: false)
          .listen((data) {
            if (mounted) {
              setState(() {
                _localOrders = List<Map<String, dynamic>>.from(data);
                _isLoading = false;
              });
            }
          });
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // --- LOGIC TO DEDUCT STOCK ON ACCEPT ---
  Future<bool> _deductStockForOrder(int orderId) async {
    try {
      // 1. Get Items
      final items = await supabase.from('order_items').select('product_id, quantity, product_name').eq('order_id', orderId);
      
      for (var item in items) {
        final productId = item['product_id'];
        final orderQty = item['quantity'] as int;
        final name = item['product_name'];

        // 2. Get Current Stock
        final product = await supabase.from('shop_products').select('stock_quantity').eq('id', productId).single();
        final currentStock = product['stock_quantity'] as int;

        // 3. Validate
        if (currentStock < orderQty) {
          if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: Not enough stock for $name. Available: $currentStock"), backgroundColor: Colors.red));
          return false; 
        }

        // 4. Update
        await supabase.from('shop_products').update({
          'stock_quantity': currentStock - orderQty
        }).eq('id', productId);
      }
      return true;
    } catch (e) {
      return false;
    }
  }

  Future<void> _quickUpdateStatus(int orderId, String newStatus) async {
    // If Accepting, Deduct Stock FIRST
    if (newStatus == 'Confirmed') {
      final success = await _deductStockForOrder(orderId);
      if (!success) return; // Stop if stock failed
    }

    // 1. Optimistic Update (Instant UI)
    final index = _localOrders.indexWhere((o) => o['id'] == orderId);
    if (index != -1) {
      setState(() => _localOrders[index]['status'] = newStatus);
    }

    try {
      // 2. Update DB
      await supabase.from('orders').update({'status': newStatus}).eq('id', orderId);
      await AuditService.logAction('QUICK_STATUS_UPDATE', {'id': orderId, 'status': newStatus});

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Order marked as $newStatus"), backgroundColor: Colors.green, duration: const Duration(milliseconds: 800)));

        if (newStatus == 'Confirmed') {
          final fullOrder = await supabase.from('orders').select('*, profiles(*)').eq('id', orderId).single();
          if (mounted) Navigator.push(context, MaterialPageRoute(builder: (ctx) => OrderDetailsPage(order: fullOrder)));
        }
      }
    } catch (e) {
      // Revert if failed
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Update failed: $e"), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text("Incoming Orders", style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: Colors.white,
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          labelColor: Theme.of(context).primaryColor,
          unselectedLabelColor: Colors.grey,
          indicatorWeight: 3,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold),
          tabs: const [
            Tab(text: "ALL"),
            Tab(text: "TODAY"),
            Tab(text: "NEW"),
            Tab(text: "ONGOING"),
            Tab(text: "HISTORY"),
          ],
        ),
      ),
      body: _isLoading 
          ? const Center(child: CircularProgressIndicator()) 
          : Column(
              children: [
                Container(
                  color: Colors.white,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: "Search Order ID...",
                      prefixIcon: const Icon(Icons.search, color: Colors.grey),
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildOrderList(null),
                      _buildOrderList(null, todayOnly: true),
                      _buildOrderList(['Pending']),
                      _buildOrderList(['Confirmed', 'Shipped']),
                      _buildOrderList(['Delivered', 'Cancelled']),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildOrderList(List<String>? statuses, {bool todayOnly = false}) {
    final filtered = _localOrders.where((order) {
      final status = order['status'] ?? 'Pending';
      final createdString = order['created_at'];

      if (todayOnly) {
        final created = DateTime.parse(createdString).toLocal();
        final now = DateTime.now();
        if (created.year != now.year || created.month != now.month || created.day != now.day) return false;
      }
      if (statuses != null && !statuses.contains(status)) return false;
      if (_searchQuery.isNotEmpty) return order['id'].toString().contains(_searchQuery);
      return true;
    }).toList();

    if (filtered.isEmpty) return _buildEmptyState();

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: filtered.length,
      itemBuilder: (context, index) => _buildOrderCard(filtered[index]),
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> order) {
    final status = order['status'] ?? 'Pending';
    final isRx = order['prescription_url'] != null;
    final total = (order['total_amount'] ?? 0).toString();
    final time = _formatTimeAgo(order['created_at']);
    
    Color statusColor = Colors.blue;
    Color statusBg = Colors.blue.shade50;
    
    if (status == 'Pending') { statusColor = Colors.orange; statusBg = Colors.orange.shade50; }
    if (status == 'Cancelled') { statusColor = Colors.red; statusBg = Colors.red.shade50; }
    if (status == 'Delivered') { statusColor = Colors.green; statusBg = Colors.green.shade50; }

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
      color: Colors.white,
      child: InkWell(
        onTap: () async {
          final fullOrder = await supabase.from('orders').select('*, profiles(*)').eq('id', order['id']).single();
          if (mounted) Navigator.push(context, MaterialPageRoute(builder: (ctx) => OrderDetailsPage(order: fullOrder)));
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text("#${order['id']} • $time", style: TextStyle(color: Colors.grey.shade600, fontSize: 12, fontWeight: FontWeight.bold)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: statusBg, borderRadius: BorderRadius.circular(6)),
                    child: Text(status.toUpperCase(), style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 10)),
                  )
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    height: 45, width: 45,
                    decoration: BoxDecoration(color: isRx ? Colors.purple.shade50 : Colors.green.shade50, shape: BoxShape.circle),
                    child: Icon(isRx ? Icons.file_present_rounded : Icons.shopping_bag_outlined, color: isRx ? Colors.purple : Colors.green),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(isRx ? "Prescription Request" : "Cart Order", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 4),
                        Text(isRx ? "Needs Verification" : "Total: ₹$total", style: TextStyle(color: isRx ? Colors.orange : Colors.grey.shade700, fontSize: 13, fontWeight: FontWeight.w500)),
                      ],
                    ),
                  ),
                ],
              ),
              const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1)),
              if (status == 'Pending') 
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _quickUpdateStatus(order['id'], 'Cancelled'),
                        style: OutlinedButton.styleFrom(foregroundColor: Colors.red, side: BorderSide(color: Colors.red.shade200)),
                        child: const Text("Reject"),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => _quickUpdateStatus(order['id'], 'Confirmed'),
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white, elevation: 0),
                        child: const Text("Accept"),
                      ),
                    ),
                  ],
                )
              else if (status == 'Confirmed')
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final fullOrder = await supabase.from('orders').select('*, profiles(*)').eq('id', order['id']).single();
                      if (mounted) Navigator.push(context, MaterialPageRoute(builder: (ctx) => OrderDetailsPage(order: fullOrder)));
                    },
                    icon: const Icon(Icons.inventory_2, size: 18),
                    label: const Text("Process Order (Ship)"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.blue, foregroundColor: Colors.white),
                  ),
                )
              else 
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () async {
                      final fullOrder = await supabase.from('orders').select('*, profiles(*)').eq('id', order['id']).single();
                      if (mounted) Navigator.push(context, MaterialPageRoute(builder: (ctx) => OrderDetailsPage(order: fullOrder)));
                    },
                    child: const Text("View Details"),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.filter_list_off, size: 60, color: Colors.grey.shade300), const SizedBox(height: 16), Text("No orders found.", style: TextStyle(color: Colors.grey.shade500))]));
  }

  String _formatTimeAgo(String timestamp) {
    final date = DateTime.parse(timestamp);
    final diff = DateTime.now().difference(date);
    if (diff.inMinutes < 1) return "Just now";
    if (diff.inMinutes < 60) return "${diff.inMinutes}m ago";
    if (diff.inHours < 24) return "${diff.inHours}h ago";
    return "${diff.inDays}d ago";
  }
}