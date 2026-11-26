import 'package:supabase_flutter/supabase_flutter.dart';

typedef PaymentAction =
    Future<Map<String, dynamic>> Function(Map<String, dynamic> payload);

Future<Map<String, dynamic>> invokePayment(Map<String, dynamic> payload) async {
  final response = await Supabase.instance.client.functions
      .invoke('payments', body: payload)
      .timeout(const Duration(seconds: 35));
  return Map<String, dynamic>.from(response.data as Map);
}

class MyFatoorahService {
  const MyFatoorahService({this.invoke = invokePayment});

  final PaymentAction invoke;

  Future<({String id, Uri url})> createInvoice(
    String productId,
    String platform,
  ) async {
    final data = await invoke({
      'action': 'mf_create',
      'product_id': productId,
      'method': 'all',
      'platform': platform,
    });
    final id = data['payment_id'];
    final url = Uri.tryParse(data['url']?.toString() ?? '');
    if (data['ok'] != true ||
        id is! String ||
        id.isEmpty ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty) {
      throw const FormatException('Invalid checkout response');
    }
    return (id: id, url: url);
  }

  Future<String> status(String id) async {
    final data = await invoke({'action': 'mf_status', 'payment_id': id});
    final status = data['status'];
    if (data['ok'] != true || status is! String) {
      throw const FormatException('Invalid payment status');
    }
    return status;
  }
}
