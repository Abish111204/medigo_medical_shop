import 'package:medigo_shop/main.dart';

class AuditService {
  /// Logs critical actions for compliance (HIPAA/Drug Control)
  static Future<void> logAction(String action, Map<String, dynamic> details) async {
    final user = supabase.auth.currentUser;
    if (user == null) return;

    try {
      await supabase.from('audit_logs').insert({
        'user_id': user.id,
        'action': action,
        'details': details,
        'created_at': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      print("Audit Log Failed: $e");
    }
  }
}