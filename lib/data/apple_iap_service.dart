import 'dart:async';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'myfatoorah_service.dart' show invokePayment;

/// معرفات باقات الشراء داخل التطبيق لمتجر أبل (StoreKit)
class AppleIapProducts {
  static const String coins500 = 'com.faisal.koutbo4.coins_500';
  static const String coins1000 = 'com.faisal.koutbo_4.coins_1000';
  static const String coins5000 = 'com.faisal.koutbo_4.coins_5000';
  static const String coins15000 = 'com.faisal.koutbo_4.coins_15000';
  static const String coins50000 = 'com.faisal.koutbo_4.coins_50000';

  static const Set<String> allIds = {
    coins500,
    coins1000,
    coins5000,
    coins15000,
    coins50000,
    'com.faisal.koutbo4.coins_1000',
    'com.faisal.koutbo4.coins_5000',
    'com.faisal.koutbo4.coins_15000',
    'com.faisal.koutbo4.coins_50000',
    'com.faisal.koutbo_4.coins_500',
    'com.koutbo4.coins_500',
    'com.koutbo4.coins_1000',
    'com.koutbo4.coins_5000',
    'com.koutbo4.coins_15000',
    'com.koutbo4.coins_50000',
  };

  /// خريطة تحويل معرف المنتج إلى عدد النقاط الإجمالي (شاملاً البونص)
  static int coinsForProduct(String productId) {
    if (productId.endsWith('coins_500')) return 500;
    if (productId.endsWith('coins_1000')) return 1000;
    if (productId.endsWith('coins_5000')) return 5500; // 5000 + 500
    if (productId.endsWith('coins_15000')) return 17500; // 15000 + 2500
    if (productId.endsWith('coins_50000')) return 65000; // 50000 + 15000
    return 0;
  }
}

/// نتيجة عملية الشراء عبر أبل
class ApplePurchaseResult {
  const ApplePurchaseResult({
    required this.isSuccess,
    this.message,
    this.productId,
    this.transactionId,
    this.newBalance,
    this.pending = false,
  });

  final bool isSuccess;
  final String? message;
  final String? productId;
  final String? transactionId;
  final int? newBalance;
  final bool pending;
}

class AppleIapService {
  AppleIapService({required SupabaseClient client}) : _db = client;

  static AppleIapService? instance;
  final SupabaseClient _db;
  final InAppPurchase _iap = InAppPurchase.instance;
  final Map<String, ProductDetails> _products = {};
  final Set<String> _verifying = {};
  final Set<String> _pendingProducts = {};
  Future<void>? _initializing;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  bool _purchaseInProgress = false;

  void Function(ApplePurchaseResult)? onPurchaseCompleted;

  bool get purchaseInProgress => _purchaseInProgress;
  bool canBuy(String id) =>
      !_purchaseInProgress && !_pendingProducts.contains(id);
  Map<String, ProductDetails> get products => Map.unmodifiable(_products);

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    _subscription ??= _iap.purchaseStream.listen(
      (items) => unawaited(_process(items)),
      onError: (Object error) {
        _purchaseInProgress = false;
        _notify('تعذر الاتصال بمتجر Apple. جرّب تحديث المتجر.');
      },
    );
    await refreshProducts();
    await retryUnfinished();
  }

  Future<void> refreshProducts() async {
    try {
      if (!await _iap.isAvailable()) return;
      final response = await _iap.queryProductDetails(AppleIapProducts.allIds);
      if (response.error != null) return;
      _products
        ..clear()
        ..addEntries(response.productDetails.map((p) => MapEntry(p.id, p)));
    } catch (_) {
      // The refresh button can retry transient StoreKit failures.
    }
  }

  Future<bool> buyProduct(String productId) async {
    final user = _db.auth.currentUser;
    final product = _products[productId];
    if (!canBuy(productId) ||
        user == null ||
        user.isAnonymous ||
        product == null) {
      return false;
    }
    _purchaseInProgress = true;
    try {
      final started = await _iap.buyConsumable(
        purchaseParam: PurchaseParam(
          productDetails: product,
          applicationUserName: user.id,
        ),
      );
      if (!started) _purchaseInProgress = false;
      return started;
    } catch (_) {
      _purchaseInProgress = false;
      return false;
    }
  }

  Future<void> _process(List<PurchaseDetails> items) async {
    for (final item in items) {
      switch (item.status) {
        case PurchaseStatus.pending:
          _pendingProducts.add(item.productID);
          _purchaseInProgress = false;
          _notify('الشراء بانتظار موافقة Apple.', pending: true);
        case PurchaseStatus.canceled:
          _pendingProducts.remove(item.productID);
          _purchaseInProgress = false;
          await _complete(item);
          _notify('تم إلغاء الشراء.');
        case PurchaseStatus.error:
          _pendingProducts.remove(item.productID);
          _purchaseInProgress = false;
          await _complete(item);
          _notify('تعذر إتمام الشراء من Apple.');
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          _pendingProducts.remove(item.productID);
          final id = item.purchaseID;
          if (id == null || id.isEmpty) {
            _purchaseInProgress = false;
            _notify('رقم المعاملة غير متاح. حدّث المتجر لإعادة المحاولة.');
            continue;
          }
          await _verify(
            id,
            item.productID,
            item.verificationData.serverVerificationData,
            () => _complete(item),
          );
      }
    }
  }

  Future<void> retryUnfinished() async {
    final user = _db.auth.currentUser;
    if (user == null || user.isAnonymous) return;
    try {
      for (final tx in await SK2Transaction.unfinishedTransactions()) {
        if (_db.auth.currentUser?.id != user.id) break;
        if (tx.appAccountToken != null &&
            tx.appAccountToken!.toLowerCase() != user.id) {
          continue;
        }
        final id = int.tryParse(tx.id);
        if (id == null) continue;
        await _verify(
          tx.id,
          tx.productId,
          tx.receiptData ?? '',
          () => SK2Transaction.finish(id),
        );
      }
    } catch (_) {
      // StoreKit keeps uncompleted transactions for the next retry.
    }
  }

  Future<void> _verify(
    String id,
    String productId,
    String signedData,
    Future<void> Function() finish,
  ) async {
    if (!_verifying.add(id)) return;
    final user = _db.auth.currentUser;
    try {
      if (user == null || user.isAnonymous) return;
      final result = await invokePayment({
        'action': 'apple_verify',
        'product_id': productId,
        'transaction_id': id,
        'verification_data': signedData,
      });
      if (result['ok'] != true || result['status'] != 'paid') {
        throw const FormatException('Purchase not credited');
      }
      try {
        await finish();
      } catch (_) {
        // The server will recognize the transaction on a later retry.
      }
      _purchaseInProgress = false;
      if (_db.auth.currentUser?.id != user.id) return;
      onPurchaseCompleted?.call(
        ApplePurchaseResult(
          isSuccess: true,
          productId: productId,
          transactionId: id,
          newBalance: (result['balance'] as num?)?.toInt(),
          message: 'تم تأكيد الشراء وتحديث رصيدك.',
        ),
      );
    } on FunctionException catch (error) {
      _purchaseInProgress = false;
      if (_db.auth.currentUser?.id != user?.id) return;
      final details = error.details;
      final code = details is Map ? details['error'] : null;
      if (code == 'revoked') {
        try {
          await finish();
        } catch (_) {}
        _notify('تم استرداد هذه المعاملة لدى Apple.');
      } else if (code == 'account_mismatch') {
        _notify('افتح المتجر من حساب اللعبة المرتبط بعملية الشراء.');
      } else {
        _notify(
          'الشراء قيد التحقق. حدّث المتجر لمتابعة إضافة النقاط.',
          pending: true,
        );
      }
    } catch (_) {
      _purchaseInProgress = false;
      _notify(
        'الشراء قيد التحقق. حدّث المتجر لمتابعة إضافة النقاط.',
        pending: true,
      );
    } finally {
      _verifying.remove(id);
    }
  }

  Future<void> _complete(PurchaseDetails item) async {
    if (!item.pendingCompletePurchase) return;
    try {
      await _iap.completePurchase(item);
    } catch (_) {}
  }

  void _notify(String message, {bool pending = false}) {
    onPurchaseCompleted?.call(
      ApplePurchaseResult(isSuccess: false, message: message, pending: pending),
    );
  }
}
