import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../bloc/auth_cubit.dart';
import '../core/config.dart';
import '../core/sound.dart';
import '../core/theme.dart';
import '../data/apple_iap_service.dart';
import '../data/myfatoorah_service.dart';
import 'effects.dart';
import 'widgets.dart';

/// باقة النقاط المتاحة للشراء في المتجر بالدينار الكويتي (KWD) والدولار (USD)
class CoinPackage {
  const CoinPackage({
    required this.id,
    required this.title,
    required this.matchesText,
    required this.coins,
    required this.bonus,
    required this.icon,
    this.badge,
    this.isPopular = false,
  });

  final String id;
  final String title;
  final String matchesText;
  final int coins;
  final int bonus;
  final IconData icon;
  final String? badge;
  final bool isPopular;

  int get totalCoins => coins + bonus;
}

const List<CoinPackage> kCoinPackages = [
  CoinPackage(
    id: 'com.faisal.koutbo4.coins_500',
    title: 'صرة البداية (صكة واحدة)',
    matchesText: 'صكة كاملة ٢٠ دقيقة • ٥٠٠ نقطة',
    coins: 500,
    bonus: 0,
    icon: Icons.hourglass_top_rounded,
  ),
  CoinPackage(
    id: 'com.faisal.koutbo_4.coins_1000',
    title: 'كيس النقاط (صكتان)',
    matchesText: 'صكتان كاملتان ٤٠ دقيقة • ١,٠٠٠ نقطة',
    coins: 1000,
    bonus: 0,
    icon: Icons.monetization_on_outlined,
  ),
  CoinPackage(
    id: 'com.faisal.koutbo_4.coins_5000',
    title: 'صرة الديوانية (١١ صكة)',
    matchesText: '١١ صكة (٣ ساعات و٤٠ دقيقة) • ٥,٠٠٠ + ٥٠٠ هدية',
    coins: 5000,
    bonus: 500,
    icon: Icons.savings_outlined,
    badge: 'الأكثر طلباً 🔥 (+500 بونص)',
    isPopular: true,
  ),
  CoinPackage(
    id: 'com.faisal.koutbo_4.coins_15000',
    title: 'صندوق المحترفين (٣٥ صكة)',
    matchesText: '٣٥ صكة (١١.٥ ساعة لعب) • ١٥,٠٠٠ + ٢,٥٠٠ هدية',
    coins: 15000,
    bonus: 2500,
    icon: Icons.inventory_2_outlined,
    badge: 'توفير إضافي ✨ (+2,500 بونص)',
  ),
  CoinPackage(
    id: 'com.faisal.koutbo_4.coins_50000',
    title: 'خزانة النقاط الكبرى (١٣٠ صكة)',
    matchesText: '١٣٠ صكة (أكثر من ٤٣ ساعة) • ٥٠,٠٠٠ + ١٥,٠٠٠ هدية',
    coins: 50000,
    bonus: 15000,
    icon: Icons.workspace_premium_rounded,
    badge: 'القيمة الأفضل 👑 (+15,000 بونص)',
  ),
];

/// شاشة متجر النقاط والدفع عبر ماي فاتورة (MyFatoorah KNET & Cards)
class StorePage extends StatefulWidget {
  const StorePage({super.key, this.requiredPoints});

  /// النقاط المطلوبة للغرفة إن فتح المتجر بسبب نقص الرصيد
  final int? requiredPoints;

  static Future<void> show(BuildContext context, {int? requiredPoints}) {
    return Navigator.push(
      context,
      appRoute<void>(StorePage(requiredPoints: requiredPoints)),
    );
  }

  @override
  State<StorePage> createState() => _StorePageState();
}

class _StorePageState extends State<StorePage> with WidgetsBindingObserver {
  int? _currentCoins;
  bool _loading = true;
  String? _purchasingId;

  AppleIapService? get _iap => AppleIapService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_apple) _iap?.onPurchaseCompleted = _onApplePurchaseCompleted;
    _refreshStore();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshStore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_iap?.onPurchaseCompleted == _onApplePurchaseCompleted) {
      _iap?.onPurchaseCompleted = null;
    }
    super.dispose();
  }

  void _onApplePurchaseCompleted(ApplePurchaseResult result) {
    if (!mounted) return;
    setState(() => _purchasingId = null);

    if (result.isSuccess) {
      _fetchBalance();
      context.read<AuthCubit>().refreshCoins();
      SoundService.instance.play(Sfx.win);

      showLuxuryDialog<void>(
        context: context,
        title: 'تم الشحن بنجاح!',
        icon: Icons.check_circle_rounded,
        accentColor: AppColors.goldLight,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              result.message ?? 'تم شحن النقاط في حسابك بنجاح!',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
            if (result.transactionId != null) ...[
              const SizedBox(height: 6),
              Text(
                'رقم المعاملة: ${result.transactionId}',
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ],
        ),
        actions: [
          GoldButton(
            label: 'رائع',
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      );
    } else {
      showSnack(context, result.message ?? 'تعذر إتمام عملية الدفع عبر أبل.');
    }
  }

  Future<void> _fetchBalance() async {
    setState(() => _loading = true);
    final uid = context.read<AuthCubit>().state.userId;
    if (AppConfig.isOnlineConfigured && uid != null && uid != 'local') {
      try {
        final row = await Supabase.instance.client
            .from('profiles')
            .select('coins')
            .eq('id', uid)
            .maybeSingle();
        if (!mounted || context.read<AuthCubit>().state.userId != uid) return;
        if (row != null && row['coins'] != null) {
          _currentCoins = (row['coins'] as num).toInt();
        }
      } catch (_) {}
    }
    if (mounted) setState(() => _loading = false);
  }

  bool get _apple => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _external =>
      kIsWeb ||
      (defaultTargetPlatform == TargetPlatform.android &&
          const bool.fromEnvironment('EXTERNAL_ANDROID_CHECKOUT'));
  final Map<String, num> _gatewayPrices = {};
  bool get _gatewayReady => _gatewayPrices.isNotEmpty;
  bool _refreshingInvoices = false;
  static const _gateway = MyFatoorahService();

  Future<void> _refreshStore() async {
    await _fetchBalance();
    if (!mounted) return;
    if (_apple) {
      await _iap?.refreshProducts();
      await _iap?.retryUnfinished();
    } else if (_external) {
      final uid = context.read<AuthCubit>().state.userId;
      if (uid != null && uid != 'local') {
        try {
          final catalog = await invokePayment({'action': 'catalog'});
          if (!mounted || context.read<AuthCubit>().state.userId != uid) return;
          _gatewayPrices.clear();
          final products = catalog['products'];
          if (catalog['myfatoorah'] == true && products is List) {
            for (final row in products.whereType<Map>()) {
              final id = row['product_id'];
              final price = row['kwd_price'];
              if (id is String && price is num && price > 0) {
                _gatewayPrices[id] = price;
              }
            }
          }
        } catch (_) {
          _gatewayPrices.clear();
        }
        await _refreshInvoices();
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _refreshInvoices() async {
    if (!_external || _refreshingInvoices || !mounted) return;
    final auth = context.read<AuthCubit>();
    final uid = auth.state.userId;
    if (uid == null || uid == 'local' || auth.state.isGuest) return;
    _refreshingInvoices = true;
    try {
      final rows = await Supabase.instance.client
          .from('payments')
          .select('id')
          .eq('user_id', uid)
          .eq('provider', 'myfatoorah')
          .inFilter('status', ['pending', 'failed'])
          .not('provider_ref', 'is', null)
          .order('created_at', ascending: false)
          .limit(5);
      for (final row in rows) {
        if (!mounted || auth.state.userId != uid) break;
        try {
          if (await _gateway.status(row['id'] as String) == 'paid' && mounted) {
            showSnack(context, 'تم تأكيد الدفع وإضافة النقاط.');
          }
        } catch (_) {}
      }
      if (mounted && auth.state.userId == uid) {
        await auth.refreshCoins();
        if (mounted) await _fetchBalance();
      }
    } catch (_) {
      // A refresh can be retried without creating another invoice.
    } finally {
      _refreshingInvoices = false;
    }
  }

  Future<void> _handlePurchase(CoinPackage package) async {
    if (_purchasingId != null) return;
    final auth = context.read<AuthCubit>().state;
    if (auth.isGuest || auth.userId == null || auth.userId == 'local') {
      showSnack(context, 'سجّل دخولك أولاً لحفظ الرصيد والمشتريات.');
      return;
    }
    setState(() => _purchasingId = package.id);
    try {
      if (_apple) {
        if (await _iap?.buyProduct(package.id) == true) return;
        if (mounted) {
          showSnack(context, 'تعذر بدء الشراء. حدّث المتجر وحاول مجدداً.');
        }
      } else if (_external && _gatewayPrices.containsKey(package.id)) {
        final invoice = await _gateway.createInvoice(
          package.id,
          kIsWeb ? 'web' : 'android',
        );
        if (!mounted || context.read<AuthCubit>().state.userId != auth.userId) {
          return;
        }
        if (!await launchUrl(
          invoice.url,
          mode: LaunchMode.externalApplication,
        )) {
          if (mounted) showSnack(context, 'تعذر فتح صفحة الدفع.');
        } else if (mounted) {
          showSnack(context, 'بعد الدفع ارجع للمتجر وحدّث الرصيد.');
        }
      }
    } catch (_) {
      if (mounted) {
        showSnack(
          context,
          'تعذر بدء الدفع. حدّث الرصيد قبل المحاولة مرة أخرى.',
        );
      }
    } finally {
      if (mounted && (!_apple || _iap?.purchaseInProgress != true)) {
        setState(() => _purchasingId = null);
      }
    }
  }

  Future<void> _showPurchaseHistory() async {
    final user = context.read<AuthCubit>().state;
    final uid = user.userId;
    if (user.isGuest || uid == null || uid == 'local') return;
    final payments = Supabase.instance.client
        .from('payments')
        .select('coins,status,provider_ref,created_at')
        .eq('user_id', uid)
        .eq('provider', _apple ? 'apple' : 'myfatoorah')
        .order('created_at', ascending: false)
        .limit(20);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .65,
          child: Column(
            children: [
              Text('سجل الشراء', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              Expanded(
                child: FutureBuilder(
                  future: payments,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(child: Text('تعذر تحميل السجل.'));
                    }
                    final rows = snapshot.data;
                    if (rows == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (rows.isEmpty) {
                      return const Center(
                        child: Text('لا توجد عمليات شراء مسجلة.'),
                      );
                    }
                    return ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        final status = switch (row['status']) {
                          'paid' => 'مؤكدة',
                          'refunded' => 'مستردة',
                          'failed' => 'تعذر الدفع',
                          'canceled' => 'ملغاة',
                          'expired' => 'منتهية',
                          _ => 'قيد التحقق',
                        };
                        return ListTile(
                          title: Text('${row['coins']} نقطة'),
                          subtitle: row['provider_ref'] == null
                              ? null
                              : Text('${row['provider_ref']}'),
                          trailing: Text(status),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('متجر النقاط'),
        centerTitle: true,
        actions: [
          if (!context.watch<AuthCubit>().state.isGuest)
            IconButton(
              tooltip: 'سجل الشراء',
              icon: const Icon(Icons.history_rounded),
              onPressed: _showPurchaseHistory,
            ),
          IconButton(
            tooltip: 'تحديث الرصيد',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refreshStore,
          ),
        ],
      ),
      body: FeltBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                children: [
                  // كارت الرصيد الحالي
                  _buildBalanceHeader(),
                  const SizedBox(height: 12),

                  // تنبيه الدخول كضيف
                  if (context.watch<AuthCubit>().state.isGuest) ...[
                    _buildGuestWarningBanner(),
                    const SizedBox(height: 12),
                  ],

                  // بطاقة بوابة الدفع المعتمدة (MyFatoorah / KNET)
                  _buildPaymentGatewayBanner(),
                  const SizedBox(height: 14),

                  // رسالة تنبيه عند نقص الرصيد المطلوب لغرفة معينة
                  if (widget.requiredPoints != null &&
                      _currentCoins != null &&
                      _currentCoins! < widget.requiredPoints!) ...[
                    _buildDeficitWarning(widget.requiredPoints!),
                    const SizedBox(height: 18),
                  ],

                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'باقات شحن النقاط',
                          style: TextStyle(
                            color: AppColors.goldLight,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.gold.withAlpha(30),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppColors.gold.withAlpha(120),
                          ),
                        ),
                        child: const Text(
                          '٥٠٠ نقطة = صكة',
                          style: TextStyle(
                            color: AppColors.goldLight,
                            fontWeight: FontWeight.w800,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // قائمة الباقات
                  for (final pkg in kCoinPackages) ...[
                    _buildPackageCard(pkg),
                    const SizedBox(height: 12),
                  ],

                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBalanceHeader() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B3D2B), Color(0xFF0F261B)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold.withAlpha(140), width: 1.3),
        boxShadow: const [
          BoxShadow(
            color: Colors.black45,
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.goldLight, AppColors.gold],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: AppColors.gold.withAlpha(130), blurRadius: 12),
              ],
            ),
            child: const Icon(
              Icons.monetization_on_rounded,
              color: Color(0xFF261905),
              size: 32,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'رصيدك الحالي',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                  ),
                ),
                const SizedBox(height: 3),
                _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _currentCoins == null
                            ? 'غير متاح'
                            : '$_currentCoins نقطة',
                        style: const TextStyle(
                          color: AppColors.goldLight,
                          fontWeight: FontWeight.w900,
                          fontSize: 22,
                        ),
                      ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentGatewayBanner() {
    final text = _apple
        ? 'الشراء عبر App Store. تظهر الأسعار بعملة حسابك.'
        : _gatewayReady
        ? 'يتم الدفع عبر صفحة ماي فاتورة.'
        : 'بوابة الدفع غير متاحة حالياً. جرّب تحديث المتجر.';
    return ListTile(
      leading: const Icon(Icons.verified_user_outlined),
      title: Text(text),
    );
  }

  Widget _buildGuestWarningBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0x33E67E22),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE67E22).withAlpha(160)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.account_circle_outlined,
            color: Color(0xFFF39C12),
            size: 22,
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'أنت مسجل حالياً كـ (زائر / Guest)',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'سجّل الدخول بحسابك لتتمكن من الشحن وحفظ النقاط في حسابك.',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 10.5,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => context.read<AuthCubit>().signOut(),
            child: const Text(
              'دخول',
              style: TextStyle(
                color: AppColors.goldLight,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeficitWarning(int required) {
    final deficit = required - (_currentCoins ?? 0);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0x33E74C3C),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE74C3C).withAlpha(160)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFFFF7675),
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'تحتاج إلى $deficit نقطة إضافية لدخول الغرفة (الرسم: $required).',
              style: const TextStyle(
                color: Color(0xFFFFD2D2),
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPackageCard(CoinPackage pkg) {
    final isBusy = _purchasingId == pkg.id;
    final gatewayPrice = _gatewayPrices[pkg.id];
    final price = _apple
        ? _iap?.products[pkg.id]?.price
        : gatewayPrice == null
        ? null
        : '${gatewayPrice.toStringAsFixed(3)} د.ك';

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: pkg.isPopular
              ? [const Color(0xFF233B2E), const Color(0xFF13231B)]
              : [const Color(0xFF162534), const Color(0xFF0C1620)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: pkg.isPopular ? AppColors.gold : Colors.white.withAlpha(45),
          width: pkg.isPopular ? 1.5 : 1.0,
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black45, blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // أيقونة الباقة
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: pkg.isPopular
                          ? AppColors.gold.withAlpha(120)
                          : Colors.white.withAlpha(30),
                    ),
                  ),
                  child: Icon(
                    pkg.icon,
                    color: pkg.isPopular ? AppColors.goldLight : Colors.white70,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),

                // تفاصيل الباقة والفيش
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pkg.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        pkg.matchesText,
                        style: const TextStyle(
                          color: Color(0xFF68D391),
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${pkg.coins} نقطة',
                              style: const TextStyle(
                                color: AppColors.goldLight,
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                              ),
                            ),
                            if (pkg.bonus > 0) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2ECC71).withAlpha(40),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(
                                      0xFF2ECC71,
                                    ).withAlpha(140),
                                  ),
                                ),
                                child: Text(
                                  '+${pkg.bonus} هدية',
                                  style: const TextStyle(
                                    color: Color(0xFF58F29A),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 9.5,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // زر الشراء بالدينار الكويتي والدولار
                ElevatedButton(
                  onPressed:
                      _purchasingId != null ||
                          price == null ||
                          (_apple && _iap?.canBuy(pkg.id) != true)
                      ? null
                      : () => _handlePurchase(pkg),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: pkg.isPopular
                        ? AppColors.gold
                        : const Color(0xFF2E4053),
                    foregroundColor: pkg.isPopular
                        ? const Color(0xFF1E1304)
                        : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                  ),
                  child: isBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(price ?? 'غير متاحة'),
                ),
              ],
            ),
          ),

          // شارة الباقة المميزة
          if (pkg.badge != null)
            Positioned(
              top: -8,
              left: 14,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFE67E22), Color(0xFFD35400)],
                  ),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [
                    BoxShadow(color: Colors.black45, blurRadius: 4),
                  ],
                ),
                child: Text(
                  pkg.badge!,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 10,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
