import 'package:flutter/material.dart';
import 'package:medigo_shop/main.dart';
import 'package:medigo_shop/pages/products_page.dart';
import 'package:medigo_shop/pages/pos_billing_page.dart';
import 'package:medigo_shop/pages/scan_order_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  int _shopId = 0;
  String _shopName = "Loading...";
  bool _initLoading = true;

  @override
  void initState() {
    super.initState();
    _initShop();
  }

  Future<void> _initShop() async {
    try {
      final user = supabase.auth.currentUser;
      if (user == null) return;
      final shop = await supabase.from('shops').select('id, name').eq('owner_id', user.id).single();
      if (mounted) {
        setState(() {
          _shopId = shop['id'];
          _shopName = shop['name'];
          _initLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _initLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_initLoading) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    // 1. LIVE STREAMS
    final orderStream = supabase.from('orders').stream(primaryKey: ['id']).eq('shop_id', _shopId);
    final productStream = supabase.from('shop_products').stream(primaryKey: ['id']).eq('shop_id', _shopId);

    return Scaffold(
      appBar: AppBar(title: Text(_shopName, style: const TextStyle(fontWeight: FontWeight.bold))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // LIVE STATS SECTION
          StreamBuilder(
            stream: orderStream,
            builder: (context, AsyncSnapshot<List<Map<String, dynamic>>> orderSnap) {
              final orders = orderSnap.data ?? [];
              final online = orders.where((o) => o['order_type'] != 'WALK_IN').length;
              final walkin = orders.where((o) => o['order_type'] == 'WALK_IN').length;

              return StreamBuilder(
                stream: productStream,
                builder: (context, AsyncSnapshot<List<Map<String, dynamic>>> prodSnap) {
                  final products = prodSnap.data ?? [];
                  final totalStock = products.length;
                  final lowStock = products.where((p) => (p['stock_quantity'] ?? 0) < (p['min_reorder_level'] ?? 10)).length;

                  return Row(
                    children: [
                      _buildStatCard("Online Orders", "$online", Colors.purple, Icons.wifi),
                      const SizedBox(width: 8),
                      _buildStatCard("Walk-In Bills", "$walkin", Colors.green, Icons.storefront),
                      const SizedBox(width: 8),
                      _buildStatCard("Low Stock", "$lowStock", Colors.orange, Icons.warning_amber),
                    ],
                  );
                },
              );
            },
          ),

          const SizedBox(height: 24),
          const Text("Operations", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),

          Row(
            children: [
              Expanded(
                child: _buildBigButton(context, "Billing (POS)", "Walk-in Customers", Colors.green, Icons.point_of_sale, 
                  () => Navigator.push(context, MaterialPageRoute(builder: (ctx) => const PosBillingPage()))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildBigButton(context, "Inventory", "Stock & Purchases", Colors.blue, Icons.inventory_2, 
                  () => Navigator.push(context, MaterialPageRoute(builder: (ctx) => const ProductsPage()))),
              ),
            ],
          ),

          const SizedBox(height: 24),
          ListTile(
            title: const Text("Scan / Audit"),
            subtitle: const Text("Check product details via QR"),
            leading: const Icon(Icons.qr_code_scanner, color: Colors.indigo),
            tileColor: Colors.indigo.shade50,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (ctx) => const ScanOrderPage())),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(String title, String value, Color color, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
        child: Column(
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
            Text(title, style: TextStyle(fontSize: 11, color: color), textAlign: TextAlign.center, maxLines: 1),
          ],
        ),
      ),
    );
  }

  Widget _buildBigButton(BuildContext context, String title, String sub, Color color, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 120,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: color.withOpacity(0.3), blurRadius: 8, offset: const Offset(0, 4))]),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: Colors.white, size: 32),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
              Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ],
        ),
      ),
    );
  }
}