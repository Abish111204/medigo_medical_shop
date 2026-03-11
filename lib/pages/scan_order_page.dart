import 'package:flutter/material.dart';
import 'package:medigo_shop/main.dart'; 
import 'package:medigo_shop/pages/pos_billing_page.dart'; // Import POS Page
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ScanOrderPage extends StatefulWidget {
  const ScanOrderPage({super.key});

  @override
  State<ScanOrderPage> createState() => _ScanOrderPageState();
}

class _ScanOrderPageState extends State<ScanOrderPage> {
  bool _isScanning = true;
  bool _isLoading = true;
  
  // Inventory Cache
  List<Map<String, dynamic>> _shopInventory = [];
  
  // Results
  List<Map<String, dynamic>> _scannedItems = [];

  @override
  void initState() {
    super.initState();
    _fetchInventory();
  }

  Future<void> _fetchInventory() async {
    try {
      final userId = supabase.auth.currentUser!.id;
      final shop = await supabase.from('shops').select('id').eq('owner_id', userId).single();
      final shopId = shop['id'];

      final data = await supabase
          .from('shop_products')
          .select('id, name, stock_quantity, price')
          .eq('shop_id', shopId);
      
      setState(() {
        _shopInventory = List<Map<String, dynamic>>.from(data);
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error loading inventory: $e")));
      }
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (!_isScanning) return;
    
    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
      final String rawData = barcodes.first.rawValue!;
      _processQrData(rawData);
    }
  }

  // --- CHANGED: Advanced Parsing Logic ---
  void _processQrData(String data) {
    setState(() => _isScanning = false); 

    List<Map<String, dynamic>> results = [];
    List<String> rawItems = [];

    // 1. Split Data
    if (data.contains('|')) {
      final parts = data.split('|');
      for (var part in parts) {
        if (part.startsWith('Rx:')) {
          rawItems = part.substring(3).split(',');
        }
      }
    } else {
      rawItems = data.split(RegExp(r'[\n,]'));
    }

    // 2. Parse Each Item
    for (var rawItem in rawItems) {
      String itemStr = rawItem.trim();
      if (itemStr.isEmpty) continue;

      String name = itemStr;
      String strength = "N/A";
      int qty = 1;

      // Regex: Name<Strength>[Qty]
      final RegExp regex = RegExp(r'^(.*?)<([^>]+)>\[([^\]]+)\]$');
      final match = regex.firstMatch(itemStr);

      if (match != null) {
        name = match.group(1)?.trim() ?? itemStr;
        strength = match.group(2)?.trim() ?? "N/A";
        qty = int.tryParse(match.group(3)?.trim() ?? "1") ?? 1;
      } else {
        // Fallback cleanup
        name = itemStr.replaceAll(RegExp(r'\(.*?\)'), '').trim();
      }

      // 3. Match with Inventory
      Map<String, dynamic>? matchProduct;
      try {
        final searchName = name.toLowerCase();
        matchProduct = _shopInventory.firstWhere(
          (p) {
            final pName = p['name'].toString().toLowerCase();
            return pName.contains(searchName) || searchName.contains(pName);
          },
        );
      } catch (e) {
        matchProduct = null;
      }

      results.add({
        'name': name,
        'strength': strength,
        'prescribed_qty': qty,
        'is_available': matchProduct != null && (matchProduct['stock_quantity'] as int) > 0,
        'stock': matchProduct != null ? matchProduct['stock_quantity'] : 0,
        'price': matchProduct != null ? matchProduct['price'] : 0.0,
        'product_id': matchProduct?['id'],
        'matched_name': matchProduct?['name'],
        'is_picked': matchProduct != null && (matchProduct['stock_quantity'] as int) > 0, // Auto-select available
      });
    }

    setState(() {
      _scannedItems = results;
    });
  }

  void _resetScanner() {
    setState(() {
      _scannedItems = [];
      _isScanning = true;
    });
  }

  // --- CHANGED: Navigate to POS Page ---
  void _goToBilling() {
    // Filter only picked and available items
    final selected = _scannedItems.where((i) => i['is_picked'] == true && i['product_id'] != null).toList();
    
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("No items selected for billing")));
      return;
    }

    // Map to Cart Format expected by PosBillingPage
    final List<Map<String, dynamic>> cartItems = selected.map((item) {
      return {
        'id': item['product_id'],
        'name': item['matched_name'] ?? item['name'],
        'price': item['price'],
        'qty': item['prescribed_qty'], // Use prescribed quantity!
        'max_stock': item['stock']
      };
    }).toList();

    Navigator.push(
      context, 
      MaterialPageRoute(builder: (context) => PosBillingPage(prefilledCart: cartItems))
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Scan Prescription"),
        actions: [
          if (!_isScanning)
            IconButton(onPressed: _resetScanner, icon: const Icon(Icons.qr_code_scanner), tooltip: "Scan Again"),
        ],
      ),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator())
        : _isScanning 
          ? _buildScannerView() 
          : _buildChecklistView(),
    );
  }

  Widget _buildScannerView() {
    return Stack(
      children: [
        MobileScanner(onDetect: _onDetect),
        Center(
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.green, width: 4),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        const Positioned(
          bottom: 50,
          left: 0, right: 0,
          child: Text("Align QR Code within frame", textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16, backgroundColor: Colors.black54)),
        )
      ],
    );
  }

  Widget _buildChecklistView() {
    if (_scannedItems.isEmpty) {
      return const Center(child: Text("No items found."));
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          color: Colors.blue.shade50,
          child: Row(
            children: [
              const Icon(Icons.receipt_long, color: Colors.blue),
              const SizedBox(width: 12),
              Expanded(child: Text("Prescription Items (${_scannedItems.length})", style: const TextStyle(fontWeight: FontWeight.bold))),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: _scannedItems.length,
            separatorBuilder: (ctx, i) => const Divider(),
            itemBuilder: (ctx, i) {
              final item = _scannedItems[i];
              final bool isAvailable = item['is_available'];
              final bool isPicked = item['is_picked'];

              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Checkbox(
                  value: isPicked,
                  activeColor: Colors.green,
                  onChanged: isAvailable ? (val) => setState(() => _scannedItems[i]['is_picked'] = val) : null,
                ),
                title: Text(
                  "${item['name']} (${item['strength']})", // Show Strength
                  style: TextStyle(fontWeight: FontWeight.bold, color: isAvailable ? Colors.black : Colors.grey),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isAvailable) 
                      Text("Matched: ${item['matched_name']}", style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                    Row(
                      children: [
                        Text("Prescribed Qty: ${item['prescribed_qty']}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                        const SizedBox(width: 10),
                        if(isAvailable)
                          Text("Price: ₹${item['price']}", style: const TextStyle(color: Colors.green))
                        else
                          const Text("Out of Stock", style: TextStyle(color: Colors.red)),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          child: ElevatedButton.icon(
            onPressed: _goToBilling,
            icon: const Icon(Icons.shopping_cart_checkout),
            label: const Text("PROCEED TO BILLING"),
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(double.infinity, 50),
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
            ),
          ),
        )
      ],
    );
  }
}