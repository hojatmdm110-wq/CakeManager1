// ============================================================
// main.dart - نقطه ورود، روتر اصلی و bottom navigation
// ============================================================
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'core/constants.dart';
import 'core/helpers.dart';
import 'core/backup_service.dart';
import 'core/license_service.dart'; // v40: قفل نرم‌افزار
import 'core/app_lock_service.dart'; // v41: قفل ورود با اثر انگشت/پین
import 'core/theme.dart';
import 'providers/store.dart';
import 'widgets/widgets.dart';
import 'features/inventory_pages.dart';
import 'features/commerce_pages.dart';
import 'features/admin_pages.dart';
import 'features/returns_pages.dart';
import 'features/expenses_pages.dart';
import 'features/license_activation_page.dart'; // v40: صفحه فعال‌سازی
import 'features/lock_screen_page.dart'; // v41: صفحه قفل ورود
import 'features/help_page.dart'; // v48: صفحه راهنما

// ---- لیست صفحات (v37: اضافه شدن id ماژول برای navigation ریشه‌ای) ----
// v36: انبار کیک تولیدی حذف شد - ادغام در صفحه تولید (تب انبار کیک).
// v37: هر PageEntry یک id ماژول دارد تا navigation به‌جای index عددی از id استفاده کند.
// اینطوری حذف/اضافه ماژول مشکلی در navigation ایجاد نمی‌کند.
final List<_PageEntry> _pages = [
  _PageEntry('dashboard', 'داشبورد', Icons.dashboard_rounded, AppColors.moduleColors['dashboard']!, () => DashboardPage(go: (id) => _globalGoById(id))),
  _PageEntry('materials', 'مواد اولیه', Icons.inventory_2_rounded, AppColors.moduleColors['materials']!, () => const MaterialsPage()),
  _PageEntry('recipes', 'فرمول‌ها', Icons.menu_book_rounded, AppColors.moduleColors['recipes']!, () => const RecipesPage()),
  _PageEntry('conversion', 'تبدیل فرمول', Icons.calculate_rounded, AppColors.moduleColors['conversion']!, () => const ConversionPage()),
  _PageEntry('molds', 'قالب‌ها', Icons.cake_rounded, AppColors.moduleColors['molds']!, () => const MoldsPage()),
  _PageEntry('units', 'واحدها', Icons.straighten_rounded, AppColors.moduleColors['units']!, () => const UnitsPage()),
  _PageEntry('production', 'تولید', Icons.local_fire_department_rounded, AppColors.moduleColors['production']!, () => const ProductionPage()),
  _PageEntry('sales', 'فروش', Icons.point_of_sale_rounded, AppColors.moduleColors['sales']!, () => const SalesPage()),
  _PageEntry('customers', 'مشتریان', Icons.people_rounded, AppColors.moduleColors['customers']!, () => const CustomersPage()),
  _PageEntry('suppliers', 'تأمین‌کنندگان', Icons.local_shipping_rounded, AppColors.moduleColors['suppliers']!, () => const SuppliersPage()),
  _PageEntry('purchases', 'خرید', Icons.shopping_cart_rounded, AppColors.moduleColors['purchases']!, () => const PurchasesPage()),
  _PageEntry('returns', 'ضایعات و برگشت‌ها', Icons.undo_rounded, AppColors.moduleColors['returns']!, () => const ReturnsPage()),
  _PageEntry('settlements', 'بدهی‌ها و تسویه', Icons.account_balance_wallet_rounded, AppColors.moduleColors['settlements']!, () => const SettlementsPage()),
  _PageEntry('cheques', 'چک‌ها', Icons.account_balance_wallet_rounded, AppColors.moduleColors['cheques']!, () => const ChequesPage()), // v48fix3
  _PageEntry('accounts', 'حساب‌ها و صندوق', Icons.savings_rounded, AppColors.moduleColors['accounts']!, () => const AccountsPage()), // v48fix5
  _PageEntry('costing', 'هزینه‌یابی', Icons.price_change_rounded, AppColors.moduleColors['costing']!, () => const CostingPage()),
  _PageEntry('expenses', 'هزینه‌های جاری', Icons.receipt_long_rounded, AppColors.moduleColors['expenses']!, () => const ExpensesPage()),
  _PageEntry('reports', 'گزارش‌گیری', Icons.assessment_rounded, AppColors.moduleColors['reports']!, () => const ReportsPage()),
  _PageEntry('calendar', 'تقویم کاری', Icons.calendar_month_rounded, AppColors.moduleColors['calendar']!, () => const CalendarPage()),
  _PageEntry('notifications', 'اعلانات', Icons.notifications_rounded, AppColors.moduleColors['notifications']!, () => const NotificationsPage()),
  _PageEntry('store', 'فروشگاه', Icons.store_rounded, AppColors.moduleColors['store']!, () => const StorePage()),
  _PageEntry('settings', 'تنظیمات', Icons.settings_rounded, AppColors.moduleColors['settings']!, () => const SettingsPage()),
  _PageEntry('help', 'راهنما', Icons.help_outline_rounded, AppColors.moduleColors['help']!, () => HelpPage(go: (id) => _globalGoById(id))), // v48: صفحه راهنما
];

// ---- bottom navigation با id ماژول (v37: ریشه‌ای، بدون index عددی) ----
// این آیتم‌ها در bottom navigation نمایش داده می‌شوند.
const List<String> _bottomNavIds = ['dashboard', 'materials', 'sales', 'calendar', 'production'];

// ---- callback جهتی برای navigation از بیرون (مثل داشبورد) ----
// v37: navigation بر اساس id ماژول (string) به‌جای index عددی.
// این ریشه‌ای است: حذف/اضافه ماژول هیچ navigation را خراب نمی‌کند.
void Function(String)? _globalNavigateById;
void _globalGoById(String id) => _globalNavigateById?.call(id);
// حفظ _globalGo(int) برای سازگاری با کدهای قدیمی (تبدیل به id)
@Deprecated('Use _globalGoById instead')
void _globalGo(int i) {
  if (i >= 0 && i < _pages.length) _globalNavigateById?.call(_pages[i].id);
}

class _PageEntry {
  final String id;          // v37: شناسه ماژول (مثل 'production', 'sales')
  final String title; final IconData icon; final Color color; final Widget Function() builder;
  _PageEntry(this.id, this.title, this.icon, this.color, this.builder);
}

// ---- helper: پیدا کردن index یک PageEntry بر اساس id ----
int _pageIndexById(String id) => _pages.indexWhere((p) => p.id == id);
String _pageIdByIndex(int i) => (i >= 0 && i < _pages.length) ? _pages[i].id : 'dashboard';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const CakeManagerApp());
}

class CakeManagerApp extends StatelessWidget {
  const CakeManagerApp({super.key});
  @override Widget build(BuildContext context) {
    return ChangeNotifierProvider(create: (_) => Store()..init(),
      child: Consumer<Store>(builder: (context, store, _) {
        AppTheme.applyPalette(store.colorPaletteId);
        return MaterialApp(
          title: AppStrings.appName,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          // ---- v36: حالت تم سه‌گانه (light/dark/system) ----
          themeMode: switch (store.themeMode) {
            'dark' => ThemeMode.dark,
            'light' => ThemeMode.light,
            _ => ThemeMode.system, // system (پیروی از تم گوشی)
          },
          builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
          // v40: درب قفل نرم‌افزار — اگر فعال نباشد، صفحه فعال‌سازی نمایش داده می‌شود
          home: const _LicenseGate(child: HomePage()),
        );
      }),
    );
  }
}

// ============================================================
// _LicenseGate - درب قفل فعال‌سازی نرم‌افزار (v40) + قفل ورود (v41)
// ============================================================
// در هر بار اجرای برنامه، وضعیت فعال‌سازی را بررسی می‌کند.
// اگر فعال نباشد، صفحه فعال‌سازی را نمایش می‌دهد.
// در غیر این صورت، صفحه اصلی برنامه را نمایش می‌دهد.
// v41: اگر قفل ورود (پین/اثر انگشت) فعال باشد، صفحه قفل ورود نمایش داده می‌شود.
class _LicenseGate extends StatefulWidget {
  final Widget child;
  const _LicenseGate({required this.child});
  @override State<_LicenseGate> createState() => _LicenseGateState();
}

class _LicenseGateState extends State<_LicenseGate> with WidgetsBindingObserver {
  bool? _activated;
  bool _locked = false;  // v41: آیا صفحه قفل ورود نمایش داده شود؟
  bool _gatePaused = false;

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);  // v41: برای قفل هنگام resume
    _check();
  }

  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _check() async {
    final ok = await LicenseService.isActivated();
    // v41: اگر فعال‌سازی OK و قفل ورود فعال است، صفحه قفل نمایش بده
    final lockEnabled = await AppLockService.isEnabled();
    if (mounted) {
      setState(() {
        _activated = ok;
        _locked = ok && lockEnabled;
      });
    }
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) async {
    // v41: وقتی اپ از background به foreground برمی‌گردد، اگر قفل ورود فعال است، صفحه قفل نمایش بده
    if (state == AppLifecycleState.resumed && _gatePaused) {
      _gatePaused = false;
      final lockEnabled = await AppLockService.isEnabled();
      if (lockEnabled && _activated == true && mounted) {
        setState(() => _locked = true);
      }
    } else if (state == AppLifecycleState.paused) {
      _gatePaused = true;
    }
  }

  void _onUnlocked() {
    setState(() => _locked = false);
  }

  @override Widget build(BuildContext context) {
    if (_activated == null) {
      return const Directionality(textDirection: TextDirection.rtl,
        child: Scaffold(body: Center(child: CircularProgressIndicator(strokeWidth: 2))));
    }
    if (_activated == false) {
      return LicenseActivationPage(onActivated: () => setState(() => _activated = true));
    }
    // v41: نمایش صفحه قفل ورود
    if (_locked) {
      return LockScreenPage(onUnlocked: _onUnlocked);
    }
    return widget.child;
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  // v37: به‌جای index عددی، id ماژول فعلی ذخیره می‌شود (پایدار در برابر حذف/اضافه ماژول).
  String _currentId = 'dashboard';
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  DateTime? _lastBackPress;

  // ---- مدیریت دکمه برگشت: ابتدا به داشبورد، سپس دوبار زدن برای خروج ----
  Future<void> _handleBackPress() async {
    if (_currentId != 'dashboard') {
      setState(() => _currentId = 'dashboard');
      return;
    }
    final now = DateTime.now();
    final messenger = ScaffoldMessenger.of(context);
    if (_lastBackPress == null || now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
      _lastBackPress = now;
      messenger.showSnackBar(const SnackBar(
        content: Text('برای خروج از برنامه، دوباره دکمه بازگشت را بزنید'),
        duration: Duration(seconds: 2),
      ));
      return;
    }
    _lastBackPress = null;
    await SystemNavigator.pop();
  }

  // v58fix: انتخاب تم — پاپ‌آپ بیضی عمودی سفارشی با OverlayEntry.
  // همیشه باز می‌شود (تضمین‌شده چون مستقیم به Overlay اضافه می‌شود)، فقط آیکن، تیک فعال.
  // مکان: سمت چپ دکمه، زیر دکمه (مطابق درخواست کاربر).
  Future<void> _showThemePicker(BuildContext context, Store store) async {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final Size size = box.size;
    // مختصات دکمه در صفحه
    final Offset topLeft = box.localToGlobal(Offset.zero);
    final Offset bottomLeft = box.localToGlobal(Offset(0, size.height));
    final double screenWidth = MediaQuery.of(context).size.width;
    final double screenHeight = MediaQuery.of(context).size.height;

    // ابعاد پاپ‌آپ بیضی عمودی
    const double popupWidth = 56;   // عرض بیضی
    const double itemHeight = 44;    // ارتفاع هر آیکن
    const double popupHeight = 3 * itemHeight + 16; // ارتفاع کل + padding
    // v58fix: سمت چپ دکمه — left = لبه چپ دکمه (در RTL، دکمه سمت راست AppBar است)
    // اما برای هم‌راستا شدن، popup زیر دکمه متمرکز شود
    double leftPos = topLeft.dx + (size.width - popupWidth) / 2;
    if (leftPos < 4) leftPos = 4;
    if (leftPos + popupWidth > screenWidth - 4) leftPos = screenWidth - 4 - popupWidth;
    // top = پایین دکمه + فاصله
    double topPos = bottomLeft.dy + 6;
    // اگر از پایین صفحه بیرون می‌زند، بالای دکمه باز کن
    if (topPos + popupHeight > screenHeight - 8) {
      topPos = topLeft.dy - popupHeight - 6;
    }

    late OverlayEntry entry;
    entry = OverlayEntry(builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final bgColor = isDark ? const Color(0xFF2A211A) : Colors.white;
      final borderColor = isDark ? const Color(0xFF3D3329) : const Color(0xFFE8E0D2);
      return Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          // لایه شفاف برای بستن با tap بیرون
          Positioned.fill(child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => entry.remove(),
          )),
          // پاپ‌آپ بیضی عمودی
          Positioned(
            left: leftPos,
            top: topPos,
            child: Container(
              width: popupWidth,
              height: popupHeight,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(popupWidth / 2),  // بیضی عمودی
                border: Border.all(color: borderColor, width: 0.8),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.4 : 0.15), blurRadius: 10, offset: const Offset(0, 3))],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _themeOvalItem(ctx, entry, Icons.light_mode_rounded, const Color(0xFFFFB300), 'light', store.themeMode == 'light', store),
                  _themeOvalItem(ctx, entry, Icons.dark_mode_rounded, const Color(0xFF5C6BC0), 'dark', store.themeMode == 'dark', store),
                  _themeOvalItem(ctx, entry, Icons.brightness_auto_rounded, const Color(0xFF00897B), 'system', store.themeMode == 'system', store),
                ],
              ),
            ),
          ),
        ]),
      );
    });
    Overlay.of(context).insert(entry);
  }

  // v58fix: آیتم بیضی عمودی — فقط آیکن، تیک فعال در گوشه
  Widget _themeOvalItem(BuildContext ctx, OverlayEntry entry, IconData icon, Color color, String mode, bool isSelected, Store store) {
    return InkWell(
      borderRadius: BorderRadius.circular(28),
      onTap: () {
        entry.remove();
        if (mode != store.themeMode) {
          store.saveSetting('theme_mode', mode);
        }
      },
      child: Container(
        width: 48,
        height: 40,
        margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primaryColor.withOpacity(0.15) : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Stack(alignment: Alignment.center, children: [
          Icon(icon, size: 24, color: isSelected ? AppTheme.primaryColor : color),
          if (isSelected)
            Positioned(
              bottom: 2,
              right: 2,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: AppTheme.primaryColor, shape: BoxShape.circle, border: Border.all(color: Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFF2A211A) : Colors.white, width: 1.2)),
                child: const Icon(Icons.check_rounded, size: 10, color: Colors.white),
              ),
            ),
        ]),
      ),
    );
  }


  // ---- خروج با دکمه (تأیید) ----
  Future<void> _exitWithConfirm() async {
    final ok = await ConfirmDialog.show(context, message: 'خروج از برنامه؟');
    if (ok == true) {
      await SystemNavigator.pop();
    }
  }

  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // v37: navigation بر اساس id ماژول (string)
    _globalNavigateById = (id) => setState(() => _currentId = id);
  }

  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      final store = context.read<Store>();
      if (store.backupOnExit) {
        try { await BackupService.backup(); } catch (_) {}
      }
    }
  }

  @override Widget build(BuildContext context) {
    final store = context.watch<Store>();
    final currentIndex = _pageIndexById(_currentId);
    final currentEntry = currentIndex >= 0 ? _pages[currentIndex] : _pages[0];
    final bottomIndex = _bottomNavIds.indexOf(_currentId);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async { if (!didPop) await _handleBackPress(); },
      child: Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        // v48fix6: فقط عنوان بخش بدون ایکون + truncate سرریز برای جلوگیری از افتادن روی دکمه سایدبار
        title: Text(currentEntry.title, style: const TextStyle(fontSize: 18, fontFamily: 'Vazirmatn', fontWeight: FontWeight.w700),
          maxLines: 1, overflow: TextOverflow.ellipsis),
        leading: IconButton(icon: const Icon(Icons.menu_rounded), onPressed: () => _scaffoldKey.currentState?.openDrawer()),
        actions: [
          if (store.loading) const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))),
          IconButton(icon: const Icon(Icons.search_rounded), tooltip: 'جستجوی کلی', onPressed: () => showSearch(context: context, delegate: GlobalSearchDelegate(onNavigate: (id) => setState(() => _currentId = id)))),
          Stack(alignment: Alignment.topLeft, children: [
            IconButton(icon: const Icon(Icons.notifications_rounded), onPressed: () => setState(() => _currentId = 'notifications')),
            if (store.unreadCount > 0)
              Positioned(top: 6, left: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.5)), child: Text(H.num(store.unreadCount), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 9, fontWeight: FontWeight.w700, color: Colors.white)))),
          ]),
          // v54/v56fix1: دکمه تم → آیکون سفید مثل سایر دکمه‌های AppBar.
          // v56fix1: Builder برای گرفتن context محلی دکمه (نه کل Scaffold) تا مکان
          // popup دقیقاً زیر دکمه و هم‌راستا با لبه راست دکمه باشد.
          Builder(builder: (btnCtx) => IconButton(
            icon: Icon(store.themeMode == 'dark' ? Icons.dark_mode_rounded
                : (store.themeMode == 'light' ? Icons.light_mode_rounded : Icons.brightness_auto_rounded)),
            tooltip: 'حالت نمایش: ${store.themeMode == 'dark' ? 'تاریک' : (store.themeMode == 'light' ? 'روشن' : 'سیستم')}',
            onPressed: () => _showThemePicker(btnCtx, store),
          )),
          // v48fix7: حذف دکمه خروج از AppBar — خروج از سایدبار قابل دسترسی است
        ],
      ),
      drawer: _AppDrawer(currentId: _currentId, onSelected: (id) { setState(() => _currentId = id); Navigator.pop(context); }, onExit: _exitWithConfirm),
      body: store.loading && _currentId == 'dashboard'
        ? const Center(child: CircularProgressIndicator())
        : currentEntry.builder(),
      bottomNavigationBar: _BottomNav(
        currentIndex: bottomIndex < 0 ? 0 : bottomIndex,
        onTap: (i) => setState(() => _currentId = _bottomNavIds[i]),
        unreadCount: store.unreadCount,
      ),
      ),
    );
  }
}

// ---- bottom navigation: تخت، گوشه مربع، کادر مستطیل بزرگ دور آیکون فعال با حرکت نرم و افکت کشیدگی ----
class _BottomNav extends StatefulWidget {
  final int currentIndex; final ValueChanged<int> onTap; final int unreadCount;
  const _BottomNav({required this.currentIndex, required this.onTap, this.unreadCount = 0});
  @override State<_BottomNav> createState() => _BottomNavState();
}

class _BottomNavState extends State<_BottomNav> with SingleTickerProviderStateMixin {
  static final _items = [
    _NavItem('خانه', Icons.home_rounded),
    _NavItem('انبار', Icons.inventory_2_rounded),
    _NavItem('فروش', Icons.point_of_sale_rounded),
    _NavItem('تقویم', Icons.calendar_month_rounded),
    _NavItem('تولید', Icons.bakery_dining_rounded),
  ];

  late final AnimationController _ctrl;
  late final Animation<double> _curve;
  int _oldIndex = 0;

  @override void initState() {
    super.initState();
    _oldIndex = widget.currentIndex;
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
    _curve = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
  }
  @override void didUpdateWidget(covariant _BottomNav old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) {
      _oldIndex = old.currentIndex;
      _ctrl.forward(from: 0);
    }
  }
  @override void dispose() { _ctrl.dispose(); super.dispose(); }

  double _xFor(int i, int n, bool rtl) => (rtl ? 1 - 2 * i / (n - 1) : -1 + 2 * i / (n - 1)).toDouble();

  @override Widget build(BuildContext context) {
    final n = _items.length;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // v46: بازگرداندن سبک v44 — پس‌زمینه سفید (تم روشن) / تیره گرم (تم تاریک)
    // کادر آیکون فعال: افکت شیشه‌ای (BackdropFilter blur) + رنگ پالت بسیار کم‌رنگ + border پالت
    // آیکون و متن فعال: رنگ پالت؛ غیرفعال: خاکستری ملایم
    final barColor = isDark ? const Color(0xFF2A211A) : Colors.white;
    final inactiveColor = isDark ? const Color(0xFF9B8E7D) : const Color(0xFF8B7E6A);
    // v46: رنگ بسیار کم‌رنگ پالت برای شیشه (۸٪)
    final activeCardColor = AppTheme.primaryColor.withOpacity(isDark ? 0.10 : 0.06);
    final activeCardBorder = AppTheme.primaryColor.withOpacity(isDark ? 0.45 : 0.35);
    return Container(
      decoration: BoxDecoration(
        color: barColor,
        border: Border(top: BorderSide(color: isDark ? const Color(0xFF3D3329) : const Color(0xFFE8E0D2), width: 0.5)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(isDark ? 0.3 : 0.06), blurRadius: 4, offset: const Offset(0, -1))],
      ),
      child: SafeArea(child: SizedBox(height: 68, child: Stack(children: [
        // ---- کادر شیشه‌ای دور آیکون فعال: لغزش نرم + کش در حین حرکت + شیشه (blur) ----
        // v70fix: کادر با حالت کشیده (مستطیلی) از موقعیت قبلی به جدید حرکت می‌کند.
        // کش در وسط حرکت بیشینه است (sin(t*π)) تا روی آیکون انتخابی کشیده دیده شود.
        AnimatedBuilder(animation: _curve, builder: (_, __) {
          final t = _curve.value;
          final pos = _xFor(_oldIndex, n, rtl) + (_xFor(widget.currentIndex, n, rtl) - _xFor(_oldIndex, n, rtl)) * t;
          // v70fix: کش در حین حرکت — sin(t*π) در وسط بیشینه (1.5x) و در ابتدا/انتها عادی (1x).
          final stretch = 1 + 0.5 * math.sin(t * math.pi);
          return Align(
            alignment: Alignment(pos, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / n,
              child: Center(child: ClipRRect(
                // v48fix4: گردی کمتر (8 به‌جای 13) — گوشه‌های کم‌گرد
                borderRadius: BorderRadius.circular(8),
                // v46: افکت شیشه‌ای واقعی — blur روی پس‌زمینه زیر
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                  child: Container(
                    width: 64 * stretch, height: 52,
                    decoration: BoxDecoration(
                      // v46: بسیار کم‌رنگ — تقریباً شفاف با تون ملایم پالت
                      color: activeCardColor,
                      // v48fix4: گردی کمتر (8)
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: activeCardBorder, width: 1.0),
                    ),
                  ),
                ),
              )),
            ),
          );
        }),
        // ---- ردیف آیتم‌ها ----
        Row(children: [for (int i = 0; i < n; i++) Expanded(child: _buildItem(context, i, isDark, inactiveColor))]),
      ]))),
    );
  }

  Widget _buildItem(BuildContext context, int i, bool isDark, Color inactiveColor) {
    final item = _items[i];
    final active = i == widget.currentIndex;
    // v70fix: آیکون فعال ابتدا بزرگ‌تر (1.25) سپس به اندازه عادی (1.0) برمی‌گردد.
    // کاربر: «اول بزرگتر بشه بعد کوچک بشه اندازه اولش بشه».
    return InkWell(
      onTap: () => widget.onTap(i),
      child: Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(alignment: Alignment.topLeft, children: [
          // v70fix: انیمیشن scale بر اساس progress انیمیشن کادر (همگام با کش).
          // t=0 → scale 1.0 (عادی)، t=0.5 → scale 1.25 (بزرگ‌تر)، t=1 → scale 1.0 (عادی).
          AnimatedBuilder(animation: _curve, builder: (_, __) {
            final t = _curve.value;
            final isMovingTarget = (i == widget.currentIndex);
            final scale = isMovingTarget ? (1.0 + 0.25 * math.sin(t * math.pi)) : 1.0;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Transform.scale(
                scale: scale,
                child: Icon(item.icon,
                  key: ValueKey('icon_${i}_$active'),
                  size: 23,
                  color: active ? AppTheme.primaryColor : inactiveColor,
                  // v57fix: سایه ملایم زیر آیکون فعال برای برجسته‌تر شدن
                  shadows: active ? [Shadow(color: AppTheme.primaryColor.withOpacity(0.3), blurRadius: 6, offset: const Offset(0, 2))] : null,
                ),
              ),
            );
          }),
          if (i == 3 && widget.unreadCount > 0) Positioned(top: -3, left: -5, child: Container(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), decoration: BoxDecoration(color: AppColors.danger, borderRadius: BorderRadius.circular(8), border: Border.all(color: isDark ? const Color(0xFF241C16) : Colors.white, width: 1)), child: Text(H.num(widget.unreadCount), style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 8, fontWeight: FontWeight.w700, color: Colors.white)))),
        ]),
        const SizedBox(height: 4),
        // v57fix: متن فعال با انیمیشن fade + وزن بیشتر
        AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 200),
          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active ? AppTheme.primaryColor : inactiveColor),
          child: Text(item.label),
        ),
      ]))),
    );
  }
}

class _NavItem {
  final String label; final IconData icon;
  const _NavItem(this.label, this.icon);
}

class _AppDrawer extends StatelessWidget {
  final String currentId; final ValueChanged<String> onSelected; final VoidCallback onExit;
  const _AppDrawer({required this.currentId, required this.onSelected, required this.onExit});
  @override Widget build(BuildContext context) {
    final store = context.watch<Store>();
    return Drawer(
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF241C16) : const Color(0xFFFDFBF8),
      child: SafeArea(child: CustomScrollView(slivers: [
        SliverToBoxAdapter(child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          decoration: BoxDecoration(gradient: LinearGradient(colors: [AppTheme.primaryColor, AppTheme.primaryLightColor], begin: Alignment.topRight, end: Alignment.bottomLeft)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              // v68fix: تصویر واقعی نرم‌افزار (به‌جای آیکون کیک پیش‌فرض)
              Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(14)), child: Image.asset('assets/assets/app_icon_512.png', width: 48, height: 48, fit: BoxFit.contain)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(store.storeInfo?.name ?? AppStrings.appName, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white)),
                Text(AppStrings.tagline, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.white70)),
              ])),
            ]),
            const SizedBox(height: 12),
            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(20)),
              child: Text('نسخه ${AppStrings.appVersion}', style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: Colors.white))),
          ]),
        )),
        SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8), sliver: SliverList(delegate: SliverChildBuilderDelegate(
          (ctx, i) => _DrawerTile(
            title: _pages[i].title, icon: _pages[i].icon, color: _pages[i].color,
            selected: _pages[i].id == currentId, badge: _badge(store, _pages[i].id), onTap: () => onSelected(_pages[i].id),
          ),
          childCount: _pages.length,
        ))),
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: Card(child: ListTile(leading: const Icon(Icons.power_settings_new_rounded, color: AppColors.danger), title: const Text('خروج از برنامه', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: FontWeight.w600)), onTap: () { Navigator.pop(context); onExit(); })))),
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ])),
    );
  }
  // v37: badge بر اساس id ماژول (نه index عددی)
  String? _badge(Store s, String id) {
    switch (id) {
      case 'materials': return s.materials.isEmpty ? null : H.num(s.materials.length);
      case 'recipes': return s.recipes.isEmpty ? null : H.num(s.recipes.length);
      case 'production': {
        // v37: badge تولید — تعداد تولیدهای فعال (غیرتکمیل و غیربرگشت) از cache همگام.
        // استفاده از productionStatusCounts (async) در badge غیرممکن است، پس از شمارش مستقیم استفاده می‌کنیم.
        // به‌جای آن، فقط در صورت وجود تولید فعال، badge نمایش می‌دهیم (در drawer، به‌صورت async به‌روز می‌شود).
        return null;  // badge در drawer از طریق FutureBuilder در نسخه بعدی به‌روز خواهد شد
      }
      case 'customers': return s.customers.isEmpty ? null : H.num(s.customers.length);
      case 'suppliers': return s.suppliers.isEmpty ? null : H.num(s.suppliers.length);
      case 'notifications': return s.unreadCount == 0 ? null : H.num(s.unreadCount);
      default: return null;
    }
  }
}

class _DrawerTile extends StatelessWidget {
  final String title; final IconData icon; final Color color;
  final bool selected; final String? badge; final VoidCallback onTap;
  const _DrawerTile({required this.title, required this.icon, required this.color, required this.selected, this.badge, required this.onTap});
  @override Widget build(BuildContext context) {
    return Material(color: Colors.transparent, child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(margin: const EdgeInsets.symmetric(vertical: 2, horizontal: 4), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: selected ? color : color.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
            child: Icon(icon, size: 18, color: selected ? Colors.white : color)),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 14, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? color : (Theme.of(context).brightness == Brightness.dark ? const Color(0xFFE8DFD3) : const Color(0xFF3D2B1F))))),
          if (badge != null) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(10)), child: Text(badge!, style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, fontWeight: FontWeight.w700, color: color))),
        ]),
      ),
    ));
  }
}

// v57fix2: کلاس _ThemeOvalPopup حذف شد — به‌جای آن از showMenu استاندارد Flutter
// استفاده می‌شود که همیشه باز می‌شود و توسط Flutter مدیریت موقعیت می‌شود.
// کاربر گزارش داده بود که popup قبلی «کلا نابود شد، باز نمیشه».
