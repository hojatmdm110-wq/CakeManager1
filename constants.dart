// ============================================================
// constants.dart - ثابت‌ها، رنگ‌ها و پالت‌های برند نرم افزار قنادی
// ============================================================
import 'package:flutter/material.dart';

class AppColors {
  // برند اصلی: کاراملی/قهوه‌ای شیرین (مناسب قنادی)
  static const Color primary = Color(0xFF8B4513);
  static const Color primaryLight = Color(0xFFB87333);
  static const Color primaryDark = Color(0xFF5D2E0C);
  static const Color secondary = Color(0xFFFFB74D);
  static const Color accent = Color(0xFFE91E63);

  static const Color bg = Color(0xFFFAF6F1);
  static const Color surface = Colors.white;
  static const Color cardBg = Colors.white;

  static const Color success = Color(0xFF43A047);
  static const Color warning = Color(0xFFFFA000);
  static const Color danger = Color(0xFFE53935);
  static const Color info = Color(0xFF1E88E5);

  // رنگ‌های ماژول‌ها (حذف: accounting, staff, quality, orders)
  static const Map<String, Color> moduleColors = {
    'dashboard': Color(0xFF6A1B9A),
    'materials': Color(0xFF1565C0),
    'finished_products': Color(0xFF558B2F),
    'recipes': Color(0xFF6A1B9A),
    'molds': Color(0xFFE65100),
    'units': Color(0xFF00838F),
    'production': Color(0xFF2E7D32),
    'sales': Color(0xFFC2185B),
    'customers': Color(0xFF1976D2),
    'suppliers': Color(0xFF00796B),
    'purchases': Color(0xFF558B2F),
    'returns': Color(0xFFD84315),
    'settlements': Color(0xFF00838F),
    'costing': Color(0xFF6D4C41),
    'expenses': Color(0xFFAD1457),
    'invoice_design': Color(0xFF4527A0),
    'reports': Color(0xFF5E35B1),
    'settings': Color(0xFF607D8B),
    'conversion': Color(0xFFEF6C00),
    'calendar': Color(0xFF00897B),
    'notifications': Color(0xFFE53935),
    'store': Color(0xFF8E24AA),
    'help': Color(0xFF1976D2), // v48: رنگ ماژول راهنما
    'cheques': Color(0xFF00695C), // v48fix3: رنگ ماژول چک‌ها
    'accounts': Color(0xFF00838F), // v48fix5: رنگ ماژول حساب‌ها/صندوق
  };
}

// پالت‌های رنگی قابل انتخاب در تنظیمات (مدل غنی‌شده: primary / primaryLight / secondary / accent)
class ColorPalette {
  final String id, name;
  final Color primary, primaryLight, secondary, accent;
  const ColorPalette(this.id, this.name, this.primary, this.primaryLight, this.secondary, this.accent);
  // گرادیان دکمه/کارت برند
  List<Color> get gradient => [primary, primaryLight];
}

const List<ColorPalette> colorPalettes = [
  ColorPalette('caramel',    'کاراملی',      Color(0xFF8B4513), Color(0xFFB87333), Color(0xFFD4A373), Color(0xFFE91E63)),
  ColorPalette('chocolate',  'شکلاتی',       Color(0xFF4E342E), Color(0xFF795548), Color(0xFFA1887F), Color(0xFFFFB74D)),
  ColorPalette('mocha',      'نسکافه‌ای',     Color(0xFF3E2723), Color(0xFF5D4037), Color(0xFF8D6E63), Color(0xFFFF7043)),
  ColorPalette('gold',       'طلایی',        Color(0xFF8B6914), Color(0xFFB8860B), Color(0xFFDAA520), Color(0xFFC0392B)),
  ColorPalette('rose',       'رز طلایی',     Color(0xFFAD1457), Color(0xFFD81B60), Color(0xFFF48FB1), Color(0xFFFFD54F)),
  ColorPalette('fuchsia',    'سرخابی',       Color(0xFF880E4F), Color(0xFFAD1457), Color(0xFFEC407A), Color(0xFFFFEB3B)),
  ColorPalette('emerald',    'زمردی',        Color(0xFF1B5E20), Color(0xFF388E3C), Color(0xFF81C784), Color(0xFFFFCA28)),
  ColorPalette('olive',      'زیتونی',       Color(0xFF33691E), Color(0xFF558B2F), Color(0xFFAED581), Color(0xFFFF8F00)),
  ColorPalette('ocean',      'اقیانوس',      Color(0xFF01579B), Color(0xFF0288D1), Color(0xFF4FC3F7), Color(0xFFFFAB40)),
  ColorPalette('indigo',     'نیلی',         Color(0xFF1A237E), Color(0xFF283593), Color(0xFF5C6BC0), Color(0xFFFFAB40)),
  ColorPalette('violet',     'بنفش سلطنتی',  Color(0xFF4527A0), Color(0xFF5E35B1), Color(0xFF9575CD), Color(0xFFFFD54F)),
  ColorPalette('turquoise',  'فیروزه‌ای',    Color(0xFF006064), Color(0xFF00838F), Color(0xFF26C6DA), Color(0xFFFFCA28)),
  ColorPalette('coral',      'مرجانی',       Color(0xFFBF360C), Color(0xFFD84315), Color(0xFFFF8A65), Color(0xFFFFC107)),
  ColorPalette('charcoal',   'زغالی',        Color(0xFF263238), Color(0xFF37474F), Color(0xFF78909C), Color(0xFFFF7043)),
  ColorPalette('saffron',    'زعفرانی',      Color(0xFFE65100), Color(0xFFF57C00), Color(0xFFFFB74D), Color(0xFF6A1B9A)),
  ColorPalette('plum',       'آلو',          Color(0xFF4A148C), Color(0xFF6A1B9A), Color(0xFFBA68C8), Color(0xFFFFC107)),
  ColorPalette('teal',       'سبزآبی',       Color(0xFF004D40), Color(0xFF00695C), Color(0xFF4DB6AC), Color(0xFFFF7043)),
  ColorPalette('crimson',    'لاچی',         Color(0xFF8E0000), Color(0xFFB71C1C), Color(0xFFE57373), Color(0xFFFFC107)),
  ColorPalette('slate',      'سربی',         Color(0xFF37474F), Color(0xFF546E7A), Color(0xFF90A4AE), Color(0xFFFF7043)),
  ColorPalette('amber',      'کهربایی',      Color(0xFFFF6F00), Color(0xFFFF8F00), Color(0xFFFFB300), Color(0xFF4A148C)),
];

class AppSizes {
  static const double radius = 14;
  static const double radiusSm = 8;
  static const double radiusLg = 20;
  static const double padding = 16;
  static const double paddingSm = 8;
  static const double paddingLg = 24;
  static const double cardElevation = 1.5;
  static const double iconSize = 22;
  static const double titleSize = 18;
  static const double bodySize = 14;
  static const double captionSize = 12;
  static const double fieldSpacing = 18; // v41: فاصله بیشتر بین فیلدها برای خوانایی بهتر
}

class AppStrings {
  static const String appName = 'دستیار قنادی ارکیده';
  static const String appVersion = '۳.۲۵.۱۵';
  static const String tagline = 'سیستم جامع مدیریت تولید قنادی';
  static const String developer = 'آریا کد';
  static const String developerEmail = 'hojatmdm110@gmail.com';
}

// بخش‌های قابل فعال/غیرفعال در فاکتور
class InvoiceSection {
  final String id, label;
  const InvoiceSection(this.id, this.label);
}
const List<InvoiceSection> invoiceSections = [
  InvoiceSection('header', 'سربرگ و عنوان فاکتور'),
  InvoiceSection('logo', 'نمایش لوگو'),
  InvoiceSection('seller', 'کادر مشخصات فروشنده'),
  InvoiceSection('customer', 'اطلاعات خریدار'),
  InvoiceSection('items_table', 'جدول اقلام'),
  InvoiceSection('summary', 'جمع‌بندی و مالیات'),
  InvoiceSection('signature', 'امضا و مهر'),
  InvoiceSection('footer', 'فوتر و توضیحات'),
];

// رنگ‌های متناوب برای ردیف‌های جدول فاکتور
const List<Color> invoiceRowColors = [
  Color(0xFFFFFFFF),
  Color(0xFFFDF6EC),
];

// تعریف ماژول‌ها (۱۶ ماژول: افزودن «انبار کیک تولیدی»)
class ModuleDef {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  const ModuleDef(this.id, this.title, this.subtitle, this.icon, this.color);
}

const List<ModuleDef> allModules = [
  ModuleDef('dashboard', 'داشبورد', 'نمای کلی و KPI', Icons.dashboard_rounded, Color(0xFF6A1B9A)),
  ModuleDef('materials', 'مواد اولیه', 'انبار و موجودی', Icons.inventory_2_rounded, Color(0xFF1565C0)),
  // v36: انبار کیک تولیدی از allModules حذف شد — ادغام در صفحه تولید (تب انبار کیک)
  // moduleColors['finished_products'] همچنان حفظ شده تا کدهای موجود بدون خطا کار کنند.
  ModuleDef('recipes', 'فرمول‌ها', 'دستور پخت و نسخه‌بندی', Icons.menu_book_rounded, Color(0xFF6A1B9A)),
  ModuleDef('conversion', 'تبدیل فرمول', 'بر اساس وزن و قالب', Icons.calculate_rounded, Color(0xFFEF6C00)),
  ModuleDef('molds', 'قالب‌ها', 'اشکال و ابعاد', Icons.cake_rounded, Color(0xFFE65100)),
  ModuleDef('units', 'واحدها', 'تبدیل واحدها', Icons.straighten_rounded, Color(0xFF00838F)),
  ModuleDef('production', 'تولید', 'برنامه‌ریزی و اجرا (انبار کیک در تب دوم)', Icons.local_fire_department_rounded, Color(0xFF2E7D32)),
  ModuleDef('sales', 'فروش', 'فاکتور و تسویه', Icons.point_of_sale_rounded, Color(0xFFC2185B)),
  ModuleDef('customers', 'مشتریان', 'CRM و سابقه', Icons.people_rounded, Color(0xFF1976D2)),
  ModuleDef('suppliers', 'تأمین‌کنندگان', 'مدیریت تأمین', Icons.local_shipping_rounded, Color(0xFF00796B)),
  ModuleDef('purchases', 'خرید', 'رسید انبار', Icons.shopping_cart_rounded, Color(0xFF558B2F)),
  ModuleDef('returns', 'ضایعات و برگشت‌ها', 'برگشت فروش/خرید/تولید و ضایعات', Icons.undo_rounded, Color(0xFFD84315)),
  ModuleDef('settlements', 'بدهی‌ها و تسویه', 'بدهکار و طلبکار', Icons.account_balance_wallet_rounded, Color(0xFF00838F)),
  ModuleDef('costing', 'هزینه‌یابی', 'قیمت تمام‌شده', Icons.price_change_rounded, Color(0xFF6D4C41)),
  ModuleDef('expenses', 'هزینه‌های جاری', 'هزینه‌های عملیاتی کسب‌وکار', Icons.receipt_long_rounded, Color(0xFFAD1457)),
  // v40: ماژول «طراحی فاکتور» مستقل حذف شد — تنظیمات فاکتور اکنون در صفحه «تنظیمات» است
  // ModuleDef('invoice_design', 'طراحی فاکتور', 'ویرایشگر گرافیکی فاکتور', Icons.design_services_rounded, Color(0xFF4527A0)),
  ModuleDef('reports', 'گزارش‌گیری', 'تحلیل و خروجی', Icons.assessment_rounded, Color(0xFF5E35B1)),
  ModuleDef('calendar', 'تقویم کاری', 'رویدادها و یادآوری', Icons.calendar_month_rounded, Color(0xFF00897B)),
  ModuleDef('notifications', 'اعلانات', 'هشدارها و یادآور', Icons.notifications_rounded, Color(0xFFE53935)),
  ModuleDef('store', 'فروشگاه', 'اطلاعات و لوگو', Icons.store_rounded, Color(0xFF8E24AA)),
  ModuleDef('cheques', 'چک‌ها', 'مدیریت چک‌های دریافتی/پرداختی', Icons.account_balance_wallet_rounded, Color(0xFF00695C)), // v48fix3
  ModuleDef('accounts', 'حساب‌ها و صندوق', 'صندوق، بانک، جابجایی وجه', Icons.savings_rounded, Color(0xFF00838F)), // v48fix5
  ModuleDef('settings', 'تنظیمات', 'پیکربندی و پشتیبان', Icons.settings_rounded, Color(0xFF607D8B)),
];

// ---- دسته‌بندی‌های هزینه‌های جاری (v13) ----
class ExpenseCategoryDef {
  final String id;
  final String title;
  final IconData icon;
  final Color color;
  const ExpenseCategoryDef(this.id, this.title, this.icon, this.color);
}

const List<ExpenseCategoryDef> expenseCategories = [
  ExpenseCategoryDef('rent', 'اجاره', Icons.home_work_rounded, Color(0xFF5D4037)),
  ExpenseCategoryDef('salary', 'حقوق و دستمزد', Icons.badge_rounded, Color(0xFF1976D2)),
  ExpenseCategoryDef('utilities', 'آب و برق و گاز', Icons.bolt_rounded, Color(0xFFF9A825)),
  ExpenseCategoryDef('phone', 'تلفن و اینترنت', Icons.phone_rounded, Color(0xFF00838F)),
  ExpenseCategoryDef('advertising', 'تبلیغات و بازاریابی', Icons.campaign_rounded, Color(0xFFE91E63)),
  ExpenseCategoryDef('maintenance', 'نگهداری و تعمیرات', Icons.build_rounded, Color(0xFF6D4C41)),
  ExpenseCategoryDef('transport', 'حمل و نقل', Icons.local_shipping_rounded, Color(0xFF558B2F)),
  ExpenseCategoryDef('taxes', 'مالیات و عوارض', Icons.account_balance_rounded, Color(0xFFD84315)),
  ExpenseCategoryDef('other', 'سایر', Icons.more_horiz_rounded, Color(0xFF757575)),
];

// دسته‌بندی بر اساس id
ExpenseCategoryDef expenseCategoryById(String id) {
  return expenseCategories.firstWhere(
    (c) => c.id == id,
    orElse: () => expenseCategories.last,
  );
}
