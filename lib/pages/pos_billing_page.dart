import 'package:flutter/material.dart';
import 'package:medigo_shop/main.dart';
import 'package:medigo_shop/services/audit_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class PosBillingPage extends StatefulWidget {
  final List<Map<String, dynamic>>? prefilledCart;

  const PosBillingPage({super.key, this.prefilledCart});

  @override
  State<PosBillingPage> createState() => _PosBillingPageState();
}

class _PosBillingPageState extends State<PosBillingPage> {
  List<Map<String, dynamic>> _cart = [];
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;
  String _selectedPaymentMode = 'CASH';
  
  double get _totalAmount => _cart.fold(0, (sum, item) => sum + (item['price'] * item['qty']));

  @override
  void initState() {
    super.initState();
    if (widget.prefilledCart != null) {
      _cart = List.from(widget.prefilledCart!);
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchProducts(String query) async {
    if (query.length < 2) {
      setState(() => _searchResults = []);
      return;
    }
    setState(() => _isSearching = true);

    try {
      final user = supabase.auth.currentUser;
      if (user == null) return;
      
      final shop = await supabase.from('shops').select('id').eq('owner_id', user.id).single();
      
      final data = await supabase
          .from('shop_products')
          .select('id, name, generic_name, price, stock_quantity')
          .eq('shop_id', shop['id'])
          .or('name.ilike.%$query%,generic_name.ilike.%$query%')
          .limit(10);

      if (mounted) {
        setState(() {
          _searchResults = List<Map<String, dynamic>>.from(data);
          _isSearching = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  void _addToCart(Map<String, dynamic> product) {
    final index = _cart.indexWhere((item) => item['id'] == product['id']);
    int currentQty = index != -1 ? _cart[index]['qty'] : 0;
    
    // Check local limit first
    if (currentQty + 1 > product['stock_quantity']) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Insufficient Stock!"), backgroundColor: Colors.red));
      return;
    }

    setState(() {
      if (index != -1) {
        _cart[index]['qty']++;
      } else {
        _cart.add({
          'id': product['id'],
          'name': product['name'],
          'price': product['price'],
          'qty': 1,
          'max_stock': product['stock_quantity']
        });
      }
      _searchCtrl.clear();
      _searchResults = []; 
    });
  }

  void _showEditDialog(int index) {
    final item = _cart[index];
    final qtyCtrl = TextEditingController(text: item['qty'].toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Edit ${item['name']}"),
        content: TextField(
          controller: qtyCtrl,
          decoration: InputDecoration(labelText: "Quantity", helperText: "Max: ${item['max_stock']}"),
          keyboardType: TextInputType.number,
        ),
        actions: [
          TextButton(
            onPressed: () {
              final newQty = int.tryParse(qtyCtrl.text) ?? 1;
              if (newQty > item['max_stock']) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Exceeds Stock!"), backgroundColor: Colors.red));
                return;
              }
              setState(() => _cart[index]['qty'] = newQty);
              Navigator.pop(ctx);
            },
            child: const Text("Update"),
          )
        ],
      ),
    );
  }

  void _removeFromCart(int index) {
    setState(() => _cart.removeAt(index));
  }

  Future<void> _processCheckout() async {
    if (_cart.isEmpty) return;
    
    try {
      final user = supabase.auth.currentUser;
      final shop = await supabase.from('shops').select('id').eq('owner_id', user!.id).single();

      // 1. Create Order
      final orderRes = await supabase.from('orders').insert({
        'shop_id': shop['id'],
        'customer_id': null, 
        'total_amount': _totalAmount,
        'status': 'Delivered', 
        'order_type': 'WALK_IN',
        'payment_method': _selectedPaymentMode,
        'is_prescription_verified': true, 
        'delivery_address': 'Store Counter',
      }).select().single();

      final orderId = orderRes['id'];

      // 2. Process Items & Deduct Stock LIVE
      for (var item in _cart) {
        // Record Item
        await supabase.from('order_items').insert({
          'order_id': orderId,
          'product_id': item['id'],
          'product_name': item['name'],
          'quantity': item['qty'],
          'price': item['price']
        });

        // --- CRITICAL FIX: Fetch FRESH stock from DB to avoid sync issues ---
        final freshProd = await supabase.from('shop_products').select('stock_quantity').eq('id', item['id']).single();
        final int currentDbStock = freshProd['stock_quantity'];
        final int newStock = currentDbStock - (item['qty'] as int);

        // Update DB (Triggers Streams in other pages)
        await supabase.from('shop_products').update({'stock_quantity': newStock}).eq('id', item['id']);
      }

      await AuditService.logAction('OFFLINE_SALE', {'order_id': orderId, 'amount': _totalAmount});

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Bill Generated & Stock Updated!"), backgroundColor: Colors.green));
        setState(() => _cart.clear());
      }

    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("POS Terminal")),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                hintText: 'Search Product...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                filled: true,
                fillColor: Colors.white
              ),
              onChanged: _searchProducts,
            ),
          ),

          if (_isSearching) const LinearProgressIndicator(),
          if (_searchResults.isNotEmpty)
            Container(
              height: 150,
              color: Colors.grey.shade100,
              child: ListView.separated(
                separatorBuilder: (ctx, i) => const Divider(height: 1),
                itemCount: _searchResults.length,
                itemBuilder: (ctx, i) {
                  final p = _searchResults[i];
                  return ListTile(
                    tileColor: Colors.white,
                    title: Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text("Stock: ${p['stock_quantity']}"),
                    trailing: Text("₹${p['price']}", style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                    onTap: () => _addToCart(p),
                  );
                },
              ),
            ),

          Expanded(
            child: _cart.isEmpty 
              ? const Center(child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.shopping_cart_outlined, size: 60, color: Colors.black12),
                    SizedBox(height: 10),
                    Text("Cart is Empty", style: TextStyle(color: Colors.grey))
                  ],
                ))
              : ListView.builder(
                  itemCount: _cart.length,
                  itemBuilder: (ctx, i) {
                    final item = _cart[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      child: ListTile(
                        title: Text(item['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text("₹${item['price']} x ${item['qty']}"),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text("₹${(item['price'] * item['qty']).toStringAsFixed(0)}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            IconButton(icon: const Icon(Icons.edit, color: Colors.blue), onPressed: () => _showEditDialog(i)),
                            IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () => _removeFromCart(i)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
          ),

          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 10, offset: const Offset(0,-5))]
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("Payment Mode:", style: TextStyle(fontWeight: FontWeight.bold)),
                    DropdownButton<String>(
                      value: _selectedPaymentMode,
                      items: ['CASH','UPI','CARD'].map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
                      onChanged: (v) => setState(() => _selectedPaymentMode = v!),
                    ),
                  ],
                ),
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("Total Payable", style: TextStyle(fontSize: 18)),
                    Text("₹$_totalAmount", style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.green)),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _cart.isEmpty ? null : _processCheckout,
                    icon: const Icon(Icons.print),
                    label: const Text("COMPLETE & PRINT BILL"),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.blue, foregroundColor: Colors.white),
                  ),
                ),
              ],
            ),
          )
        ],
      ),
    );
  }
}