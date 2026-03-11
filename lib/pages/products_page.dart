import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'; 
import 'package:flutter/material.dart';
import 'package:medigo_shop/main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_animate/flutter_animate.dart';

class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key});

  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  int? _shopId;
  List<Map<String, dynamic>> _products = [];
  bool _isLoading = true;
  StreamSubscription? _productSubscription;

  final List<String> _categories = [
    'Tablets', 'Syrups', 'Injections', 'Surgicals', 'Wellness', 'Baby Care', 'Other'
  ];

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _productSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initData() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;

    try {
      // 1. Get Shop ID
      final shop = await supabase.from('shops').select('id').eq('owner_id', user.id).single();
      _shopId = shop['id'];

      // 2. Initial Fetch (Fast Load)
      final initialData = await supabase
          .from('shop_products')
          .select()
          .eq('shop_id', _shopId!)
          .order('name');
      
      if (mounted) {
        setState(() {
          _products = List<Map<String, dynamic>>.from(initialData);
          _isLoading = false;
        });
      }

      // 3. Start Live Listener (Keeps it in sync with POS/Orders)
      _productSubscription = supabase
          .from('shop_products')
          .stream(primaryKey: ['id'])
          .eq('shop_id', _shopId!)
          .order('name')
          .listen((data) {
            if (mounted) {
              setState(() {
                _products = List<Map<String, dynamic>>.from(data);
              });
            }
          });

    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // --- SMART DELETE (Instant) ---
  Future<void> _deleteProduct(int id, String name) async {
    bool? confirm = await showDialog(
      context: context, 
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Item?"),
        content: Text("Are you sure you want to delete '$name'?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true), 
            style: TextButton.styleFrom(foregroundColor: Colors.red), 
            child: const Text("Delete")
          ),
        ],
      )
    );

    if (confirm != true) return;

    // OPTIMISTIC DELETE: Remove from UI immediately
    final backupList = List<Map<String, dynamic>>.from(_products);
    setState(() {
      _products.removeWhere((p) => p['id'] == id);
    });

    try {
      await supabase.from('shop_products').delete().eq('id', id);
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Product deleted."), backgroundColor: Colors.red));
    } on PostgrestException catch(e) {
      // Restore if failed (Foreign Key Error)
      setState(() => _products = backupList);

      if (e.code == '23503') {
        if(mounted) {
          bool? forceDelete = await showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text("Item in Sales History"),
              content: const Text("This item was sold previously. Unlink from history and delete permanently?"),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Cancel")),
                ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, true), 
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
                  child: const Text("Unlink & Delete"),
                ),
              ],
            ),
          );

          if (forceDelete == true) {
            // Unlink & Retry Delete
            await supabase.from('order_items').update({'product_id': null}).eq('product_id', id);
            await supabase.from('shop_products').delete().eq('id', id);
            setState(() { _products.removeWhere((p) => p['id'] == id); }); // Ensure removed
            if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Item unlinked and deleted."), backgroundColor: Colors.orange));
          }
        }
      } else {
        if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: ${e.message}")));
      }
    } catch(e) {
      setState(() => _products = backupList); // Restore
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
    }
  }

  // --- ADD / EDIT DIALOG ---
  void _showProductDialog({Map<String, dynamic>? product}) {
    final isEdit = product != null;
    final nameCtrl = TextEditingController(text: product?['name']);
    final genericCtrl = TextEditingController(text: product?['generic_name']);
    final priceCtrl = TextEditingController(text: product != null ? product['price'].toString() : '');
    final stockCtrl = TextEditingController(text: product != null ? product['stock_quantity'].toString() : '');
    
    String selectedCategory = product?['category'] ?? 'Tablets';
    if (!_categories.contains(selectedCategory)) selectedCategory = 'Other';

    bool isRx = product?['is_prescription_required'] ?? false;
    String? imageUrl = product?['image_url'];
    
    File? newImageFile;
    Uint8List? newImageBytes; 
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          
          Future<void> pickImage() async {
            final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
            if (res != null) {
              setDialogState(() {
                if (kIsWeb) newImageBytes = res.files.single.bytes;
                else if (res.files.single.path != null) newImageFile = File(res.files.single.path!);
              });
            }
          }

          Future<void> save() async {
            if (nameCtrl.text.isEmpty || priceCtrl.text.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Name and Price are required")));
              return;
            }
            setDialogState(() => isSaving = true);
            
            try {
              // 1. Upload Image
              if (newImageFile != null || newImageBytes != null) {
                final fileName = '${DateTime.now().millisecondsSinceEpoch}.jpg';
                final path = 'product_images/$fileName';
                if (kIsWeb && newImageBytes != null) {
                   await supabase.storage.from('shop_images').uploadBinary(path, newImageBytes!, fileOptions: const FileOptions(contentType: 'image/jpeg'));
                } else if (newImageFile != null) {
                   await supabase.storage.from('shop_images').upload(path, newImageFile!, fileOptions: const FileOptions(contentType: 'image/jpeg'));
                }
                imageUrl = supabase.storage.from('shop_images').getPublicUrl(path);
              }

              // 2. Prepare Data
              final data = {
                'shop_id': _shopId,
                'name': nameCtrl.text.trim(),
                'generic_name': genericCtrl.text.trim(),
                'category': selectedCategory,
                'price': double.tryParse(priceCtrl.text) ?? 0,
                'stock_quantity': int.tryParse(stockCtrl.text) ?? 0,
                'is_prescription_required': isRx,
                'image_url': imageUrl,
                'is_available': true,
              };

              if (isEdit) {
                // EDIT: Update DB then Local
                await supabase.from('shop_products').update(data).eq('id', product['id']);
                
                // Manual Update Local State (Faster than Stream)
                final index = _products.indexWhere((p) => p['id'] == product['id']);
                if (index != -1 && mounted) {
                  setState(() {
                    _products[index] = {..._products[index], ...data};
                  });
                }
              } else {
                // ADD: Insert and Get Returned Row
                final newRow = await supabase.from('shop_products').insert(data).select().single();
                
                // Manual Add Local State (Instant)
                if (mounted) {
                  setState(() {
                    _products.add(newRow);
                    _products.sort((a, b) => (a['name'] as String).compareTo(b['name'] as String)); // Keep sorted
                  });
                }
              }

              if(mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isEdit ? "Updated!" : "Added!"), backgroundColor: Colors.green));
              }
            } catch (e) {
              setDialogState(() => isSaving = false);
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e")));
            }
          }

          return AlertDialog(
            title: Text(isEdit ? "Edit Medicine" : "Add Medicine"),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: pickImage,
                  child: Container(
                    height: 100, width: 100,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300),
                      image: (newImageFile != null || newImageBytes != null)
                          ? DecorationImage(
                              image: kIsWeb ? MemoryImage(newImageBytes!) as ImageProvider : FileImage(newImageFile!), 
                              fit: BoxFit.cover
                            )
                          : (imageUrl != null ? DecorationImage(image: NetworkImage(imageUrl!), fit: BoxFit.cover) : null),
                    ),
                    child: (newImageFile == null && newImageBytes == null && imageUrl == null)
                        ? const Icon(Icons.add_a_photo, color: Colors.grey) : null,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: "Brand Name")),
                const SizedBox(height: 10),
                TextField(controller: genericCtrl, decoration: const InputDecoration(labelText: "Generic Name")),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: TextField(controller: priceCtrl, decoration: const InputDecoration(labelText: "Price (₹)"), keyboardType: TextInputType.number)),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: stockCtrl, decoration: const InputDecoration(labelText: "Stock Qty"), keyboardType: TextInputType.number)),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: selectedCategory,
                  items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setDialogState(() => selectedCategory = v!),
                ),
                SwitchListTile(title: const Text("Rx Required?"), value: isRx, onChanged: (v) => setDialogState(() => isRx = v)),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
              ElevatedButton(onPressed: isSaving ? null : save, child: Text(isSaving ? "Saving..." : "Save")),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    return Scaffold(
      appBar: AppBar(title: const Text("Inventory"), elevation: 0),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showProductDialog(),
        label: const Text("Add"),
        icon: const Icon(Icons.add),
        backgroundColor: Theme.of(context).primaryColor,
      ),
      body: _products.isEmpty 
          ? const Center(child: Text("No items in inventory."))
          : GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, 
                childAspectRatio: 0.70,
                crossAxisSpacing: 10, 
                mainAxisSpacing: 10
              ),
              itemCount: _products.length,
              itemBuilder: (ctx, i) {
                final p = _products[i];
                final stock = p['stock_quantity'] ?? 0;
                // ALERT: Red if stock < 10
                final isLow = stock < 10;
                final imgUrl = p['image_url'];

                return GestureDetector(
                  onTap: () => _showProductDialog(product: p),
                  child: Card(
                    color: isLow ? Colors.red.shade50 : Colors.white,
                    elevation: 3,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: isLow ? const BorderSide(color: Colors.red, width: 1.5) : BorderSide.none
                    ),
                    child: Stack(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Container(
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                ),
                                child: imgUrl != null 
                                    ? ClipRRect(
                                        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                                        child: Image.network(imgUrl, fit: BoxFit.cover, errorBuilder: (_,__,___) => const Icon(Icons.medication)),
                                      )
                                    : const Icon(Icons.medication, size: 40, color: Colors.grey),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text("₹${p['price']}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                                      Text(
                                        isLow ? "Low: $stock" : "Qty: $stock",
                                        style: TextStyle(
                                          fontSize: 12, 
                                          fontWeight: FontWeight.bold,
                                          color: isLow ? Colors.red : Colors.grey.shade700
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        // DELETE BUTTON
                        Positioned(
                          top: 4, right: 4,
                          child: InkWell(
                            onTap: () => _deleteProduct(p['id'], p['name']),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                              child: const Icon(Icons.delete, color: Colors.red, size: 18),
                            ),
                          ),
                        )
                      ],
                    ),
                  ),
                ).animate().fadeIn().scale(delay: (i * 20).ms);
              },
            ),
    );
  }
}