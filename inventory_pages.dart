// ============================================================
// inventory_pages.dart - داشبورد، مواد اولیه (FIFO)، فرمول، تبدیل، قالب، واحدها، تولید
// ============================================================
import 'dart:async'; // v37: Timer برای debounce در فرم تولید
import 'dart:io' show File;  // v48fix4: برای ذخیره PDF دستور پخت
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;  // v48fix4: PDF چاپ
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path_provider/path_provider.dart' show getTemporaryDirectory;  // v48fix4: مسیر cache
import 'package:pdf/pdf.dart' show PdfPageFormat, PdfColors;  // v48fix4: PDF دستور پخت
import 'package:pdf/widgets.dart' as pw;  // v48fix4: PDF دستور پخت
import 'package:shamsi_date/shamsi_date.dart';  // v48fix7: Jalali برای گردش مالی
import '../core/constants.dart';
import '../core/db.dart';
import '../core/helpers.dart';
import '../core/models.dart';
import '../core/stock_service.dart';
import '../core/theme.dart';
import '../providers/store.dart';
import '../widgets/widgets.dart';
import 'expenses_pages.dart';
import 'admin_pages.dart'; // v40: برای دسترسی به CostingPage از فرم تعریف کالا
import 'commerce_pages.dart'; // v61: برای هدایت دکمه ورود/خروج انبار به فاکتور خرید/فروش

// ===================== ۱) داشبورد =====================
class DashboardPage extends StatefulWidget {
  // v37: navigation با id ماژول (string) به‌جای index عددی
  final void Function(String moduleId)? go;
  const DashboardPage({super.key, this.go});
  @override State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  Map<String, double> _monthly = {};
  int _sales = 0, _productions = 0, _customers = 0;
  double _salesTotal = 0, _todayPurchases = 0;
  int _supplierDebtCount = 0;
  List<MapEntry<String, double>> _prodByRecipe = []; // نام فرمول → تعداد تولید
  List<MapEntry<String, double>> _costByType = [];   // دسته ماده → ارزش
  // v48fix7: گردش مالی — درآمد/هزینه/خرید/دریافتی واریز/برداشت
  double _flowSales = 0, _flowExpenses = 0, _flowPurchases = 0, _flowReceipts = 0, _flowWithdrawals = 0;
  Store? _store;
  bool _loadingStats = false;

  @override void initState() {
    super.initState();
    // بعد از اولین فریم: به Store گوش بده تا اگر داده‌ها دیر آماده شدند (مسابقه init)، دوباره بارگذاری کنیم
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _store = context.read<Store>();
      _store!.addListener(_onStoreChange);
      _loadStats();
    });
  }

  @override void dispose() {
    _store?.removeListener(_onStoreChange);
    super.dispose();
  }

  void _onStoreChange() {
    // با هر تغییر Store (ثبت تولید/فروش/خرید و ...) آمار را به‌روز می‌کنیم
    // تا کارت‌های آماری و چارت‌ها بلافاصله پس از ثبت سند آپدیت شوند
    if (_store != null && !_store!.loading && !_loadingStats) _loadStats();
  }

  Future<void> _loadStats() async {
    if (_loadingStats) return;
    _loadingStats = true;
    final s = context.read<Store>();
    try {
      _monthly = await s.monthlySales();
      _sales = await s.countRows('sales');
      // کارت تولید: فقط تولیدات تکمیل‌شده شمرده می‌شوند (برنامه‌ریزی/در حال اجرا/لغو شمرده نمی‌شوند)
      final prodDone = await DB.rawFirst("SELECT COUNT(*) c FROM productions WHERE status = 'done'");
      // باگ: کارت‌های آماری کار نمی‌کردند چون SUM(total) گاهی int و گاهی double برمی‌گرداند
      // و cast مستقیم به double خطا می‌داد و کل _loadStats را متوقف می‌کرد.
      // حالا با num و toDouble امن استخراج می‌شود و در صورت خطا، مقدار قبلی حفظ می‌شود.
      _productions = (prodDone?['c'] as num?)?.toInt() ?? 0;
      _customers = await s.countRows('customers');
      // v71fix: «فروش کل» = SUM(sales.total) - SUM(sale_returns.total) تا
      // فاکتور برگشت‌خورده فروش را به‌اشتباه بالا نبرد.
      _salesTotal = (await s.sumWhere('sales', 'total')) - (await s.sumWhere('sale_returns', 'total'));
      final tpRow = await DB.rawFirst('SELECT COALESCE(SUM(total),0) s FROM purchases WHERE date = ?', [H.today()]);
      _todayPurchases = (tpRow?['s'] as num?)?.toDouble() ?? 0;
      final debt = await DB.rawFirst('SELECT COUNT(*) c FROM suppliers WHERE balance > 0');
      _supplierDebtCount = (debt?['c'] as num?)?.toInt() ?? 0;
      // v47: افزایش سقف به ۲۰ ردیف تا نمودار تولید محصولات بتواند محصولات بیشتر را نمایش دهد
      // (نمودار خودش نام‌ها را با چرخش و در صورت لزوم با «۵ برتر + سایر» مدیریت می‌کند).
      final prodRows = await DB.rawQuery('SELECT r.name name, COUNT(*) c FROM productions p LEFT JOIN recipes r ON r.id = p.recipe_id GROUP BY p.recipe_id ORDER BY c DESC LIMIT 20');
      _prodByRecipe = prodRows.map((r) => MapEntry(r['name'] as String? ?? 'نامشخص', (r['c'] as num).toDouble())).toList();
      // v68fix/v69fix: نمودار «ترکیب هزینه‌های جاری» از جدول expenses خوانده می‌شود.
      // category در DB انگلیسی است (rent, salary...) → به فارسی ترجمه می‌شود.
      // v69fix2: اگر expenses خالی است، fallback به «ارزش انبار مواد به تفکیک دسته»
      // تا نمودار همیشه چیزی نمایش دهد (مشکل گزارش «نمودار نمایش داده نمی‌شود»).
      final jmExp = Jalali.now();
      final monthStartExp = '${jmExp.year}/${jmExp.month.toString().padLeft(2, '0')}/01';
      var expRows = await DB.rawQuery(
        "SELECT COALESCE(category, 'other') AS cat, SUM(amount) AS amt FROM expenses WHERE date >= ? GROUP BY COALESCE(category, 'other') ORDER BY amt DESC LIMIT 8",
        [monthStartExp]);
      // fallback: اگر ماه جاری خالی است، کل هزینه‌ها
      if (expRows.isEmpty) {
        expRows = await DB.rawQuery(
          "SELECT COALESCE(category, 'other') AS cat, SUM(amount) AS amt FROM expenses GROUP BY COALESCE(category, 'other') ORDER BY amt DESC LIMIT 8");
      }
      // ترجمه category انگلیسی به فارسی
      final catMap = {for (final c in expenseCategories) c.id: c.title};
      var costByType = expRows.map((r) {
        final catId = (r['cat'] as String? ?? 'other');
        return MapEntry(catMap[catId] ?? 'سایر', (r['amt'] as num?)?.toDouble() ?? 0);
      }).where((e) => e.value > 0).toList();
      // v69fix2: fallback به ارزش انبار مواد اگر expenses خالی است
      if (costByType.isEmpty) {
        final byType = <String, double>{};
        for (final m in s.materials) {
          byType[m.type] = (byType[m.type] ?? 0) + m.stock * m.cost;
        }
        final sorted = byType.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        costByType = sorted.take(4).toList();
      }
      _costByType = costByType;
      // v48fix7: گردش مالی (ماه جاری) — درآمد فروش، هزینه‌ها، خرید، دریافتی حساب، برداشت حساب
      final jm = Jalali.now();
      final monthStart = '${jm.year}/${jm.month.toString().padLeft(2, '0')}/01';
      // v72fix: «درآمد فروش» ماه = SUM(sales.total) - SUM(sale_returns.total).
      // در v71 در برگشت کامل sale.paid ثابت می‌ماند، پس SUM(paid) درآمد فروش را بازتاب نمی‌دهد.
      final sRow = await DB.rawFirst(
        "SELECT (COALESCE((SELECT SUM(total) FROM sales WHERE date >= ? AND date <= ?), 0) "
        "- COALESCE((SELECT SUM(total) FROM sale_returns WHERE date >= ? AND date <= ?), 0)) AS s",
        [monthStart, H.today(), monthStart, H.today()]);
      _flowSales = (sRow?['s'] as num?)?.toDouble() ?? 0;
      final eRow = await DB.rawFirst("SELECT COALESCE(SUM(amount),0) s FROM expenses WHERE date >= ? AND date <= ?", [monthStart, H.today()]);
      _flowExpenses = (eRow?['s'] as num?)?.toDouble() ?? 0;
      final pRow = await DB.rawFirst("SELECT COALESCE(SUM(total),0) s FROM purchases WHERE date >= ? AND date <= ?", [monthStart, H.today()]);
      _flowPurchases = (pRow?['s'] as num?)?.toDouble() ?? 0;
      // v73fix: «دریافتی‌ها» شامل تراکنش‌های فروش/چک/انتقال-بین-حساب‌ها (ref_type='transfer') نباشد.
      // نکته: ref_type واقعی برای انتقال بین حساب‌ها 'transfer' است (نه 'transfer_in').
      final rRow = await DB.rawFirst("SELECT COALESCE(SUM(amount),0) s FROM account_transactions WHERE type='in' AND ref_type NOT IN ('sale','cheque','transfer','sale_return','purchase_return','expense') AND date >= ? AND date <= ?", [monthStart, H.today()]);
      _flowReceipts = (rRow?['s'] as num?)?.toDouble() ?? 0;
      // v73fix: «برداشت‌ها» شامل تراکنش‌های هزینه/چک/انتقال-بین-حساب‌ها/برگشت‌ها نباشد.
      final wRow = await DB.rawFirst("SELECT COALESCE(SUM(amount),0) s FROM account_transactions WHERE type='out' AND ref_type NOT IN ('expense','cheque','transfer','sale_return','purchase_return','sale','purchase') AND date >= ? AND date <= ?", [monthStart, H.today()]);
      _flowWithdrawals = (wRow?['s'] as num?)?.toDouble() ?? 0;
    } catch (_) {
      // در صورت بروز هر خطا، مقدار قبلی حفظ می‌شود تا کارت‌ها خالی نشوند
    } finally {
      _loadingStats = false;
      if (mounted) setState(() {});
    }
  }

  // v37: navigation بر اساس id ماژول (string)
  void _go(String moduleId) => widget.go?.call(moduleId);

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    return RefreshIndicator(onRefresh: () async { await s.refreshAll(); await _loadStats(); },
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 28), children: [
        // ---- هدر هیرو ----
        Container(padding: const EdgeInsets.fromLTRB(18, 18, 18, 16), decoration: BoxDecoration(
          gradient: LinearGradient(colors: [AppTheme.primaryColor, AppTheme.primaryLightColor], begin: Alignment.topRight, end: Alignment.bottomLeft),
          borderRadius: BorderRadius.circular(18)),
          child: Row(children: [
            Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.cake_rounded, color: Colors.white, size: 30)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.storeInfo?.name ?? AppStrings.appName, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 2),
              Text(AppStrings.tagline, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.white70)),
            ])),
            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.calendar_today_rounded, size: 13, color: Colors.white), const SizedBox(width: 4), Text(H.today(), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white))])),
          ]),
        ),
        const SizedBox(height: 14),
        // ---- v46: بنر راهنمای داشبورد ----
        const HelpBanner(text: 'به داشبورد خوش آمدید. با دکمه «+» در پایین می‌توانید بخش‌های دلخواه را به دسترسی اضافه/حذف کنید. روی نمودارها انگشت بگذارید تا مقدار دقیق را ببینید.'),
        // ---- کاشی‌های آماری ۲×۲ (گرادیان) ----
        GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.7,
          children: [
            _DashTile(label: 'فروش کل', value: H.moneyShort(_salesTotal), icon: Icons.point_of_sale_rounded, gradient: const [Color(0xFF1565C0), Color(0xFF42A5F5)], onTap: () => _go('sales')),
            _DashTile(label: 'تولید', value: H.num(_productions), icon: Icons.precision_manufacturing_rounded, gradient: const [Color(0xFF2E7D32), Color(0xFF66BB6A)], onTap: () => _go('production')),
            _DashTile(label: 'مواد رو به اتمام', value: H.num(s.lowStockCount), badge: 'نیازمند تأمین', icon: Icons.warning_amber_rounded, gradient: const [Color(0xFFE65100), Color(0xFFFFB74D)], onTap: () => _go('materials')),
            _DashTile(label: 'ارزش انبار', value: H.moneyShort(s.inventoryValue), icon: Icons.attach_money_rounded, gradient: const [Color(0xFF6A1B9A), Color(0xFFAB47BC)], onTap: () => _go('materials')),
          ],
        ),
        const SizedBox(height: 14),
        // ---- چارت روند فروش ----
        // v48: نمودار روند فروش حذف شد چون کاربر گزارش داد کار نمی‌کند.
        // ---- چارت ترکیب هزینه‌ها (کل عرض) ----
        // v48fix3/v63: ارتفاع نمودار کمی بیشتر شد (150→185) تا نمودار دایره‌ای بزرگتر و خواناتر باشد.
        // v68fix/v69fix2: عنوان عمومی «ترکیب هزینه‌ها» — اگر هزینه‌ای ثبت نشده، ارزش انبار نمایش داده می‌شود.
        _DashCard(title: 'ترکیب هزینه‌ها', icon: Icons.donut_large_rounded, color: AppColors.moduleColors['costing']!,
          child: SizedBox(height: 185, child: _costByType.isEmpty ? const _EmptyChart('داده‌ای نیست') : _CostDonut(data: _costByType))),
        const SizedBox(height: 12),
        // ---- چارت تولید محصولات (زیر ترکیب هزینه‌ها، کل عرض) ----
        _DashCard(title: 'تولید محصولات', icon: Icons.bar_chart_rounded, color: AppColors.moduleColors['production']!,
          child: SizedBox(height: 150, child: _prodByRecipe.isEmpty ? const _EmptyChart('داده‌ای نیست') : _ProductionBars(data: _prodByRecipe))),
        const SizedBox(height: 12),
        // ---- v48fix7: کارت گردش مالی (ماه جاری) ----
        _DashCard(title: 'گردش مالی (ماه جاری)', icon: Icons.account_balance_rounded, color: AppColors.moduleColors['accounts']!,
          child: _CashFlowSummary(sales: _flowSales, expenses: _flowExpenses, purchases: _flowPurchases, receipts: _flowReceipts, withdrawals: _flowWithdrawals)),
        const SizedBox(height: 12),
        // ---- ردیف آمار سریع (۴ کارت کوچک) ----
        GridView.count(crossAxisCount: 4, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.82,
          children: [
            _MiniStat(label: 'خرید امروز', value: H.moneyShort(_todayPurchases), icon: Icons.shopping_cart_rounded, color: AppColors.moduleColors['purchases']!, onTap: () => _go('purchases')),
            _MiniStat(label: 'بدهی تأمین‌کننده', value: H.num(_supplierDebtCount), icon: Icons.local_shipping_rounded, color: AppColors.moduleColors['suppliers']!, onTap: () => _go('suppliers')),
            _MiniStat(label: 'موجودی کالا', value: H.num(s.materials.length), icon: Icons.inventory_2_rounded, color: AppColors.moduleColors['materials']!, onTap: () => _go('materials')),
            _MiniStat(label: 'مشتریان', value: H.num(_customers), icon: Icons.people_rounded, color: AppColors.moduleColors['customers']!, onTap: () => _go('customers')),
          ],
        ),
        const SizedBox(height: 18),
        // ---- v46: گرید دسترسی به بخش‌ها (مربعی، نامحدود، با علامت +) ----
        // v48fix6: حذف دکمه مداد کنار عنوان — ویرایش چیدمان از تنظیمات قابل دسترسی است.
        SectionTitle(title: 'دسترسی به بخش‌ها'),
        () {
          // v46: لیست ماژول‌های نمایش‌داده‌شده: انتخاب کاربر، یا همه به‌عنوان پیش‌فرض
          final selected = s.dashboardShortcuts;
          final visible = selected.isNotEmpty
              ? selected.map((id) => allModules.firstWhere((m) => m.id == id, orElse: () => allModules.first)).toList()
              : allModules.where((m) => m.id != 'dashboard').toList();
          // v46: کارت افزودن همیشه در انتها
          final totalCount = visible.length + 1; // +1 برای کارت افزودن
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            // v46: فاصله بین کارت‌ها کمتر (4 به‌جای 10) و گوشه‌های مربعی
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 4, crossAxisSpacing: 4, childAspectRatio: 1.0),
            itemCount: totalCount,
            itemBuilder: (_, i) {
              if (i == totalCount - 1) {
                // v46: کارت افزودن با علامت +
                return ModuleTile(
                  title: 'افزودن بخش',
                  icon: Icons.add_rounded,
                  color: AppTheme.primaryColor,
                  square: true,
                  isAdd: true,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DashboardShortcutsEditor())),
                );
              }
              final m = visible[i];
              String? badge;
              if (m.id == 'materials' && s.lowStockCount > 0) badge = H.num(s.lowStockCount);
              if (m.id == 'notifications' && s.unreadCount > 0) badge = H.num(s.unreadCount);
              return ModuleTile(title: m.title, icon: m.icon, color: m.color, badge: badge, square: true, onTap: () => _go(m.id));
            },
          );
        }(),
      ]),
    );
  }
}

// ---- کاشی آماری گرادیانی ----
class _DashTile extends StatelessWidget {
  final String label, value; final IconData icon; final List<Color> gradient; final String? badge; final VoidCallback? onTap;
  const _DashTile({required this.label, required this.value, required this.icon, required this.gradient, this.badge, this.onTap});
  @override Widget build(BuildContext context) {
    return Material(color: Colors.transparent, child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(14),
      child: Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(
        gradient: LinearGradient(colors: gradient, begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: gradient[1].withOpacity(0.25), blurRadius: 8, offset: const Offset(0, 3))]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [
            Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: Colors.white.withOpacity(0.22), borderRadius: BorderRadius.circular(8)), child: Icon(icon, color: Colors.white, size: 18)),
            if (badge != null) ...[
              const SizedBox(width: 6),
              Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(6)), child: Text(badge!, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w700, color: Colors.white))),
            ],
          ]),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white.withOpacity(0.9))),
        ])),
    ));
  }
}

// ---- کارت داشبورد با عنوان ----
class _DashCard extends StatelessWidget {
  final String title; final IconData icon; final Color color; final Widget child;
  const _DashCard({required this.title, required this.icon, required this.color, required this.child});
  @override Widget build(BuildContext context) {
    return Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(icon, size: 16, color: color), const SizedBox(width: 6), Text(title, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: color))]),
      const SizedBox(height: 6), child,
    ])));
  }
}

// ---- آمار سریع کوچک ----
class _MiniStat extends StatelessWidget {
  final String label, value; final IconData icon; final Color color; final VoidCallback? onTap;
  const _MiniStat({required this.label, required this.value, required this.icon, required this.color, this.onTap});
  @override Widget build(BuildContext context) {
    return Material(color: Colors.transparent, child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(10),
      child: Container(padding: const EdgeInsets.symmetric(vertical: 8), decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: color.withOpacity(0.2))),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(height: 4),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 2),
          Text(label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w600, color: Color(0xFF7A6B58))),
        ]))));
  }
}

class _EmptyChart extends StatelessWidget {
  final String msg; const _EmptyChart(this.msg);
  @override Widget build(BuildContext context) => Center(child: Text(msg, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFFBDB0A0))));
}

// ---- چارت خطی روند فروش ----
class _SalesLineChart extends StatelessWidget {
  final Map<String, double> data;
  const _SalesLineChart({required this.data});
  @override Widget build(BuildContext context) {
    final entries = data.entries.toList();
    final maxV = entries.fold<double>(0, (m, e) => e.value > m ? e.value : m);
    if (maxV == 0) return const _EmptyChart('داده‌ای نیست');
    return LineChart(LineChartData(
      lineTouchData: LineTouchData(enabled: true, touchTooltipData: LineTouchTooltipData(getTooltipItems: (spots) => spots.map((sp) => LineTooltipItem(H.money(sp.y), const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.white))).toList())),
      titlesData: FlTitlesData(topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)), rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, getTitlesWidget: (v, _) {
          final i = v.toInt(); if (i < 0 || i >= entries.length) return const SizedBox();
          return Padding(padding: const EdgeInsets.only(top: 4), child: Text(entries[i].key.substring(5), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, color: Color(0xFF7A6B58))));
        }))),
      borderData: FlBorderData(show: false),
      gridData: const FlGridData(show: false),
      lineBarsData: [LineChartBarData(spots: [for (int i = 0; i < entries.length; i++) FlSpot(i.toDouble(), entries[i].value)],
        isCurved: true, color: AppTheme.primaryColor, barWidth: 3, isStrokeCapRound: true,
        dotData: const FlDotData(show: true), belowBarData: BarAreaData(show: true, color: AppTheme.primaryColor.withOpacity(0.12)))],
      minY: 0, maxY: maxV * 1.1,
    ));
  }
}

// ---- دونات ترکیب هزینه‌ها ----
// v48fix6: رنگ از دسته‌بندی materialCategories + درصد روی برش (نه عنوان)
class _CostDonut extends StatelessWidget {
  final List<MapEntry<String, double>> data;
  const _CostDonut({required this.data});
  static const _fallbackColors = [Color(0xFF8D6E63), Color(0xFF5C6BC0), Color(0xFF789262), Color(0xFFFFA726), Color(0xFF26A69A), Color(0xFFEC407A)];
  static const _typeLabels = {
    'raw': 'مواد خام',
    'packaging': 'بسته‌بندی',
    'other': 'سایر',
    'finished': 'محصول تمام‌شده',
  };
  String _tr(String key) => _typeLabels[key] ?? key;
  // v48fix6: رنگ دسته از تنظیمات (materialCategories)؛ اگر نبود از fallback
  Color _colorFor(String key, Store s) {
    final cat = s.materialCategories.firstWhere((c) => c['key'] == key, orElse: () => <String, String>{});
    final hex = cat['color'];
    if (hex != null && hex.startsWith('#')) {
      try {
        final v = int.parse(hex.substring(1), radix: 16);
        return Color(v + 0xFF000000);
      } catch (_) {}
    }
    return _fallbackColors[(_typeLabels.keys.toList().indexOf(key) == -1 ? 0 : _typeLabels.keys.toList().indexOf(key)) % _fallbackColors.length];
  }
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final total = data.fold<double>(0, (s2, e) => s2 + e.value);
    if (total == 0) return const _EmptyChart('داده‌ای نیست');
    final sections = <PieChartSectionData>[];
    for (int i = 0; i < data.length; i++) {
      final pct = (data[i].value / total * 100);
      sections.add(PieChartSectionData(
        value: data[i].value,
        color: _colorFor(data[i].key, s),
        // v63: شعاع برش کمی بزرگتر (18→28) برای نمودار خواناتر
        radius: 28,
        // v48fix6: درصد روی برش (نه عنوان دسته)
        title: pct >= 8 ? '${H.num(pct.toStringAsFixed(0))}٪' : '',
        // v63: فونت عنوان کمی بزرگتر (9→11)
        titleStyle: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
        titlePositionPercentageOffset: 0.6,
      ));
    }
    return Row(children: [
      Expanded(flex: 3, child: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: PieChart(PieChartData(
          sectionsSpace: 2,
          // v63: شعاع فضای مرکزی کمی بزرگتر (22→30) متناسب با شعاع برش
          centerSpaceRadius: 30,
          sections: sections,
        )),
      )),
      // راهنما — نام دسته + درصد
      Expanded(flex: 2, child: Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final e in data.asMap().entries) Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: _colorFor(e.value.key, s), borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 6),
                Expanded(child: Text(_tr(e.value.key), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF5C4A38), fontWeight: FontWeight.w500))),
                Text('${H.num((e.value.value / total * 100).toStringAsFixed(0))}٪', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w800, color: _colorFor(e.value.key, s))),
                const SizedBox(width: 4),
                Text(H.num(e.value.value.toStringAsFixed(0)), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF7A6B58))),
              ]),
            ),
          ],
        ),
      )),
    ]);
  }
}

// ---- v48fix7: خلاصه گردش مالی (ماه جاری) ----
class _CashFlowSummary extends StatelessWidget {
  final double sales, expenses, purchases, receipts, withdrawals;
  const _CashFlowSummary({required this.sales, required this.expenses, required this.purchases, required this.receipts, required this.withdrawals});
  @override Widget build(BuildContext context) {
    // خالص = درآمد فروش + دریافتی - هزینه - خرید - برداشت
    final net = sales + receipts - expenses - purchases - withdrawals;
    final items = [
      ('درآمد فروش', sales, Icons.point_of_sale_rounded, AppColors.success),
      ('دریافتی حساب', receipts, Icons.south_west_rounded, AppColors.info),
      ('هزینه‌ها', expenses, Icons.trending_down_rounded, AppColors.danger),
      ('خرید', purchases, Icons.shopping_cart_rounded, AppColors.warning),
      ('برداشت حساب', withdrawals, Icons.north_east_rounded, AppColors.moduleColors['returns']!),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ...items.map((it) => Padding(padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(it.$3, size: 16, color: it.$4),
          const SizedBox(width: 6),
          Expanded(child: Text(it.$1, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w500))),
          Text(H.moneyShort(it.$2), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700,
            color: (it.$2 >= 0 && it.$1.contains('درآمد')) || (it.$2 >= 0 && it.$1.contains('دریافتی')) ? AppColors.success : AppColors.danger)),
        ]))),
      const Divider(height: 10, thickness: 0.7),
      Padding(padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Icon(Icons.account_balance_wallet_rounded, size: 18, color: net >= 0 ? AppColors.success : AppColors.danger),
          const SizedBox(width: 6),
          const Expanded(child: Text('خالص گردش', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w800))),
          Text(H.moneyShort(net), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w800,
            color: net >= 0 ? AppColors.success : AppColors.danger)),
        ])),
    ]);
  }
}
// v47: مدیریت نام‌های زیاد — نام‌های چرخیده (−۴۵°) و جمع‌آوری مازاد در ستون «سایر».
class _ProductionBars extends StatelessWidget {
  final List<MapEntry<String, double>> data;
  const _ProductionBars({required this.data});
  static const _colors = [Color(0xFFE91E63), Color(0xFF6A1B9A), Color(0xFFE65100), Color(0xFF43A047), Color(0xFF1E88E5), Color(0xFF8D6E63)];

  // v47: اگر تعداد محصولات بیشتر از این حد باشد، ۵ مورد برتر + «سایر» نمایش داده می‌شود.
  static const int _maxBars = 8;

  List<MapEntry<String, double>> get _normalized {
    if (data.length <= _maxBars) return data;
    // ۵ برتر بر اساس مقدار
    final sorted = [...data]..sort((a, b) => b.value.compareTo(a.value));
    final top = sorted.take(_maxBars - 1).toList();
    final othersSum = sorted.skip(_maxBars - 1).fold<double>(0, (s, e) => s + e.value);
    return [...top, MapEntry('سایر', othersSum)];
  }

  @override Widget build(BuildContext context) {
    final list = _normalized;
    final maxV = list.fold<double>(0, (m, e) => e.value > m ? e.value : m);
    if (maxV == 0) return const _EmptyChart('داده‌ای نیست');
    // v45: gradient رنگ برای هر میله
    final groups = <BarChartGroupData>[];
    for (int i = 0; i < list.length; i++) {
      final color = _colors[i % _colors.length];
      groups.add(BarChartGroupData(x: i, barRods: [
        BarChartRodData(
          toY: list[i].value,
          width: 14,
          color: color,
          gradient: LinearGradient(colors: [color.withOpacity(0.65), color], begin: Alignment.bottomCenter, end: Alignment.topCenter),
          backDrawRodData: BackgroundBarChartRodData(show: true, toY: maxV * 1.15, color: Colors.grey.withOpacity(0.08)),
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(5), topRight: Radius.circular(5)),
        ),
      ]));
    }
    return BarChart(BarChartData(
      alignment: BarChartAlignment.spaceAround,
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        // v47: نام‌ها چرخیده (−۴۵°) و با ارتفاع بیشتر محور رزرو شده
        bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 44, getTitlesWidget: (v, _) {
          final i = v.toInt(); if (i < 0 || i >= list.length) return const SizedBox();
          final name = list[i].key;
          // نام بلند کوتاه شود (حفظ نیمه اول)
          final short = name.length > 11 ? '${name.substring(0, 10)}…' : name;
          return Padding(padding: const EdgeInsets.only(top: 6),
            child: Transform.rotate(
              angle: -0.785, // −۴۵ درجه
              child: Text(short, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, color: Color(0xFF7A6B58), fontWeight: FontWeight.w600)),
            ));
        })),
      ),
      borderData: FlBorderData(show: false),
      gridData: const FlGridData(show: false),
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(
          getTooltipColor: (_) => Colors.brown.shade800,
          tooltipRoundedRadius: 6,
          // v48fix6: فقط نام محصول در tooltip (نه تعداد/درصد)
          getTooltipItem: (group, gIdx, rod, rIdx) => BarTooltipItem(
            list[gIdx].key,
            const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
          ),
        ),
      ),
      barGroups: groups,
      maxY: maxV * 1.2,
    ));
  }
}

// ===================== ۲) مواد اولیه (تعریف کالا + ورود/خروج + FIFO) =====================
class MaterialsPage extends StatefulWidget {
  const MaterialsPage({super.key});
  @override State<MaterialsPage> createState() => _MaterialsPageState();
}
class _MaterialsPageState extends State<MaterialsPage> {
  String _q = '';
  String _filter = 'all'; // all, low, out
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    // v34: کیک‌های تولیدی (type='finished') در این انبار نمایش داده نمی‌شوند.
    // انبار مواد اولیه فقط شامل: مواد خام، بسته‌بندی، سایر می‌باشد.
    // محصولات تمام‌شده (کیک) فقط از طریق «تولید» با وضعیت تکمیل ساخته می‌شوند و در انبار کیک مستقل نمایش داده می‌شوند.
    // v63: سویچ «آمار تولیدات» به صفحه تولید منتقل شد.
    final allMaterials = s.materials.where((m) => m.type != 'finished').toList();
    var list = allMaterials.where((m) => m.name.contains(_q) || m.code.contains(_q)).toList();
    if (_filter == 'low') list = list.where((m) => m.stock <= m.minStock && m.stock > 0).toList();
    if (_filter == 'out') list = list.where((m) => m.stock <= 0).toList();
    return Scaffold(
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: SearchField(hint: 'جستجوی کالا…', onChanged: (v) => setState(() => _q = v))),
        // ---- فیلتر سریع ----
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
          _filterChip('همه', 'all', allMaterials.length),
          const SizedBox(width: 6),
          _filterChip('رو به اتمام', 'low', allMaterials.where((m) => m.stock <= m.minStock && m.stock > 0).length),
          const SizedBox(width: 6),
          _filterChip('ناموجود', 'out', allMaterials.where((m) => m.stock <= 0).length),
        ])),
        const SizedBox(height: 4),
        Expanded(child: list.isEmpty
          ? EmptyState(message: 'کالایی یافت نشد', actionLabel: 'افزودن کالا', onAction: () => _edit(context))
          : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemBuilder: (_, i) => _MaterialCard(index: i, material: list[i], onEdit: () => _edit(context, material: list[i]), onStockIn: () => _stockMove(context, list[i], true), onStockOut: () => _stockMove(context, list[i], false), onHistory: () => _showMovements(context, list[i]), onDelete: () async {
                if (await ConfirmDialog.show(context, message: 'حذف «${list[i].name}»؟') == true) {
                  await s.deleteMaterial(list[i].id!); if (context.mounted) showSuccess(context, 'حذف شد');
                }
              }),
            )),
      ]),
      floatingActionButton: LabeledFAB(label: 'کالای جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  Widget _filterChip(String label, String key, int count) {
    final active = _filter == key;
    final color = key == 'low' ? AppColors.warning : (key == 'out' ? AppColors.danger : AppColors.moduleColors['materials']!);
    return Expanded(child: GestureDetector(onTap: () => setState(() => _filter = key),
      child: Container(padding: const EdgeInsets.symmetric(vertical: 8), decoration: BoxDecoration(
        color: active ? color : color.withOpacity(0.08), borderRadius: BorderRadius.circular(10),
        border: Border.all(color: active ? color : color.withOpacity(0.3)),
      ), child: Column(children: [
        Text(H.num(count), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700, color: active ? Colors.white : color)),
        Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: active ? Colors.white : color)),
      ]))));
  }
  Future<void> _edit(BuildContext context, {MaterialItem? material}) async {
    final s = context.read<Store>();
    final code = TextEditingController(text: material?.code ?? await DB.nextCode('materials', 'M'));
    final name = TextEditingController(text: material?.name);
    final cost = TextEditingController(text: material?.cost.toStringAsFixed(0) ?? '');
    final sellPrice = TextEditingController(text: material?.sellPrice.toStringAsFixed(0) ?? '');
    final minStock = TextEditingController(text: material?.minStock.toStringAsFixed(0) ?? '0');
    final stock = TextEditingController(text: material?.stock.toStringAsFixed(0) ?? '0');
    final barcode = TextEditingController(text: material?.barcode ?? '');
    int? unitId = material?.unitId;
    String type = material?.type ?? 'raw';
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(material == null ? 'تعریف کالای جدید' : 'ویرایش کالا'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        // v48fix2: کادر «اطلاعات اصلی»
        Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['materials']!.withOpacity(0.05), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['materials']!.withOpacity(0.22))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(Icons.inventory_2_rounded, size: 16, color: AppColors.moduleColors['materials']),
              const SizedBox(width: 6),
              Text('اطلاعات اصلی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['materials'])),
            ]),
            const SizedBox(height: 8),
            formField('نام کالا', name, validator: H.required),
            formRow([formField('کد', code), formDropdown<String>('واحد', unitId?.toString(), s.units.where((u) => u.isActive).map((u) => DropdownMenuItem(value: u.id.toString(), child: Text(u.name))).toList(), (v) => ss(() => unitId = v == null ? null : H.parseInt(v)))]),
            formRow([
              // v45: Dropdown دسته‌بندی از store (قابل تنظیم) + دکمه مدیریت دسته‌بندی
              Expanded(child: DropdownButtonFormField<String>(
                value: type,
                decoration: const InputDecoration(labelText: 'نوع کالا'),
                items: [
                  // v45: دسته‌بندی‌های قابل تنظیم کاربر (به جز finished)
                  ...s.materialCategories.map((c) => DropdownMenuItem(value: c['key'], child: Row(children: [
                    Container(width: 10, height: 10, margin: const EdgeInsets.only(left: 6), decoration: BoxDecoration(color: _hexColor(c['color']!), shape: BoxShape.circle)),
                    Text(c['name']!),
                  ]))),
                ],
                onChanged: (v) => ss(() => type = v ?? 'raw'),
              )),
              // v45/v48fix3: دکمه مدیریت دسته‌بندی قشنگ‌تر (با border، متن و آیکن)
              Tooltip(
                message: 'مدیریت دسته‌بندی‌ها (افزودن/ویرایش/حذف)',
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _showCategoryManager(context, s, onChanged: (newType) => ss(() => type = newType ?? type)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppColors.moduleColors['materials']!.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.moduleColors['materials']!.withOpacity(0.35), width: 1),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.category_rounded, color: AppColors.moduleColors['materials'], size: 18),
                        const SizedBox(width: 5),
                        Text('دسته‌ها', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.moduleColors['materials'])),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          ]),
        ),
        // v48fix2: کادر «قیمت‌ها»
        Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['costing']!.withOpacity(0.05), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['costing']!.withOpacity(0.22))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(Icons.price_change_rounded, size: 16, color: AppColors.moduleColors['costing']),
              const SizedBox(width: 6),
              Text('قیمت‌ها', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['costing'])),
            ]),
            const SizedBox(height: 8),
            formField('قیمت خرید (ت)', cost, validator: H.requiredNum, kb: TextInputType.number),
            formRow([formField('قیمت فروش (ت)', sellPrice, kb: TextInputType.number), formField('بارکد', barcode)]),
          ]),
        ),
        // v48fix2: کادر «انبار»
        Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.info.withOpacity(0.05), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.info.withOpacity(0.22))),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Icon(Icons.warehouse_rounded, size: 16, color: AppColors.info),
              const SizedBox(width: 6),
              const Text('انبار', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.info)),
            ]),
            const SizedBox(height: 8),
            formRow([formField('موجودی اولیه', stock, kb: TextInputType.number, readOnly: material != null), formField('حداقل موجودی', minStock, kb: TextInputType.number)]),
            if (material == null) Padding(padding: const EdgeInsets.only(top: 4), child: const Text('موجودی اولیه به‌عنوان ورود اولیه ثبت می‌شود', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A)))),
            if (material != null) Padding(padding: const EdgeInsets.only(top: 4), child: const Text('موجودی فقط از طریق ورود/خروج انبار (FIFO) تغییر می‌کند و از این فرم قفل است.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A)))),
          ]),
        ),
        // ---- v40: دکمه دسترسی سریع به هزینه‌یابی (فقط برای کالای ذخیره‌شده) ----
        if (material != null && material.id != null) Padding(padding: const EdgeInsets.only(top: 10), child: OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(ctx); // ابتدا فرم ویرایش را ببند
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CostingPage()));
          },
          icon: Icon(Icons.price_change_rounded, color: AppColors.moduleColors['costing']),
          label: const Text('دسترسی سریع به هزینه‌یابی', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.moduleColors['costing'],
            side: BorderSide(color: AppColors.moduleColors['costing']!.withOpacity(0.4), width: 1.2),
            padding: const EdgeInsets.symmetric(vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
        )),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final m = MaterialItem(id: material?.id, code: code.text, name: name.text, type: type,
            unitId: unitId, cost: H.parseDouble(cost.text) ?? 0,
            stock: H.parseDouble(stock.text) ?? 0, minStock: H.parseDouble(minStock.text) ?? 0,
            sellPrice: H.parseDouble(sellPrice.text) ?? 0, barcode: barcode.text.isEmpty ? null : barcode.text,
            expiryDate: material?.expiryDate, supplierId: material?.supplierId, isActive: true);
          if (material == null) await s.addMaterial(m); else await s.updateMaterial(m);
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }

  // ---- v45: مدیریت دسته‌بندی‌های کالا (افزودن/ویرایش/حذف) ----
  Color _hexColor(String hex) {
    try {
      final c = hex.replaceAll('#', '');
      return Color(int.parse('FF$c', radix: 16));
    } catch (_) { return Colors.grey; }
  }

  Future<void> _showCategoryManager(BuildContext context, Store s, {ValueChanged<String?>? onChanged}) async {
    final refresh = await showDialog<bool>(
      context: context,
      builder: (ctx) => _CategoryManagerDialog(),
    );
    if (refresh == true) {
      // اگر کاربر تغییری ایجاد کرد، state را به‌روز کن
      onChanged?.call(s.materialCategories.isNotEmpty ? s.materialCategories.last['key'] : 'raw');
    }
  }
  // ---- ورود/خروج به انبار ----
  Future<void> _stockMove(BuildContext context, MaterialItem m, bool isIn) async {
    final s = context.read<Store>();
    final qty = TextEditingController();
    final price = TextEditingController(text: m.cost.toStringAsFixed(0));
    final batch = TextEditingController();
    final notes = TextEditingController();
    // v63: فرم ورود/خروج انبار فقط برای هدایت به فاکتور خرید/فروش است.
    // دکمه‌های «انصراف» و «ثبت سریع» حذف شدند تا ورود/خروج همیشه از طریق فاکتور باشد
    // و در بدهی/طرف حساب (تأمین‌کننده/مشتری) ثبت شود. فقط دکمه «رسید خرید» (ورود)
    // و «فاکتور فروش» (خروج) باقی مانده است.
    showDialog(context: context, builder: (ctx) => FormDialog(
      title: Text(isIn ? 'ورود به انبار: ${m.name}' : 'خروج از انبار: ${m.name}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [const Text('موجودی فعلی: ', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)), Text(H.qty(m.stock, s.unitName(m.unitId)), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700))]),
        const SizedBox(height: 8),
        // v63: راهنما برای کاربر — ورود/خروج از طریق فاکتور ثبت می‌شود تا در بدهی/طلب حساب شود
        Container(padding: const EdgeInsets.all(8), margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: AppColors.info.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.info),
            const SizedBox(width: 6),
            Expanded(child: Text(isIn
              ? 'ورود کالا از طریق «رسید خرید» ثبت می‌شود و بدهی تأمین‌کننده ایجاد می‌گردد.'
              : 'خروج کالا از طریق «فاکتور فروش» ثبت می‌شود و طلب مشتری ایجاد می‌گردد.',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.info))),
          ])),
        formField('مقدار', qty, validator: H.requiredNum, kb: TextInputType.number),
        if (isIn) formField('قیمت واحد (ت)', price, kb: TextInputType.number),
        if (isIn) formField('شماره بچ (اختیاری)', batch),
        formField('توضیحات', notes, maxLines: 1),
      ])),
      actions: [
        // v63: فقط دکمه رسید خرید (ورود) / فاکتور فروش (خروج) — بدون انصراف و ثبت سریع
        ElevatedButton.icon(
          icon: Icon(isIn ? Icons.shopping_cart_rounded : Icons.receipt_long_rounded, size: 18),
          label: Text(isIn ? 'رسید خرید' : 'فاکتور فروش', style: const TextStyle(fontFamily: 'Vazirmatn')),
          onPressed: () {
            final q = H.parseDouble(qty.text) ?? 0;
            if (q <= 0) { showError(context, 'مقدار معتبر وارد کنید'); return; }
            final priceVal = H.parseDouble(price.text) ?? 0;
            Navigator.pop(ctx);
            // هدایت به فاکتور خرید/فروش با prefill
            Navigator.push(context, MaterialPageRoute(builder: (_) => isIn
              ? PurchasesPage(prefillMaterialId: m.id, prefillQty: q, prefillPrice: isIn ? priceVal : null)
              : SalesPage(prefillMaterialId: m.id, prefillQty: q)));
          },
        ),
      ],
    ));
  }
  // ---- نمایش حرکات انبار ----
  Future<void> _showMovements(BuildContext context, MaterialItem m) async {
    final s = context.read<Store>();
    final mvs = await s.stockMovements(m.id!);
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) => Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('سابقه انبار: ${m.name}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text('موجودی فعلی: ${H.qty(m.stock, s.unitName(m.unitId))}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, color: Color(0xFF6B5D4F))),
      const Divider(),
      if (mvs.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Center(child: Text('حرکتی ثبت نشده')))
      else SizedBox(height: 400, child: ListView.separated(itemCount: mvs.length, separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, i) {
          final mv = mvs[mvs.length - 1 - i];
          final isIn = mv.type == 'in';
          return ListTile(dense: true,
            leading: Icon(isIn ? Icons.add_circle : Icons.remove_circle, color: isIn ? AppColors.success : AppColors.warning, size: 20),
            title: Text('${isIn ? "+" : "-"}${H.qty(mv.quantity, s.unitName(mv.unitId))}', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700, color: isIn ? AppColors.success : AppColors.warning)),
            subtitle: Text('${H.toJalali(mv.date)} • مانده: ${H.qty(mv.balanceAfter, s.unitName(mv.unitId))}${mv.notes != null ? " • ${mv.notes}" : ""}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11)),
            trailing: isIn ? Text(H.money(mv.unitPrice * mv.quantity), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12)) : null,
          );
        }),
      ),
      const SizedBox(height: 16),
    ])));
  }
}

// ---- کارت حرفه‌ای ماده اولیه ----
class _MaterialCard extends StatelessWidget {
  final int index;
  final MaterialItem material;
  final VoidCallback onEdit, onStockIn, onStockOut, onHistory, onDelete;
  const _MaterialCard({this.index = 0, required this.material, required this.onEdit, required this.onStockIn, required this.onStockOut, required this.onHistory, required this.onDelete});
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final m = material;
    final low = m.stock <= m.minStock && m.stock > 0;
    final out = m.stock <= 0;
    final statusColor = out ? AppColors.danger : (low ? AppColors.warning : AppColors.success);
    final statusLabel = out ? 'ناموجود' : (low ? 'رو به اتمام' : 'موجود');
    final maxBar = (m.minStock > 0 ? m.minStock * 2 : 10).toDouble();
    final progress = (m.stock / maxBar).clamp(0.0, 1.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // پس‌زمینه یکی‌دومیون (متناوب) + بوردر تیره‌تر
    final rowBg = isDark
      ? (index.isEven ? const Color(0xFF2A211A) : const Color(0xFF322820))
      : (index.isEven ? Colors.white : const Color(0xFFF6F1E8));
    return Card(
      color: rowBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSizes.radius), side: BorderSide(color: statusColor.withOpacity(0.45), width: 1.3)),
      child: InkWell(onTap: onEdit, borderRadius: BorderRadius.circular(AppSizes.radius),
        child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // ---- هدر ----
          Row(children: [
            Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: statusColor.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
              child: Icon(Icons.inventory_2_rounded, color: statusColor, size: 20)),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('کد: ${m.code} • ${s.unitName(m.unitId) ?? '-'}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
            ])),
            Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: statusColor.withOpacity(0.12), borderRadius: BorderRadius.circular(20)),
              child: Text(statusLabel, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: statusColor))),
          ]),
          const SizedBox(height: 10),
          // ---- نوار موجودی ----
          Row(children: [
            const Text('موجودی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
            const Spacer(),
            Text(H.qty(m.stock, s.unitName(m.unitId)), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: statusColor)),
          ]),
          const SizedBox(height: 4),
          ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: progress, minHeight: 6, backgroundColor: statusColor.withOpacity(0.12), valueColor: AlwaysStoppedAnimation<Color>(statusColor))),
          const SizedBox(height: 4),
          Text('حداقل: ${H.qty(m.minStock, s.unitName(m.unitId))}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
          const SizedBox(height: 16),
          // ---- قیمت‌ها ----
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: AppColors.moduleColors['materials']!.withOpacity(0.06), borderRadius: BorderRadius.circular(8)),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('خرید', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                Text(H.money(m.cost), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w600)),
              ])),
              Container(width: 1, height: 24, color: Colors.grey.shade300),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('فروش', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                Text(H.money(m.sellPrice), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.success)),
              ])),
              if (m.cost > 0 && m.sellPrice > 0) ...[
                Container(width: 1, height: 24, color: Colors.grey.shade300),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('سود', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                  Text(H.money(m.sellPrice - m.cost), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.info)),
                ])),
              ],
            ])),
          const SizedBox(height: 16),
          // ---- دکمه‌های عملیات ----
          Row(children: [
            Expanded(child: _actionBtn(Icons.add_circle, 'ورود', AppColors.success, onStockIn)),
            const SizedBox(width: 4),
            Expanded(child: _actionBtn(Icons.remove_circle, 'خروج', AppColors.warning, onStockOut)),
            const SizedBox(width: 4),
            Expanded(child: _actionBtn(Icons.history, 'سابقه', AppColors.info, onHistory)),
            const SizedBox(width: 4),
            IconButton(onPressed: onDelete, icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 20), padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 36, minHeight: 36)),
          ]),
        ])),
      ),
    );
  }
  Widget _actionBtn(IconData icon, String label, Color color, VoidCallback onTap) {
    return Material(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(8), child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w600, color: color)),
      ]))));
  }
}

// ===================== ۳) فرمول‌ها =====================
class RecipesPage extends StatefulWidget {
  const RecipesPage({super.key});
  @override State<RecipesPage> createState() => _RecipesPageState();
}
class _RecipesPageState extends State<RecipesPage> {
  String _q = '';
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final list = s.recipes.where((r) => r.name.contains(_q) || r.code.contains(_q)).toList();
    return Scaffold(
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: SearchField(hint: 'جستجوی فرمول…', onChanged: (v) => setState(() => _q = v))),
        Expanded(child: list.isEmpty
          ? EmptyState(message: 'هنوز فرمولی ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context))
          : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 0, 12, 80), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final r = list[i];
                return TileCard(
                  leading: CircleAvatar(backgroundColor: AppColors.moduleColors['recipes']!.withOpacity(0.12), child: Icon(Icons.menu_book_rounded, color: AppColors.moduleColors['recipes'])),
                  title: r.name, subtitle: 'کد: ${r.code} • ${H.num(r.servings)} نفر • نسخه ${H.num(r.version)}',
                  trailing: H.num(r.servings), onTap: () => _edit(context, recipe: r),
                  actions: [
                    // v48fix4: چاپ / PDF دستور پخت از لیست
                    IconButton(icon: const Icon(Icons.print_rounded, color: AppColors.info, size: 20), tooltip: 'چاپ دستور پخت', onPressed: () async {
                      final items = await s.recipeItems(r.id!);
                      if (!context.mounted) return;
                      await _printRecipe(context, s, recipe: r, items: items, instructions: r.instructions ?? '');
                    }),
                    IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
                      if (await ConfirmDialog.show(context, message: 'حذف «${r.name}»؟') == true) { await s.deleteRecipe(r.id!); if (context.mounted) showSuccess(context, 'حذف شد'); }
                    }),
                  ],
                );
              }),
        ),
      ]),
      floatingActionButton: LabeledFAB(label: 'فرمول جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  Future<void> _edit(BuildContext context, {Recipe? recipe}) async {
    final s = context.read<Store>();
    final code = TextEditingController(text: recipe?.code ?? await DB.nextCode('recipes', 'R'));
    final name = TextEditingController(text: recipe?.name);
    final servings = TextEditingController(text: (recipe?.servings ?? 1).toString());
    final notes = TextEditingController(text: recipe?.notes ?? '');
    // v48fix4: دستور پخت (قابل چاپ/PDF)
    final instructions = TextEditingController(text: recipe?.instructions ?? '');
    final salePrice = TextEditingController(text: recipe?.salePrice.toStringAsFixed(0) ?? '');
    int? moldId = recipe?.moldId;
    // v48fix7: دسته‌بندی پیش‌فرض — اگر فرمول جدید و دسته‌بندی‌ها موجودند، اولین دسته را انتخاب کن
    String? category = recipe?.category ?? (s.recipeCategories.isNotEmpty ? s.recipeCategories.first['code'] as String : null);
    // v48fix7: قالب پیش‌فرض — اگر فرمول جدید و قالب‌ها موجودند، اولین را انتخاب کن
    if (moldId == null && recipe == null && s.molds.isNotEmpty) moldId = s.molds.first.id;
    List<RecipeItem> items = recipe == null ? [] : await s.recipeItems(recipe.id!);
    double recipeCost() => items.fold<double>(0, (sum, it) {
      final mat = s.materialById(it.materialId);
      return sum + it.quantity * (mat?.cost ?? 0) * (1 + it.wastePercent / 100);
    });
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(recipe == null ? 'فرمول جدید' : 'ویرایش فرمول'),
      content: SizedBox(width: double.maxFinite, child: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('نام فرمول', name, validator: H.required),
        formRow([formField('کد', code), formField('تعداد نفرات پایه', servings, validator: H.requiredNum, kb: TextInputType.number)]),
        formRow([
          DropdownButtonFormField<String>(value: category, decoration: const InputDecoration(labelText: 'دسته‌بندی'), items: s.recipeCategories.map((c) => DropdownMenuItem(value: c['code'] as String, child: Text(c['name'] as String))).toList(), onChanged: (v) => ss(() => category = v)),
          DropdownButtonFormField<int>(value: moldId, decoration: const InputDecoration(labelText: 'قالب'), items: s.molds.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))).toList(), onChanged: (v) => ss(() => moldId = v)),
        ]),
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => _manageCategories(context), icon: const Icon(Icons.category_outlined, size: 18), label: const Text('مدیریت دسته‌بندی‌ها'))),
        const SizedBox(height: 16),
        SectionTitle(title: 'مواد تشکیل‌دهنده', action: TextButton.icon(onPressed: () async {
          // ---- پاس دادن لیست مواد قبلاً انتخاب‌شده برای جلوگیری از انتخاب مجدد ----
          final alreadySelected = items.where((i) => i.materialId != null).map((i) => i.materialId!).toList();
          final it = await _addItem(ctx, s, alreadySelected: alreadySelected);
          if (it != null) ss(() => items.add(it));
        }, icon: const Icon(Icons.add), label: const Text('افزودن ماده'))),
        if (items.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('ماده‌ای اضافه نشده', style: TextStyle(color: Color(0xFF8B7E6A)))),
        ...items.asMap().entries.map((e) => formItemTile(
          leading: const Icon(Icons.circle, size: 10, color: AppColors.primary),
          title: Text(s.materialById(e.value.materialId)?.name ?? 'ماده', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF3D2B1F))),
          subtitle: Text('${H.qty(e.value.quantity, s.unitName(e.value.unitId))} • ضایعات: ${H.percent(e.value.wastePercent)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w500, color: Color(0xFF6B5D4F))),
          trailing: IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () => ss(() => items.removeAt(e.key))),
        )),
        // ---- قیمت‌گذاری فرمول ----
        if (items.isNotEmpty) Container(margin: const EdgeInsets.only(top: 4), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.moduleColors['recipes']!.withOpacity(0.08), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.moduleColors['recipes']!.withOpacity(0.2))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.price_change_rounded, size: 18, color: AppColors.danger),
              const SizedBox(width: 6),
              Text('قیمت تمام‌شده (محاسبه از مواد): ${H.money(recipeCost())}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.danger)),
            ]),
            const SizedBox(height: 2),
            Text('قیمت پیشنهادی فروش (با ۳۰٪ سود): ${H.money(recipeCost() * 1.3)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.primary, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            formField('قیمت فروش این فرمول (ت) — ذخیره و همیشه قابل ویرایش', salePrice, kb: TextInputType.number, hint: 'قیمت فروش پیش‌فرض برای فاکتور'),
          ])),
        // v48fix4: بخش «دستور پخت» (قابل چاپ/PDF)
        Container(margin: const EdgeInsets.only(top: 4), padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AppColors.moduleColors['recipes']!.withOpacity(0.06), borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.moduleColors['recipes']!.withOpacity(0.22))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.menu_book_rounded, size: 16, color: AppColors.moduleColors['recipes']),
              const SizedBox(width: 6),
              Text('دستور پخت', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['recipes'])),
              const Spacer(),
              // v48fix4: دکمه چاپ/PDF دستور پخت (اگر recipe ذخیره شده باشد)
              if (recipe != null) IconButton(icon: Icon(Icons.print_rounded, color: AppColors.moduleColors['recipes'], size: 20),
                tooltip: 'چاپ / PDF دستور پخت + مواد اولیه',
                onPressed: () => _printRecipe(context, s, recipe: recipe!, items: items, instructions: instructions.text)),
            ]),
            const SizedBox(height: 6),
            TextFormField(controller: instructions, maxLines: 6, minLines: 4,
              decoration: const InputDecoration(labelText: 'مراحل دستور پخت (هر مرحله در یک خط)',
                hintText: '۱. ...\n۲. ...\n۳. ...',
                alignLabelWithHint: true, border: OutlineInputBorder()),
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, height: 1.6)),
          ])),
        formField('یادداشت', notes, maxLines: 2),
      ])))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        // v48fix4: چاپ/PDF دستور پخت از داخل فرم
        if (recipe != null) TextButton.icon(onPressed: () => _printRecipe(context, s, recipe: recipe, items: items, instructions: instructions.text),
          icon: Icon(Icons.print_rounded, color: AppColors.info, size: 18), label: const Text('چاپ دستور')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final r = Recipe(id: recipe?.id, code: code.text, name: name.text, category: category,
            servings: H.parseInt(servings.text) ?? 1, moldId: moldId, notes: notes.text,
            instructions: instructions.text.isEmpty ? null : instructions.text,
            salePrice: H.parseDouble(salePrice.text) ?? 0,
            isActive: true, version: recipe?.version ?? 1, parentId: recipe?.parentId);
          int id;
          if (recipe == null) id = await s.addRecipe(r); else { id = recipe.id!; await s.updateRecipe(r); }
          await s.saveRecipeItems(id, items);
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }

  // v48fix4: چاپ / PDF دستور پخت + مواد اولیه (recipe) — تابع top-level
  Future<void> _printRecipe(BuildContext context, Store s, {required Recipe recipe, required List<RecipeItem> items, required String instructions}) async {
    await printRecipePdf(context, s, recipe: recipe, items: items, instructions: instructions);
  }
  Future<RecipeItem?> _addItem(BuildContext ctx, Store s, {List<int> alreadySelected = const []}) async {
    int? matId; int? unitId;
    final qty = TextEditingController();
    final waste = TextEditingController(text: '0');
    // ---- لیست مواد قابل انتخاب: فقط مواد فعالی که قبلاً انتخاب نشده‌اند نمایش داده می‌شوند ----
    // (باگ: کاربر می‌خواست موادی که قبلاً انتخاب شده نمایش داده شوند تا دوباره انتخاب نکند)
    // v64: فیلتر type != 'finished' — فقط مواد اولیه (مواد خام، بسته‌بندی، سایر) نمایش داده شوند،
    // نه کیک‌های تولیدی (که از طریق فرمول ساخته می‌شوند و نباید در فرمول دیگر به‌عنوان ماده اولیه باشند).
    final availableMaterials = s.materials.where((m) => m.isActive && m.type != 'finished' && !alreadySelected.contains(m.id)).toList();
    final selectedMaterials = s.materials.where((m) => m.type != 'finished' && alreadySelected.contains(m.id)).toList();
    return showDialog<RecipeItem>(context: ctx, builder: (c) => StatefulBuilder(builder: (c, ss) => FormDialog(
      title: const Text('افزودن ماده به فرمول'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        // ---- اگر ماده‌ای قبلاً انتخاب شده، لیست آن‌ها را نمایش می‌دهیم ----
        if (selectedMaterials.isNotEmpty) ...[
          Container(padding: const EdgeInsets.all(8), margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: AppColors.success.withOpacity(0.08), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.success.withOpacity(0.3))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [const Icon(Icons.check_circle, size: 16, color: AppColors.success), const SizedBox(width: 6),
                Text('مواد انتخاب‌شده (${H.num(selectedMaterials.length)})', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.success))]),
              const SizedBox(height: 4),
              Wrap(spacing: 4, runSpacing: 4, children: selectedMaterials.map((m) =>
                Chip(visualDensity: VisualDensity.compact, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: Text(m.name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10)),
                  backgroundColor: AppColors.success.withOpacity(0.12),
                  avatar: const Icon(Icons.check, size: 12, color: AppColors.success))).toList()),
            ]),
          ),
        ],
        // ---- Dropdown مواد: فقط مواد انتخاب‌نشده نمایش داده می‌شوند ----
        DropdownButtonFormField<int>(
          value: matId,
          decoration: InputDecoration(
            labelText: 'ماده اولیه',
            helperText: availableMaterials.isEmpty ? 'همه مواد قبلاً انتخاب شده‌اند' : '${H.num(availableMaterials.length)} ماده قابل انتخاب',
          ),
          items: availableMaterials.map((m) => DropdownMenuItem(value: m.id, child: Text('${m.name} (${s.unitName(m.unitId) ?? '-'})'))).toList(),
          onChanged: (v) {
            ss(() {
              matId = v;
              // ---- نمایش خودکار واحد ماده انتخاب‌شده ----
              // (باگ: کاربر می‌خواست با انتخاب ماده، واحد خودکار پر شود)
              if (v != null) {
                final mat = s.materialById(v);
                if (mat != null) unitId = mat.unitId;
              }
            });
          },
        ),
        // ---- نمایش واحد به‌صورت فقط-خواندنی (تأیید خودکار بودن) ----
        if (unitId != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [
            const Icon(Icons.auto_awesome, size: 14, color: AppColors.info),
            const SizedBox(width: 4),
            Text('واحد خودکار: ${s.unitName(unitId) ?? '-'}',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.info)),
          ])),
        formRow([
          // واحد قابل تغییر است اما پیش‌فرض از روی ماده پر می‌شود
          DropdownButtonFormField<int>(value: unitId, decoration: const InputDecoration(labelText: 'واحد (قابل تغییر)'), items: s.units.map((u) => DropdownMenuItem(value: u.id, child: Text(u.name))).toList(), onChanged: (v) => ss(() => unitId = v)),
          formField('مقدار', qty, validator: H.requiredNum, kb: TextInputType.number)
        ]),
        formField('درصد ضایعات', waste, kb: TextInputType.number),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: matId == null ? null : () {
          if (matId == null || qty.text.isEmpty) return;
          Navigator.pop(c, RecipeItem(recipeId: 0, materialId: matId!, quantity: H.parseDouble(qty.text) ?? 0, unitId: unitId, wastePercent: H.parseDouble(waste.text) ?? 0));
        }, icon: const Icon(Icons.add), label: const Text('افزودن')),
      ],
    )));
  }

  // ---- v14: مدیریت دسته‌بندی فرمول‌ها (افزودن/حذف/ویرایش) ----
  Future<void> _manageCategories(BuildContext context) async {
    final s = context.read<Store>();
    await showDialog(context: context, builder: (ctx) => _RecipeCategoryManagerDialog());
  }
}

// ---- دیالوگ مدیریت دسته‌بندی فرمول‌ها ----
class _RecipeCategoryManagerDialog extends StatefulWidget {
  @override State<_RecipeCategoryManagerDialog> createState() => _RecipeCategoryManagerDialogState();
}
class _RecipeCategoryManagerDialogState extends State<_RecipeCategoryManagerDialog> {
  List<Map<String, dynamic>> _list = [];
  bool _loading = true;

  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final s = context.read<Store>();
    _list = await s.allRecipeCategories();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _add() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final orderCtrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(context: context, builder: (c) => FormDialog(
      title: const Text('دسته‌بندی جدید'),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('نام نمایشی (مثلاً کیک)', nameCtrl, validator: H.required),
        formField('کد (انگلیسی، مثلاً cake)', codeCtrl, validator: H.required),
        formField('ترتیب نمایش', orderCtrl, kb: TextInputType.number),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')),
        ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('افزودن')),
      ],
    ));
    if (ok != true) return;
    final s = context.read<Store>();
    try {
      await s.addRecipeCategory(codeCtrl.text.trim(), nameCtrl.text.trim(),
        sortOrder: H.parseInt(orderCtrl.text) ?? 0);
      if (mounted) showSuccess(context, 'دسته‌بندی اضافه شد');
      await _load();
    } catch (e) { if (mounted) showError(context, '$e'); }
  }

  Future<void> _edit(Map<String, dynamic> row) async {
    final codeCtrl = TextEditingController(text: row['code'] as String);
    final nameCtrl = TextEditingController(text: row['name'] as String);
    final orderCtrl = TextEditingController(text: (row['sort_order'] as int).toString());
    final ok = await showDialog<bool>(context: context, builder: (c) => FormDialog(
      title: const Text('ویرایش دسته‌بندی'),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('نام نمایشی', nameCtrl, validator: H.required),
        formField('کد', codeCtrl, validator: H.required),
        formField('ترتیب نمایش', orderCtrl, kb: TextInputType.number),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')),
        ElevatedButton(onPressed: () => Navigator.pop(c, true), child: const Text('ذخیره')),
      ],
    ));
    if (ok != true) return;
    final s = context.read<Store>();
    try {
      await s.updateRecipeCategory(row['id'] as int,
        code: codeCtrl.text.trim(), name: nameCtrl.text.trim(),
        sortOrder: H.parseInt(orderCtrl.text) ?? 0);
      if (mounted) showSuccess(context, 'ذخیره شد');
      await _load();
    } catch (e) { if (mounted) showError(context, '$e'); }
  }

  Future<void> _delete(Map<String, dynamic> row) async {
    if (await ConfirmDialog.show(context, message: 'حذف دسته‌بندی «${row['name']}»؟ فرمول‌های دارای این دسته به «بدون دسته» تبدیل می‌شوند.') != true) return;
    final s = context.read<Store>();
    await s.deleteRecipeCategory(row['id'] as int);
    if (mounted) showSuccess(context, 'حذف شد');
    await _load();
  }

  @override Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.category_rounded, color: AppColors.primary), const SizedBox(width: 8),
        const Text('مدیریت دسته‌بندی فرمول‌ها'),
        const Spacer(),
        IconButton(icon: const Icon(Icons.add_circle, color: AppColors.primary), onPressed: _add, tooltip: 'افزودن دسته'),
      ]),
      content: SizedBox(width: double.maxFinite, child: _loading
        ? const Center(child: CircularProgressIndicator())
        : _list.isEmpty
          ? const EmptyState(message: 'هنوز دسته‌بندی ثبت نشده', icon: Icons.category_outlined)
          : ListView.separated(shrinkWrap: true, itemCount: _list.length, separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (_, i) {
                final c = _list[i];
                return TileCard(
                  leading: CircleAvatar(backgroundColor: AppColors.moduleColors['recipes']!.withOpacity(0.12), child: Text((c['name'] as String).characters.first, style: const TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700))),
                  title: c['name'] as String, subtitle: 'کد: ${c['code']} • ترتیب: ${c['sort_order']}',
                  onTap: () => _edit(c),
                  actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () => _delete(c))],
                );
              }),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('بستن'))],
    );
  }
}

// ===================== ۴) تبدیل فرمول (اجرا بر اساس نفرات و قالب) =====================
class ConversionPage extends StatefulWidget {
  const ConversionPage({super.key});
  @override State<ConversionPage> createState() => _ConversionPageState();
}
class _ConversionPageState extends State<ConversionPage> {
  int? _recipeId; int? _moldId;
  String _criterion = 'weight'; // معیار محاسبه: weight / servings / mold
  final _refCtrl = TextEditingController(text: '1000');   // وزن مرجع (گرم)
  final _targetCtrl = TextEditingController(text: '1500'); // وزن هدف (گرم)
  final _moldsCountCtrl = TextEditingController(text: '1'); // تعداد قالب (بر اساس معیار قالب)
  final _servingsCtrl = TextEditingController();          // تعداد نفرات هدف (اختیاری)
  List<RecipeItem> _items = [];
  Map<int, double> _converted = {};
  int _moldsNeeded = 0;
  double _factor = 1;        // ضریب اصلی (بر اساس وزن)
  double _servingsFactor = 1;
  int _targetServings = 0;
  double _baseCost = 0;       // قیمت تمام‌شده مرجع
  double _newCost = 0;        // قیمت تمام‌شده تخمینی جدید
  double _newWeight = 0;
  double _suggestedDiameter = 0; // قطر پیشنهادی قالب (cm)
  List<Mold> _suggestedMolds = []; // قالب‌های منطبق از انبار
  String _note = '';

  @override void dispose() { _refCtrl.dispose(); _targetCtrl.dispose(); _servingsCtrl.dispose(); _moldsCountCtrl.dispose(); super.dispose(); }

  Future<void> _compute() async {
    if (_recipeId == null) return;
    final s = context.read<Store>();
    final recipe = s.recipeById(_recipeId);
    _items = await s.recipeItems(_recipeId!);
    final ref = H.parseDouble(_refCtrl.text) ?? 0;
    final target = H.parseDouble(_targetCtrl.text) ?? 0;
    _targetServings = H.parseInt(_servingsCtrl.text) ?? 0;
    // اگر وزن مرجع خالی است از yield فرمول استفاده کن
    final effRef = ref > 0 ? ref : (recipe?.baseYield ?? 0);
    // ---- محاسبه ضریب بر اساس معیار انتخاب‌شده ----
    double computedFactor = 1.0;
    double computedWeight = 0;
    if (_criterion == 'servings') {
      // معیار نفرات: ضریب = نفرات هدف ÷ نفرات پایه فرمول
      final baseServ = (recipe?.servings ?? 0) > 0 ? recipe!.servings : 1;
      computedFactor = _targetServings > 0 ? _targetServings / baseServ : 1.0;
      computedWeight = computedFactor * effRef;
    } else if (_criterion == 'mold') {
      // معیار قالب: وزن هدف = تعداد قالب × ظرفیت قالب انتخاب‌شده
      final selectedMold = _moldId != null ? s.moldById(_moldId) : null;
      final cap = (selectedMold?.effectiveCapacity ?? 0) > 0
          ? selectedMold!.effectiveCapacity!
          : (selectedMold != null && selectedMold.servingsPerMold > 0 ? selectedMold.servingsPerMold * 100.0 : 0);
      final count = H.parseInt(_moldsCountCtrl.text) ?? 1;
      computedWeight = (cap * count).toDouble();
      computedFactor = (effRef > 0 && computedWeight > 0) ? computedWeight / effRef : 1.0;
      _moldsNeeded = count;
    } else {
      // معیار وزن (پیش‌فرض)
      computedFactor = (effRef > 0 && target > 0) ? target / effRef : 1.0;
      computedWeight = target;
    }
    _factor = computedFactor;
    _newWeight = computedWeight;
    // ضریب نفرات (نمایش/تقاطع‌گیری) — اگر وارد شده باشد
    _servingsFactor = (recipe != null && recipe.servings > 0 && _targetServings > 0)
        ? _targetServings / recipe.servings : _factor;
    _converted = {for (final it in _items) it.materialId!: it.quantity * _factor * (1 + it.wastePercent / 100)};
    // محاسبه قیمت تمام‌شده مرجع و جدید
    _baseCost = 0; _newCost = 0;
    for (final it in _items) {
      final unitCost = await s.fifoAvgCost(it.materialId!);
      _baseCost += it.quantity * unitCost * (1 + it.wastePercent / 100);
      _newCost += it.quantity * _factor * unitCost * (1 + it.wastePercent / 100);
    }
    // ---- قالب انتخاب‌شده یا پیشنهاد قالب ----
    _moldsNeeded = 0; _note = ''; _suggestedDiameter = 0; _suggestedMolds = [];
    final baseMold = recipe?.moldId != null ? s.moldById(recipe!.moldId) : null;
    final selectedMold = _moldId != null ? s.moldById(_moldId) : null;
    if (selectedMold != null) {
      // قالب مشخص‌شده توسط کاربر
      final cap = (selectedMold.effectiveCapacity ?? 0) > 0 ? selectedMold.effectiveCapacity! : (selectedMold.servingsPerMold > 0 ? selectedMold.servingsPerMold * 100.0 : 0);
      if (cap > 0 && _newWeight > 0) {
        _moldsNeeded = (_newWeight / cap).ceil();
        _note = 'قالب انتخابی: ${selectedMold.name} (ظرفیت ${H.num(cap)} گرم) • برای ${H.num(_newWeight)} گرم، ${H.num(_moldsNeeded)} قالب لازم است';
      } else {
        _note = 'قالب انتخابی: ${selectedMold.name} • ظرفیت مؤثر ثبت نشده';
      }
    } else if (_newWeight > 0) {
      // ---- پیشنهاد قالب بر اساس وزن هدف ----
      // منطق: برای قالب گرد، مساحت ∝ قطر² و وزن ∝ مساحت (ارتفاع ثابت) → قطر جدید = قطرپایه × √ضریب
      if (baseMold != null && (baseMold.dimA ?? 0) > 0) {
        _suggestedDiameter = baseMold.dimA! * math.sqrt(_factor > 0 ? _factor : 1);
        _note = 'قالب پایه فرمول: ${baseMold.name} (قطر ${H.num(baseMold.dimA)}، وزن مرجع ${H.num(effRef)}g) '
            '→ برای وزن ${H.num(_newWeight)}g (ضریب ${H.num(_factor.toStringAsFixed(2))})، قالبی با قطر حدود ${H.num(_suggestedDiameter.toStringAsFixed(0))}cm پیشنهاد می‌شود.';
      } else if (effRef > 0) {
        // بدون قطر پایه: فقط ظرفیت هدف = وزن هدف
        _note = 'فرمول قالب پایه با قطر مشخص ندارد. برای وزن ${H.num(_newWeight)}g، قالبی با ظرفیت حدود ${H.num(_newWeight)} گرم پیشنهاد می‌شود.';
      } else {
        _note = 'محاسبه فقط بر اساس نسبت وزن هدف به مرجع';
      }
      // قالب‌های منطبق از انبار: نزدیک‌ترین ظرفیت به وزن هدف، یا نزدیک‌ترین قطر به قطر پیشنهادی
      final all = s.molds.where((m) => m.isActive).toList();
      if (_suggestedDiameter > 0) {
        all.sort((a, b) {
          final da = ((a.dimA ?? 0) - _suggestedDiameter).abs();
          final db = ((b.dimA ?? 0) - _suggestedDiameter).abs();
          return da.compareTo(db);
        });
      } else {
        all.sort((a, b) {
          final ca = ((a.effectiveCapacity ?? 0) - _newWeight).abs();
          final cb = ((b.effectiveCapacity ?? 0) - _newWeight).abs();
          return ca.compareTo(cb);
        });
      }
      _suggestedMolds = all.take(3).toList();
    }
    if (mounted) setState(() {});
  }

  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final recipe = s.recipeById(_recipeId);
    return Scaffold(
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('تبدیل فرمول بر اساس وزن، نفرات یا قالب', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('معیار محاسبه را انتخاب کنید؛ مواد لازم و قالب پیشنهادی بر اساس آن محاسبه می‌شود.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(value: _recipeId, decoration: const InputDecoration(labelText: 'انتخاب فرمول مرجع'), items: s.recipes.map((r) => DropdownMenuItem(value: r.id, child: Text(r.name))).toList(), onChanged: (v) { setState(() => _recipeId = v); _compute(); }),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(value: _criterion, decoration: const InputDecoration(labelText: 'معیار محاسبه'), items: const [
            DropdownMenuItem(value: 'weight', child: Text('بر اساس وزن هدف')),
            DropdownMenuItem(value: 'servings', child: Text('بر اساس تعداد نفرات')),
            DropdownMenuItem(value: 'mold', child: Text('بر اساس قالب')),
          ], onChanged: (v) { setState(() => _criterion = v ?? 'weight'); _compute(); }),
          const SizedBox(height: 16),
          formField('وزن مرجع کیک (g)', _refCtrl, kb: TextInputType.number, hint: 'مثلاً ۱۰۰۰', onChanged: (_) => _compute()),
          if (_criterion == 'weight')
            formField('وزن هدف کیک (g)', _targetCtrl, kb: TextInputType.number, hint: 'مثلاً ۱۵۰۰', onChanged: (_) => _compute()),
          if (_criterion == 'servings')
            formField('تعداد نفرات هدف', _servingsCtrl, kb: TextInputType.number, hint: 'مثلاً ۲۰ نفر', onChanged: (_) => _compute()),
          if (_criterion == 'mold') ...[
            Row(children: [
              Expanded(child: DropdownButtonFormField<int>(value: _moldId, isDense: true, decoration: const InputDecoration(labelText: 'قالب'), items: s.molds.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))).toList(), onChanged: (v) { setState(() => _moldId = v); _compute(); })),
              const SizedBox(width: 8),
              Expanded(child: formField('تعداد قالب', _moldsCountCtrl, kb: TextInputType.number, hint: 'مثلاً ۲', onChanged: (_) => _compute())),
            ]),
          ],
          if (_criterion != 'mold') Row(children: [
            Expanded(child: DropdownButtonFormField<int>(value: _moldId, isDense: true, decoration: const InputDecoration(labelText: 'قالب جدید (اختیاری)'), items: s.molds.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))).toList(), onChanged: (v) { setState(() => _moldId = v); _compute(); })),
            const SizedBox(width: 8),
            if (_moldId != null) TextButton.icon(onPressed: () {
              final m = s.moldById(_moldId);
              final cap = (m?.effectiveCapacity ?? 0) > 0 ? m!.effectiveCapacity! : 0;
              if (cap > 0) { _targetCtrl.text = H.num(cap).replaceAll(RegExp(r'[^\d]'), ''); _compute(); }
            }, icon: const Icon(Icons.auto_awesome), label: const Text('پر کردن از ظرفیت قالب')),
          ]),
        ]))),
        const SizedBox(height: 16),
        if (recipe != null && _items.isNotEmpty) ...[
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
            Row(children: [
              Expanded(child: _SummaryChip(icon: Icons.scale_rounded, label: 'وزن هدف', value: '${H.num(_newWeight)} g', color: AppColors.moduleColors['conversion']!)),
              if (_targetServings > 0) Expanded(child: _SummaryChip(icon: Icons.people_rounded, label: 'نفرات هدف', value: H.num(_targetServings), color: AppColors.secondary)),
              Expanded(child: _SummaryChip(icon: Icons.percent_rounded, label: 'ضریب وزن', value: H.num(_factor.toStringAsFixed(2)), color: AppColors.info)),
            ]),
            if (_targetServings > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [const Spacer(), Text('ضریب نفرات: ${H.num(_servingsFactor.toStringAsFixed(2))} (پایه ${H.num(recipe?.servings ?? 0)} نفر)', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A), fontWeight: FontWeight.w600))])),
            const SizedBox(height: 16),
            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: AppColors.moduleColors['conversion']!.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                const Icon(Icons.functions_rounded, size: 18, color: AppColors.primary),
                const SizedBox(width: 6),
                Expanded(child: Text('ضریب = وزن هدف ÷ وزن مرجع = ${H.num(_factor.toStringAsFixed(3))}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700))),
              ])),
            if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_note, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A)))),
            const Divider(height: 14),
            Row(children: [
              Expanded(child: _SummaryChip(icon: Icons.payments_rounded, label: 'تمام‌شده مرجع', value: H.moneyShort(_baseCost), color: AppColors.danger)),
              Expanded(child: _SummaryChip(icon: Icons.trending_up_rounded, label: 'تمام‌شده جدید', value: H.moneyShort(_newCost), color: AppColors.success)),
              Expanded(child: _SummaryChip(icon: Icons.sell_rounded, label: 'پیشنهاد فروش', value: H.moneyShort(_newCost * 1.3), color: AppColors.primary)),
            ]),
          ]))),
        const SizedBox(height: 16),
        // ---- پیشنهاد قالب (وقتی قالبی انتخاب نشده) ----
        if (_moldId == null && _newWeight > 0 && (_suggestedDiameter > 0 || _suggestedMolds.isNotEmpty)) ...[
          SectionTitle(title: 'پیشنهاد قالب'),
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), decoration: BoxDecoration(color: AppColors.moduleColors['molds']!.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
              child: Row(children: [Icon(Icons.lightbulb_rounded, size: 18, color: AppColors.moduleColors['molds']), const SizedBox(width: 6), Expanded(child: Text(_note, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600)))])),
            if (_suggestedDiameter > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [
              Icon(Icons.straighten_rounded, size: 16, color: AppColors.moduleColors['molds']!),
              const SizedBox(width: 6),
              Text('قطر پیشنهادی: ${H.num(_suggestedDiameter.toStringAsFixed(0))} سانتی‌متر (بر اساس √ضریب وزن)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['molds']!)),
            ])),
            if (_suggestedMolds.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('قالب‌های نزدیک در انبار:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A))),
              ..._suggestedMolds.map((m) => ListTile(dense: true, contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(backgroundColor: AppColors.moduleColors['molds']!.withOpacity(0.12), child: Icon(Icons.cake_rounded, size: 18, color: AppColors.moduleColors['molds']!)),
                title: Text(m.name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: Text('قطر: ${H.num(m.dimA ?? 0)} • ظرفیت: ${H.num(m.effectiveCapacity ?? 0)}g • ${m.shapeLabel}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10)),
                trailing: ElevatedButton(onPressed: () { setState(() => _moldId = m.id); _compute(); }, style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12), minimumSize: const Size(0, 32)), child: const Text('انتخاب', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))),
              )),
            ],
          ]))),
          const SizedBox(height: 16),
        ],
        SectionTitle(title: 'مواد قابل استفاده در دستور جدید (${H.num(_items.length)})'),
          ..._converted.entries.map((e) {
            final mat = s.materialById(e.key);
            final baseItem = _items.firstWhere((i) => i.materialId == e.key);
            final convertedQty = e.value;
            final baseQty = baseItem.quantity;
            final stockOk = mat == null || mat.stock >= convertedQty;
            return TileCard(
              leading: CircleAvatar(backgroundColor: AppColors.moduleColors['conversion']!.withOpacity(0.12), child: Icon(Icons.scale_rounded, color: AppColors.moduleColors['conversion'])),
              title: mat?.name ?? 'ماده',
              subtitle: 'پایه: ${H.qty(baseQty, s.unitName(baseItem.unitId))} → جدید: ${H.qty(convertedQty, s.unitName(baseItem.unitId))} • موجودی: ${H.qty(mat?.stock ?? 0, s.unitName(mat?.unitId))}',
              trailing: stockOk ? 'کافی' : 'ناکافی', accent: stockOk ? AppColors.success : AppColors.danger,
            );
          }),
          const SizedBox(height: 16),
          SizedBox(width: double.infinity, child: ElevatedButton.icon(
            onPressed: () async => _createProduction(context),
            icon: const Icon(Icons.precision_manufacturing_rounded),
            label: const Text('ثبت تولید با مواد جدید'),
          )),
        ],
      ]),
    );
  }

  // v59fix: پارامتر asWaste — اگر true، کیک به انبار تولیدی وارد نمی‌شود و
  // مستقیم در جدول wastes ثبت می‌شود. مواد قابل برگشت نیست (در انبار می‌مانند کسر شده).
  // v59b: به‌جای یک تولید با produced_qty=N، N تولید جدا با produced_qty=1 ایجاد می‌کند
  // تا در صفحه تولیدات N کارت مستقل نمایش داده شود (درخواست کاربر: هر کیک یک کارت).
  // کد همه N کارت یکسان است (به‌عنوان شماره بچ) ولی id/شناسه متفاوت دارند.
  // v68fix: پارامتر asWaste حذف شد (دکمه ضایعات حذف شد).
  // v68fix: ابتدا از کاربر تعداد تولید و قیمت جدید پرسیده می‌شود (نه خودکار از تعداد قالب).
  Future<void> _createProduction(BuildContext context) async {
    if (_recipeId == null) return;
    final s = context.read<Store>();
    final recipe = s.recipeById(_recipeId);
    final code = await DB.nextCode('productions', 'PR');
    final now = DateTime.now().toIso8601String();
    final servings = recipe != null ? (recipe.servings * _factor).round().clamp(1, 100000) : 1;
    final defaultQty = _moldsNeeded > 0 ? _moldsNeeded.toDouble() : 1.0;
    // v68fix: قیمت پیشنهادی = هزینه تخمینی جدید (چون ترکیب تغییر کرده)
    final suggestedPrice = _newCost > 0 ? _newCost : (recipe?.salePrice ?? 0);
    // ---- پرسش تعداد تولید و قیمت از کاربر ----
    final qtyCtrl = TextEditingController(text: defaultQty.toStringAsFixed(0));
    final priceCtrl = TextEditingController(text: suggestedPrice.toStringAsFixed(0));
    final formKey = GlobalKey<FormState>();
    final dialogOk = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('ثبت تولید با مواد جدید', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
      content: SizedBox(width: double.maxFinite, child: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(color: AppColors.moduleColors['conversion']!.withOpacity(0.08), borderRadius: BorderRadius.circular(10)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('فرمول: ${recipe?.name ?? '-'}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text('وزن جدید: ${H.num(_newWeight)} گرم • هزینه تخمینی هر کیک: ${H.money(_newCost)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
          ])),
        TextFormField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'تعداد تولید (کیک)', labelStyle: TextStyle(fontFamily: 'Vazirmatn')), validator: H.requiredNum),
        const SizedBox(height: 8),
        TextFormField(controller: priceCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قیمت هر کیک (تومان)', labelStyle: TextStyle(fontFamily: 'Vazirmatn'), helperText: 'به دلیل تغییر ترکیب، قیمت جدید وارد کنید'), validator: H.requiredNum),
      ])))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')),
        ElevatedButton.icon(onPressed: () { if (formKey.currentState!.validate()) Navigator.pop(c, true); }, icon: const Icon(Icons.check_circle_outline), label: const Text('ثبت تولید')),
      ],
    ));
    if (dialogOk != true) return;
    final producedQty = H.parseDouble(qtyCtrl.text) ?? defaultQty;
    final unitPrice = H.parseDouble(priceCtrl.text) ?? suggestedPrice;
    if (producedQty <= 0) { showError(context, 'تعداد معتبر وارد کنید'); return; }
    // ---- کنترل موجودی کافی برای همه مواد (اگر فروش منفی غیرفعال) ----
    if (!s.negativeSales) {
      final shortages = <String>[];
      for (final e in _converted.entries) {
        final mat = s.materialById(e.key);
        // v68fix: مواد لازم = کل converted × (تعداد تولید / تعداد پیش‌فرض)
        final totalNeed = e.value * (producedQty / (defaultQty > 0 ? defaultQty : 1));
        if (mat != null && mat.stock < totalNeed) {
          shortages.add('• ${mat.name}: موجودی ${H.qty(mat.stock, s.unitName(mat.unitId))}، لازم ${H.qty(totalNeed, s.unitName(mat.unitId))}');
        }
      }
      if (shortages.isNotEmpty) {
        if (context.mounted) {
          await showDialog<void>(context: context, builder: (c) => AlertDialog(
            title: const Text('موجودی مواد کافی نیست', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
            content: SingleChildScrollView(child: Text('ثبت تولید ممکن نیست. مواد زیر کمبود دارند:\n\n${shortages.join('\n')}\n\nبرای ادامه، در تنظیمات گزینه «خروج مواد در صورت منفی بودن» را فعال کنید یا ابتدا از طریق خرید، موجودی مواد را افزایش دهید.',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13))),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('متوجه شدم'))],
          ));
        }
        return;
      }
    }
    // v59b: تعداد کیک = N → N رکورد production جدا با produced_qty=1
    final nCakes = producedQty.round().clamp(1, 10000);
    final List<int> createdPids = [];
    try {
      for (int i = 0; i < nCakes; i++) {
        final pid = await DB.transaction((db) async {
          final pid = await db.insert('productions', {
            'code': code, 'recipe_id': _recipeId, 'mold_id': _moldId,
            'servings': servings, 'produced_qty': 1,
            'planned_date': H.today(),
            'status': 'done',
            'yield_actual': _factor,
            'notes': 'تولید از تبدیل فرمول (وزن ${H.num(_newWeight)}g، تعداد ${H.num(nCakes)}، قیمت ${H.money(unitPrice)})',
            'created_at': now, 'updated_at': now,
          });
          return pid;
        });
        createdPids.add(pid);
        // ---- ورود محصول تمام‌شده به انبار کیک تولیدی (یک کیک) ----
        await s.consumeForProduction(pid, _recipeId!, servings, code, allowNegative: s.negativeSales, producedQty: 1);
        // v68fix: به‌روزرسانی unit_price لایه production این کیک به قیمت جدید
        if (unitPrice > 0) {
          await DB.rawExec('UPDATE stock_batches SET unit_price = ? WHERE ref_type = ? AND ref_id = ?',
            [unitPrice, 'production', pid]);
        }
      }
      // v68fix: به‌روزرسانی sale_price فرمول با قیمت جدید (چون ترکیب تغییر کرده)
      if (recipe != null && unitPrice > 0) {
        await DB.rawExec('UPDATE recipes SET sale_price = ?, updated_at = ? WHERE id = ?',
          [unitPrice, now, _recipeId]);
      }
      await s.refreshAll();
      if (context.mounted) {
        showSuccess(context, 'تولید $code ثبت شد: ${H.num(nCakes)} کیک (هر کیک یک کارت جدا) با قیمت ${H.money(unitPrice)} به انبار وارد شد');
      }
    } catch (e) {
      if (context.mounted) showError(context, '$e');
    }
  }
}

class _SummaryChip extends StatelessWidget {
  final IconData icon; final String label; final String value; final Color color;
  const _SummaryChip({required this.icon, required this.label, required this.value, required this.color});
  @override Widget build(BuildContext context) {
    return Container(margin: const EdgeInsets.symmetric(horizontal: 4), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
      child: Column(children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w700, color: color)),
        Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
      ]));
  }
}

// ===================== ۵) قالب‌ها =====================
class MoldsPage extends StatefulWidget {
  const MoldsPage({super.key});
  @override State<MoldsPage> createState() => _MoldsPageState();
}
class _MoldsPageState extends State<MoldsPage> {
  String _q = '';
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    final list = s.molds.where((m) => m.name.contains(_q) || m.code.contains(_q)).toList();
    return Scaffold(
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: SearchField(hint: 'جستجوی قالب…', onChanged: (v) => setState(() => _q = v))),
        Expanded(child: list.isEmpty
          ? EmptyState(message: 'هنوز قالبی ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context))
          : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 0, 12, 80), itemCount: list.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final m = list[i];
                return TileCard(
                  leading: CircleAvatar(backgroundColor: AppColors.moduleColors['molds']!.withOpacity(0.12), child: Icon(Icons.cake_rounded, color: AppColors.moduleColors['molds'])),
                  title: m.name, subtitle: 'کد: ${m.code} • ${m.shapeLabel}${m.dimA != null ? ' • ${H.num(m.dimA)}×${H.num(m.dimB)}' : ''} • ${H.num(m.servingsPerMold)} نفر',
                  trailing: m.shapeLabel, onTap: () => _edit(context, mold: m),
                  actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
                    if (await ConfirmDialog.show(context, message: 'حذف «${m.name}»؟') == true) { await s.deleteMold(m.id!); if (context.mounted) showSuccess(context, 'حذف شد'); }
                  })],
                );
              }),
        ),
      ]),
      floatingActionButton: LabeledFAB(label: 'قالب جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  Future<void> _edit(BuildContext context, {Mold? mold}) async {
    final code = TextEditingController(text: mold?.code ?? await DB.nextCode('molds', 'MD'));
    final name = TextEditingController(text: mold?.name);
    final dimA = TextEditingController(text: mold?.dimA?.toStringAsFixed(0) ?? '');
    final dimB = TextEditingController(text: mold?.dimB?.toStringAsFixed(0) ?? '');
    final cap = TextEditingController(text: mold?.effectiveCapacity?.toStringAsFixed(0) ?? '');
    final servings = TextEditingController(text: (mold?.servingsPerMold ?? 1).toString());
    String shape = mold?.shapeType ?? 'round';
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(mold == null ? 'قالب جدید' : 'ویرایش قالب'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formField('نام', name, validator: H.required),
        formRow([formField('کد', code), DropdownButtonFormField<String>(value: shape, decoration: const InputDecoration(labelText: 'شکل'), items: const [
          DropdownMenuItem(value: 'round', child: Text('گرد')), DropdownMenuItem(value: 'square', child: Text('مربع')),
          DropdownMenuItem(value: 'rectangle', child: Text('مستطیل')), DropdownMenuItem(value: 'heart', child: Text('قلبی')),
          DropdownMenuItem(value: 'hexagon', child: Text('شش‌ضلعی')), DropdownMenuItem(value: 'star', child: Text('ستاره')),
          DropdownMenuItem(value: 'flower', child: Text('گل‌دار')), DropdownMenuItem(value: 'ring', child: Text('حلقه‌ای')),
          DropdownMenuItem(value: 'loaf', child: Text('نان‌بستی')), DropdownMenuItem(value: 'character', child: Text('کاراکتری')),
          DropdownMenuItem(value: 'custom', child: Text('سفارشی')),
        ], onChanged: (v) => ss(() => shape = v ?? 'round'))]),
        formRow([formField('طول/قطر (cm)', dimA, kb: TextInputType.number), formField('عرض (cm)', dimB, kb: TextInputType.number)]),
        formRow([formField('ظرفیت مؤثر', cap, kb: TextInputType.number), formField('نفرات هر قالب', servings, kb: TextInputType.number)]),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final s = context.read<Store>();
          final m = Mold(id: mold?.id, code: code.text, name: name.text, shapeType: shape,
            dimA: H.parseDouble(dimA.text), dimB: H.parseDouble(dimB.text),
            effectiveCapacity: H.parseDouble(cap.text), servingsPerMold: H.parseInt(servings.text) ?? 1, isActive: true);
          if (mold == null) await s.addMold(m); else await s.updateMold(m);
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }
}

// ===================== ۶) واحدها =====================
class UnitsPage extends StatefulWidget {
  const UnitsPage({super.key});
  @override State<UnitsPage> createState() => _UnitsPageState();
}
class _UnitsPageState extends State<UnitsPage> {
  @override Widget build(BuildContext context) {
    final s = context.watch<Store>();
    return Scaffold(
      body: s.units.isEmpty
        ? EmptyState(message: 'هنوز واحدی ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context))
        : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 12, 12, 80), itemCount: s.units.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (_, i) {
              final u = s.units[i];
              return TileCard(
                leading: CircleAvatar(backgroundColor: AppColors.moduleColors['units']!.withOpacity(0.12), child: Icon(Icons.straighten_rounded, color: AppColors.moduleColors['units'])),
                title: '${u.name} (${u.symbol ?? '-'})', subtitle: 'کد: ${u.code} • ${u.isBase ? "واحد پایه" : "ضریب: ${H.num(u.factor)}"} • ${_typeLabel(u.type)}',
                trailing: u.isBase ? 'پایه' : 'فرعی',
                onTap: () => _edit(context, unit: u),
                actions: [IconButton(icon: const Icon(Icons.delete_outline, color: AppColors.danger), onPressed: () async {
                  if (await ConfirmDialog.show(context, message: 'حذف «${u.name}»؟') == true) { await s.deleteUnit(u.id!); if (context.mounted) showSuccess(context, 'حذف شد'); }
                })],
              );
            }),
      floatingActionButton: LabeledFAB(label: 'واحد جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  String _typeLabel(String t) => switch (t) { 'weight' => 'وزن', 'volume' => 'حجم', 'count' => 'عددی', _ => t };
  Future<void> _edit(BuildContext context, {Unit? unit}) async {
    final s = context.read<Store>();
    final code = TextEditingController(text: unit?.code ?? '');
    final name = TextEditingController(text: unit?.name);
    final symbol = TextEditingController(text: unit?.symbol ?? '');
    final factor = TextEditingController(text: unit?.factor.toStringAsFixed(3) ?? '1');
    String type = unit?.type ?? 'weight';
    bool isBase = unit?.isBase ?? false;
    int? baseId = unit?.baseId;
    final formKey = GlobalKey<FormState>();
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => FormDialog(
      title: Text(unit == null ? 'واحد جدید' : 'ویرایش واحد'),
      content: SingleChildScrollView(child: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        formRow([formField('کد', code, validator: H.required), formField('نام', name, validator: H.required)]),
        formRow([formField('نماد', symbol), DropdownButtonFormField<String>(value: type, decoration: const InputDecoration(labelText: 'نوع'), items: const [
          DropdownMenuItem(value: 'weight', child: Text('وزن')), DropdownMenuItem(value: 'volume', child: Text('حجم')), DropdownMenuItem(value: 'count', child: Text('عددی')),
        ], onChanged: (v) => ss(() => type = v ?? 'weight'))]),
        SwitchListTile(title: const Text('واحد پایه'), value: isBase, onChanged: (v) => ss(() => isBase = v)),
        if (!isBase) formRow([
          formField('ضریب تبدیل', factor, validator: H.requiredNum, kb: TextInputType.number),
          DropdownButtonFormField<int>(value: baseId, decoration: const InputDecoration(labelText: 'واحد پایه'), items: s.units.where((u) => u.isBase && u.type == type && u.id != unit?.id).map((u) => DropdownMenuItem(value: u.id, child: Text(u.name))).toList(), onChanged: (v) => ss(() => baseId = v)),
        ]),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
        ElevatedButton(onPressed: () async {
          if (!formKey.currentState!.validate()) return;
          final u = Unit(id: unit?.id, code: code.text, name: name.text, symbol: symbol.text, type: type,
            isBase: isBase, factor: H.parseDouble(factor.text) ?? 1, baseId: baseId, isActive: true);
          if (unit == null) await s.addUnit(u); else await s.updateUnit(u);
          if (ctx.mounted) { Navigator.pop(ctx); showSuccess(context, 'ذخیره شد'); }
        }, child: const Text('ذخیره')),
      ],
    )));
  }
}

// ===================== ۷) تولید =====================
class ProductionPage extends StatefulWidget {
  const ProductionPage({super.key});
  @override State<ProductionPage> createState() => _ProductionPageState();
}
class _ProductionPageState extends State<ProductionPage> {
  List<Map<String, dynamic>> _list = [];
  Map<String, int> _statusCounts = {};
  double _totalProduced = 0;
  // v58fix: فیلتر دسته‌بندی (از recipe_categories)
  String? _selectedCategory;
  // v60fix: جستجوی تولید بر اساس نام/کد کیک یا کد تولید
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();
  // v68fix: فیلتر وضعیت — با کلیک روی کارت مربع status، لیست به همان وضعیت فیلتر می‌شود.
  String? _statusFilter;
  // v75-dev باه UI: کارت‌های تولید در وضعیت‌های مختلف مخفی باشند؛ با کلیک روی دکمه
  // وضعیت، کارت‌های زیرمجموعش باز/بسته شوند (collapse/expand). حالت پیش‌فرض: همه باز.
  Set<String> _collapsedStatuses = <String>{};
  // v65: حالت انتخاب چندگانه (تیک‌زدن کارت‌ها) حذف شد — تبدیل وضعیت/برگشت گروهی حالا dialog‌محور هستند.
  // v63: سویچ بین «تولید» و «آمار تولیدات» (منتقل‌شده از انبار)
  String _view = 'production'; // production | production_stats
  @override void initState() { super.initState(); _load(); }
  @override void dispose() { _searchCtrl.dispose(); super.dispose(); }
  Future<void> _load() async {
    // v41: همه تولیدها (شامل done) نمایش داده می‌شوند — کاربر می‌تواند تولید تکمیل‌شده را ویرایش/حذف کند.
    // رکوردها حذف نمی‌شوند — فقط وضعیت عوض می‌شود.
    // v55: تولیدات done که کیک‌هایشان کامل فروخته رفته پنهان می‌شوند — ولی فقط بر اساس
    // مانده لایه‌های production این تولید (remaining_qty). این معیار دقیق‌تر از mat_remaining
    // است چون mat_remaining شامل لایه‌های sale_return از تولیدهای دیگر هم می‌شود.
    // وقتی فاکتور برگشت بخورد، کیک به لایه production این تولید برمی‌گردد → remaining_qty>0
    // → تولید دوباره نمایش داده می‌شود و کاربر می‌تواند «برگشت از تولید» بزند.
    // v58fix: افزودن r.category برای فیلتر دسته‌بندی + expiry_date از stock_batches.
    // v58fix: نمایش تولیدات برگشتی (status='returned') همیشه — کاربر می‌خواهد ببیند.
    final filterClause = _selectedCategory != null
      ? " AND r.category = ? "
      : "";
    final filterArgs = _selectedCategory != null ? [_selectedCategory!] : <Object>[];
    _list = await DB.rawQuery(
      "SELECT p.*, r.name recipe_name, r.category recipe_category, r.sale_price recipe_sale_price, "
      // v58fix: expiry_date از اولین stock_batches لایه production این تولید
      "(SELECT b4.expiry_date FROM stock_batches b4 WHERE b4.ref_type = 'production' AND b4.ref_id = p.id AND b4.expiry_date IS NOT NULL ORDER BY b4.id ASC LIMIT 1) AS expiry_date, "
      // v59c-fix: قیمت تمام‌شده (unit_price) لایه production — بهای واقعی این کیک
      // نکته مهم: در جدول stock_batches ستون unit_price است (نه cost). ستون cost وجود ندارد.
      // قبلاً کوئری به b5.cost اشاره می‌کرد که خطای SQLite می‌داد و کل صفحه را crash می‌کرد.
      "(SELECT b5.unit_price FROM stock_batches b5 WHERE b5.ref_type = 'production' AND b5.ref_id = p.id ORDER BY b5.id ASC LIMIT 1) AS unit_cost, "
      // v59c: قیمت فروش محصول finished (از materials.sell_price)
      "(SELECT m.sell_price FROM materials m WHERE m.id = (SELECT b6.material_id FROM stock_batches b6 WHERE b6.ref_type = 'production' AND b6.ref_id = p.id LIMIT 1)) AS sell_price, "
      "COALESCE((SELECT SUM(b.quantity_remaining) FROM stock_batches b WHERE b.ref_type = 'production' AND b.ref_id = p.id), 0) AS remaining_qty, "
      // v48fix3: returned_qty = مجموع کیک‌های برگشتی از فروش برای material این production
      // (از همه sales، نه فقط این production) — برای اصلاح «فروخته/مانده» هنگام برگشت از فروش.
      "COALESCE((SELECT SUM(sri.quantity) FROM sale_return_items sri "
      "  WHERE sri.material_id = (SELECT b3.material_id FROM stock_batches b3 WHERE b3.ref_type = 'production' AND b3.ref_id = p.id LIMIT 1)), 0) AS returned_qty, "
      "COALESCE((SELECT SUM(b2.quantity_remaining) FROM stock_batches b2 "
      "  WHERE b2.material_id = (SELECT b3.material_id FROM stock_batches b3 WHERE b3.ref_type = 'production' AND b3.ref_id = p.id LIMIT 1) "
      "  AND b2.ref_type IN ('production','sale_return')), 0) AS mat_remaining "
          "FROM productions p LEFT JOIN recipes r ON r.id = p.recipe_id "
          // v55: فقط تولیدات done که remaining_qty (مانده لایه‌های production این تولید) > 0
          // نمایش داده می‌شوند. تولیدات دیگر وضعیت‌ها (planned/in_progress/returned/canceled)
          // همیشه نمایش داده می‌شوند.
          // v58fix: تولیدات returned همیشه نمایش داده شوند (کاربر می‌خواهد ببیند).
          // v71fix: وقتی فیلتر وضعیت روی «تکمیل» (done) است، همه تولیدات done نمایش داده
          // شوند (حتی remaining_qty=0) تا کاربر تاریخچه کامل تولیدات تکمیل‌شده را ببیند.
          "WHERE NOT (p.status = 'done' AND "
          "  COALESCE((SELECT SUM(b.quantity_remaining) FROM stock_batches b "
          "    WHERE b.ref_type = 'production' AND b.ref_id = p.id), 0) <= 0 "
          "  AND ? != 'done') "
          "$filterClause"
          "ORDER BY p.id DESC LIMIT 200",
          // v75-dev باه UI: فیلتر وضعیت حذف شد (به‌جای آن collapse/expand). برای اطمینان از
          // نمایش تولیدات done با remaining=0، '?' را 'done' ثابت می‌گذاریم.
          [...filterArgs, 'done']);
    final s = context.read<Store>();
    _statusCounts = await s.productionStatusCounts();
    _totalProduced = await s.totalProducedQty();
    if (mounted) setState(() {});
  }
  @override Widget build(BuildContext context) {
    // v39: صفحه تولید ساده — انبار کیک حذف شد (درخواست کاربر).
    // فقط یک لیست تولیدات با FAB «تولید جدید».
    // v59fix: دکمه «برگشت گروهی» در AppBar اضافه شد تا کاربر بتواند مستقیماً
    // وارد حالت انتخاب شود (قبلاً فقط با long-press روی کارت فعال می‌شد که
    // کاربر نمی‌توانست کشف کند).
    return Scaffold(
      appBar: AppBar(
        title: const Text('تولید کیک',
          style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
        centerTitle: true,
      ),
      body: Column(children: [
        // v63/v64: سویچ بین «تولید» و «آمار تولیدات» — همیشه نمایش داده می‌شود
        // (مشکل قبلی: وقتی production_stats فعال بود، سویچ نمایش داده نمی‌شد و
        //  کاربر نمی‌توانست به تولید برگردد.)
        Padding(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: AppColors.moduleColors['production']!.withOpacity(0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.moduleColors['production']!.withOpacity(0.22))),
          child: Row(children: [
            Expanded(child: GestureDetector(
              onTap: () => setState(() => _view = 'production'),
              child: Container(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8), decoration: BoxDecoration(
                color: _view == 'production' ? AppColors.moduleColors['production'] : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.precision_manufacturing_rounded, size: 18, color: _view == 'production' ? Colors.white : AppColors.moduleColors['production']),
                const SizedBox(width: 6),
                Text('تولید', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: _view == 'production' ? Colors.white : AppColors.moduleColors['production'])),
              ])),
            )),
            Expanded(child: GestureDetector(
              onTap: () => setState(() => _view = 'production_stats'),
              child: Container(padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8), decoration: BoxDecoration(
                color: _view == 'production_stats' ? AppColors.moduleColors['production'] : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.insights_rounded, size: 18, color: _view == 'production_stats' ? Colors.white : AppColors.moduleColors['production']),
                const SizedBox(width: 6),
                Text('آمار تولیدات', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: _view == 'production_stats' ? Colors.white : AppColors.moduleColors['production'])),
              ])),
            )),
          ]),
        )),
        if (_view == 'production_stats')
          // v64: وقتی آمار تولیدات انتخاب شده، فقط آن نمایش داده می‌شود (سویچ باقی می‌ماند)
          Expanded(child: _ProductionStatsView())
        else ...[
        // v69fix: تب‌بندی وضعیت‌ها — قابل اسکرول افقی (برای صفحه‌های کوچک) + نشانگر تعداد.
        // کلیک روی تب → فیلتر لیست به همان وضعیت. تب «همه» همه را نشان می‌دهد.
        // v75-dev باه UI: دکمه‌های وضعیت ۲×۲ زیر هم در پایین سرچ باکس و فیلتر.
        // هر دکمه کارت‌های زیرمجموعش را باز/بسته می‌کند (collapse/expand).
        // حالت پیش‌فرض: همه باز. کلیک toggle می‌کند.
        Padding(padding: const EdgeInsets.fromLTRB(8, 6, 8, 4), child: Column(children: [
          // ردیف اول: همه + برنامه‌ریزی
          Row(children: [
            _statusToggleCard('همه', null, _list.length, AppColors.moduleColors['production']!, Icons.list_rounded, isWide: true),
            const SizedBox(width: 6),
            _statusToggleCard('برنامه‌ریزی', 'planned', _statusCounts['planned'] ?? 0, AppColors.info, Icons.event_note_rounded),
          ]),
          const SizedBox(height: 6),
          // ردیف دوم: در حال اجرا + تکمیل
          Row(children: [
            _statusToggleCard('در حال اجرا', 'in_progress', _statusCounts['in_progress'] ?? 0, AppColors.warning, Icons.play_arrow_rounded),
            const SizedBox(width: 6),
            _statusToggleCard('تکمیل', 'done', _statusCounts['done'] ?? 0, AppColors.success, Icons.check_circle_rounded),
          ]),
          const SizedBox(height: 6),
          // ردیف سوم: لغو/برگشتی (تنها در این ردیف)
          Row(children: [
            _statusToggleCard('لغو/برگشتی', 'returned', (_statusCounts['returned'] ?? 0) + (_statusCounts['canceled'] ?? 0), AppColors.moduleColors['returns']!, Icons.undo_rounded, isWide: true),
          ]),
        ])),
        // v68fix: کارت‌های آمار بالای صفحه حذف شدند — به پایین منتقل می‌شوند.
        // v58fix/v64: فیلتر دسته‌بندی + جستجو در یک سطر کنار هم
        Builder(builder: (ctx) {
          final s = ctx.watch<Store>();
          return Padding(padding: const EdgeInsets.fromLTRB(8, 8, 4, 4), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // فیلتر دسته‌بندی (اگر دسته‌ای وجود دارد) — Expanded برای اشغال فضای مناسب
            if (s.recipeCategories.isNotEmpty) Expanded(flex: 2, child: DropdownButtonFormField<String>(
              value: _selectedCategory,
              decoration: const InputDecoration(labelText: 'دسته‌بندی', isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
              items: [
                const DropdownMenuItem<String>(value: null, child: Text('همه دسته‌ها')),
                ...s.recipeCategories.map((c) => DropdownMenuItem<String>(value: c['code'] as String, child: Text(c['name'] as String? ?? ''))),
              ],
              onChanged: (v) { setState(() { _selectedCategory = v; }); _load(); },
            )),
            if (s.recipeCategories.isNotEmpty) const SizedBox(width: 8),
            // فیلد جستجو — Expanded برای اشغال بقیه فضا
            Expanded(flex: 3, child: TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                labelText: 'جستجو (نام/کد کیک یا کد تولید)',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () { _searchCtrl.clear(); setState(() => _searchQuery = ''); },
                    )
                  : null,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _searchQuery = v.trim()),
            )),
          ]));
        }),
        // v65: دکمه‌های «تبدیل وضعیت گروهی» و «برگشت گروهی» زیر سطر جستجو/فیلتر
        // به‌جای فعال کردن حالت تیک‌زدن، مستقیم dialog باز می‌کنند.
        Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 4), child: Row(children: [
          Expanded(child: ElevatedButton.icon(
            onPressed: () => _showBulkStatusDialog(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.moduleColors['production']!.withOpacity(0.12),
              foregroundColor: AppColors.moduleColors['production'],
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: AppColors.moduleColors['production']!.withOpacity(0.35))),
            ),
            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
            label: const Text('تبدیل وضعیت گروهی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
          )),
          const SizedBox(width: 8),
          Expanded(child: ElevatedButton.icon(
            onPressed: () => _showBulkReturnDialog(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.moduleColors['returns']!.withOpacity(0.12),
              foregroundColor: AppColors.moduleColors['returns'],
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: AppColors.moduleColors['returns']!.withOpacity(0.35))),
            ),
            icon: const Icon(Icons.inventory_2_outlined, size: 18),
            label: const Text('برگشت گروهی به انبار', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
          )),
        ])),
        // v68fix: دکمه «حذف گروهی تولیدات»
        Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 4), child: SizedBox(width: double.infinity, child: ElevatedButton.icon(
          onPressed: () => _showBulkDeleteDialog(),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.danger.withOpacity(0.1),
            foregroundColor: AppColors.danger,
            elevation: 0,
            padding: const EdgeInsets.symmetric(vertical: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: AppColors.danger.withOpacity(0.35))),
          ),
          icon: const Icon(Icons.delete_sweep_rounded, size: 18),
          label: const Text('حذف گروهی تولیدات', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
        ))),
        // v60fix/v68fix: فیلتر زنده لیست بر اساس جستجو + فیلتر وضعیت
        Builder(builder: (_) {
          final q = _searchQuery.toLowerCase();
          List<Map<String, dynamic>> filtered = _list;
          // v75-dev باه UI: حذف کارت‌های وضعیت‌های بسته (collapse). کارت‌های باز نمایش داده می‌شوند.
          if (_collapsedStatuses.isNotEmpty) {
            filtered = filtered.where((p) {
              final st = p['status'] as String? ?? 'planned';
              // returned و canceled در یک دکمه («لغو/برگشتی») با هم toggle می‌شوند
              if (st == 'returned' || st == 'canceled') {
                return !_collapsedStatuses.contains('returned');
              }
              return !_collapsedStatuses.contains(st);
            }).toList();
          }
          if (q.isNotEmpty) {
            filtered = filtered.where((p) {
              final name = (p['recipe_name'] as String? ?? '').toLowerCase();
              final code = (p['code'] as String? ?? '').toLowerCase();
              return name.contains(q) || code.contains(q);
            }).toList();
          }
          return Expanded(child: filtered.isEmpty
            ? (_list.isEmpty
                ? EmptyState(message: 'هنوز تولیدی ثبت نشده', actionLabel: 'افزودن', onAction: () => _edit(context))
                : EmptyState(message: 'تولیدی مطابق جستجو یافت نشد', icon: Icons.search_off_rounded))
            : ListView.separated(padding: const EdgeInsets.fromLTRB(12, 4, 12, 80), itemCount: filtered.length, separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, i) {
                final p = filtered[i];
                final st = p['status'] as String? ?? 'planned';
                final stLabel = switch (st) { 'planned' => 'برنامه‌ریزی', 'in_progress' => 'در حال اجرا', 'done' => 'تکمیل', 'canceled' => 'لغو', 'returned' => 'برگشت‌خورده', 'wasted' => 'ضایعات', _ => st };
                final stColor = switch (st) { 'planned' => AppColors.info, 'in_progress' => AppColors.warning, 'done' => AppColors.success, 'canceled' => AppColors.danger, 'returned' => AppColors.moduleColors['returns']!, 'wasted' => AppColors.danger, _ => AppColors.info };
                double producedQty = (p['produced_qty'] as num?)?.toDouble() ?? 0;
                final bool isProduced = (st == 'done');
                if (!isProduced) producedQty = 0;
                if (st == 'returned') producedQty = 0;
                double remaining = (p['remaining_qty'] as num?)?.toDouble() ?? 0;
                if (st == 'returned') remaining = 0;
                if (!isProduced) remaining = 0;
                final returnedQty = (p['returned_qty'] as num?)?.toDouble() ?? 0;
                final realUnsold = (remaining - returnedQty).clamp(0.0, remaining);
                final soldQty = producedQty > 0 ? (producedQty - realUnsold).clamp(0.0, producedQty) : 0.0;
                final displayRemaining = realUnsold;
                // v59c: قیمت‌ها — تمام‌شده (cost) و فروش (sell_price)
                final unitCost = (p['unit_cost'] as num?)?.toDouble() ?? 0;
                final sellPrice = (p['sell_price'] as num?)?.toDouble() ?? ((p['recipe_sale_price'] as num?)?.toDouble() ?? 0);
                final prodDate = (p['planned_date'] as String?)?.isNotEmpty == true
                  ? p['planned_date'] as String
                  : (p['created_at'] as String?) ?? '';
                // v59c: آیا این کارت قابل «برگشت به انبار» است؟
                //   - تولیدات done با کیک فروخته‌نشده (displayRemaining > 0) → برگشت‌پذیر
                //   - تولیدات returned (که قبلاً برگشت خورده‌اند ولی هنوز لایه دارند) → برگشت‌پذیر
                //   - تولیدات done که کیکشان کامل فروخته رفته → غیربرگشت‌پذیر (ابتدا فاکتور را برگشت بزنید)
                //   - تولیدات done که کیکشان فروخته شده ولی بخشی برگشتی از فروش دارد → برگشت‌پذیر (displayRemaining>0)
                final pid = p['id'] as int;
                // v65: حالت تیک‌زدن حذف شد — تبدیل وضعیت/برگشت گروهی حالا dialog‌محور هستند.
                return Card(
                  // v59c: کارت فشرده‌تر — padding کمتر، elevation کم
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8),
                    side: BorderSide(
                      color: stColor.withOpacity(0.3),
                      width: 0.8)),
                  elevation: 0.5,
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    onTap: () => _edit(context, row: p),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),  // v63: padding کمتر برای ارتفاع کمتر
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        // نوار رنگی وضعیت
                        Container(width: 3, height: 48, margin: const EdgeInsets.only(left: 8, top: 2), decoration: BoxDecoration(color: stColor, borderRadius: BorderRadius.circular(2))),
                        // v60fix: آیکون کیک کمی بزرگ‌تر برای هماهنگی با متن درشت‌تر
                        Icon(Icons.cake_rounded, size: 28, color: stColor.withOpacity(0.85)),
                        const SizedBox(width: 10),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          // v60fix: ردیف اول: نام کیک + برچسب وضعیت (متن درشت‌تر، فاصله بیشتر)
                          Row(children: [
                            Expanded(child: Text(p['recipe_name'] as String? ?? 'نامشخص', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis)),
                            const SizedBox(width: 6),
                            Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: stColor.withOpacity(0.12), borderRadius: BorderRadius.circular(8), border: Border.all(color: stColor.withOpacity(0.3), width: 0.5)),
                              child: Text(stLabel, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: stColor))),
                          ]),
                          const SizedBox(height: 4),
                          // v60fix: ردیف دوم: کد + تاریخ (درشت‌تر)
                          Builder(builder: (_) {
                            final dateText = prodDate.isNotEmpty ? H.toJalali(DateTime.tryParse(prodDate)) : '';
                            final parts = <String>['#${p['code']}'];
                            if (dateText.isNotEmpty) parts.add(dateText);
                            return Text(parts.join('  •  '),
                              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF8B7E6A)));
                          }),
                          // v59c: ردیف قیمت‌ها — تمام‌شده + فروش + سود
                          if (isProduced && (unitCost > 0 || sellPrice > 0)) ...[
                            const SizedBox(height: 4),
                            Wrap(spacing: 10, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [
                              if (unitCost > 0) ...[
                                Text('تمام‌شده: ', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.danger.withOpacity(0.85), fontWeight: FontWeight.w600)),
                                Text(H.money(unitCost), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger)),
                              ],
                              if (sellPrice > 0) ...[
                                Text('فروش: ', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.success.withOpacity(0.85), fontWeight: FontWeight.w600)),
                                Text(H.money(sellPrice), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.success)),
                                if (unitCost > 0) ...[
                                  Text('(${H.money(sellPrice - unitCost)})', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: (sellPrice - unitCost) >= 0 ? AppColors.success.withOpacity(0.7) : AppColors.danger.withOpacity(0.7), fontWeight: FontWeight.w600)),
                                ],
                              ],
                            ]),
                          ],
                          // v63: نشان وضعیت فروش «در انبار» به سمت راست (زیر دکمه‌ها) منتقل شد
                          // تا ارتفاع کارت کمتر شود. این بخش از Expanded حذف شد.
                          if (st == 'in_progress') ...[
                            const SizedBox(height: 4),
                            Text('در حال تولید', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning, fontWeight: FontWeight.w600)),
                          ] else if (st == 'planned') ...[
                            const SizedBox(height: 4),
                            Text('برنامه‌ریزی', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.info, fontWeight: FontWeight.w600)),
                          ],
                        ])),
                        const SizedBox(width: 6),
                        // v63: دکمه‌ها + نشان «در انبار» در یک Column (دکمه‌ها بالا، نشان پایین)
                        // این کار ارتفاع کارت را کم می‌کند چون نشان از Expanded حذف شد.
                        Column(crossAxisAlignment: CrossAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            // v60fix: دکمه «ثبت ضایعات» در کارت (مستقیم از لیست تولیدات)
                            _buildWasteButton(pid),
                            // v59c: دکمه «برگشت به انبار» تک‌به‌تک (دکمه چاپ حذف شد)
                            _buildReturnButton(pid),
                            // دکمه حذف (کوتاه) — فقط در حالت عادی
                            _buildDeleteButton(pid),
                          ]),
                          // v63: نشان «در انبار» زیر دکمه‌ها (سمت چپ دکمه حذف)
                          if (producedQty > 0 || st == 'returned') ...[
                            const SizedBox(height: 4),
                            Builder(builder: (_) {
                              final String label;
                              final Color color;
                              if (st == 'returned') {
                                label = 'برگشت‌خورده'; color = AppColors.moduleColors['returns']!;
                              } else if (soldQty >= 1) {
                                label = 'فروخته شده'; color = AppColors.info;
                              } else if (displayRemaining > 0) {
                                label = 'در انبار'; color = AppColors.success;
                              } else {
                                label = 'موجودی صفر'; color = AppColors.danger;
                              }
                              return Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(5), border: Border.all(color: color.withOpacity(0.3), width: 0.5)),
                                child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: color)));
                            }),
                          ],
                        ]),
                      ]),
                    ),
                  ),
                );
              }),
            );
          }),
        // v65: نوارهای پایین گروهی حذف شدند — تبدیل وضعیت/برگشت گروهی حالا dialog‌محور هستند.
        ],
      ]),
      // v65: FAB فقط در حالت عادی (نه آمار تولیدات) نمایش داده می‌شود
      floatingActionButton: _view == 'production_stats'
        ? null
        : LabeledFAB(label: 'تولید جدید', icon: Icons.add, onPressed: () => _edit(context)),
    );
  }
  // v65: دیالوگ «تبدیل وضعیت گروهی» — کاربر تعداد تولیدات را از یک وضعیت source انتخاب
  // و وضعیت destination را مشخص می‌کند. سیستم N تولید از source را به destination تبدیل می‌کند.
  // شامل «تکمیل» (done) هم می‌شود (با مصرف مواد اولیه و ورود محصول به انبار).
  Future<void> _showBulkStatusDialog() async {
    // گروه‌بندی تولیدات بر اساس وضعیت
    final byStatus = <String, List<Map<String, dynamic>>>{};
    for (final p in _list) {
      final st = p['status'] as String? ?? 'planned';
      byStatus.putIfAbsent(st, () => []).add(p);
    }
    // v68fix: وضعیت‌های source شامل done هم می‌شوند (برگشت از تکمیل).
    final sourceStatuses = <String, String>{
      'planned': 'برنامه‌ریزی',
      'in_progress': 'در حال اجرا',
      'done': 'تکمیل',
      'canceled': 'لغو',
    };
    // وضعیت‌های destination: planned, in_progress, done, canceled
    final destStatuses = <String, String>{
      'planned': 'برنامه‌ریزی',
      'in_progress': 'در حال اجرا',
      'done': 'تکمیل',
      'canceled': 'لغو',
    };
    final colorFor = <String, Color>{
      'planned': AppColors.info,
      'in_progress': AppColors.warning,
      'done': AppColors.success,
      'canceled': AppColors.danger,
    };
    String? sourceStatus;
    int convertCount = 0;
    String? destStatus;
    final countCtrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => AlertDialog(
      title: Text('تبدیل وضعیت گروهی', style: const TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        // نمایش تعداد موجود هر وضعیت
        Container(padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: AppColors.moduleColors['production']!.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('تعداد موجود هر وضعیت:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final entry in sourceStatuses.entries)
                Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: colorFor[entry.key]!.withOpacity(0.1), borderRadius: BorderRadius.circular(6), border: Border.all(color: colorFor[entry.key]!.withOpacity(0.3))),
                  child: Text('${entry.value}: ${H.num((byStatus[entry.key]?.length ?? 0))}',
                    style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: colorFor[entry.key]))),
              Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: AppColors.success.withOpacity(0.1), borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.success.withOpacity(0.3))),
                child: Text('تکمیل: ${H.num((byStatus['done']?.length ?? 0))}',
                  style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.success))),
            ]),
          ])),
        // انتخاب وضعیت source
        Text('از کدام وضعیت تبدیل شود؟', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final entry in sourceStatuses.entries)
            ChoiceChip(
              label: Text('${entry.value} (${byStatus[entry.key]?.length ?? 0})',
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: sourceStatus == entry.key ? Colors.white : colorFor[entry.key])),
              selected: sourceStatus == entry.key,
              selectedColor: colorFor[entry.key],
              backgroundColor: colorFor[entry.key]!.withOpacity(0.1),
              onSelected: (sel) { ss(() { sourceStatus = sel ? entry.key : null; convertCount = 0; countCtrl.text = '0'; }); },
            ),
        ]),
        const SizedBox(height: 12),
        // تعداد
        Text('چند تولید تبدیل شود؟', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(child: TextFormField(
            controller: countCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'تعداد',
              suffixText: sourceStatus != null ? '/ ${byStatus[sourceStatus]?.length ?? 0}' : null,
            ),
            onChanged: (v) { ss(() { convertCount = (H.parseInt(v) ?? 0); }); },
          )),
          if (sourceStatus != null && (byStatus[sourceStatus]?.isNotEmpty ?? false)) ...[
            const SizedBox(width: 8),
            TextButton(onPressed: () { ss(() { convertCount = byStatus[sourceStatus]!.length; countCtrl.text = H.num(convertCount); }); },
              child: const Text('همه', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12))),
          ],
        ]),
        const SizedBox(height: 12),
        // انتخاب وضعیت destination
        Text('به کدام وضعیت تبدیل شود؟', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final entry in destStatuses.entries)
            if (entry.key != sourceStatus)
              ChoiceChip(
                label: Text(entry.value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: destStatus == entry.key ? Colors.white : colorFor[entry.key])),
                selected: destStatus == entry.key,
                selectedColor: colorFor[entry.key],
                backgroundColor: colorFor[entry.key]!.withOpacity(0.1),
                onSelected: (sel) { ss(() { destStatus = sel ? entry.key : null; }); },
              ),
        ]),
        // هشدار برای done
        if (destStatus == 'done')
          Container(padding: const EdgeInsets.all(8), margin: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warning),
              const SizedBox(width: 6),
              Expanded(child: Text('تبدیل به «تکمیل» باعث می‌شود مواد اولیه از انبار کسر و کیک‌ها به انبار تولیدی وارد شوند. مطمئن شوید موجودی مواد کافی است.',
                style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.warning, height: 1.5))),
            ])),
        // v68fix: هشدار برای برگشت از done
        if (sourceStatus == 'done' && destStatus != 'done')
          Container(padding: const EdgeInsets.all(8), margin: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.undo_rounded, size: 16, color: AppColors.danger),
              const SizedBox(width: 6),
              Expanded(child: Text('برگشت از «تکمیل»: کیک‌ها از انبار تولیدی خارج و مواد اولیه به انبار برمی‌گردند. اگر کیک‌ها فروخته شده باشند، این عمل ممکن نیست.',
                style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.danger, height: 1.5))),
            ])),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف', style: TextStyle(fontFamily: 'Vazirmatn'))),
        ElevatedButton.icon(
          onPressed: (sourceStatus == null || destStatus == null || convertCount <= 0) ? null : () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.check_circle_outline, size: 18),
          label: const Text('تبدیل', style: TextStyle(fontFamily: 'Vazirmatn')),
        ),
      ],
    )));
    if (ok != true || sourceStatus == null || destStatus == null || convertCount <= 0) return;
    // محاسبه تعداد موجود source
    final sourceList = byStatus[sourceStatus]!;
    if (convertCount > sourceList.length) {
      showError(context, 'تعداد وارد شده ($convertCount) بیشتر از موجود (${sourceList.length}) است');
      return;
    }
    // تأییدیه نهایی
    final sourceLabel = sourceStatuses[sourceStatus]!;
    final destLabel = destStatuses[destStatus]!;
    final confirm = await ConfirmDialog.show(context,
      title: 'تأیید تبدیل وضعیت',
      message: '$convertCount تولید از «$sourceLabel» به «$destLabel» تبدیل شوند؟${destStatus == 'done' ? '\n\nمواد اولیه از انبار کسر و کیک‌ها به انبار تولیدی وارد می‌شوند.' : ''}',
      confirmText: 'تأیید',
      confirmColor: AppColors.moduleColors['production']!);
    if (confirm != true) return;
    // انتخاب N تولید از source (به ترتیب تاریخ صعودی — قدیمی‌ترین‌ها اول)
    final toConvert = sourceList.toList()
      ..sort((a, b) {
        final da = (a['planned_date'] as String?) ?? (a['created_at'] as String?) ?? '';
        final db = (b['planned_date'] as String?) ?? (b['created_at'] as String?) ?? '';
        return da.compareTo(db);
      });
    final selected = toConvert.take(convertCount).toList();
    // اجرای تبدیل
    final store = context.read<Store>();
    int success = 0;
    final errors = <String>[];
    for (final p in selected) {
      final pid = p['id'] as int;
      try {
        if (destStatus == 'done' && sourceStatus != 'done') {
          // تبدیل به done: نیاز به consumeForProduction (مواد کسر + محصول وارد)
          final recipeId = p['recipe_id'] as int?;
          final servings = (p['servings'] as num?)?.toInt() ?? 1;
          final code = p['code'] as String? ?? '';
          if (recipeId == null) throw Exception('فرمول ندارد');
          await store.consumeForProduction(pid, recipeId, servings, code, allowNegative: store.negativeSales, producedQty: 1);
          await DB.update('productions', {'status': 'done', 'updated_at': DateTime.now().toIso8601String()}, 'id = ?', [pid]);
        } else if (sourceStatus == 'done' && destStatus != 'done') {
          // v68fix: برگشت از done → returnProduction (مواد به انبار، کیک از انبار تولیدی خارج)
          await store.returnProduction(pid);
          await DB.update('productions', {'status': destStatus, 'updated_at': DateTime.now().toIso8601String()}, 'id = ?', [pid]);
        } else {
          // planned, in_progress, canceled: فقط UPDATE مستقیم
          await DB.update('productions', {'status': destStatus, 'updated_at': DateTime.now().toIso8601String()}, 'id = ?', [pid]);
        }
        success++;
      } catch (e) {
        errors.add('#$pid: $e');
      }
    }
    await store.refreshAll();
    await _load();
    if (context.mounted) {
      if (errors.isEmpty) {
        showSuccess(context, '$success تولید به «$destLabel» تبدیل شد');
      } else {
        showError(context, '$success موفق، ${errors.length} خطا:\n${errors.take(3).join('\n')}');
      }
    }
  }

  // v65: دیالوگ «برگشت گروهی به انبار» — تولیدات done با کیک فروخته‌نشده را لیست می‌کند.
  // کاربر چندتا را انتخاب و همگی به انبار برگشت می‌خورند.
  Future<void> _showBulkReturnDialog() async {
    // فیلتر تولیدات قابل برگشت: done یا returned با displayRemaining > 0
    final returnable = <Map<String, dynamic>>[];
    for (final p in _list) {
      final st = p['status'] as String? ?? 'planned';
      final producedQty = (p['produced_qty'] as num?)?.toDouble() ?? 0;
      final isProduced = (st == 'done' || st == 'returned');
      if (!isProduced) continue;
      double remaining = (p['remaining_qty'] as num?)?.toDouble() ?? 0;
      if (st == 'returned') remaining = 0;
      if (!isProduced) remaining = 0;
      final returnedQty = (p['returned_qty'] as num?)?.toDouble() ?? 0;
      final realUnsold = (remaining - returnedQty).clamp(0.0, remaining);
      if (realUnsold > 0) {
        returnable.add(p);
      }
    }
    if (returnable.isEmpty) {
      showError(context, 'هیچ تولید قابل برگشتی وجود ندارد (تولیدات done با کیک فروخته‌نشده)');
      return;
    }
    final selected = <int>{};
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => AlertDialog(
      title: Text('برگشت گروهی به انبار', style: const TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
      content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        // هشدار
        Container(padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.warning),
            const SizedBox(width: 6),
            Expanded(child: Text('برگشت به انبار: تولید لغو می‌شود، مواد اولیه به انبار برمی‌گردد و کیک‌های فروخته‌نشده از انبار خارج می‌شوند.',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.warning, height: 1.5))),
          ])),
        // دکمه انتخاب همه
        Row(children: [
          TextButton.icon(onPressed: () { ss(() { selected.clear(); for (final p in returnable) selected.add(p['id'] as int); }); },
            icon: const Icon(Icons.select_all_rounded, size: 18),
            label: const Text('همه', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12))),
          const Spacer(),
          Text('${selected.length} از ${returnable.length}',
            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.moduleColors['returns']!)),
        ]),
        const SizedBox(height: 8),
        // لیست تولیدات قابل برگشت
        ...returnable.map((p) {
          final pid = p['id'] as int;
          final name = p['recipe_name'] as String? ?? 'نامشخص';
          final code = p['code'] as String? ?? '';
          final st = p['status'] as String? ?? 'planned';
          double remaining = (p['remaining_qty'] as num?)?.toDouble() ?? 0;
          if (st == 'returned') remaining = 0;
          final returnedQty = (p['returned_qty'] as num?)?.toDouble() ?? 0;
          final realUnsold = (remaining - returnedQty).clamp(0.0, remaining);
          final isSelected = selected.contains(pid);
          return CheckboxListTile(
            value: isSelected,
            onChanged: (v) { ss(() { if (v == true) selected.add(pid); else selected.remove(pid); }); },
            dense: true,
            activeColor: AppColors.moduleColors['returns'],
            title: Text('$name ($code)', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w600)),
            subtitle: Text('کیک فروخته‌نشده: ${H.num(realUnsold.toStringAsFixed(0))}',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
          );
        }),
      ]))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف', style: TextStyle(fontFamily: 'Vazirmatn'))),
        ElevatedButton.icon(
          onPressed: selected.isEmpty ? null : () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.moduleColors['returns'], foregroundColor: Colors.white),
          icon: const Icon(Icons.undo_rounded, size: 18),
          label: Text('برگشت (${selected.length})', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      ],
    )));
    if (ok != true || selected.isEmpty) return;
    // تأییدیه نهایی
    final confirm = await ConfirmDialog.show(context,
      title: 'برگشت به انبار گروهی',
      message: '${selected.length} تولید به انبار برمی‌گردند و تولیدشان لغو می‌شود. مواد اولیه هر کیک به انبار برگشت می‌خورد. ادامه؟',
      confirmText: 'برگشت ${selected.length} تولید',
      confirmColor: AppColors.moduleColors['returns']!);
    if (confirm != true) return;
    // اجرای برگشت
    final store = context.read<Store>();
    int success = 0;
    final errors = <String>[];
    for (final pid in selected.toList()) {
      try {
        await store.returnProduction(pid);
        success++;
      } catch (e) {
        errors.add('#$pid: $e');
      }
    }
    await _load();
    if (context.mounted) {
      if (errors.isEmpty) {
        showSuccess(context, '$success تولید به انبار برگشت');
      } else {
        showError(context, '$success موفق، ${errors.length} خطا:\n${errors.take(3).join('\n')}');
      }
    }
  }

  // v68fix: دیالوگ «حذف گروهی تولیدات» — کاربر چند تولید را انتخاب و حذف می‌کند.
  Future<void> _showBulkDeleteDialog() async {
    if (_list.isEmpty) { showError(context, 'تولیدی برای حذف وجود ندارد'); return; }
    final selected = <int>{};
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => AlertDialog(
      title: Text('حذف گروهی تولیدات', style: const TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
      content: SizedBox(width: double.maxFinite, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(padding: const EdgeInsets.all(8), margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(color: AppColors.danger.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.danger),
            const SizedBox(width: 6),
            Expanded(child: const Text('تولیدات done که کیک‌هایشان فروخته شده باشند قابل حذف نیستند.',
              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: AppColors.danger, height: 1.4))),
          ])),
        Text('انتخاب تولیدات (${selected.length} از ${_list.length}):', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Row(children: [
          TextButton(onPressed: () => ss(() { selected.clear(); for (final p in _list) selected.add(p['id'] as int); }), child: const Text('انتخاب همه', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))),
          TextButton(onPressed: () => ss(() => selected.clear()), child: const Text('پاک کردن', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11))),
        ]),
        const SizedBox(height: 4),
        Flexible(child: ListView.builder(shrinkWrap: true, itemCount: _list.length,
          itemBuilder: (_, i) {
            final p = _list[i];
            final pid = p['id'] as int;
            final name = p['recipe_name'] as String? ?? '-';
            final code = p['code'] as String? ?? '';
            final st = p['status'] as String? ?? 'planned';
            final stLabel = switch (st) { 'planned' => 'برنامه‌ریزی', 'in_progress' => 'در حال اجرا', 'done' => 'تکمیل', 'canceled' => 'لغو', 'returned' => 'برگشت‌خورده', 'wasted' => 'ضایعات', _ => st };
            return CheckboxListTile(
              value: selected.contains(pid),
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('$code • $name', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12)),
              subtitle: Text(stLabel, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
              onChanged: (v) => ss(() { if (v == true) selected.add(pid); else selected.remove(pid); }),
            );
          })),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف', style: TextStyle(fontFamily: 'Vazirmatn'))),
        ElevatedButton.icon(
          onPressed: selected.isEmpty ? null : () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.delete_sweep_rounded, size: 18), style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
          label: Text('حذف ${selected.length} تولید', style: const TextStyle(fontFamily: 'Vazirmatn')),
        ),
      ],
    )));
    if (ok != true || selected.isEmpty) return;
    final confirm = await ConfirmDialog.show(context,
      title: 'تأیید حذف',
      message: '${selected.length} تولید حذف شوند؟ این عمل قابل برگشت نیست.',
      confirmText: 'حذف', confirmColor: AppColors.danger);
    if (confirm != true) return;
    final store = context.read<Store>();
    int success = 0;
    final errors = <String>[];
    for (final pid in selected.toList()) {
      try {
        await store.deleteProduction(pid);
        success++;
      } catch (e) {
        errors.add('#$pid: $e');
      }
    }
    await _load();
    if (context.mounted) {
      if (errors.isEmpty) {
        showSuccess(context, '$success تولید حذف شد');
      } else {
        showError(context, '$success حذف شد، ${errors.length} خطا:\n${errors.take(3).join('\n')}');
      }
    }
  }

  // v59c: دکمه «برگشت به انبار» تک‌به‌تک — فقط اگر کارت قابل برگشت باشد و در حالت عادی (نه انتخاب گروهی)
  Widget _buildReturnButton(int pid) {
    // پیدا کردن کارت از _list
    final p = _list.firstWhere((e) => (e['id'] as int) == pid, orElse: () => <String, dynamic>{});
    if (p.isEmpty) return const SizedBox.shrink();
    final st = p['status'] as String? ?? 'planned';
    final producedQty = (p['produced_qty'] as num?)?.toDouble() ?? 0;
    final isProduced = (st == 'done');
    final remaining = (p['remaining_qty'] as num?)?.toDouble() ?? 0;
    final returnedQty = (p['returned_qty'] as num?)?.toDouble() ?? 0;
    final realUnsold = (remaining - returnedQty).clamp(0.0, remaining);
    final displayRemaining = isProduced ? realUnsold : 0.0;
    final bool canReturn = (st == 'done') && displayRemaining > 0;
    // v65: حالت انتخاب حذف شد — فقط canReturn چک می‌شود
    if (!canReturn) return const SizedBox(width: 0);
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      iconSize: 16,
      icon: Icon(Icons.undo_rounded, color: AppColors.moduleColors['returns']),
      tooltip: 'برگشت به انبار',
      onPressed: () async {
        final msg = 'این کیک (۱ عدد) به انبار برمی‌گردد و تولید لغو می‌شود. مواد اولیه به انبار برگشت می‌خورد. ادامه؟';
        if (await ConfirmDialog.show(context, title: 'برگشت به انبار', message: msg, confirmText: 'برگشت', confirmColor: AppColors.moduleColors['returns']!) == true) {
          try {
            await context.read<Store>().returnProduction(pid);
            await _load(); if (context.mounted) showSuccess(context, 'برگشت ثبت شد و مواد این کیک به انبار برگشت');
          } catch (e) { if (context.mounted) showError(context, '$e'); }
        }
      },
    );
  }
  // v60fix: دکمه «ثبت ضایعات» در کارت تولید — برای کیک‌های done که در انبار هستند
  // کاربر می‌تواند مستقیماً از لیست تولیدات کیک خراب را به ضایعات ببرد بدون ورود
  // به فرم ویرایش.
  Widget _buildWasteButton(int pid) {
    final p = _list.firstWhere((e) => (e['id'] as int) == pid, orElse: () => <String, dynamic>{});
    if (p.isEmpty) return const SizedBox.shrink();
    final st = p['status'] as String? ?? 'planned';
    final producedQty = (p['produced_qty'] as num?)?.toDouble() ?? 0;
    final isProduced = (st == 'done');
    final remaining = (p['remaining_qty'] as num?)?.toDouble() ?? 0;
    final returnedQty = (p['returned_qty'] as num?)?.toDouble() ?? 0;
    final realUnsold = (remaining - returnedQty).clamp(0.0, remaining);
    final displayRemaining = isProduced ? realUnsold : 0.0;
    final bool canWaste = (st == 'done') && displayRemaining > 0;
    // v65: حالت انتخاب حذف شد — فقط canWaste چک می‌شود
    if (!canWaste) return const SizedBox(width: 0);
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      iconSize: 16,
      icon: Icon(Icons.delete_sweep_rounded, color: AppColors.danger),
      tooltip: 'ثبت ضایعات',
      onPressed: () => _showWasteDialogForCard(context, pid),
    );
  }
  // v60fix: دیالوگ ثبت ضایعات از کارت تولید (بدون ورود به فرم ویرایش)
  Future<void> _showWasteDialogForCard(BuildContext context, int pid) async {
    final s = context.read<Store>();
    // پیدا کردن material_id کیک تولیدی از stock_batches
    final batchRows = await DB.rawQuery(
      "SELECT material_id, SUM(quantity_remaining) AS qty "
      "FROM stock_batches WHERE ref_type = 'production' AND ref_id = ? "
      "GROUP BY material_id ORDER BY qty DESC LIMIT 1", [pid]);
    if (batchRows.isEmpty || (batchRows.first['qty'] as num?)?.toDouble() == 0) {
      if (context.mounted) showError(context, 'این تولید کیک موجودی در انبار ندارد');
      return;
    }
    final materialId = batchRows.first['material_id'] as int;
    final availableQty = (batchRows.first['qty'] as num?)?.toDouble() ?? 0;
    final mat = s.materialById(materialId);
    if (mat == null) {
      if (context.mounted) showError(context, 'کیک تولیدی پیدا نشد');
      return;
    }
    final qtyCtrl = TextEditingController(text: '1');
    final reasonCtrl = TextEditingController();
    String stage = 'after_baking';
    String wasteType = 'abnormal';  // v75-dev بخش ۷: نوع ضایعات (natural_loss=افت طبیعی / abnormal=غیرعادی)
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, ss) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Row(children: [
            Icon(Icons.delete_sweep_rounded, color: AppColors.danger, size: 22),
            const SizedBox(width: 8),
            const Text('ثبت ضایعات کیک', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
          ]),
          content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(
              color: AppColors.moduleColors['production']!.withOpacity(0.08),
              borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                Icon(Icons.cake_rounded, color: AppColors.moduleColors['production'], size: 20),
                const SizedBox(width: 8),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(mat.name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
                  Text('موجودی قابل ضایعات: ${H.num(availableQty)} عدد', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                ])),
              ]),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'تعداد کیک ضایعاتی', helperText: 'حداکثر مقدار موجودی'),
              validator: (v) {
                final n = H.parseDouble(v) ?? 0;
                if (n <= 0) return 'تعداد باید بیشتر از صفر باشد';
                if (n > availableQty) return 'بیشتر از موجودی ($availableQty)';
                return null;
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(value: stage, decoration: const InputDecoration(labelText: 'مرحله ضایعات'),
              items: const [
                DropdownMenuItem(value: 'after_baking', child: Text('پس از پخت')),
                DropdownMenuItem(value: 'during_production', child: Text('حین تولید')),
                DropdownMenuItem(value: 'storage', child: Text('در انبار (فساد)')),
                DropdownMenuItem(value: 'transport', child: Text('حین حمل')),
              ], onChanged: (v) => ss(() => stage = v ?? 'after_baking'),
            ),
            const SizedBox(height: 8),
            // v75-dev بخش ۷: نوع ضایعات — افت طبیعی (جذب در بهای تمام‌شده) / غیرعادی (هزینه جدا)
            DropdownButtonFormField<String>(value: wasteType, decoration: const InputDecoration(labelText: 'نوع ضایعات', helperText: 'افت طبیعی = جذب در بهای تمام‌شده، غیرعادی = هزینه جدا'),
              items: const [
                DropdownMenuItem(value: 'abnormal', child: Text('ضایعات غیرعادی')),
                DropdownMenuItem(value: 'natural_loss', child: Text('افت طبیعی تولید')),
              ], onChanged: (v) => ss(() => wasteType = v ?? 'abnormal'),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'علت ضایعات (اختیاری)', alignLabelWithHint: true,
                hintText: 'مثلاً بخار رفت، سوخت، فاسد شد'),
            ),
          ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(c, true);
              },
              icon: const Icon(Icons.delete_sweep_rounded, size: 18),
              label: const Text('ثبت ضایعات', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      )),
    );
    if (result != true) return;
    final qty = H.parseDouble(qtyCtrl.text) ?? 0;
    if (qty <= 0) return;
    final reason = reasonCtrl.text.trim();
    if (context.mounted) {
      final ok = await ConfirmDialog.show(context,
        title: 'تأیید ثبت ضایعات',
        message: '$qty عدد از کیک «${mat.name}» به‌عنوان ضایعات ثبت شود؟ این مقدار از انبار خارج می‌شود.',
        confirmText: 'ثبت ضایعات',
        confirmColor: AppColors.danger);
      if (ok != true) return;
    }
    try {
      await s.recordWaste(materialId, qty, mat.unitId,
        productionId: pid, reason: reason, stage: stage, allowNegative: false, wasteType: wasteType);
      await _load();
      if (context.mounted) showSuccess(context, '$qty کیک به‌عنوان ضایعات ثبت شد');
    } catch (e) {
      if (context.mounted) showError(context, '$e');
    }
  }
  // v65: دکمه حذف — همیشه نمایش داده می‌شود (حالت انتخاب حذف شد)
  Widget _buildDeleteButton(int pid) {
    return IconButton(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      iconSize: 16,
      icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 16),
      tooltip: 'حذف',
      onPressed: () async {
        final hasCons = (await DB.count('production_consumptions', where: 'production_id = ?', whereArgs: [pid])) > 0;
        final msg = hasCons ? 'حذف تولید؟ مواد مصرف‌شده و محصول برگشت می‌خورند.' : 'حذف تولید؟';
        if (await ConfirmDialog.show(context, message: msg) == true) {
          await context.read<Store>().deleteProduction(pid);
          await _load(); if (context.mounted) showSuccess(context, hasCons ? 'حذف شد و مواد برگشت' : 'حذف شد');
        }
      },
    );
  }
  Widget _statusChip(String label, int count, Color color, IconData icon) {
    return Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 2), padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Column(children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(height: 4),
        Text(H.num(count), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w800, color: color)),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w600, color: color)),
      ])));
  }
  // v68fix: کارت مربع status در پایین صفحه — کلیک → فیلتر لیست به همان وضعیت. کلیک دوباره → پاک فیلتر.
  // v75-dev باه UI: کارت وضعیت مربع با فاصله کم — toggle (collapse/expand).
  // isWide=true: عرض بیشتر (مثلاً برای «همه» یا ردیف تنها).
  Widget _statusToggleCard(String label, String? statusKey, int count, Color color, IconData icon, {bool isWide = false}) {
    // برای «همه» (statusKey=null): اگر هیچ وضعیتی بسته نباشد، یعنی «همه باز» → active=true
    // برای یک وضعیت مشخص: اگر در _collapsedStatuses نباشد (یعنی باز است) → active=true
    final bool isOpen;
    if (statusKey == null) {
      isOpen = _collapsedStatuses.isEmpty;
    } else {
      isOpen = !_collapsedStatuses.contains(statusKey);
    }
    return Expanded(child: InkWell(
      onTap: () => setState(() {
        if (statusKey == null) {
          // «همه»: اگر همه باز بود، همه را بست (مخفی)؛ وگرنه همه را باز کن
          if (_collapsedStatuses.isEmpty) {
            _collapsedStatuses = {'planned', 'in_progress', 'done', 'returned', 'canceled'};
          } else {
            _collapsedStatuses = <String>{};
          }
        } else {
          // toggle این وضعیت
          if (_collapsedStatuses.contains(statusKey)) {
            _collapsedStatuses.remove(statusKey);
          } else {
            _collapsedStatuses.add(statusKey);
          }
        }
      }),
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        height: 56,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: isOpen ? color.withOpacity(0.16) : color.withOpacity(0.04),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: isOpen ? color : color.withOpacity(0.25), width: isOpen ? 1.5 : 1),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Text(H.num(count), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w800, color: color)),
              const SizedBox(width: 4),
              Icon(isOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 14, color: color.withOpacity(0.7)),
            ]),
            const SizedBox(height: 1),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w700, color: color)),
          ]),
        ]),
      ),
    ));
  }
  Widget _statusCard(String label, String statusKey, int count, Color color, IconData icon) {
    final active = _statusFilter == statusKey;
    return Expanded(child: InkWell(onTap: () => setState(() { _statusFilter = active ? null : statusKey; }), borderRadius: BorderRadius.circular(10),
      child: Container(padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: active ? color.withOpacity(0.18) : color.withOpacity(0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? color : color.withOpacity(0.3), width: active ? 1.5 : 1),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 4),
          Text(H.num(count), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w700, color: color)),
        ]))));
  }
  // v69fix: تب وضعیت (در نوار بالای لیست تولید) — کلیک → فیلتر لیست به همان وضعیت.
  Widget _statusTab(String label, String? statusKey, int count, Color color, IconData icon) {
    final active = _statusFilter == statusKey;
    // v69fix: عرض ثابت برای استفاده در SingleChildScrollView افقی
    // v71fix: با تغییر تب، _load دوباره اجرا می‌شود تا تولیدات done (remaining=0) هم
    // وقتی فیلتر «تکمیل» فعال است نمایش داده شوند.
    return SizedBox(width: 70, child: InkWell(onTap: () {
      setState(() { _statusFilter = active ? null : statusKey; });
      _load();
    }, borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(duration: const Duration(milliseconds: 200), curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: active ? color.withOpacity(0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? color : Colors.transparent, width: 1),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 16, color: active ? color : color.withOpacity(0.7)),
          const SizedBox(height: 3),
          Text(H.num(count), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w800, color: active ? color : const Color(0xFF3E2C1A))),
          const SizedBox(height: 1),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 8.5, fontWeight: FontWeight.w700, color: active ? color : const Color(0xFF6B5D4F))),
        ]))));
  }
  // v48fix6: chip فشرده‌تر برای ردیف تولید/فروخته/مانده — متن داخل کادر با فاصله مناسب
  Widget _qtyChip(String label, double qty, Color color) {
    return Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(color: color.withOpacity(0.08), borderRadius: BorderRadius.circular(6), border: Border.all(color: color.withOpacity(0.45), width: 0.8)),
      child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('$label ', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w600, color: color.withOpacity(0.9))),
        Flexible(child: Text(H.num(qty), style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w800, color: color), overflow: TextOverflow.ellipsis)),
      ]));
  }
  Future<void> _edit(BuildContext context, {Map<String, dynamic>? row}) async {
    // v39: فرم تولید به‌صورت صفحه کامل (Full Screen Page) باز می‌شود، نه dialog.
    // dialog با محتوای زیاد (مواد لازم) هنگ می‌کرد. صفحه کامل اسکرول نرم دارد.
    await Navigator.push(context, MaterialPageRoute(builder: (ctx) => ProductionEditPage(row: row, onSaved: () => _load())));
  }
}

// ===================== v39: صفحه ویرایش تولید (Full Screen Page) =====================
// به‌جای dialog، یک صفحه کامل. این از هنگ dialog جلوگیری می‌کند.
class ProductionEditPage extends StatefulWidget {
  final Map<String, dynamic>? row;
  final Future<void> Function() onSaved;
  const ProductionEditPage({super.key, this.row, required this.onSaved});
  @override State<ProductionEditPage> createState() => _ProductionEditPageState();
}

class _ProductionEditPageState extends State<ProductionEditPage> {
  late final TextEditingController _code;
  late final TextEditingController _servings;
  late final TextEditingController _producedQty;
  late final TextEditingController _plannedDate;
  late final TextEditingController _notes;
  int? _recipeId;
  int? _moldId;
  String _status = 'planned';
  bool _hasConsumption = false;
  bool _loadingCode = false;
  bool _loadingMaterials = false;
  bool _saving = false;
  List<RecipeItem> _recipeItems = [];
  List<Map<String, dynamic>> _materialStatus = [];
  double _scaleFactor = 1.0;
  Store? _store;

  @override void initState() {
    super.initState();
    final row = widget.row;
    _code = TextEditingController(text: row?['code'] as String? ?? '');
    _recipeId = row?['recipe_id'] as int?;
    _moldId = row?['mold_id'] as int?;
    _servings = TextEditingController(text: (row?['servings'] as int? ?? 1).toString());
    _producedQty = TextEditingController(text: (row?['produced_qty'] as num?)?.toDouble().toStringAsFixed(0) ?? '1');
    _plannedDate = TextEditingController(text: row?['planned_date'] as String? ?? H.today());
    _notes = TextEditingController(text: row?['notes'] as String? ?? '');
    _status = row?['status'] as String? ?? 'planned';
    _initialize();
  }

  Future<void> _initialize() async {
    final s = context.read<Store>();
    _store = s;
    final row = widget.row;
    if (row != null) {
      _hasConsumption = (await DB.count('production_consumptions',
        where: 'production_id = ?', whereArgs: [row['id']])) > 0;
    } else {
      setState(() => _loadingCode = true);
      try {
        _code.text = await DB.nextCode('productions', 'PR');
      } catch (_) {
        _code.text = 'PR-NEW';
      } finally {
        if (mounted) setState(() => _loadingCode = false);
      }
    }
    if (row != null && _recipeId != null) {
      await _refreshMaterials();
    }
    if (mounted) setState(() {});
  }

  @override void dispose() {
    _code.dispose();
    _servings.dispose();
    _producedQty.dispose();
    _plannedDate.dispose();
    _notes.dispose();
    super.dispose();
  }

  // v59fix: دیالوگ جستجوی فرمول (کیک) با فیلتر زنده بر اساس نام یا کد
  Future<void> _showRecipeSearch(BuildContext context) async {
    final s = context.read<Store>();
    final searchCtrl = TextEditingController();
    String query = '';
    final selected = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, ss) {
        final all = s.recipes;
        final q = query.trim();
        final filtered = q.isEmpty
          ? all
          : all.where((r) => r.name.toLowerCase().contains(q.toLowerCase()) ||
                            r.code.toLowerCase().contains(q.toLowerCase())).toList();
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('انتخاب فرمول', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                  controller: searchCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'جستجوی نام یا کد کیک',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: q.isNotEmpty
                      ? IconButton(icon: const Icon(Icons.clear, size: 18),
                          onPressed: () { searchCtrl.clear(); ss(() => query = ''); })
                      : null,
                  ),
                  onChanged: (v) => ss(() => query = v),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 320,
                  child: filtered.isEmpty
                    ? Center(child: Text(q.isEmpty ? 'فرمولی ثبت نشده' : 'کیکی یافت نشد',
                        style: const TextStyle(fontFamily: 'Vazirmatn', color: Colors.grey)))
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final r = filtered[i];
                          final isCurrent = r.id == _recipeId;
                          return ListTile(
                            leading: Icon(Icons.cake_rounded,
                              color: isCurrent ? AppColors.moduleColors['production'] : Colors.grey.shade400, size: 22),
                            title: Text(r.name, style: TextStyle(
                              fontFamily: 'Vazirmatn', fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500)),
                            subtitle: Text('کد: ${r.code}',
                              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.grey)),
                            trailing: isCurrent
                              ? Icon(Icons.check_circle, color: AppColors.moduleColors['production'], size: 20)
                              : null,
                            onTap: () => Navigator.pop(ctx, r.id),
                          );
                        },
                      ),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
            ],
          ),
        );
      }),
    );
    searchCtrl.dispose();
    if (selected != null && selected != _recipeId) {
      setState(() => _recipeId = selected);
      final r = s.recipeById(selected);
      if (r != null) {
        _servings.text = r.servings > 0 ? r.servings.toString() : '1';
        setState(() => _moldId = r.moldId);
        await _refreshMaterials();
      }
    }
  }

  Future<void> _refreshMaterials() async {
    final s = _store;
    if (s == null || _recipeId == null) { _materialStatus = []; return; }
    final rid = _recipeId!;
    if (mounted) setState(() => _loadingMaterials = true);
    try {
      _recipeItems = await s.recipeItems(rid);
      final recipe = s.recipeById(rid);
      final baseServings = recipe?.servings ?? 1;
      final targetServings = H.parseInt(_servings.text) ?? 1;
      final producedQty = H.parseDouble(_producedQty.text) ?? 1;
      // v41: ضریب مصرف = (نفرات هدف / نفرات پایه) × تعداد کیک تولیدی
      final servingsFactor = baseServings > 0 ? targetServings / baseServings : 1.0;
      _scaleFactor = producedQty > 0 ? servingsFactor * producedQty : servingsFactor;
      _materialStatus = [];
      for (final it in _recipeItems) {
        if (it.materialId == null) continue;
        final mat = s.materialById(it.materialId);
        final requiredQty = it.quantity * _scaleFactor * (1 + it.wastePercent / 100);
        final stock = mat?.stock ?? 0;
        final short = (stock < requiredQty) ? (requiredQty - stock) : 0.0;
        _materialStatus.add({
          'material': mat,
          'base_qty': it.quantity,
          'required_qty': requiredQty,
          'stock': stock,
          'short': short,
          'unit_name': s.unitName(it.unitId),
          'unit_id': it.unitId,
        });
      }
    } finally {
      if (mounted) setState(() => _loadingMaterials = false);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_recipeId == null) { showError(context, 'فرمول را انتخاب کنید'); return; }
    final s = _store;
    if (s == null) return;
    setState(() => _saving = true);
    try {
      // v41: برای ویرایش تولید done، ابتدا مواد قبلی را برگشت بزن و دوباره کسر کن
      final row = widget.row;
      final isEditing = row != null;
      final oldStatus = row?['status'] as String?;
      final wasDone = oldStatus == 'done' || _hasConsumption;
      if (_status == 'done') {
        await _refreshMaterials();
        bool hasShortage = false;
        final shortages = <String>[];
        for (final m in _materialStatus) {
          if ((m['short'] as double) > 0) {
            hasShortage = true;
            final mat = m['material'] as MaterialItem?;
            shortages.add('• ${mat?.name ?? 'ماده نامشخص'}: موجودی ${H.qty(m['stock'] as double, m['unit_name'] as String?)}، لازم ${H.qty(m['required_qty'] as double, m['unit_name'] as String?)}');
          }
        }
        if (hasShortage && !s.negativeSales) {
          await showDialog<void>(context: context, builder: (c) => AlertDialog(
            title: const Text('موجودی مواد کافی نیست', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
            content: SingleChildScrollView(child: Text('ثبت تولید ممکن نیست. مواد زیر کمبود دارند:\n\n${shortages.join('\n')}\n\nبرای ادامه، در تنظیمات گزینه «خروج مواد در صورت منفی بودن» را فعال کنید یا ابتدا از طریق خرید، موجودی مواد را افزایش دهید.',
              style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13))),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('متوجه شدم'))],
          ));
          return;
        }
      }
      final now = DateTime.now().toIso8601String();
      final sv = H.parseInt(_servings.text) ?? 1;
      final pqRaw = H.parseDouble(_producedQty.text) ?? 0;
      final pq = pqRaw > 0 ? pqRaw : 1.0;
      if (pqRaw <= 0) _producedQty.text = '1';
      if (!isEditing) {
        // v59b: به‌جای یک تولید با produced_qty=N، N تولید جدا با produced_qty=1 بساز
        // تا در صفحه تولیدات N کارت مستقل نمایش داده شود (درخواست کاربر: هر کیک یک کارت).
        // کد همه N کارت یکسان است (شماره بچ) ولی id متفاوت دارند.
        final nCakes = pq.round().clamp(1, 10000);
        for (int i = 0; i < nCakes; i++) {
          final data = {'code': _code.text, 'recipe_id': _recipeId, 'mold_id': _moldId,
            'servings': sv, 'produced_qty': 1.0,
            'planned_date': _plannedDate.text, 'status': _status, 'notes': _notes.text,
            'created_at': now, 'updated_at': now};
          final newId = await DB.insert('productions', data);
          if (_status == 'done') {
            try {
              await s.consumeForProduction(newId, _recipeId!, sv, _code.text, allowNegative: s.negativeSales, producedQty: 1);
            } catch (e) {
              if (mounted) showError(context, '$e');
            }
          }
        }
      } else {
        final id = row['id'] as int;
        final data = {'code': _code.text, 'recipe_id': _recipeId, 'mold_id': _moldId,
          'servings': sv, 'produced_qty': pq,
          'planned_date': _plannedDate.text, 'status': _status, 'notes': _notes.text,
          'created_at': row?['created_at'] as String? ?? now, 'updated_at': now};
        // v41: اگر تولید قبلا done بوده و اکنون هم done است، ابتدا مواد قبلی را برگشت بزن
        if (wasDone) {
          await s.returnProductionForEdit(id);
        }
        await DB.update('productions', data, 'id = ?', [id]);
        // v41: اگر وضعیت جدید done است، مواد را دوباره کسر کن
        if (_status == 'done') {
          try {
            await s.consumeForProduction(id, _recipeId!, sv, _code.text, allowNegative: s.negativeSales, producedQty: pq);
          } catch (e) {
            if (mounted) showError(context, '$e');
          }
        }
      }
      await s.refreshAll();
      await widget.onSaved();
      if (mounted) {
        Navigator.pop(context);
        if (!isEditing && _status == 'done') {
          final nCakes = pq.round().clamp(1, 10000);
          showSuccess(context, 'تولید ثبت شد: $nCakes کیک (هر کیک یک کارت جدا) به انبار اضافه شد');
        } else if (_status == 'done') {
          showSuccess(context, 'تولید ثبت شد و ${H.num(pq)} کیک به انبار اضافه شد');
        } else {
          showSuccess(context, 'ذخیره شد');
        }
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // v60fix: دیالوگ ثبت ضایعات کیک تولیدی (وقتی تولید done است و کیک در انبار است)
  // کاربر می‌تواند تعداد کیک خراب‌شده و علت را وارد کند. ضایعات از انبار خارج می‌شود
  // و در جدول wastes ثبت می‌شود.
  Future<void> _showWasteDialog(BuildContext context) async {
    final row = widget.row;
    if (row == null) return;
    final pid = row['id'] as int;
    final s = _store ?? context.read<Store>();
    // پیدا کردن material_id کیک تولیدی از stock_batches (لایه‌های production این تولید)
    final batchRows = await DB.rawQuery(
      "SELECT material_id, SUM(quantity_remaining) AS qty "
      "FROM stock_batches WHERE ref_type = 'production' AND ref_id = ? "
      "GROUP BY material_id ORDER BY qty DESC LIMIT 1", [pid]);
    if (batchRows.isEmpty || (batchRows.first['qty'] as num?)?.toDouble() == 0) {
      if (context.mounted) showError(context, 'این تولید کیک موجودی در انبار ندارد');
      return;
    }
    final materialId = batchRows.first['material_id'] as int;
    final availableQty = (batchRows.first['qty'] as num?)?.toDouble() ?? 0;
    final mat = s.materialById(materialId);
    if (mat == null) {
      if (context.mounted) showError(context, 'کیک تولیدی پیدا نشد');
      return;
    }
    // دیالوگ برای تعداد و علت
    final qtyCtrl = TextEditingController(text: '1');
    final reasonCtrl = TextEditingController();
    String stage = 'after_baking';
    String wasteType = 'abnormal';  // v75-dev بخش ۷: نوع ضایعات (natural_loss=افت طبیعی / abnormal=غیرعادی)
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, ss) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Row(children: [
            Icon(Icons.delete_sweep_rounded, color: AppColors.danger, size: 22),
            const SizedBox(width: 8),
            const Text('ثبت ضایعات کیک', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
          ]),
          content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(
              color: AppColors.moduleColors['production']!.withOpacity(0.08),
              borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                Icon(Icons.cake_rounded, color: AppColors.moduleColors['production'], size: 20),
                const SizedBox(width: 8),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(mat.name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700)),
                  Text('موجودی قابل ضایعات: ${H.num(availableQty)} عدد', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F))),
                ])),
              ]),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'تعداد کیک ضایعاتی', helperText: 'حداکثر مقدار موجودی'),
              validator: (v) {
                final n = H.parseDouble(v) ?? 0;
                if (n <= 0) return 'تعداد باید بیشتر از صفر باشد';
                if (n > availableQty) return 'بیشتر از موجودی ($availableQty)';
                return null;
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(value: stage, decoration: const InputDecoration(labelText: 'مرحله ضایعات'),
              items: const [
                DropdownMenuItem(value: 'after_baking', child: Text('پس از پخت')),
                DropdownMenuItem(value: 'during_production', child: Text('حین تولید')),
                DropdownMenuItem(value: 'storage', child: Text('در انبار (فساد)')),
                DropdownMenuItem(value: 'transport', child: Text('حین حمل')),
              ], onChanged: (v) => ss(() => stage = v ?? 'after_baking'),
            ),
            const SizedBox(height: 8),
            // v75-dev بخش ۷: نوع ضایعات — افت طبیعی (جذب در بهای تمام‌شده) / غیرعادی (هزینه جدا)
            DropdownButtonFormField<String>(value: wasteType, decoration: const InputDecoration(labelText: 'نوع ضایعات', helperText: 'افت طبیعی = جذب در بهای تمام‌شده، غیرعادی = هزینه جدا'),
              items: const [
                DropdownMenuItem(value: 'abnormal', child: Text('ضایعات غیرعادی')),
                DropdownMenuItem(value: 'natural_loss', child: Text('افت طبیعی تولید')),
              ], onChanged: (v) => ss(() => wasteType = v ?? 'abnormal'),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'علت ضایعات (اختیاری)', alignLabelWithHint: true,
                hintText: 'مثلاً بخار رفت، سوخت، فاسد شد'),
            ),
          ]),
          ),  // Form بسته
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('انصراف')),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(c, true);
              },
              icon: const Icon(Icons.delete_sweep_rounded, size: 18),
              label: const Text('ثبت ضایعات', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      )),
    );
    if (result != true) return;
    final qty = H.parseDouble(qtyCtrl.text) ?? 0;
    if (qty <= 0) return;
    final reason = reasonCtrl.text.trim();
    // تأییدیه نهایی
    if (context.mounted) {
      final ok = await ConfirmDialog.show(context,
        title: 'تأیید ثبت ضایعات',
        message: '$qty عدد از کیک «${mat.name}» به‌عنوان ضایعات ثبت شود؟ این مقدار از انبار خارج می‌شود.',
        confirmText: 'ثبت ضایعات',
        confirmColor: AppColors.danger);
      if (ok != true) return;
    }
    try {
      await s.recordWaste(materialId, qty, mat.unitId,
        productionId: pid, reason: reason, stage: stage, allowNegative: false, wasteType: wasteType);
      if (context.mounted) showSuccess(context, '$qty کیک به‌عنوان ضایعات ثبت شد');
    } catch (e) {
      if (context.mounted) showError(context, '$e');
    }
  }

  @override Widget build(BuildContext context) {
    final s = _store ?? context.watch<Store>();
    final row = widget.row;
    return Scaffold(
      appBar: AppBar(
        title: Text(row == null ? 'تولید جدید' : 'ویرایش تولید', style: const TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // ---- انتخاب فرمول (با جستجوی نام کیک) ----
          // v59fix: اضافه شدن جستجوی نام کیک — وقتی تعداد فرمول‌ها زیاد است،
          // پیدا کردن کیک در dropdown سخت است. حالا با لمس فیلد، یک dialog جستجو
          // باز می‌شود که کاربر می‌تواند نام یا کد کیک را تایپ کند و فیلتر شود.
          InkWell(
            onTap: _hasConsumption ? null : () => _showRecipeSearch(context),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'فرمول',
                helperText: 'با انتخاب فرمول، نفرات و قالب خودکار پر می‌شوند',
                suffixIcon: _recipeId != null && !_hasConsumption
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 20),
                      onPressed: () async {
                        setState(() { _recipeId = null; _recipeItems = []; _materialStatus = []; });
                      },
                    )
                  : const Icon(Icons.search, size: 20),
              ),
              child: Text(
                _recipeId != null
                  ? (s.recipeById(_recipeId)?.name ?? '—')
                  : 'برای جستجوی کیک لمس کنید',
                style: TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 16,
                  color: _recipeId != null ? Colors.black87 : Colors.grey.shade600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          // ---- فیلدها با فاصله مناسب (نه به هم چسبیده) ----
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: TextFormField(
              controller: _code,
              decoration: InputDecoration(labelText: 'کد', enabled: !_hasConsumption && !_loadingCode),
              readOnly: _hasConsumption || _loadingCode,
            )),
            const SizedBox(width: 12),
            Expanded(child: TextFormField(
              controller: _servings,
              keyboardType: TextInputType.number,
              // v41: حتی در حالت done هم قابل ویرایش است (با رفرش مواد)
              decoration: InputDecoration(
                labelText: 'تعداد نفرات',
                helperText: _recipeId != null
                  ? (s.recipeById(_recipeId)?.servings ?? 0) > 0
                    ? 'پایه: ${H.num(s.recipeById(_recipeId)?.servings ?? 0)} نفر'
                    : 'بدون نفرات پایه'
                  : 'ابتدا فرمول را انتخاب کنید',
              ),
              onChanged: (val) => _refreshMaterials(),
            )),
          ]),
          const SizedBox(height: 16),
          TextFormField(
            controller: _producedQty,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'تعداد کیک تولیدی',
              helperText: 'با تکمیل تولید، این تعداد به انبار اضافه می‌شود و مواد به همین نسبت کسر می‌شود',
            ),
            onChanged: (_) => _refreshMaterials(),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            value: _moldId,
            decoration: const InputDecoration(labelText: 'قالب', helperText: 'از فرمول پر شده، قابل تغییر است'),
            items: s.molds.map((m) => DropdownMenuItem(value: m.id, child: Text(m.name))).toList(),
            onChanged: _hasConsumption ? null : (v) => setState(() => _moldId = v),
          ),
          const SizedBox(height: 16),
          dateField('تاریخ برنامه', _plannedDate),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(value: _status, decoration: const InputDecoration(labelText: 'وضعیت'), items: [
            const DropdownMenuItem(value: 'planned', child: Text('برنامه‌ریزی')),
            const DropdownMenuItem(value: 'in_progress', child: Text('در حال اجرا')),
            const DropdownMenuItem(value: 'done', child: Text('تکمیل')),
            DropdownMenuItem(value: 'canceled', enabled: !_hasConsumption, child: const Text('لغو')),
          ], onChanged: (v) => setState(() => _status = v ?? 'planned')),
          if (_hasConsumption) Padding(padding: const EdgeInsets.only(top: 12), child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.warning.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: const Text('برای این تولید مواد از انبار مصرف شده است. اگر تعداد کیک را تغییر دهید، مواد قبلی به انبار برمی‌گردند و مواد جدید بر اساس تعداد جدید کسر می‌شوند. کد و فرمول قفل شده‌اند.',
              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning)),
          )),
          const SizedBox(height: 16),
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(labelText: 'یادداشت'),
            maxLines: 2,
          ),
          // ---- نمایش مواد ----
          if (_recipeId != null) ...[
            const SizedBox(height: 24),
            SectionTitle(title: 'مواد لازم برای تولید (${H.num(_recipeItems.length)})'),
            if (_loadingMaterials) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
            else if (_materialStatus.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('این فرمول ماده‌ای ندارد. ابتدا در بخش فرمول‌ها مواد را اضافه کنید.', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning)))
            else ...[
              Builder(builder: (_) {
                int okCount = 0, lowCount = 0;
                for (final m in _materialStatus) {
                  if ((m['short'] as double) > 0) lowCount++; else okCount++;
                }
                final allOk = lowCount == 0;
                final canProduce = allOk || s.negativeSales;
                return Container(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: (canProduce ? AppColors.success : AppColors.danger).withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: (canProduce ? AppColors.success : AppColors.danger).withOpacity(0.3))),
                  child: Row(children: [
                    Icon(canProduce ? Icons.check_circle_rounded : Icons.block_rounded, color: canProduce ? AppColors.success : AppColors.danger, size: 22),
                    const SizedBox(width: 8),
                    Expanded(child: Text(canProduce
                      ? (allOk ? 'تمام مواد کافی هستند ($okCount ماده) — آماده تولید' : 'برخی مواد کم است اما «خروج مواد در صورت منفی» فعال است ($lowCount مورد) — تولید مجاز است')
                      : '$lowCount ماده با کمبود موجودی — تولید مسدود. در تنظیمات «خروج مواد در صورت منفی» را فعال کنید.',
                      style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: canProduce ? AppColors.success : AppColors.danger))),
                  ]));
              }),
              ..._materialStatus.map((m) {
                final mat = m['material'] as MaterialItem?;
                final requiredQty = m['required_qty'] as double;
                final baseQty = m['base_qty'] as double;
                final stock = m['stock'] as double;
                final short = m['short'] as double;
                final unitName = m['unit_name'] as String?;
                final ok = short <= 0;
                return Container(margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: (ok ? AppColors.success : AppColors.danger).withOpacity(0.05),
                    borderRadius: BorderRadius.circular(8), border: Border.all(color: (ok ? AppColors.success : AppColors.danger).withOpacity(0.25))),
                  child: Row(children: [
                    Icon(ok ? Icons.check_circle_outline : Icons.error_outline, color: ok ? AppColors.success : AppColors.danger, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(mat?.name ?? 'ماده نامشخص', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('پایه: ${H.qty(baseQty, unitName)} × ضریب ${H.num(_scaleFactor.toStringAsFixed(2))} = لازم: ${H.qty(requiredQty, unitName)}',
                        style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF6B5D4F))),
                      Text('موجودی انبار: ${H.qty(stock, unitName)}' + (short > 0 ? '  ⛔ کمبود: ${H.qty(short, unitName)}' : '  ✓ کافی'),
                        style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: ok ? AppColors.success : AppColors.danger)),
                    ])),
                  ]));
              }),
            ],
          ],
          const SizedBox(height: 32),
          // ---- دکمه ذخیره ----
          SizedBox(
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
              label: Text(_saving ? 'در حال ذخیره...' : 'ذخیره تولید', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.moduleColors['production'],
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          // v60fix: دکمه «ثبت ضایعات» — فقط برای تولید done با کیک موجود در انبار
          if (widget.row != null && _hasConsumption) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 50,
              child: OutlinedButton.icon(
                onPressed: _saving ? null : () => _showWasteDialog(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  side: BorderSide(color: AppColors.danger.withOpacity(0.5)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.delete_sweep_rounded),
                label: const Text('ثبت به‌عنوان ضایعات (کیک خراب)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
          const SizedBox(height: 16),
        ]),
      ),
    );
  }
}

// ============================================================
// v45: مدیریت دسته‌بندی‌های کالا (افزودن/ویرایش/حذف)
// ============================================================
class _CategoryManagerDialog extends StatefulWidget {
  @override State<_CategoryManagerDialog> createState() => _CategoryManagerDialogState();
}

class _CategoryManagerDialogState extends State<_CategoryManagerDialog> {
  @override
  Widget build(BuildContext context) {
    final s = context.watch<Store>();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(children: [
          Icon(Icons.category_rounded, color: AppColors.moduleColors['materials']),
          const SizedBox(width: 8),
          const Text('مدیریت دسته‌بندی کالا', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: SizedBox(width: double.maxFinite, child: Column(mainAxisSize: MainAxisSize.min, children: [
          // راهنما
          Container(padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(color: AppColors.moduleColors['materials']!.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline_rounded, size: 18, color: AppColors.moduleColors['materials']),
              const SizedBox(width: 8),
              const Expanded(child: Text('دسته‌بندی‌ها برای دسته‌بندی کالاها در فرم فروش و خرید استفاده می‌شوند. حذف یک دسته، کالاهای آن را به «سایر» منتقل می‌کند.',
                style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Color(0xFF6B5D4F)))),
            ]),
          ),
          Flexible(child: ListView.separated(
            shrinkWrap: true,
            itemCount: s.materialCategories.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (ctx, i) {
              final cat = s.materialCategories[i];
              final color = _parseHex(cat['color'] ?? '#789262');
              return ListTile(
                leading: CircleAvatar(backgroundColor: color, radius: 14),
                title: Text(cat['name'] ?? '', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: Text('${_countMaterials(s, cat['key']!)} کالا',
                  style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF8B7E6A))),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(icon: const Icon(Icons.edit_rounded, size: 20, color: Colors.blue), tooltip: 'ویرایش',
                    onPressed: () => _editCategory(context, s, cat)),
                  IconButton(icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.red), tooltip: 'حذف',
                    onPressed: () => _deleteCategory(context, s, cat['key']!)),
                ]),
              );
            },
          )),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('بستن')),
          ElevatedButton.icon(
            onPressed: () => _addCategory(context, s),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('افزودن دسته', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.moduleColors['materials'], foregroundColor: Colors.white),
          ),
        ],
      ),
    );
  }

  Color _parseHex(String hex) {
    try { return Color(int.parse('FF${hex.replaceAll('#', '')}', radix: 16)); }
    catch (_) { return Colors.grey; }
  }

  int _countMaterials(Store s, String key) {
    return s.materials.where((m) => m.type == key).length;
  }

  static const _colorPalette = ['#8D6E63', '#5C6BC0', '#789262', '#FFA726', '#26A69A', '#EC407A', '#7E57C2', '#42A5F5', '#66BB6A', '#FF7043'];

  Future<void> _addCategory(BuildContext context, Store s) async {
    await _showEditForm(context, 'افزودن دسته‌بندی', '', _colorPalette[0], (n, c) async {
      if (n.trim().isEmpty) return false;
      return await s.addMaterialCategory(n, c);
    });
    if (mounted) setState(() {});
  }

  Future<void> _editCategory(BuildContext context, Store s, Map<String, String> cat) async {
    await _showEditForm(context, 'ویرایش دسته‌بندی', cat['name'] ?? '', cat['color'] ?? '#789262', (n, c) async {
      if (n.trim().isEmpty) return false;
      return await s.updateMaterialCategory(cat['key']!, n, c);
    });
    if (mounted) setState(() {});
  }

  Future<void> _showEditForm(BuildContext context, String title, String initialName, String initialColor, Future<bool> Function(String, String) onSave) async {
    final nameCtrl = TextEditingController(text: initialName);
    String selectedColor = initialColor;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, ss) => AlertDialog(
        title: Text(title, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'نام دسته‌بندی', labelStyle: TextStyle(fontFamily: 'Vazirmatn')), autofocus: true),
          const SizedBox(height: 16),
          const Text('رنگ:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: _colorPalette.map((c) {
            final selected = c == selectedColor;
            return GestureDetector(
              onTap: () => ss(() => selectedColor = c),
              child: Container(width: 32, height: 32, decoration: BoxDecoration(
                color: _parseHex(c),
                shape: BoxShape.circle,
                border: Border.all(color: selected ? Colors.black : Colors.transparent, width: 3),
              ), child: selected ? const Icon(Icons.check, color: Colors.white, size: 18) : null),
            );
          }).toList()),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          ElevatedButton(onPressed: () async {
            final ok = await onSave(nameCtrl.text, selectedColor);
            if (ok && ctx.mounted) Navigator.pop(ctx);
          }, child: const Text('ذخیره')),
        ],
      )),
    );
  }

  Future<void> _deleteCategory(BuildContext context, Store s, String key) async {
    final count = s.materials.where((m) => m.type == key).length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف دسته‌بندی', style: TextStyle(fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700)),
        content: Text(count > 0
          ? 'این دسته $count کالا دارد. با حذف، همه آن کالاها به «سایر» منتقل می‌شوند. ادامه می‌دهید؟'
          : 'این دسته‌بندی حذف شود؟',
          style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (confirm == true) {
      await s.deleteMaterialCategory(key);
      if (mounted) setState(() {});
    }
  }
}

// v48fix4: تابع top-level برای چاپ / PDF دستور پخت + مواد اولیه
// از هر دو صفحه «فرمول‌ها» و «تولید» قابل صدا زدن است.
const MethodChannel _recipePrintChannel = MethodChannel('com.cakemanager.cakemanager/print');

Future<void> printRecipePdf(BuildContext context, Store s, {required Recipe recipe, required List<RecipeItem> items, required String instructions}) async {
  try {
    pw.Font? fontReg, fontBold;
    try {
      fontReg = pw.Font.ttf(await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'));
      fontBold = pw.Font.ttf(await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'));
    } catch (_) {}
    final theme = (fontReg != null && fontBold != null) ? pw.ThemeData.withFont(base: fontReg, bold: fontBold) : pw.ThemeData();
    final storeName = s.storeInfo?.name ?? AppStrings.appName;
    double recipeCost() => items.fold<double>(0, (sum, it) {
      final mat = s.materialById(it.materialId);
      return sum + it.quantity * (mat?.cost ?? 0) * (1 + it.wastePercent / 100);
    });
    final cost = recipeCost();
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      margin: const pw.EdgeInsets.all(40),
      textDirection: pw.TextDirection.rtl,
      build: (ctx) => [
        pw.Center(child: pw.Text(storeName, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold))),
        pw.SizedBox(height: 4),
        pw.Center(child: pw.Text('دستور پخت و مواد اولیه', style: const pw.TextStyle(fontSize: 14, color: PdfColors.grey700))),
        pw.Divider(),
        pw.SizedBox(height: 10),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('نام: ${recipe.name}', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.Text('کد: ${recipe.code}', style: const pw.TextStyle(fontSize: 12)),
        ]),
        pw.SizedBox(height: 4),
        pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text('تعداد نفرات: ${H.num(recipe.servings)}', style: const pw.TextStyle(fontSize: 11)),
          pw.Text('تاریخ: ${H.faDigits(H.today())}', style: const pw.TextStyle(fontSize: 11)),
        ]),
        pw.SizedBox(height: 16),
        pw.Text('مواد اولیه', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.blue700)),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headers: ['ردیف', 'ماده اولیه', 'مقدار', 'واحد', 'ضایعات', 'قیمت'],
          data: [
            for (int i = 0; i < items.length; i++)
              [
                H.num(i + 1),
                s.materialById(items[i].materialId)?.name ?? '-',
                H.num(items[i].quantity),
                s.unitName(items[i].unitId) ?? '-',
                H.percent(items[i].wastePercent),
                H.money(items[i].quantity * (s.materialById(items[i].materialId)?.cost ?? 0) * (1 + items[i].wastePercent / 100)),
              ],
          ],
          headerStyle: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.blue700),
          cellStyle: const pw.TextStyle(fontSize: 11),
          cellAlignment: pw.Alignment.center,
          headerAlignment: pw.Alignment.center,
        ),
        pw.SizedBox(height: 8),
        pw.Container(alignment: pw.Alignment.centerLeft, child: pw.Text('بهای تمام‌شده کل: ${H.money(cost)}', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.red700))),
        pw.SizedBox(height: 20),
        pw.Text('دستور پخت', style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.green700)),
        pw.SizedBox(height: 6),
        if (instructions.trim().isEmpty)
          pw.Text('(دستور پخت ثبت نشده)', style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey600))
        else
          ...instructions.split('\n').where((l) => l.trim().isNotEmpty).map((line) =>
            pw.Padding(padding: const pw.EdgeInsets.only(bottom: 4), child: pw.Text(line.trim(), style: const pw.TextStyle(fontSize: 12, height: 1.8)))),
      ],
    ));
    final dir = await getTemporaryDirectory();
    final safeCode = recipe.code.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final path = '${dir.path}/recipe_$safeCode.pdf';
    await File(path).writeAsBytes(await doc.save());
    await _recipePrintChannel.invokeMethod('printPdf', {'path': path, 'name': 'دستور پخت ${recipe.name}'});
    if (context.mounted) showSuccess(context, 'دستور پخت آماده چاپ است؛ پرینتر یا «ذخیره به‌عنوان PDF» را انتخاب کنید');
  } catch (e) {
    if (context.mounted) showError(context, '$e');
  }
}

class _ProductionStatsView extends StatefulWidget {
  @override State<_ProductionStatsView> createState() => _ProductionStatsViewState();
}
class _ProductionStatsViewState extends State<_ProductionStatsView> {
  List<Map<String, dynamic>> _stats = [];
  bool _loading = true;
  String _sortBy = 'produced'; // produced | sold | revenue | profit
  Store? _store;

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _store = context.read<Store>();
      _store!.addListener(_onStoreChange);
      _load();
    });
  }
  @override void dispose() {
    _store?.removeListener(_onStoreChange);
    super.dispose();
  }
  // v62: با هر تغییر Store (ثبت تولید/فروش/ضایعات) آمار را به‌روز می‌کنیم
  void _onStoreChange() {
    if (_store != null && !_loading) _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      // v61: کوئری آمار هر کیک تولیدی (type='finished')
      // produced_total = تعداد کل تولیدشده (تنها productions done)
      // sold_total = تعداد فروخته شده (از sale_items که recipe/ماده‌شان همین کیک است)
      // in_stock = موجودی فعلی در انبار (materials.stock)
      // wasted = تعداد ضایعات (از wastes که production_id یا material_id این کیک است)
      // revenue = درآمد فروش (sum sale_items quantity * unit_price)
      final rows = await DB.rawQuery('''
        SELECT
          m.id AS mat_id, m.name AS cake_name, m.sell_price, m.stock AS current_stock,
          COALESCE(p.produced, 0) AS produced,
          COALESCE(s.sold, 0) AS sold,
          COALESCE(s.revenue, 0) AS revenue,
          COALESCE(w.wasted, 0) AS wasted
        FROM materials m
        LEFT JOIN (
          SELECT recipe_id_name, COUNT(*) AS produced_cnt, SUM(produced_qty) AS produced
          FROM (
            SELECT p.id, p.recipe_id, p.produced_qty,
                   (SELECT name FROM recipes r WHERE r.id = p.recipe_id) AS recipe_id_name
            FROM productions p WHERE p.status = 'done'
          ) t GROUP BY recipe_id_name
        ) p ON p.recipe_id_name = m.name
        LEFT JOIN (
          SELECT si.material_id, SUM(si.quantity) AS sold, SUM(si.quantity * si.unit_price) AS revenue
          FROM sale_items si
          GROUP BY si.material_id
        ) s ON s.material_id = m.id
        LEFT JOIN (
          SELECT material_id, SUM(quantity) AS wasted FROM wastes GROUP BY material_id
        ) w ON w.material_id = m.id
        WHERE m.type = 'finished' AND m.is_active = 1
        ORDER BY m.name
      ''');
      final stats = <Map<String, dynamic>>[];
      for (final r in rows) {
        final produced = (r['produced'] as num?)?.toDouble() ?? 0;
        final sold = (r['sold'] as num?)?.toDouble() ?? 0;
        final wasted = (r['wasted'] as num?)?.toDouble() ?? 0;
        final currentStock = (r['current_stock'] as num?)?.toDouble() ?? 0;
        final revenue = (r['revenue'] as num?)?.toDouble() ?? 0;
        // سود تقریبی = درآمد - (فروخته‌شده × بهای تمام‌شده تقریبی)
        // بهای تمام‌شده تقریبی = (تولید کل - در انبار - ضایعات) بهای مواد / تولید کل
        // برای سادگی: سود = درآمد - (فروخته‌شده × sell_price × 0.6) — تقریبی
        // بهتر: سود = درآمد - (فروخته‌شده × cost_estimate). چون cost دقیق را نداریم، از proportions استفاده می‌کنیم.
        stats.add({
          'mat_id': r['mat_id'],
          'cake_name': r['cake_name'] as String? ?? '',
          'sell_price': (r['sell_price'] as num?)?.toDouble() ?? 0,
          'produced': produced,
          'sold': sold,
          'wasted': wasted,
          'in_stock': currentStock,
          'revenue': revenue,
          // سود تقریبی = درآمد - (فروخته‌شده × 70٪ قیمت فروش) — فرض متوسط 30٪ تمام‌شده
          'profit': revenue * 0.30,
        });
      }
      if (mounted) setState(() { _stats = stats; _loading = false; });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _sorted {
    final list = List<Map<String, dynamic>>.from(_stats);
    list.sort((a, b) {
      switch (_sortBy) {
        case 'sold': return ((b['sold'] as double) - (a['sold'] as double)).toInt();
        case 'revenue': return ((b['revenue'] as double) - (a['revenue'] as double)).toInt();
        case 'profit': return ((b['profit'] as double) - (a['profit'] as double)).toInt();
        default: return ((b['produced'] as double) - (a['produced'] as double)).toInt();
      }
    });
    return list;
  }

  @override Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_stats.isEmpty) {
      return EmptyState(message: 'هنوز کیک تولیدی ثبت نشده', icon: Icons.cake_rounded);
    }
    // محاسبه مجموع‌ها برای کارت خلاصه
    final totalProduced = _stats.fold<double>(0, (s, r) => s + (r['produced'] as double));
    final totalSold = _stats.fold<double>(0, (s, r) => s + (r['sold'] as double));
    final totalWasted = _stats.fold<double>(0, (s, r) => s + (r['wasted'] as double));
    final totalRevenue = _stats.fold<double>(0, (s, r) => s + (r['revenue'] as double));
    final totalInStock = _stats.fold<double>(0, (s, r) => s + (r['in_stock'] as double));

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 80), children: [
        // ---- کارت خلاصه کلی ----
        Container(padding: const EdgeInsets.all(14), margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [AppColors.moduleColors['production']!, AppColors.moduleColors['production']!.withOpacity(0.7)], begin: Alignment.topRight, end: Alignment.bottomLeft),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.insights_rounded, color: Colors.white, size: 22),
              const SizedBox(width: 8),
              const Text('خلاصه تولیدات', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
              const Spacer(),
              Text('${_stats.length} نوع کیک', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.white70)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _summaryMini('تولید کل', H.num(totalProduced), Icons.cake_rounded),
              const SizedBox(width: 8),
              _summaryMini('فروخته', H.num(totalSold), Icons.sell_rounded),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              _summaryMini('در انبار', H.num(totalInStock), Icons.inventory_2_rounded),
              const SizedBox(width: 8),
              _summaryMini('ضایعات', H.num(totalWasted), Icons.delete_sweep_rounded, color: AppColors.danger),
            ]),
            const SizedBox(height: 8),
            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                const Icon(Icons.payments_rounded, color: Colors.white, size: 18),
                const SizedBox(width: 6),
                const Text('درآمد کل فروش:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Colors.white)),
                const Spacer(),
                Text(H.money(totalRevenue), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
              ])),
          ]),
        ),
        // ---- سوییچ مرتب‌سازی ----
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: [
          const Text('مرتب‌سازی بر اساس:', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF6B5D4F))),
          const SizedBox(width: 8),
          Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
            _sortChip('تولید', 'produced'),
            const SizedBox(width: 6),
            _sortChip('فروش', 'sold'),
            const SizedBox(width: 6),
            _sortChip('درآمد', 'revenue'),
            const SizedBox(width: 6),
            _sortChip('سود تقریبی', 'profit'),
          ]))),
        ])),
        // ---- کارت‌های آمار هر کیک ----
        ..._sorted.map((r) => _cakeStatsCard(r)),
      ]),
    );
  }

  Widget _summaryMini(String label, String value, IconData icon, {Color color = Colors.white}) {
    return Expanded(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 6),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Colors.white70)),
          Text(value, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700, color: color)),
        ])),
      ])));
  }

  Widget _sortChip(String label, String key) {
    final active = _sortBy == key;
    final color = AppColors.moduleColors['production']!;
    return GestureDetector(onTap: () => setState(() => _sortBy = key),
      child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(
        color: active ? color : color.withOpacity(0.08), borderRadius: BorderRadius.circular(8),
        border: Border.all(color: active ? color : color.withOpacity(0.3)),
      ), child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w600, color: active ? Colors.white : color))));
  }

  Widget _cakeStatsCard(Map<String, dynamic> r) {
    final name = r['cake_name'] as String;
    final produced = r['produced'] as double;
    final sold = r['sold'] as double;
    final wasted = r['wasted'] as double;
    final inStock = r['in_stock'] as double;
    final revenue = r['revenue'] as double;
    final profit = r['profit'] as double;
    final sellPrice = r['sell_price'] as double;
    // درصد فروش = فروخته / تولید
    final soldPct = produced > 0 ? (sold / produced * 100).clamp(0, 100) : 0.0;
    final wastePct = produced > 0 ? (wasted / produced * 100).clamp(0, 100) : 0.0;
    // max برای نرمال‌سازی چارت
    final maxBar = [produced, sold, inStock, wasted].reduce((a, b) => a > b ? a : b);
    return Container(margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.moduleColors['production']!.withOpacity(0.2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // ردیف عنوان کیک + قیمت فروش
        Row(children: [
          CircleAvatar(backgroundColor: AppColors.moduleColors['production']!.withOpacity(0.15), radius: 16, child: Icon(Icons.cake_rounded, size: 18, color: AppColors.moduleColors['production'])),
          const SizedBox(width: 8),
          Expanded(child: Text(name, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w700))),
          if (sellPrice > 0) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: AppColors.success.withOpacity(0.12), borderRadius: BorderRadius.circular(6)),
            child: Text('فروش: ${H.money(sellPrice)}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.success))),
        ]),
        const SizedBox(height: 10),
        // چارت میله‌ای: تولید / فروخته / در انبار / ضایعات
        if (maxBar > 0) ...[
          _barRow('تولید', produced, maxBar, AppColors.moduleColors['production']!),
          const SizedBox(height: 4),
          _barRow('فروخته', sold, maxBar, AppColors.success),
          const SizedBox(height: 4),
          _barRow('در انبار', inStock, maxBar, AppColors.info),
          const SizedBox(height: 4),
          _barRow('ضایعات', wasted, maxBar, AppColors.danger),
          const SizedBox(height: 10),
        ],
        // درصدها
        Row(children: [
          _pctChip('فروش $soldPct%', soldPct >= 80 ? AppColors.success : (soldPct >= 50 ? AppColors.warning : AppColors.danger)),
          const SizedBox(width: 6),
          _pctChip('ضایعات $wastePct%', wasted > 10 ? AppColors.danger : AppColors.moduleColors['returns']!),
        ]),
        const SizedBox(height: 8),
        // درآمد و سود
        Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.05), borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('درآمد', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF6B5D4F))),
              Text(H.money(revenue), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.success)),
            ])),
            Container(width: 1, height: 30, color: Colors.grey.shade300),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('سود تقریبی (۳۰٪)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF6B5D4F))),
              Text(H.money(profit), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.primary)),
            ])),
          ])),
      ]),
    );
  }

  Widget _barRow(String label, double value, double max, Color color) {
    final pct = max > 0 ? (value / max).clamp(0.0, 1.0) : 0.0;
    return Row(children: [
      SizedBox(width: 50, child: Text(label, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFF6B5D4F)))),
      const SizedBox(width: 6),
      Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: pct, backgroundColor: color.withOpacity(0.12), valueColor: AlwaysStoppedAnimation<Color>(color), minHeight: 8))),
      const SizedBox(width: 6),
      SizedBox(width: 40, child: Text(H.num(value), textAlign: TextAlign.end, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700))),
    ]);
  }

  Widget _pctChip(String label, Color color) {
    return Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(6), border: Border.all(color: color.withOpacity(0.3))),
      child: Text(label, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: FontWeight.w700, color: color)));
  }
}
