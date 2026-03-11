import 'package:flutter/material.dart';
import 'package:medigo_shop/main.dart';
import 'package:medigo_shop/login_page.dart'; // Needed for navigation
import 'package:flutter_animate/flutter_animate.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _isLoading = true;
  Map<String, dynamic> _shopData = {};
  final _nameCtrl = TextEditingController();
  final _placeCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  
  // Time controllers
  final _openCtrl = TextEditingController();
  final _closeCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchShopDetails();
  }

  Future<void> _fetchShopDetails() async {
    try {
      final userId = supabase.auth.currentUser!.id;
      final data = await supabase.from('shops').select().eq('owner_id', userId).single();
      
      setState(() {
        _shopData = data;
        _nameCtrl.text = data['name'] ?? '';
        _placeCtrl.text = data['place'] ?? '';
        _phoneCtrl.text = data['phone_number'] ?? '';
        _openCtrl.text = data['opening_time'] ?? '';
        _closeCtrl.text = data['closing_time'] ?? '';
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _updateShop() async {
    setState(() => _isLoading = true);
    try {
      await supabase.from('shops').update({
        'name': _nameCtrl.text,
        'place': _placeCtrl.text,
        'phone_number': _phoneCtrl.text,
        'opening_time': _openCtrl.text.isEmpty ? null : _openCtrl.text,
        'closing_time': _closeCtrl.text.isEmpty ? null : _closeCtrl.text,
      }).eq('id', _shopData['id']);

      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Shop details updated!"), backgroundColor: Colors.green));
      _fetchShopDetails();
    } catch (e) {
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red));
      setState(() => _isLoading = false);
    }
  }

  Future<void> _pickTime(TextEditingController controller) async {
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay.now());
    if (picked != null && mounted) {
      controller.text = '${picked.hour.toString().padLeft(2,'0')}:${picked.minute.toString().padLeft(2,'0')}:00';
    }
  }

  // --- LOGOUT FUNCTION ---
  Future<void> _logout() async {
    await supabase.auth.signOut();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const LoginPage()),
        (route) => false, // Clears navigation history
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Shop Profile"),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.red),
            onPressed: _logout,
            tooltip: "Logout",
          )
        ],
      ),
      body: _isLoading 
        ? const Center(child: CircularProgressIndicator()) 
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Center(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 50,
                      backgroundColor: Theme.of(context).primaryColor.withOpacity(0.1),
                      child: Icon(Icons.store, size: 50, color: Theme.of(context).primaryColor),
                    ),
                    const SizedBox(height: 16),
                    Text(_shopData['name'] ?? 'My Shop', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(20)),
                      child: Text(_shopData['type']?.toUpperCase() ?? 'SHOP', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.green.shade800)),
                    )
                  ],
                ),
              ).animate().fadeIn().scale(),

              const SizedBox(height: 32),
              
              const Text("Shop Details", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 16),
              
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Shop Name', prefixIcon: Icon(Icons.storefront))),
              const SizedBox(height: 16),
              TextField(controller: _placeCtrl, decoration: const InputDecoration(labelText: 'Location / City', prefixIcon: Icon(Icons.location_on_outlined))),
              const SizedBox(height: 16),
              TextField(controller: _phoneCtrl, decoration: const InputDecoration(labelText: 'Contact Number', prefixIcon: Icon(Icons.phone_outlined)), keyboardType: TextInputType.phone),
              
              const SizedBox(height: 24),
              const Text("Operating Hours", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 16),
              
              Row(
                children: [
                  Expanded(child: TextField(
                    controller: _openCtrl, 
                    readOnly: true, 
                    onTap: () => _pickTime(_openCtrl),
                    decoration: const InputDecoration(labelText: 'Opens At', prefixIcon: Icon(Icons.schedule))
                  )),
                  const SizedBox(width: 16),
                  Expanded(child: TextField(
                    controller: _closeCtrl, 
                    readOnly: true, 
                    onTap: () => _pickTime(_closeCtrl),
                    decoration: const InputDecoration(labelText: 'Closes At', prefixIcon: Icon(Icons.schedule))
                  )),
                ],
              ),

              const SizedBox(height: 32),
              
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _updateShop,
                  icon: const Icon(Icons.save),
                  label: const Text("Save Changes"),
                  style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                ),
              ),

              const SizedBox(height: 20),

              // Logout Button (Bottom)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout),
                  label: const Text("Logout"),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                  ),
                ),
              ),
            ],
          ),
    );
  }
}