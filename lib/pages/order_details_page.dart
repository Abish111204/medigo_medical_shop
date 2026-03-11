import 'package:flutter/material.dart';
import 'package:medigo_shop/main.dart';
import 'package:medigo_shop/services/audit_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';

class OrderDetailsPage extends StatefulWidget {
  final Map<String, dynamic> order;
  const OrderDetailsPage({super.key, required this.order});

  @override
  State<OrderDetailsPage> createState() => _OrderDetailsPageState();
}

class _OrderDetailsPageState extends State<OrderDetailsPage> {
  List<Map<String, dynamic>> _items = [];
  bool _isLoading = true;
  String _currentStatus = '';
  
  // Prescription Data
  String? _prescriptionFullUrl;
  bool _isPdf = false;

  @override
  void initState() {
    super.initState();
    _currentStatus = widget.order['status'] ?? 'Pending';
    _resolvePrescription();
    _fetchOrderItems();
  }

  void _resolvePrescription() {
    final path = widget.order['prescription_url'];
    if (path != null && path.toString().isNotEmpty) {
      final url = supabase.storage.from('prescriptions').getPublicUrl(path);
      setState(() {
        _prescriptionFullUrl = url;
        _isPdf = path.toString().toLowerCase().endsWith('.pdf');
      });
    }
  }

  Future<void> _fetchOrderItems() async {
    try {
      final data = await supabase
          .from('order_items')
          .select()
          .eq('order_id', widget.order['id']);
      
      if (mounted) setState(() { _items = List<Map<String, dynamic>>.from(data); _isLoading = false; });
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _updateStatus(String status) async {
    await supabase.from('orders').update({'status': status}).eq('id', widget.order['id']);
    await AuditService.logAction('ORDER_UPDATE', {'id': widget.order['id'], 'status': status});
    setState(() => _currentStatus = status);
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Order marked as $status")));
  }

  Future<void> _makePhoneCall(String phoneNumber) async {
    final Uri launchUri = Uri(scheme: 'tel', path: phoneNumber);
    if (await canLaunchUrl(launchUri)) {
      await launchUrl(launchUri);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.order['profiles'] ?? {};
    final customerName = "${profile['first_name'] ?? 'Guest'} ${profile['last_name'] ?? ''}".trim();
    final customerPhone = profile['phone_number'] ?? 'N/A';
    final address = widget.order['delivery_address'] ?? 'Counter Pickup / No Address';
    final note = widget.order['description'];
    final totalAmount = widget.order['total_amount'] ?? 0;
    final paymentMethod = widget.order['payment_method'] ?? 'COD';
    final date = DateFormat('MMM d, yyyy • h:mm a').format(DateTime.parse(widget.order['created_at']));

    // Status Color Logic
    Color statusColor = Colors.blue;
    if (_currentStatus == 'Pending') statusColor = Colors.orange;
    if (_currentStatus == 'Cancelled') statusColor = Colors.red;
    if (_currentStatus == 'Delivered') statusColor = Colors.green;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(title: const Text("Order Details"), elevation: 0),
      body: _isLoading 
          ? const Center(child: CircularProgressIndicator()) 
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. STATUS HEADER
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: statusColor.withOpacity(0.3)),
                    ),
                    child: Column(
                      children: [
                        Text("Status: $_currentStatus".toUpperCase(), style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(height: 4),
                        Text("Order #${widget.order['id']} • $date", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                  
                  const SizedBox(height: 20),

                  // 2. CUSTOMER DETAILS
                  const Text("Customer Details", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const CircleAvatar(child: Icon(Icons.person)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(customerName.isEmpty ? "Unknown User" : customerName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                    const SizedBox(height: 4),
                                    Text(customerPhone, style: const TextStyle(color: Colors.grey)),
                                  ],
                                ),
                              ),
                              if (customerPhone != 'N/A')
                                IconButton(
                                  icon: const Icon(Icons.call, color: Colors.green),
                                  onPressed: () => _makePhoneCall(customerPhone),
                                )
                            ],
                          ),
                          const Divider(),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.location_on, color: Colors.grey, size: 20),
                              const SizedBox(width: 8),
                              Expanded(child: Text(address, style: const TextStyle(height: 1.3))),
                            ],
                          ),
                          if (note != null && note.toString().isNotEmpty && note != 'Manual Prescription Upload')
                            Padding(
                              padding: const EdgeInsets.only(top: 8.0),
                              child: Row(
                                children: [
                                  const Icon(Icons.note, color: Colors.amber, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text("Note: $note", style: const TextStyle(fontStyle: FontStyle.italic))),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 3. ORDER ITEMS
                  const Text("Ordered Items", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.grey.shade200)),
                    child: Column(
                      children: [
                        if (_items.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(20),
                            child: Text("No items listed. Check prescription below.", style: TextStyle(color: Colors.grey)),
                          )
                        else
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: _items.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (ctx, i) {
                              final item = _items[i];
                              final price = item['price'] ?? 0;
                              final qty = item['quantity'] ?? 1;
                              final total = price * qty;
                              return ListTile(
                                title: Text(item['product_name'] ?? 'Unknown Item', style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text("₹$price x $qty"),
                                trailing: Text("₹$total", style: const TextStyle(fontWeight: FontWeight.bold)),
                              );
                            },
                          ),
                        // Total Footer
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12))),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text("Payment: $paymentMethod", style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.bold)),
                              Text("Total: ₹$totalAmount", style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green)),
                            ],
                          ),
                        )
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // 4. PRESCRIPTION (If Any)
                  if (_prescriptionFullUrl != null) ...[
                    const Text("Prescription File", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: () => launchUrl(Uri.parse(_prescriptionFullUrl!), mode: LaunchMode.externalApplication),
                      child: Container(
                        height: 200,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: _isPdf 
                          ? const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.picture_as_pdf, size: 50, color: Colors.red), SizedBox(height: 8), Text("Tap to View PDF")])
                          : ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(_prescriptionFullUrl!, fit: BoxFit.cover)),
                      ),
                    ),
                    const SizedBox(height: 30),
                  ],

                  // 5. ACTION BUTTONS
                  if (_currentStatus == 'Pending')
                    Row(
                      children: [
                        Expanded(child: OutlinedButton(
                          onPressed: () => _updateStatus('Cancelled'), 
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), side: const BorderSide(color: Colors.red), foregroundColor: Colors.red),
                          child: const Text("REJECT ORDER"),
                        )),
                        const SizedBox(width: 16),
                        Expanded(child: ElevatedButton(
                          onPressed: () => _updateStatus('Confirmed'), 
                          style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), backgroundColor: Colors.green, foregroundColor: Colors.white),
                          child: const Text("ACCEPT ORDER"),
                        )),
                      ],
                    ),
                  
                  if (_currentStatus == 'Confirmed')
                    SizedBox(width: double.infinity, child: ElevatedButton(
                      onPressed: () => _updateStatus('Shipped'),
                      style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), backgroundColor: Colors.blue, foregroundColor: Colors.white),
                      child: const Text("MARK AS SHIPPED"),
                    )),

                  if (_currentStatus == 'Shipped')
                    SizedBox(width: double.infinity, child: ElevatedButton(
                      onPressed: () => _updateStatus('Delivered'),
                      style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), backgroundColor: Colors.teal, foregroundColor: Colors.white),
                      child: const Text("COMPLETE DELIVERY"),
                    )),
                    
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }
}