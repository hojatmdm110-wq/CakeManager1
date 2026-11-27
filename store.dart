// ============================================================
// store.dart - مرکز state (نسخه ۴): FIFO واقعی، برگشت اسناد، تسویه
// ============================================================
import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:shamsi_date/shamsi_date.dart';
import '../core/db.dart';
import '../core/models.dart';
import '../core/helpers.dart';
import '../core/stock_service.dart';
import '../core/theme.dart'; // ---- v36: برای AppTheme.applyPalette در resetAllSettings ----
import '../core/notification_service.dart';
import '../core/backup_service.dart'; // v48: بکاپ خودکار
import '../core/ledger_service.dart'; // v75-dev: اتصال عملیات به حسابداری دوبل

class Store extends ChangeNotifier {
  List<Unit> units = [];
  List<MaterialItem> materials = [];
  List<Mold> molds = [];
  List<Recipe> recipes = [];
  List<Customer> customers = [];
  List<Supplier> suppliers = [];
  List<AppNotification> notifications = [];
  List<CalendarEvent> events = [];
  StoreInfo? storeInfo;

  // ---- v45: دسته‌بندی‌های قابل تنظیم کالا (مواد خام/بسته‌بندی/سایر + دلخواه) ----
  // هر دسته: {key, name, color} — key مقدار ذخیره‌شده در materials.type است.
  // دسته 'finished' (محصول تمام‌شده) از طریق تولید ساخته می‌شود و قابل حذف نیست.
  List<Map<String, String>> materialCategories = [
    {'key': 'raw', 'name': 'مواد خام', 'color': '#8D6E63'},
    {'key': 'packaging', 'name': 'بسته‌بندی', 'color': '#5C6BC0'},
    {'key': 'other', 'name': 'سایر', 'color': '#789262'},
  ];

  bool _loading = false;
  bool get loading => _loading;
  String? _error;
  String? get error => _error;

  // ---- تنظیمات ----
  bool darkMode = false;
  // ---- v36: حالت تم سه‌گانه (light/dark/system) ----
  // مقادیر: 'light', 'dark', 'system' (پیروی از تم گوشی).
  // darkMode همچنان حفظ شده تا کدهای قدیمی بدون خطا کار کنند (معادل themeMode=='dark').
  String themeMode = 'system';
  bool vatEnabled = false;
  bool negativeSales = false;
  bool backupOnExit = false;
  // v48: بکاپ خودکار
  bool autoBackupEnabled = false;
  String autoBackupInterval = 'weekly'; // daily / weekly / monthly
  String? lastAutoBackup; // ISO timestamp آخرین بکاپ خودکار
  String colorPaletteId = 'caramel';
  String invoiceOrientation = 'portrait';
  String invoiceSize = 'A4';
  String invoiceAlignH = 'center'; // تراز افقی محتوا: left/center/right
  String invoiceAlignV = 'top';    // تراز عمودی محتوا: top/middle/bottom
  int invoiceMargin = 28;          // حاشیه برگه (pt)
  String defaultInvoiceType = 'simple';
  // toggle بخش‌های فاکتور
  Map<String, bool> invoiceSections = {
    'header': true, 'logo': true, 'seller': true, 'customer': true,
    'items_table': true, 'summary': true, 'signature': true, 'footer': true,
  };
  bool showLogo = true;
  bool showSignature = true;
  bool showStamp = true;
  bool showSeller = true;
  String invoiceFooterText = 'کالاها با مسئولیت خریدار تحویل گردید. مرجوعی فقط تا ۲۴ ساعت پس از تحویل.';

  // ---- تنظیمات طراحی فاکتور (v13: ویرایشگر گرافیکی) ----
  String invoicePrimaryColor = '';     // خالی = پیش‌فرض پالت
  String invoiceAccentColor = '';
  int invoiceLogoSize = 60;            // اندازه لوگو (px)
  String invoiceFontFamily = 'Vazirmatn';
  int invoiceFontSizeBody = 10;
  int invoiceFontSizeTitle = 16;
  // v61: لیست نام بانک‌ها برای چک‌ها — قابل افزودن/ویرایش/حذف توسط کاربر
  // پیش‌فرض: بانک‌های معروف ایران؛ ذخیره‌شده در settings با کلید 'bank_names' (با | جدا)
  List<String> bankNames = const [];
  List<String> invoiceSectionOrder = const []; // ترتیب نمایش بخش‌ها
  List<String> dashboardShortcuts = const []; // آی‌دی ماژول‌های منتخب کاربر

  Future<void> init() async {
    await DB.get();
    // واحدها و قالب‌های پیش‌فرض همیشه موجود بمانند (حتی بعد از پاک‌کردن داده)
    await DB.ensureDefaults();
    await _loadSettings();
    await refreshAll();
    // v48: اجرای بکاپ خودکار در startup (اگر فعال و سررسید باشد)
    await maybeRunAutoBackup();
  }

  Future<void> _loadSettings() async {
    darkMode = (await DB.setting('dark_mode')) == '1';
    // ---- v36: بارگذاری themeMode (با fallback به darkMode قدیمی) ----
    themeMode = await DB.setting('theme_mode') ?? (darkMode ? 'dark' : 'system');
    vatEnabled = (await DB.setting('vat_enabled')) == '1';
    negativeSales = (await DB.setting('negative_sales')) == '1';
    backupOnExit = (await DB.setting('backup_on_exit')) == '1';
    // v48: بارگذاری تنظیمات بکاپ خودکار
    autoBackupEnabled = (await DB.setting('auto_backup_enabled')) == '1';
    autoBackupInterval = await DB.setting('auto_backup_interval') ?? 'weekly';
    lastAutoBackup = await DB.setting('last_auto_backup');
    colorPaletteId = await DB.setting('color_palette') ?? 'caramel';
    invoiceOrientation = await DB.setting('invoice_orientation') ?? 'portrait';
    invoiceSize = await DB.setting('invoice_size') ?? 'A4';
    invoiceAlignH = await DB.setting('invoice_align_h') ?? 'center';
    invoiceAlignV = await DB.setting('invoice_align_v') ?? 'top';
    invoiceMargin = int.tryParse(await DB.setting('invoice_margin') ?? '28') ?? 28;
    // واحد پول از تنظیمات
    H.currencyName = await DB.setting('currency') ?? 'تومان';
    H.currencySymbol = await DB.setting('currency_symbol') ?? 'ت';
    defaultInvoiceType = await DB.setting('default_invoice_type') ?? 'simple';
    showLogo = (await DB.setting('show_logo')) != '0';
    showSignature = (await DB.setting('show_signature')) != '0';
    showStamp = (await DB.setting('show_stamp')) != '0';
    showSeller = (await DB.setting('show_seller')) != '0';
    invoiceFooterText = await DB.setting('invoice_footer_text') ?? 'کالاها با مسئولیت خریدار تحویل گردید. مرجوعی فقط تا ۲۴ ساعت پس از تحویل.';
    // ---- v45: بارگذاری دسته‌بندی‌های کالا (قابل تنظیم توسط کاربر) ----
    // v48fix6: seed اولیه در اولین نصب (تا دسته‌بندی‌های پیش‌فرض در DB ذخیره شوند)
    final catsJson = await DB.setting('material_categories');
    if (catsJson != null && catsJson.isNotEmpty) {
      try {
        final list = jsonDecode(catsJson) as List;
        materialCategories = list.map((e) => Map<String, String>.from(e as Map)).toList();
      } catch (_) { /* استفاده از پیش‌فرض */ }
    } else {
      // اولین نصب: ذخیره پیش‌فرض‌ها در DB
      await DB.setSetting('material_categories', jsonEncode(materialCategories));
    }
    final secs = await DB.setting('invoice_sections');
    if (secs != null) {
      for (final part in secs.split(',')) {
        final kv = part.split(':');
        if (kv.length == 2) invoiceSections[kv[0]] = kv[1] == '1';
      }
    }
    // ---- تنظیمات طراحی فاکتور (v13) ----
    invoicePrimaryColor = await DB.setting('invoice_primary_color') ?? '';
    invoiceAccentColor = await DB.setting('invoice_accent_color') ?? '';
    invoiceLogoSize = int.tryParse(await DB.setting('invoice_logo_size') ?? '60') ?? 60;
    invoiceFontFamily = await DB.setting('invoice_font_family') ?? 'Vazirmatn';
    invoiceFontSizeBody = int.tryParse(await DB.setting('invoice_font_size_body') ?? '10') ?? 10;
    invoiceFontSizeTitle = int.tryParse(await DB.setting('invoice_font_size_title') ?? '16') ?? 16;
    final orderStr = await DB.setting('invoice_section_order') ?? '';
    invoiceSectionOrder = orderStr.isEmpty ? const [] : orderStr.split(',').where((s) => s.isNotEmpty).toList();
    // v61: بارگذاری نام بانک‌ها — پیش‌فرض بانک‌های معروف ایران اگر تنظیم نشده
    final bankStr = await DB.setting('bank_names') ?? '';
    if (bankStr.isEmpty) {
      bankNames = const ['ملت','ملی','سپه','کشاورزی','صنعت و معدن','توسعه تعاون','مسکن','پاسارگاد','پارسیان','کارآفرین','سامان','سینا','تات','سرمایه','شهر','تجارت','رفاه کارگران','آینده','انصار','اقتصاد نوین','حکمت','دی','پست بانک','مهر ایران','قوامین','کوثر','رسالت','نوبهار'];
    } else {
      bankNames = bankStr.split('|').where((s) => s.isNotEmpty).toList();
    }
    // ---- آیکن‌های دسترسی سریع داشبورد (انتخاب کاربر) ----
    final rows = await DB.query('dashboard_shortcuts', orderBy: 'sort_order ASC, id ASC');
    // v34: محدود کردن به ۴ آیکون (اگر کاربر از نسخه قدیمی بیش از ۴ آیکون داشته باشد)
    dashboardShortcuts = rows.map((r) => r['module_id'] as String).take(maxDashboardShortcuts).toList();
  }

  Future<void> saveSetting(String key, String value) async {
    await DB.setSetting(key, value);
    switch (key) {
      case 'dark_mode':
        darkMode = value == '1';
        // ---- v36: همگام‌سازی themeMode با darkMode قدیمی ----
        themeMode = value == '1' ? 'dark' : 'light';
        break;
      case 'theme_mode':
        themeMode = value;
        // همگام‌سازی darkMode با themeMode جدید
        darkMode = value == 'dark';
        break;
      case 'vat_enabled': vatEnabled = value == '1'; break;
      case 'negative_sales': negativeSales = value == '1'; break;
      case 'backup_on_exit': backupOnExit = value == '1'; break;
      case 'auto_backup_enabled': autoBackupEnabled = value == '1'; break;
      case 'auto_backup_interval': autoBackupInterval = value; break;
      case 'last_auto_backup': lastAutoBackup = value; break;
      case 'color_palette': colorPaletteId = value; break;
      case 'invoice_orientation': invoiceOrientation = value; break;
      case 'invoice_size': invoiceSize = value; break;
      case 'invoice_align_h': invoiceAlignH = value; break;
      case 'invoice_align_v': invoiceAlignV = value; break;
      case 'invoice_margin': invoiceMargin = int.tryParse(value) ?? invoiceMargin; break;
      case 'default_invoice_type': defaultInvoiceType = value; break;
      case 'show_logo': showLogo = value == '1'; break;
      case 'show_signature': showSignature = value == '1'; break;
      case 'show_stamp': showStamp = value == '1'; break;
      case 'show_seller': showSeller = value == '1'; break;
      case 'invoice_footer_text': invoiceFooterText = value; break;
      case 'invoice_primary_color': invoicePrimaryColor = value; break;
      case 'invoice_accent_color': invoiceAccentColor = value; break;
      case 'invoice_logo_size': invoiceLogoSize = int.tryParse(value) ?? invoiceLogoSize; break;
      case 'invoice_font_family': invoiceFontFamily = value; break;
      case 'bank_names': bankNames = value.split('|').where((s) => s.isNotEmpty).toList(); break;
      case 'invoice_font_size_body': invoiceFontSizeBody = int.tryParse(value) ?? invoiceFontSizeBody; break;
      case 'invoice_font_size_title': invoiceFontSizeTitle = int.tryParse(value) ?? invoiceFontSizeTitle; break;
      case 'invoice_section_order':
        invoiceSectionOrder = value.isEmpty ? const [] : value.split(',').where((s) => s.isNotEmpty).toList();
        break;
    }
    notifyListeners();
  }

  Future<void> toggleInvoiceSection(String sectionId, bool value) async {
    invoiceSections[sectionId] = value;
    final serialized = invoiceSections.entries.map((e) => '${e.key}:${e.value ? 1 : 0}').join(',');
    await DB.setSetting('invoice_sections', serialized);
    notifyListeners();
  }

  // ---- v45: مدیریت دسته‌بندی‌های کالا ----
  // افزودن دسته‌بندی جدید (key یکتا)
  Future<bool> addMaterialCategory(String name, String color) async {
    if (name.trim().isEmpty) return false;
    // تولید key یکتا از نام (بدون فاصله، lowercase)
    String key = name.trim().replaceAll(RegExp(r'\s+'), '_').toLowerCase();
    key = key.replaceAll(RegExp(r'[^a-z0-9_آ-ی]'), '');
    if (key.isEmpty) key = 'cat_${DateTime.now().millisecondsSinceEpoch}';
    if (materialCategories.any((c) => c['key'] == key)) {
      key = '${key}_${materialCategories.length + 1}';
    }
    materialCategories.add({'key': key, 'name': name.trim(), 'color': color});
    await _saveMaterialCategories();
    notifyListeners();
    return true;
  }

  Future<bool> updateMaterialCategory(String key, String name, String color) async {
    final idx = materialCategories.indexWhere((c) => c['key'] == key);
    if (idx < 0) return false;
    materialCategories[idx] = {'key': key, 'name': name.trim(), 'color': color};
    await _saveMaterialCategories();
    notifyListeners();
    return true;
  }

  // حذف دسته‌بندی — همه کالاهای آن به 'other' منتقل می‌شوند
  Future<bool> deleteMaterialCategory(String key) async {
    if (key == 'finished') return false; // محصول تمام‌شده قابل حذف نیست
    final idx = materialCategories.indexWhere((c) => c['key'] == key);
    if (idx < 0) return false;
    materialCategories.removeAt(idx);
    // انتقال کالاهای این دسته به 'other'
    final affected = materials.where((m) => m.type == key).toList();
    for (final m in affected) {
      await updateMaterial(MaterialItem(
        id: m.id, code: m.code, name: m.name, type: 'other',
        unitId: m.unitId, stock: m.stock, minStock: m.minStock,
        cost: m.cost, sellPrice: m.sellPrice, barcode: m.barcode,
        expiryDate: m.expiryDate, supplierId: m.supplierId, isActive: m.isActive,
      ));
    }
    await _saveMaterialCategories();
    notifyListeners();
    return true;
  }

  Future<void> _saveMaterialCategories() async {
    await DB.setSetting('material_categories', jsonEncode(materialCategories));
  }

  // نام نمایشی دسته‌بندی (با fallback)
  String categoryName(String key) {
    if (key == 'finished') return 'محصول تمام‌شده';
    final c = materialCategories.where((c) => c['key'] == key).firstOrNull;
    return c?['name'] ?? 'سایر';
  }

  // رنگ دسته‌بندی (برای نمایش)
  String categoryColor(String key) {
    if (key == 'finished') return '#FFA726';
    final c = materialCategories.where((c) => c['key'] == key).firstOrNull;
    return c?['color'] ?? '#789262';
  }

  Future<void> refreshAll() async {
    _loading = true; notifyListeners();
    try {
      await Future.wait([
        _loadUnits(), _loadMaterials(), _loadMolds(), _loadRecipes(),
        _loadCustomers(), _loadSuppliers(), _loadNotifications(), _loadEvents(), _loadStoreInfo(),
        _loadRecipeCategories(), _loadHolidays(), _loadCheques(), _loadAccounts(),
      ]);
      await _checkLowStockAlerts();
      await _checkCalendarEventReminders();  // v48fix6: یادآوری رویدادهای تقویم
      _error = null;
    } catch (e) {
      _error = e.toString();
    }
    _loading = false; notifyListeners();
  }

  // ---- v48: بکاپ خودکار ----
  // در startup برنامه فراخوانی می‌شود. اگر بکاپ خودکار فعال است و از آخرین بکاپ
  // بر اساس دوره (daily/weekly/monthly) گذشته باشد، یک پشتیبان خودکار می‌سازد.
  Future<void> maybeRunAutoBackup() async {
    if (!autoBackupEnabled) return;
    final now = DateTime.now();
    final last = lastAutoBackup != null ? DateTime.tryParse(lastAutoBackup!) : null;
    bool due = false;
    if (last == null) {
      due = true; // هنوز هیچ بکاپی گرفته نشده
    } else {
      final diff = now.difference(last);
      switch (autoBackupInterval) {
        case 'daily': due = diff.inHours >= 20; break;        // ~روزانه
        case 'monthly': due = diff.inDays >= 27; break;        // ~ماهانه
        default: due = diff.inDays >= 6; break;               // weekly (پیش‌فرض)
      }
    }
    if (!due) return;
    try {
      await BackupService.backup();
      final ts = now.toIso8601String();
      await DB.setSetting('last_auto_backup', ts);
      lastAutoBackup = ts;
      notifyListeners();
    } catch (_) {
      // در صورت خطا، بی‌صدا رد شویم (بکاپ خودکار نباید برنامه را خراب کند)
    }
  }

  // ---- v36: بازگرداندن همه تنظیمات به حالت پیش‌فرض ----
  // تمام تنظیمات کاربر (تم، رنگ، فاکتور، مالیات و...) را به مقادیر اولیه برمی‌گرداند.
  // همچنین قالب‌ها و واحدهای پیش‌فرض را اگر حذف شده‌اند دوباره اضافه می‌کند.
  // داده‌های کسب‌وکار (فاکتورها، تولیدات، مشتریان، موجودی) پاک نمی‌شوند.
  Future<void> resetAllSettings() async {
    // ---- ۱) پاک کردن کلیدهای تنظیمات (به جز کلیدهای محتوایی مثل invoice_sections) ----
    // لیست کلیدهایی که باید به پیش‌فرض برگردانده شوند
    final settingsToReset = [
      'color_palette', 'dark_mode', 'theme_mode', 'vat_enabled', 'negative_sales',
      'backup_on_exit', 'invoice_orientation', 'invoice_size', 'invoice_align_h',
      'invoice_align_v', 'invoice_margin', 'default_invoice_type', 'invoice_font_family',
      'invoice_font_size_body', 'invoice_font_size_title', 'show_logo',
      'dashboard_shortcuts', 'invoice_sections',
    ];
    final defaults = <String, String>{
      'color_palette': 'caramel',
      'dark_mode': '0',
      'theme_mode': 'system',
      'vat_enabled': '0',
      'negative_sales': '0',
      'backup_on_exit': '0',
      'invoice_orientation': 'portrait',
      'invoice_size': 'A4',
      'invoice_align_h': 'center',
      'invoice_align_v': 'top',
      'invoice_margin': '28',
      'default_invoice_type': 'simple',
      'invoice_font_family': 'Vazirmatn',
      'invoice_font_size_body': '10',
      'invoice_font_size_title': '16',
      'show_logo': '1',
      'dashboard_shortcuts': '',
      'invoice_sections': '',
    };
    for (final key in settingsToReset) {
      final val = defaults[key] ?? '';
      await DB.setSetting(key, val);
    }
    // ---- ۲) اطمینان از وجود واحدها و قالب‌های پیش‌فرض ----
    await DB.ensureDefaults();
    // ---- ۳) بارگذاری مجدد تنظیمات ----
    await _loadSettings();
    // ---- ۴) اعمال پالت رنگ ----
    AppTheme.applyPalette(colorPaletteId);
    notifyListeners();
  }

  // ===================== UNITS =====================
  Future<void> _loadUnits() async {
    final rows = await DB.query('units', orderBy: 'name');
    units = rows.map(Unit.fromMap).toList();
  }
  Future<int> addUnit(Unit u) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('units', {...u.toMap(), 'created_at': now, 'updated_at': now});
    await _loadUnits(); notifyListeners();
    return id;
  }
  Future<void> updateUnit(Unit u) async {
    final now = DateTime.now().toIso8601String();
    await DB.update('units', {...u.toMap(), 'updated_at': now}, 'id = ?', [u.id]);
    await _loadUnits(); notifyListeners();
  }
  Future<void> deleteUnit(int id) async {
    // واحدهای پیش‌فرض محافظت‌شده، قابل حذف نیستند
    final u = unitById(id);
    if (u != null && DB.protectedUnitCodes.contains(u.code)) return;
    await DB.delete('units', 'id = ?', [id]);
    await _loadUnits(); notifyListeners();
  }
  String? unitName(int? id) {
    if (id == null) return null;
    final u = units.where((x) => x.id == id).toList();
    return u.isEmpty ? null : u.first.symbol ?? u.first.name;
  }
  Unit? unitById(int? id) => units.where((x) => x.id == id).toList().firstOrNull;

  // ===================== MATERIALS =====================
  Future<void> _loadMaterials() async {
    final rows = await DB.query('materials', orderBy: 'name');
    materials = rows.map(MaterialItem.fromMap).toList();
  }
  // v60fix2: refresh عمومی materials (برای فراخوانی از UI وقتی کاربر در صفحه دیگری
  // تولید کرده و برمی‌گردد تا dropdown کیک‌ها به‌روز باشد)
  Future<void> refreshMaterials() async {
    await _loadMaterials();
  }
  Future<int> addMaterial(MaterialItem m) async {
    final now = DateTime.now().toIso8601String();
    // موجودی اولیه را صفر درج می‌کنیم تا stockIn آن را تنظیم کند (جلوگیری از دوبرابر شدن)
    final map = m.toMap();
    final initStock = m.stock;
    map['stock'] = 0;
    final id = await DB.insert('materials', {...map, 'created_at': now, 'updated_at': now});
    if (initStock > 0) {
      // ساخت لایه اولیه برای موجودی آغازین (FIFO) — موجودی نهایی = initStock
      await DB.transaction((db) => StockService.stockIn(db, id, initStock, m.unitId, m.cost,
        refType: 'initial', notes: 'موجودی آغازین'));
    }
    await _loadMaterials(); notifyListeners();
    return id;
  }
  Future<void> updateMaterial(MaterialItem m) async {
    final now = DateTime.now().toIso8601String();
    await DB.update('materials', {...m.toMap(), 'updated_at': now}, 'id = ?', [m.id]);
    await _loadMaterials(); notifyListeners();
  }
  Future<void> deleteMaterial(int id) async {
    await DB.delete('materials', 'id = ?', [id]);
    await DB.delete('stock_movements', 'material_id = ?', [id]);
    await _loadMaterials(); notifyListeners();
  }
  MaterialItem? materialById(int? id) => materials.where((x) => x.id == id).toList().firstOrNull;

  // ===================== STOCK (FIFO واقعی via StockService) =====================
  Future<List<StockMovement>> stockMovements(int materialId) async {
    final rows = await DB.query('stock_movements', where: 'material_id = ?', whereArgs: [materialId], orderBy: 'date ASC, id ASC');
    return rows.map(StockMovement.fromMap).toList();
  }
  // لایه‌های فعال (محموله‌های با مانده)
  Future<List<Map<String, dynamic>>> activeBatches(int materialId) => StockService.activeBatches(materialId);

  // ورود به انبار (ساخت لایه)
  Future<int> stockIn(int materialId, double qty, int? unitId, double unitPrice,
      {String? refType, int? refId, String? batchNo, String? expiryDate, String? notes}) async {
    final bid = await DB.transaction((db) => StockService.stockIn(db, materialId, qty, unitId, unitPrice,
        refType: refType, refId: refId, batchNo: batchNo, expiryDate: expiryDate, notes: notes));
    await _loadMaterials(); notifyListeners();
    await _checkLowStockAlerts();
    return bid;
  }
  // خروج از انبار (FIFO از قدیمی‌ترین لایه) - برمی‌گرداند بهای تمام‌شده واقعی
  Future<double> stockOut(int materialId, double qty, int? unitId,
      {String? refType, int? refId, String? notes, bool allowNegative = false}) async {
    final cost = await DB.transaction((db) => StockService.stockOut(db, materialId, qty, unitId,
        refType: refType, refId: refId, notes: notes, allowNegative: allowNegative));
    await _loadMaterials(); notifyListeners();
    await _checkLowStockAlerts();
    return cost;
  }
  // میانگین قیمت FIFO (مانده فعلی)
  Future<double> fifoAvgCost(int materialId) => StockService.fifoAvgCost(materialId);
  // جدیدترین قیمت ورود به انبار (قیمت روز)
  Future<double> latestUnitPrice(int materialId) => StockService.latestUnitPrice(materialId);
  // قدیمی‌ترین قیمت موجود در انبار (جلوی صف FIFO)
  Future<double> oldestUnitPrice(int materialId) => StockService.oldestUnitPrice(materialId);
  // بهای تمام‌شده واقعی یک سند
  Future<double> documentCost(String refType, int refId) => StockService.documentCost(refType, refId);

  // v60fix: محاسبه بهای تمام‌شده کیک تولیدی بر اساس بهای مواد اولیه
  // دو حالت: 'old' = با قیمت قدیمی مواد (هنگام تولید)، 'new' = با قیمت جدید مواد (آخرین خرید)
  // این متد برای نمایش «قیمت تمام‌شده قدیم/جدید» در فرم افزودن قلم به فاکتور استفاده می‌شود.
  // برای کیک تولیدی، recipe از نام ماده پیدا می‌شود و برای هر ماده اولیه،
  // بهای قدیمی/جدید ضرب در مقدار مصرفی (با درصد ضایعات) جمع می‌شود.
  // اگر ماده اولیه کیک تولیدی نباشد یا recipe پیدا نشود، -1 برمی‌گرداند.
  Future<double> cakeCostByMaterial(int materialId, {required String mode}) async {
    final mat = materialById(materialId);
    if (mat == null || mat.type != 'finished') return -1;
    // v75-dev بخش ۱: اصلاح باگ B1+B11 — بهای قدیمی از سوابق واقعی تولید (status='done')
    // نه از فرمول فعلی محصول. بهای جدید از بازهزینه‌یابی فرمول فعلی با قیمت‌های فعلی مواد.
    if (mode == 'old') {
      // قدیمی: میانگین وزنی تاریخی تولیدات معتبر (status='done').
      // شامل تمام تولیدات done حتی اگر کامل فروخته رفته‌اند. تولیدات لغوشده/برگشتی فیلتر می‌شوند.
      final hist = await StockService.cakeHistoricalCost(materialId);
      if (hist > 0) return hist;
      // fallback: اگر هیچ تولید معتبری نیست، از fifoAvgCost (لایه‌های فعلی) استفاده کن
      return await StockService.fifoAvgCost(materialId);
    } else {
      // جدید: بازهزینه‌یابی فرمول فعلی با قیمت‌های فعلی مواد (آخرین ورود معتبر).
      // با تبدیل واحد صحیح (B6) و بدون دستمزد/سربار تخمینی (B7).
      final cur = await StockService.cakeCurrentCost(materialId);
      if (cur > 0) return cur;
      // fallback: آخرین لایه production معتبر
      return await StockService.latestUnitPrice(materialId);
    }
  }

  // ---- مدیریت اسناد با برگشت خودکار موجودی ----
  // حذف فروش: برگشت مصرف مواد + حذف برگشت‌های فروش این فاکتور + حذف اقلام + حذف فاکتور + اصلاح مانده مشتری
  // v48 باگ ۲: قبلاً فقط reverseConsumption('sale') زده می‌شد و لایه‌های اضافه‌شده از
  // «برگشت از فروش» قبلی سرجایشان می‌ماندند → موجودی اضافه می‌شد (۲→۳). حالا ابتدا تمام
  // sale_returns این sale و لایه‌های stockIn آن‌ها را هم پاک می‌کنیم تا موجودی دقیق برگردد.
  Future<void> deleteSale(int saleId) async {
    await DB.transaction((db) async {
      final now = DateTime.now().toIso8601String();
      // اطلاعات فاکتور برای اصلاح مانده مشتری
      final sale = await db.query('sales', where: 'id = ?', whereArgs: [saleId]);
      if (sale.isEmpty) return;
      final customerId = sale.first['customer_id'] as int?;
      final total = (sale.first['total'] as num?)?.toDouble() ?? 0;
      final paid = (sale.first['paid'] as num?)?.toDouble() ?? 0;
      // ---- ۱) حذف تمام برگشت‌های فروش این فاکتور و برعکس‌کردن اثر آن‌ها ----
      final saleReturns = await db.query('sale_returns', where: 'sale_id = ?', whereArgs: [saleId]);
      for (final sr in saleReturns) {
        final srId = sr['id'] as int;
        final srTotal = (sr['total'] as num?)?.toDouble() ?? 0;
        final srItems = await db.query('sale_return_items', where: 'sale_return_id = ?', whereArgs: [srId]);
        for (final sri in srItems) {
          final mid = sri['material_id'] as int?;
          final retQty = (sri['quantity'] as num?)?.toDouble() ?? 0;
          if (mid != null && retQty > 0) {
            // دوباره خارج کردن کیک از لایه production (FIFO) — برعکس sale_return
            final prodBatches = await db.query('stock_batches',
              where: 'material_id = ? AND quantity_remaining > 0',
              whereArgs: [mid], orderBy: 'date ASC, id ASC');
            double need = retQty;
            for (final b in prodBatches) {
              if (need <= 0) break;
              final avail = (b['quantity_remaining'] as num?)?.toDouble() ?? 0;
              if (avail <= 0) continue;
              final take = avail < need ? avail : need;
              await db.rawUpdate('UPDATE stock_batches SET quantity_remaining = quantity_remaining - ? WHERE id = ?', [take, b['id']]);
              await db.insert('stock_consumptions', {
                'batch_id': b['id'], 'material_id': mid, 'quantity': take,
                'unit_price': (b['unit_price'] as num?)?.toDouble() ?? 0,
                'ref_type': 'sale', 'ref_id': saleId, 'date': H.today(), 'created_at': now,
              });
              need -= take;
            }
            await db.rawUpdate('UPDATE materials SET stock = stock - ?, updated_at = ? WHERE id = ?', [retQty, now, mid]);
            await db.delete('stock_movements',
              where: 'ref_type = ? AND ref_id = ? AND type = ?',
              whereArgs: ['sale_return', srId, 'in']);
          }
        }
        // اصلاح مانده مشتری (برگشت فروش قبلاً مانده را کاهش داده بود، حالا بازگردان)
        if (customerId != null && srTotal > 0) {
          await db.rawUpdate('UPDATE customers SET balance = balance + ? WHERE id = ?', [srTotal, customerId]);
        }
        // v73fix: حذف account_transactions با ref_type='sale_return' برای این برگشت
        await db.delete('account_transactions',
          where: 'ref_type = ? AND ref_id = ?', whereArgs: ['sale_return', srId]);
        await db.delete('sale_return_items', where: 'sale_return_id = ?', whereArgs: [srId]);
        await db.delete('sale_returns', where: 'id = ?', whereArgs: [srId]);
      }
      // ---- ۲) برگشت مصرف مواد و کیک‌هایی که خود فاکتور از انبار خارج کرده بود ----
      await StockService.reverseConsumption(db, 'sale', saleId);
      // ---- ۲.۵) v73fix: حذف چک‌های متصل به این فاکتور + برگشت account_transactions چک cleared ----
      final cheques = await db.query('cheques', where: 'sale_id = ?', whereArgs: [saleId]);
      for (final cq in cheques) {
        final cqId = cq['id'] as int;
        final cqStatus = cq['status'] as String? ?? 'pending';
        final cqAmt = (cq['amount'] as num?)?.toDouble() ?? 0;
        // اگر چک cleared بود، accounts.balance قبلاً += amount شده بود → باید برگشت داده شود
        // و customers.balance قبلاً -= amount شده بود → باید برگشت داده شود
        if (cqStatus == 'cleared' && cqAmt > 0) {
          final cqTxns = await db.query('account_transactions',
            where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', cqId]);
          for (final t in cqTxns) {
            final tAccId = t['account_id'] as int?;
            final tAmt = (t['amount'] as num?)?.toDouble() ?? 0;
            if (tAccId != null && tAmt > 0) {
              // receipt: accounts += tAmt شده بود → accounts -= tAmt برگشت
              await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?',
                [tAmt, now, tAccId]);
            }
          }
          // customers.balance += cqAmt (برعکس -= در وصول چک دریافتی)
          if (customerId != null) {
            await db.rawUpdate('UPDATE customers SET balance = balance + ? WHERE id = ?', [cqAmt, customerId]);
          }
        }
        // حذف account_transactions چک + خود چک
        await db.delete('account_transactions',
          where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', cqId]);
        await db.delete('cheques', where: 'id = ?', whereArgs: [cqId]);
      }
      // ---- ۳) حذف اقلام و فاکتور ----
      await db.delete('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
      await db.delete('sales', where: 'id = ?', whereArgs: [saleId]);
      await db.delete('payments', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['sale', saleId]);
      // ---- ۳.۵) v73fix: حذف account_transactions با ref_type='sale' + برگشت accounts.balance ----
      final saleTxns = await db.query('account_transactions',
        where: 'ref_type = ? AND ref_id = ?', whereArgs: ['sale', saleId]);
      double cashPaidFromTxns = 0;
      for (final t in saleTxns) {
        final tAccId = t['account_id'] as int?;
        final tAmt = (t['amount'] as num?)?.toDouble() ?? 0;
        final tType = t['type'] as String?;
        cashPaidFromTxns += tAmt.abs();
        if (tAccId != null && tAmt > 0) {
          // type='in' با amount مثبت → accounts += amount شده بود → accounts -= amount برگشت
          // type='out' با amount منفی → accounts -= |amount| شده بود → accounts += |amount| برگشت
          // در هر دو حالت علامت برعکس: sign = (tType == 'in') ? -1 : +1
          final sign = (tType == 'in') ? -1.0 : 1.0;
          await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
            [sign * tAmt.abs(), now, tAccId]);
        }
      }
      await db.delete('account_transactions',
        where: 'ref_type = ? AND ref_id = ?', whereArgs: ['sale', saleId]);
      // ---- ۴) اصلاح مانده مشتری ----
      // v73fix: باید بدهی اصلی (که در زمان فروش ثبت شده بود) حذف شود.
      // در زمان فروش: balance += (grand - cashPrepaid - chqCleared).
      // چک cleared در گام ۲.۵ بالا برگشت داده شد (balance += cqAmt).
      // پس الان باید balance -= (total - cashPaid) باشد که cashPaid = نقدی فقط.
      // (نه total - paid چون paid شامل چک cleared است که قبلاً برگشت داده شد)
      if (customerId != null) {
        final debtToRemove = total - cashPaidFromTxns;
        await db.rawUpdate('UPDATE customers SET balance = balance - ? WHERE id = ?', [debtToRemove, customerId]);
      }
    });
    await _loadMaterials(); await _loadCustomers(); await _loadAccounts(); await _loadCheques(); notifyListeners();
  }

  // حذف خرید: برگشت ورود لایه + حذف اقلام + حذف خرید + اصلاح مانده تأمین‌کننده
  Future<void> deletePurchase(int purchaseId) async {
    final now = DateTime.now().toIso8601String();
    await DB.transaction((db) async {
      final pur = await db.query('purchases', where: 'id = ?', whereArgs: [purchaseId]);
      if (pur.isEmpty) return;
      final supplierId = pur.first['supplier_id'] as int?;
      final total = (pur.first['total'] as num?)?.toDouble() ?? 0;
      final paid = (pur.first['paid'] as num?)?.toDouble() ?? 0;
      final accountId = pur.first['account_id'] as int?;  // v58fix
      await StockService.reverseStockIn(db, 'purchase', purchaseId);
      await db.delete('purchase_items', where: 'purchase_id = ?', whereArgs: [purchaseId]);
      await db.delete('purchases', where: 'id = ?', whereArgs: [purchaseId]);
      await db.delete('payments', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['purchase', purchaseId]);
      if (supplierId != null) {
        final debt = total - paid;
        await db.rawUpdate('UPDATE suppliers SET balance = balance - ? WHERE id = ?', [debt, supplierId]);
      }
      // v58fix: برگشت مبلغ پرداختی به حساب (اگر بود) + حذف تراکنش‌های حساب
      if (accountId != null && paid > 0) {
        await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?', [paid, now, accountId]);
      }
      await db.delete('account_transactions', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['purchase', purchaseId]);    });
    await _loadMaterials(); await _loadSuppliers(); notifyListeners();
  }

  // حذف تولید: برگشت مصرف مواد + حذف لایه محصول تولید شده + حذف مصرف‌های تولید + حذف تولید
  Future<void> deleteProduction(int productionId) async {
    await DB.transaction((db) async {
      await StockService.reverseConsumption(db, 'production', productionId);
      // حذف لایه محصول تمام‌شده‌ای که برای این تولید ساخته شده بود
      await StockService.reverseStockIn(db, 'production', productionId);
      await db.delete('production_consumptions', where: 'production_id = ?', whereArgs: [productionId]);
      await db.delete('wastes', where: 'production_id = ?', whereArgs: [productionId]);
      await db.delete('productions', where: 'id = ?', whereArgs: [productionId]);
    });
    await _loadMaterials(); notifyListeners();
  }

  // v48fix6: برگشت از تولید — فقط به اندازه مانده (فروخته‌نشده) برگشت می‌خورد.
  // باگ قبلی: کل مواد اولیه برگشت می‌خورد حتی اگر بعضی کیک‌ها فروخته شده بودند.
  // راه‌حل: remaining (مقدار باقی‌مانده در لایه محصول) را می‌خوانیم؛ اگر < producedQty
  // یعنی بعضی فروخته شده‌اند → فقط به نسبت remaining/producedQty مواد را برمی‌گردانیم
  // و فقط به اندازه remaining از لایه محصول کسر می‌کنیم (نه حذف کل لایه).
  Future<void> returnProduction(int productionId) async {
    await DB.transaction((db) async {
      // خواندن produced_qty از تولید
      final prod = await db.rawQuery(
        "SELECT produced_qty FROM productions WHERE id = ?", [productionId]);
      final producedQty = (prod.first['produced_qty'] as num?)?.toDouble() ?? 0;
      final batches = await db.query('stock_batches',
        where: "ref_type = 'production' AND ref_id = ?", whereArgs: [productionId]);
      // v52/v57fix: محاسبه soldQty واقعی — باید از sale_items + sale_returns محاسبه شود
      // نه از stock_consumptions (که در createSaleReturn حذف/کاهش می‌شوند).
      // soldQty_net = SUM(sale_items.quantity برای فروش‌های این production) - SUM(sale_return_items.quantity برگشتی)
      // برای هر sale_item، production_id را از description یا از stock_consumptions (در صورت موجود) پیدا می‌کنیم.
      // v57fix: رویکرد مطمئن‌تر — از stock_consumptions استفاده می‌کنیم ولی consumption‌های برگشتی
      // (که در createSaleReturn حذف می‌شوند) را با یک روش متفاوت می‌شماریم:
      //   soldQty = (کیک‌های واقعاً فروخته شده) = producedQty - (موجودی فعلی در انبار)
      //   چون createSaleReturn کیک برگشتی را به quantity_remaining لایه production اضافه می‌کند،
      //   موجودی = unsold + returned_from_sale. پس:
      //     soldQty_real = producedQty - (current quantity_remaining of production batches)
      //   این هم invariant را حفظ می‌کند و هم soldQty واقعی را می‌دهد.
      double currentStock = 0;
      for (final b in batches) {
        currentStock += (b['quantity_remaining'] as num?)?.toDouble() ?? 0;
      }
      // v57fix: soldQty واقعی = producedQty - موجودی فعلی (شامل برگشتی‌ها)
      // این مقدار فقط برای درک منطق محاسبه شده؛ در عمل unsoldQty برای ratio استفاده می‌شود.
      // soldQty = producedQty - currentStock
      // موجودی واقعی فروخته‌نشده = currentStock (همان موجودی فیزیکی در انبار)
      final unsoldQty = currentStock.clamp(0.0, producedQty);
      final ratio = producedQty > 0 ? (unsoldQty / producedQty).clamp(0.0, 1.0) : 1.0;
      final now = DateTime.now().toIso8601String();
      // ---- ۱) برگشت مواد اولیه به اندازه unsold (ratio) ----
      final cons = await db.query('stock_consumptions',
        where: 'ref_type = ? AND ref_id = ?', whereArgs: ['production', productionId]);
      for (final c in cons) {
        final bid = c['batch_id'] as int?;
        final q = (c['quantity'] as num).toDouble() * ratio;  // فقط بخش فروخته‌نشده
        final mid = c['material_id'] as int;
        if (q > 0) {
          if (bid != null && bid > 0) {
            await db.rawUpdate('UPDATE stock_batches SET quantity_remaining = quantity_remaining + ? WHERE id = ?', [q, bid]);
          }
          await db.rawUpdate('UPDATE materials SET stock = stock + ?, updated_at = ? WHERE id = ?', [q, now, mid]);
        }
      }
      // ---- ۲) حذف/صفر کردن لایه‌های production و کسر unsold از انبار ----
      // v54: اگر consumption فروشی (ref_type='sale') به این لایه وصل است، آن را حذف نکنیم —
      // فقط quantity_remaining را ۰ کنیم. این کار invariant حسابداری را حفظ می‌کند تا اگر
      // بعداً فاکتور برگشت بخورد، کیک به همین لایه برگردد (نه گم شود).
      // اگر هیچ consumption فروشی وصل نیست، لایه را حذف کنیم (تمیزکاری).
      final prodBatchIdsForCheck = batches.map((b) => b['id'] as int).toList();
      final Set<int> batchesWithSaleCons = {};
      if (prodBatchIdsForCheck.isNotEmpty) {
        final ph = prodBatchIdsForCheck.map((_) => '?').join(',');
        final saleConsRows = await db.rawQuery(
          "SELECT DISTINCT batch_id FROM stock_consumptions WHERE ref_type = 'sale' AND batch_id IN ($ph)",
          prodBatchIdsForCheck);
        for (final r in saleConsRows) {
          batchesWithSaleCons.add(r['batch_id'] as int);
        }
      }
      for (final b in batches) {
        final rem = (b['quantity_remaining'] as num?)?.toDouble() ?? 0;
        if (rem > 0) {
          final mid = b['material_id'] as int;
          await db.rawUpdate('UPDATE materials SET stock = stock - ?, updated_at = ? WHERE id = ?', [rem, now, mid]);
        }
        // ثبت حرکت خروجی (برای audit) — فقط اگر rem>0
        if (rem > 0) {
          await db.insert('stock_movements', {
            'material_id': b['material_id'] as int, 'quantity': rem, 'unit_id': b['unit_id'],
            'type': 'out', 'ref_type': 'production', 'ref_id': productionId,
            'date': H.today(), 'notes': 'لغو تولید — برگشت کیک فروخته‌نشده', 'created_at': now,
          });
        }
        final bid = b['id'] as int;
        if (batchesWithSaleCons.contains(bid)) {
          // v54: لایه را صفر کن ولی حذف نکن (برای برگشت فاکتور بعدی)
          await db.rawUpdate('UPDATE stock_batches SET quantity_remaining = 0 WHERE id = ?', [bid]);
        } else {
          // حذف لایه (تمیزکاری)
          await db.delete('stock_batches', where: 'id = ?', whereArgs: [bid]);
        }
      }
      // حذف سوابق مصرف production و حرکت‌های خروجی تولید
      await db.delete('stock_consumptions', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['production', productionId]);
      await db.delete('stock_movements', where: "ref_type = ? AND ref_id = ? AND type = 'out'", whereArgs: ['production', productionId]);
      await db.delete('production_consumptions', where: 'production_id = ?', whereArgs: [productionId]);
      await db.rawUpdate("UPDATE productions SET status = 'returned', updated_at = ? WHERE id = ?", [now, productionId]);
    });
    await _loadMaterials(); notifyListeners();
  }

  // ---- v41: برگشت مواد برای ویرایش تولید done (بدون تغییر وضعیت) ----
  // این تابع مواد مصرف‌شده و محصول تولیدشده را به انبار برمی‌گرداند ولی وضعیت تولید را عوض نمی‌کند.
  // بعداً در همان تراکنش، مواد دوباره بر اساس producedQty جدید کسر می‌شوند.
  Future<void> returnProductionForEdit(int productionId) async {
    await DB.transaction((db) async {
      await StockService.reverseConsumption(db, 'production', productionId);
      await StockService.reverseStockIn(db, 'production', productionId);
      await db.delete('production_consumptions', where: 'production_id = ?', whereArgs: [productionId]);
    });
    await _loadMaterials(); notifyListeners();
  }

  // ---- سایر هزینه‌های فاکتور ----
  Future<List<Map<String, dynamic>>> saleCharges(int saleId) =>
    DB.query('sale_charges', where: 'sale_id = ?', whereArgs: [saleId]);
  Future<double> saleChargesTotal(int saleId) async {
    final r = await DB.rawFirst('SELECT COALESCE(SUM(amount),0) s FROM sale_charges WHERE sale_id = ?', [saleId]);
    return (r?['s'] as num?)?.toDouble() ?? 0;
  }

  // ---- مصرف مواد یک تولید (v41: اصلاح باگ مهم — ضرب در تعداد کیک تولیدی) ----
  // v41: باگ قبلی: کسر مواد فقط بر اساس servings/recipe.servings بود — وقتی کاربر ۱۰ کیک
  // تولید می‌کرد با servings=۱، فقط ۱ کیک مواد کسر می‌شد!
  // حالا: scale = (servings / recipe.servings) × producedQty — یعنی مواد به اندازه کافی برای
  // تعداد واقعی کیک‌های تولیدشده کسر می‌شود.
  // producedQty = تعداد کیک/محصول تولیدشده که با تکمیل تولید به انبار کیک (محصول نوع finished) اضافه می‌شود.
  Future<void> consumeForProduction(int productionId, int recipeId, int servings, String code,
      {bool allowNegative = false, double producedQty = 0}) async {
    final recipe = recipeById(recipeId);
    final items = await recipeItems(recipeId);
    // v41: scale = ضریب نفرات × تعداد کیک تولیدی
    // اگر producedQty = 0 (سازگاری با کد قدیمی)، فقط servings/recipe.servings استفاده می‌شود.
    final servingsFactor = (recipe != null && recipe.servings > 0) ? servings / recipe.servings : 1.0;
    final scale = producedQty > 0 ? servingsFactor * producedQty : servingsFactor;
    // جستجوی محصول تمام‌شده (finished) با نام مطابق فرمول — این محصول در انبار کیک تولیدی قرار می‌گیرد.
    MaterialItem? finishedProduct;
    if (recipe != null) {
      // ---- v36: تضمین یکتایی هر نوع کیک ----
      // اولویت ۱: مطابقت دقیق نام (مهم‌ترین برای جلوگیری از تکرار)
      // اولویت ۲: مطابقت با contains (fallback برای نام‌های مشابه)
      // این تضمین می‌کند که هر فرمول فقط یک محصول finished داشته باشد و تولید بعدی فقط موجودی را اضافه کند.
      final finishedList = materials.where((m) => m.isActive && m.type == 'finished').toList();
      finishedProduct = finishedList.where((m) => m.name.trim() == recipe.name.trim()).firstOrNull;
      finishedProduct ??= finishedList.where((m) => recipe.name.contains(m.name) || m.name.contains(recipe.name)).firstOrNull;
    }
    // ---- v34.1: ساخت خودکار محصول finished اگر وجود نداشت ----
    // این مهم‌ترین رفع اشکال است: تا پیش از این، اگه کاربر محصول finished با نام مطابق فرمول
    // نساخته بود، تولید انجام می‌شد ولی هیچ چیزی به انبار کیک اضافه نمی‌شد (silent failure).
    // حالا محصول finished خودکار با نام فرمول، کد پیشوند 'P' و واحد «عدد» ساخته می‌شود.
    if (finishedProduct == null && recipe != null) {
      final pcsUnit = units.where((u) => u.code == 'pcs').firstOrNull;
      final newCode = await DB.nextCode('materials', 'P');
      final fpId = await addMaterial(MaterialItem(
        code: newCode,
        name: recipe.name,
        type: 'finished',
        unitId: pcsUnit?.id,
        stock: 0,
        minStock: 0,
        cost: 0,
        sellPrice: recipe.salePrice,
        isActive: true,
      ));
      finishedProduct = materials.where((m) => m.id == fpId).firstOrNull;
    }
    // v75-dev بخش ۳: ذخیره بهای مواد برای journal (پس از transaction)
    double materialCostTotal = 0;
    await DB.transaction((db) async {
      // ---- ۱) کسر مواد اولیه از انبار با ضرب در تعداد کیک تولیدی (FIFO) ----
      for (final it in items) {
        if (it.materialId == null) continue;
        final qty = it.quantity * scale * (1 + it.wastePercent / 100);
        final itemCost = await StockService.stockOut(db, it.materialId!, qty, it.unitId,
          refType: 'production', refId: productionId, notes: 'تولید $code', allowNegative: allowNegative);
        materialCostTotal += itemCost;
        await db.insert('production_consumptions', {
          'production_id': productionId, 'material_id': it.materialId!,
          'quantity': qty, 'unit_id': it.unitId,
        });
      }
      // ---- ۲) ورود محصول تمام‌شده به انبار کیک تولیدی ----
      // به اندازه producedQty (تعداد کیک تولیدشده) موجودی محصول را افزایش می‌دهیم.
      if (finishedProduct != null && producedQty > 0) {
        // کپی به متغیر محلی non-null چون await در ادامه وجود دارد (non-promotion prevention)
        final fp = finishedProduct!;
        final fpId = fp.id!;
        final fpUnitId = fp.unitId;
        final fpSellPrice = fp.sellPrice;
        // بهای تمام‌شده = مجموع بهای مواد مصرفی این تولید
        // v40: استفاده از documentCostInTxn برای جلوگیری از deadlock (تراکنش قفل است)
        final docCost = await StockService.documentCostInTxn(db, 'production', productionId);
        final unitCost = producedQty > 0 ? docCost / producedQty : 0.0;
        // اگر salePrice فرمول > 0، آن را به‌عنوان قیمت فروش محصول به‌روزرسانی می‌کنیم
        final sellPrice = recipe?.salePrice ?? fpSellPrice;
        // ورود به انبار به‌عنوان لایه جدید FIFO (refType='production')
        await StockService.stockIn(db, fpId, producedQty, fpUnitId, unitCost,
          refType: 'production', refId: productionId,
          batchNo: code, notes: 'محصول تولید شده $code');
        // به‌روزرسانی قیمت فروش محصول از روی فرمول اگر خالی بود
        if (sellPrice > 0 && fpSellPrice != sellPrice) {
          await db.rawUpdate('UPDATE materials SET sell_price = ? WHERE id = ?', [sellPrice, fpId]);
        }
      }
    });
    // v75-dev بخش ۳: سند حسابداری تولید (انتقال بهای مواد به محصول).
    // فقط materialCost (دستمزد/سربار فقط اگر داده واقعی > 0 باشد — فعلاً 0).
    if (materialCostTotal > 0) {
      try {
        await LedgerService.productionJournal(
          productionId: productionId, date: H.today(), code: code,
          materialCost: materialCostTotal, laborCost: 0, overheadCost: 0,
          productName: finishedProduct?.name, productId: finishedProduct?.id,
        );
      } catch (e) {
        debugPrint('productionJournal خطا: $e');
      }
    }
    await _loadMaterials(); notifyListeners();
    // v34: نوتیفیکیشن سیستمی برای موجودی کم (بعد از تولید) — _checkLowStockAlerts نوتیف می‌فرستد
    await _checkLowStockAlerts();
  }

  // ---- تعداد تولیدها به تفکیک وضعیت ----
  Future<Map<String, int>> productionStatusCounts() async {
    final rows = await DB.rawQuery("SELECT status, COUNT(*) c FROM productions GROUP BY status");
    final map = <String, int>{
      'planned': 0, 'in_progress': 0, 'done': 0, 'canceled': 0, 'returned': 0, 'wasted': 0,
    };
    for (final r in rows) {
      final st = r['status'] as String? ?? 'planned';
      map[st] = (r['c'] as num?)?.toInt() ?? 0;
    }
    return map;
  }

  // ---- مجموع تعداد کیک تولیدشده (تنها تولیدهای تکمیل‌شده) ----
  Future<double> totalProducedQty() async {
    final r = await DB.rawFirst("SELECT COALESCE(SUM(produced_qty), 0) s FROM productions WHERE status = 'done'");
    return (r?['s'] as num?)?.toDouble() ?? 0;
  }

  // ---- v37: تعداد کیک تولیدشده برای یک محصول finished ----
  // این متد از تولیدهای تکمیل با فرمول متناظر (تطبیق نام) محاسبه می‌کند.
  // این نمایش ریشه‌ای است: به‌جای stock محصول (که با خرید/فروش تغییر می‌کند)،
  // تعداد واقعی تولیدشده از تاریخچه تولیدها محاسبه می‌شود.
  // موجودی فعلی (قابل فروش) = تعداد تولیدشده - تعداد فروخته شده (در sale_items).
  Future<double> producedCountForMaterial(int materialId) async {
    final mat = materials.where((m) => m.id == materialId).firstOrNull;
    if (mat == null) return 0;
    // پیدا کردن recipe با نام مطابق (تطبیق دقیق)
    final recipe = recipes.where((r) => r.name.trim() == mat.name.trim()).firstOrNull;
    if (recipe == null) return 0;
    final r = await DB.rawFirst(
      "SELECT COALESCE(SUM(produced_qty), 0) s FROM productions WHERE status = 'done' AND recipe_id = ?",
      [recipe.id]);
    return (r?['s'] as num?)?.toDouble() ?? 0;
  }

  // ---- v37: تعداد فروخته شده از یک محصول finished ----
  // v73fix: جدول sales ستون status ندارد (باگ قبلی: s.status != 'canceled' همیشه NULL → همه ردیف‌ها حذف → ۰).
  // در عوض، «فروخته‌شده خالص» = SUM(sale_items.quantity) - SUM(sale_return_items.quantity برای همان material).
  Future<double> soldCountForMaterial(int materialId) async {
    final r = await DB.rawFirst(
      "SELECT (COALESCE((SELECT SUM(si.quantity) FROM sale_items si "
      "WHERE si.material_id = ?), 0) "
      "- COALESCE((SELECT SUM(sri.quantity) FROM sale_return_items sri "
      "WHERE sri.material_id = ?), 0)) AS s",
      [materialId, materialId]);
    return (r?['s'] as num?)?.toDouble() ?? 0;
  }

  // ---- v37: موجودی فعلی محصول finished = تولیدشده - فروخته‌شده ----
  // این نمایش صحیح موجودی کیک در انبار است (مستقل از stock محصول که ممکن است با خطا همراه باشد).
  Future<double> availableCountForMaterial(int materialId) async {
    final produced = await producedCountForMaterial(materialId);
    final sold = await soldCountForMaterial(materialId);
    return produced - sold;
  }

  // ---- موجودی محصولات تولید شده (انبار کیک تولیدی) ----
  // فقط مواد نوع 'finished' که از طریق تولید تکمیل شده‌اند. این موارد در فاکتور قابل افزودن هستند.
  List<MaterialItem> get finishedProducts => materials.where((m) => m.isActive && m.type == 'finished').toList();

  // ---- ثبت پرداخت / تسویه حساب ----
  // type: 'receipt' (دریافت از مشتری) یا 'payment' (پرداخت به تأمین‌کننده)
  Future<int> recordPayment({required String type, required String partyType, required int partyId,
      required double amount, String? method, String? refType, int? refId, String? notes, int? accountId}) async {
    final now = DateTime.now().toIso8601String();
    final code = await DB.nextCode('payments', type == 'receipt' ? 'RC' : 'PY');
    int? payId;
    await DB.transaction((db) async {
      payId = await db.insert('payments', {
        'code': code, 'type': type, 'party_type': partyType, 'party_id': partyId,
        'ref_type': refType, 'ref_id': refId, 'amount': amount, 'method': method,
        'date': H.today(), 'notes': notes, 'created_at': now,
      });
      // اصلاح مانده طرف حساب
      final tbl = partyType == 'customer' ? 'customers' : 'suppliers';
      if (type == 'receipt') {
        // دریافت از مشتری: بدهی کاهش (balance مثبت = بدهی)
        await db.rawUpdate('UPDATE $tbl SET balance = balance - ? WHERE id = ?', [amount, partyId]);
      } else {
        // پرداخت به تأمین‌کننده: بدهی ما کاهش (balance مثبت = بدهی ما به او)
        await db.rawUpdate('UPDATE $tbl SET balance = balance - ? WHERE id = ?', [amount, partyId]);
      }
      // v48fix5: ثبت تراکنش در حساب/صندوق (اگر accountId داده شده)
      final accId = accountId ?? (accounts.isNotEmpty ? accounts.first['id'] as int : null);
      if (accId != null && refType != null) {
        await db.insert('account_transactions', {
          'account_id': accId,
          'type': type == 'receipt' ? 'in' : 'out',
          'amount': type == 'receipt' ? amount : -amount,
          'date': H.today(),
          'ref_type': refType,
          'ref_id': refId ?? payId,
          'counterparty_type': partyType,
          'counterparty_id': partyId,
          'notes': notes ?? (type == 'receipt' ? 'دریافت وجه' : 'پرداخت وجه'),
          'created_at': now,
        });
        await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
          [type == 'receipt' ? amount : -amount, now, accId]);
      }
    });
    if (partyType == 'customer') await _loadCustomers();
    else await _loadSuppliers();
    await _loadAccounts();
    notifyListeners();
    return payId!;
  }

  // ---- ثبت برگشت از فروش ----
  // اقلام برگشتی به انبار برمی‌گردند (به‌صورت لایه با قیمت خرید، چون کالا آماده است)
  Future<int> createSaleReturn(int saleId, List<Map<String, dynamic>> items, {String? reason, String? notes}) async {
    final now = DateTime.now().toIso8601String();
    final code = await DB.nextCode('sale_returns', 'SR');
    // v75-dev بخش ۳: ذخیره مقادیر برای journal (خارج transaction)
    double returnTotalForJournal = 0;
    String? saleCodeForJournal;
    int? customerIdForJournal;
    String? customerNameForJournal;
    double saleTotalForJournal = 0;
    // محاسبه بهای هر ماده قبل از تراکنش (جلوگیری از deadlock)
    final costMap = <int, double>{};
    for (final it in items) {
      final mid = it['material_id'] as int?;
      if (mid != null && !costMap.containsKey(mid)) {
        costMap[mid] = await StockService.fifoAvgCost(mid);
      }
    }
    // ---- v48 باگ ۱: جلوگیری از برگشت دوباره اقلامی که قبلاً کامل برگشت‌خورده‌اند ----
    // برای هر sale_item_id، مجموع برگشت‌های قبلی را از sale_return_items می‌خوانیم.
    // مقدار قابل برگشت = quantity فاکتور - مجموع برگشت‌های قبلی. اگر صفر شد، آن قلم skip.
    final siIds = items.map((it) => it['sale_item_id'] as int).toList();
    final prevReturnMap = <int, double>{};
    if (siIds.isNotEmpty) {
      final rows = await DB.rawQuery(
        'SELECT sale_item_id, SUM(quantity) q FROM sale_return_items '
        'WHERE sale_item_id IN (${siIds.map((_) => '?').join(',')}) GROUP BY sale_item_id',
        siIds);
      for (final r in rows) {
        prevReturnMap[r['sale_item_id'] as int] = (r['q'] as num?)?.toDouble() ?? 0;
      }
    }
    // فیلتر اقلام: فقط آن‌هایی که هنوز ظرفیت برگشت دارند
    final validItems = <Map<String, dynamic>>[];
    for (final it in items) {
      final siId = it['sale_item_id'] as int;
      final wantQty = (it['quantity'] as num).toDouble();
      final prev = prevReturnMap[siId] ?? 0;
      // خواندن quantity اصلی فاکتور
      final origRow = await DB.rawFirst('SELECT quantity FROM sale_items WHERE id = ?', [siId]);
      final origQty = (origRow?['quantity'] as num?)?.toDouble() ?? 0;
      final remaining = origQty - prev;
      if (remaining <= 0) continue; // قبلاً کامل برگشت خورده
      // محدود کردن مقدار برگشتی به باقی‌مانده
      final adjQty = wantQty > remaining ? remaining : wantQty;
      if (adjQty <= 0) continue;
      validItems.add({...it, 'quantity': adjQty});
    }
    if (validItems.isEmpty) {
      throw Exception('تمام اقلام این فاکتور قبلاً برگشت داده شده‌اند — نمی‌توان دوباره برگشت زد');
    }
    final id = await DB.transaction((db) async {
      final total = validItems.fold<double>(0, (s, it) => s + ((it['quantity'] as num) * (it['unit_price'] as num)).toDouble());
      returnTotalForJournal = total;
      final rid = await db.insert('sale_returns', {
        'code': code, 'sale_id': saleId, 'date': H.today(), 'total': total,
        'reason': reason, 'notes': notes, 'created_at': now, 'updated_at': now,
      });
      for (final it in validItems) {
        await db.insert('sale_return_items', {
          'sale_return_id': rid, 'sale_item_id': it['sale_item_id'],
          'material_id': it['material_id'], 'description': it['description'],
          'quantity': it['quantity'], 'unit_id': it['unit_id'], 'unit_price': it['unit_price'],
        });
        // v52: برگشت کیک به همان لایه‌ای که فروخته شده (لایه production یا purchase)
        // به‌جای ساخت لایه جدید sale_return — این invariant حسابداری را حفظ می‌کند:
        //   materials.stock == SUM(stock_batches.quantity_remaining)
        // و باعث می‌شود returnProduction درست کار کند (remaining واقعی).
        final mid = it['material_id'] as int?;
        if (mid != null) {
          final retQty = (it['quantity'] as num).toDouble();
          // consumptionهای این قلم فروش را پیدا کن (FIFO برعکس: از آخرین)
          final cons = await db.query('stock_consumptions',
            where: 'ref_type = ? AND ref_id = ? AND material_id = ?',
            whereArgs: ['sale', saleId, mid],
            orderBy: 'id DESC');
          double remaining = retQty;
          for (final c in cons) {
            if (remaining <= 0) break;
            final cQty = (c['quantity'] as num?)?.toDouble() ?? 0;
            final give = cQty < remaining ? cQty : remaining;  // min
            final bid = c['batch_id'] as int?;
            if (bid != null && give > 0) {
              // برگشت به لایه اصلی
              await db.rawUpdate('UPDATE stock_batches SET quantity_remaining = quantity_remaining + ? WHERE id = ?', [give, bid]);
              // کاهش consumption (اگر کل برگشت، حذف؛ وگرنه کاهش)
              if (give >= cQty - 0.0001) {
                await db.delete('stock_consumptions', where: 'id = ?', whereArgs: [c['id']]);
              } else {
                await db.rawUpdate('UPDATE stock_consumptions SET quantity = quantity - ? WHERE id = ?', [give, c['id']]);
              }
            }
            remaining -= give;
          }
          // اگر هنوز مقداری برگشتی باقی مانده (مثلاً consumption نبود)، به‌صورت لایه جدید ثبت کن
          if (remaining > 0) {
            final cost = costMap[mid] ?? 0;
            await StockService.stockIn(db, mid, remaining, it['unit_id'] as int?, cost,
              refType: 'sale_return', refId: rid, notes: 'برگشت فروش $code (مازاد)');
          }
          // افزایش موجودی ماده
          await db.rawUpdate('UPDATE materials SET stock = stock + ?, updated_at = ? WHERE id = ?', [retQty, now, mid]);
          // ثبت حرکت ورودی
          await db.insert('stock_movements', {
            'material_id': mid, 'quantity': retQty, 'unit_id': it['unit_id'] as int?,
            'type': 'in', 'ref_type': 'sale_return', 'ref_id': rid,
            'date': H.today(), 'notes': 'برگشت فروش $code', 'created_at': now,
          });
        }
      }
      // v59fix: اصلاح مانده مشتری — منطق نسبتی صحیح برای برگشت جزئی فاکتور
      // -----------------------------------------------------------------------------
      // قرارداد: customers.balance مثبت = بدهی مشتری به ما / منفی = طلب ما به مشتری
      //
      // سناریوی نمونه: فاکتور ۲ کیک × ۵۰ = ۱۰۰، پیش‌پرداخت نقد ۶۰، چک pending ۴۰
      //   در زمان فروش (روش نقدی): balance += (100 - 60) = +40 (بدهی ۴۰)
      //   accounts.balance += 60 (نقدی وارد بانک)، sale.paid = 60
      //   چک ۴۰ در cheques با status='pending' و sale_id ذخیره می‌شود (بدون اثر روی balance)
      //
      // حالا ۱ کیک (۵۰) برگشت زده می‌شود:
      //   ratio = returnedTotal / saleTotal = 50/100 = 0.5
      //   cashRefund = cashPaid × ratio = 60 × 0.5 = 30 (برگشت به بانک)
      //   chequeRefund(pending) = chequesPending × ratio = 40 × 0.5 = 20 (کاهش مبلغ چک)
      //   chequeRefund(cleared) = chequesCleared × ratio = 0 (در این مثال چک pending است)
      //
      //   منطق صحیح تغییر balance:
      //     بدهی قبلی = saleTotal - cashPaid = 100 - 60 = 40
      //     بدهی جدید = (saleTotal - returnedTotal) - (cashPaid - cashRefund)
      //              = (100 - 50) - (60 - 30) = 50 - 30 = 20
      //     delta = newDebt - oldDebt = 20 - 40 = -20
      //     یعنی balance -= 20
      //     فرمول: balance -= (returnedTotal - cashRefund - clearedRefund)
      //           = -(50 - 30 - 0) = -20 ✓
      //
      //   چک‌های pending: مبلغشان به نسبت کاهش می‌یابد (cheque.amount -= chequeRefund)
      //     اینطوری وقتی چک باقی‌مانده وصول شود: balance -= remainingAmount = 20
      //     → 20 - 20 = 0 (بدهی صفر، درست)
      //   sale.paid هم به اندازه (cashRefund + chequeRefundPending + clearedRefund) کاهش می‌یابد
      //     تا با واقعیت همخوان باشد.
      //
      //   چک‌های cleared (وصول‌شده): clearedRefund از بانک برمی‌گردد و به‌عنوان طلب مشتری
      //     در balance ثبت می‌شود (کاهش بدهی/افزایش طلب). account_transactions چک هم حذف/کاهش.
      // -----------------------------------------------------------------------------
      final saleRows = await db.query('sales', where: 'id = ?', whereArgs: [saleId]);
      final customerId = saleRows.isEmpty ? null : saleRows.first['customer_id'] as int?;
      if (customerId != null) {
        final saleTotal = (saleRows.first['total'] as num?)?.toDouble() ?? 0.0;
        final salePaidDb = (saleRows.first['paid'] as num?)?.toDouble() ?? 0.0;
        // محاسبه نسبت برگشتی (محافظت از تقسیم بر صفر)
        // v62fix: نسبت باید بر اساس باقی‌مانده فاکتور باشد (نه کل).
        //   اگر قبلاً برگشتی بوده، saleTotal_effective = saleTotal - returnedTotal_prev
        //   و ratio = total / saleTotal_effective
        //   اینطوری cashRefund تجمعی درست می‌شود (مجموع برگشت‌ها = cashPaid کل).
        final prevReturns = await db.query('sale_returns', where: 'sale_id = ?', whereArgs: [saleId]);
        final returnedTotalPrev = prevReturns.fold<double>(0, (s, r) => s + ((r['total'] as num?)?.toDouble() ?? 0));
        final saleTotalEffective = (saleTotal - returnedTotalPrev).clamp(0.001, double.infinity);
        final ratio = total / saleTotalEffective;
        final ratioClamped = ratio > 1.0 ? 1.0 : (ratio < 0.0 ? 0.0 : ratio);

        // ۱) جدا کردن cashPaid از chequePaid با خواندن account_transactions و cheques
        //    account_transactions با ref_type='sale' = پرداخت‌های نقدی/کارتی/انتقال
        // v62fix: net cash = (ref_type='sale' در این فاکتور) + (ref_type='sale_return' این فاکتور)
        //         چون sale_return قبلی account_transactions با ref_type='sale_return' و amount منفی ثبت کرده.
        //         اگر آن را تفریق نکنیم، دوباره از مبلغ اولیه bank کم می‌شود (دوبار برگشت).
        final cashInRows = await db.query('account_transactions',
          where: 'ref_type = ? AND ref_id = ?', whereArgs: ['sale', saleId]);
        final cashOutRows = await db.query('account_transactions',
          where: 'ref_type = ? AND ref_id IN (SELECT id FROM sale_returns WHERE sale_id = ?)',
          whereArgs: ['sale_return', saleId]);
        final cashIn = cashInRows.fold<double>(0, (s, t) => s + ((t['amount'] as num?)?.toDouble() ?? 0));
        final cashOut = cashOutRows.fold<double>(0, (s, t) => s + ((t['amount'] as num?)?.toDouble() ?? 0));
        final cashPaid = (cashIn + cashOut).clamp(0.0, double.infinity); // cashOut منفی است

        // ۲) چک‌های این فاکتور: pending و cleared
        final chqRows = await db.query('cheques', where: 'sale_id = ?', whereArgs: [saleId]);
        double chequesPendingAmt = 0, chequesClearedAmt = 0;
        for (final cq in chqRows) {
          final st = cq['status'] as String? ?? 'pending';
          final amt = (cq['amount'] as num?)?.toDouble() ?? 0;
          if (st == 'pending' || st == 'bounced') chequesPendingAmt += amt;
          else if (st == 'cleared') chequesClearedAmt += amt;
        }

        // ۳) مبالغ برگشتی به نسبت
        final cashRefund = cashPaid * ratioClamped;
        final chequePendingRefund = chequesPendingAmt * ratioClamped;
        final chequeClearedRefund = chequesClearedAmt * ratioClamped;

        // ۴) اصلاح مانده مشتری
        //    v69fix (دقیق): محاسبه balanceDelta بر اساس تحلیل senarioها:
        //    قبل از برگشت: balance = +X (بدهی مشتری) = cashPaid + chequesCleared + chequesPending (بخش پرداخت‌شده)
        //      (نکته: chequesPending در balance حساب شده چون فاکتور بدهی‌ساز است)
        //
        //    **برگشت کامل (fullReturn)**: کالا ۱۰۰٪ برگشت. طبق درخواست کاربر:
        //      - نقد نزد ما می‌ماند → «بدهی ما»
        //      - چک وصول‌شده (cleared) نزد ما می‌ماند → «بدهی ما» (accounts ثابت می‌ماند)
        //      - چک pending همچنان pending می‌ماند (وصول نشده) → بعداً وصول، balance را کم می‌کند
        //      - کالا برگشت → بدهی مشتری به اندازه total کاهش (balance -= total)
        //      → balanceDelta = total
        //      تحلیل: قبل از برگشت balance = (grand - cashPrepaid) - chequesCleared
        //             (بدهی = کل فاکتور - نقدی - چک وصول‌شده)
        //             بعد از برگشت کامل: balance = balance_old - total
        //             اگر کامل پرداخت (cashPrepaid + chequesCleared = grand): balance = 0 - total = -total (ما total بدهکاریم)
        //             اگر نقدی 30 + چک pending 70: balance = +70 - 100 = -30 (ما 30 بدهکاریم = نقدی)
        //               بعداً چک 70 وصول → -100 (ما 100 بدهکاریم = کل پول) ✓
        //      مثال (نقد40+چکpending60، total100): delta=100 → balance=+60→-40 (ما 40 بدهکاریم، چک pending بعداً 60 می‌کشد)
        //
        //    **برگشت جزئی (partial)**: منطق ۳.۲۵.۶ حفظ می‌شود:
        //      - نقد به بانک برگشت → طلب مشتری (balance += cashRefund در مقابل بدهی‌حذف، پس balanceDelta شامل -cashRefund)
        //      - چک cleared به بانک برگشت (منطق قبلی)
        //      - چک pending به نسبت کاهش → بعداً وصول، کم می‌کند
        //      → balanceDelta = total - cashRefund - chequeClearedRefund
        final bool fullReturn = ratioClamped >= 0.999;
        // v74fix باه ۷: در fullReturn فاکتور فروش، «جمع کل فاکتور = بدهی ما به مشتری».
        // یعنی customers.balance = -total (منفی = طلب مشتری از ما = بدهی ما).
        // شامل: پرداخت‌شده (نقدی/چک cleared که نزد ماست) + باقی‌مانده (بدهی قبلی مشتری).
        // accounts.balance ثابت می‌ماند (پول نقد نزد ما، ولی به‌عنوان بدهی به مشتری ثبت می‌شود).
        // چک‌های pending هم به‌عنوان لغو/برگشتی به بدهی مشتری برمی‌گردند (تذکر کاربر).
        //
        // محاسبه: قبل از برگشت، customers.balance = +X (X = بدهی باقی‌مانده = total - paid).
        // برای رسیدن به -total: balance -= (X + total) = balance -= (total - paid + total) = balance -= (2*total - paid).
        // ولی این غلط است چون paid را دوبار می‌شمارد. درست: balance = -total به‌صورت مستقیم تنظیم.
        // ابتدا بدهی فعلی (X) را حذف: balance -= X. سپس بدهی ما (total) را اضافه: balance -= total.
        // جمع: balance -= (X + total) که X = total - paid → balance -= (2*total - paid). نه!
        // روش مستقیم‌تر: balance_new = -total. یعنی delta = balance_new - balance_old = -total - X.
        final balanceDelta = fullReturn
          ? total + (total - salePaidDb)   // حذف بدهی قبلی (total - paid) + اضافه بدهی ما (total). نتیجه: balance = -total
          : total - cashRefund - chequeClearedRefund;  // نقد+چک cleared به بانک (منطق ۳.۲۵.۶)
        await db.rawUpdate('UPDATE customers SET balance = balance - ?, updated_at = ? WHERE id = ?',
          [balanceDelta, now, customerId]);

        // ۵) برگشت پیش‌پرداخت نقدی به حساب بانک (به نسبت) — فقط برای برگشت جزئی
        if (cashRefund > 0 && !fullReturn) {
          // v62fix: توزیع cashRefund روی account_transaction‌های sale (فقط ورودی‌ها) به ترتیب (FIFO)
          // فقط cashInRows (ref_type='sale') را می‌خوانیم، نه cashOut (که قبلاً برگشت‌خورده).
          double remainingRefund = cashRefund;
          for (final t in cashInRows) {
            if (remainingRefund <= 0.0001) break;
            final accId = t['account_id'] as int?;
            final tAmt = (t['amount'] as num?)?.toDouble() ?? 0;
            if (accId == null || tAmt <= 0) continue;
            final give = tAmt < remainingRefund ? tAmt : remainingRefund;  // min
            // کسر از حساب بانک
            await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?',
              [give, now, accId]);
            // ثبت تراکنش برگشت (out)
            await db.insert('account_transactions', {
              'account_id': accId, 'type': 'out', 'amount': -give,
              'date': H.today(), 'ref_type': 'sale_return', 'ref_id': rid,
              'counterparty_type': 'customer', 'counterparty_id': customerId,
              'notes': 'برگشت پیش‌پرداختی فاکتور $code (نسبت ${(ratioClamped*100).toStringAsFixed(1)}%)',
              'created_at': now,
            });
            remainingRefund -= give;
          }
        }
        // v68fix: برای برگشت کامل، پول نقد نزد ما می‌ماند (به‌عنوان بدهی ما در balance ثبت شد).

        // ۶) کاهش مبلغ چک‌های pending به نسبت (بدون اثر فوری روی balance)
        //    v74fix باه ۸: در fullReturn، چک‌های pending (وصول‌نشده) باید لغو شوند
        //    (status='cancelled') چون فاکتور برگشت خورده و چک دیگر معنا ندارد.
        //    این چون چک pending هنوز اثر مالی نگذاشته، فقط لغو کافی است.
        //    در partial، چک pending به نسبت کاهش می‌یابد (منطق ۳.۲۵.۶).
        if (chequePendingRefund > 0 && !fullReturn) {
          double remainingChqRefund = chequePendingRefund;
          for (final cq in chqRows) {
            if (remainingChqRefund <= 0.0001) break;
            final st = cq['status'] as String? ?? 'pending';
            if (st != 'pending' && st != 'bounced') continue;
            final cqId = cq['id'] as int;
            final cqAmt = (cq['amount'] as num?)?.toDouble() ?? 0;
            if (cqAmt <= 0) continue;
            final give = cqAmt < remainingChqRefund ? cqAmt : remainingChqRefund;  // min
            await db.rawUpdate('UPDATE cheques SET amount = amount - ? WHERE id = ?', [give, cqId]);
            remainingChqRefund -= give;
          }
        }
        // v74fix باه ۸: در fullReturn، چک‌های pending این فاکتور را لغو کن (status='cancelled')
        // این چک‌ها دیگر وصول نخواهند شد و در balance ثبت نشده‌اند (pending اثر فوری ندارد).
        // مبلغ چک به‌عنوان بخشی از «بدهی ما به مشتری = total» در customers.balance ثبت شد.
        if (fullReturn) {
          for (final cq in chqRows) {
            final st = cq['status'] as String? ?? 'pending';
            if (st == 'pending' || st == 'bounced') {
              final cqId = cq['id'] as int;
              await db.rawUpdate('UPDATE cheques SET status = ?, notes = ? WHERE id = ?',
                ['cancelled', 'لغو به‌دلیل برگشت کامل فاکتور ${code}', cqId]);
            }
          }
        }

        // ۷) چک‌های وصول‌شده (cleared) — در partial به بانک برگشت (منطق ۳.۲۵.۶)،
        //    در fullReturn نزد ما می‌ماند (به‌عنوان «بدهی ما» در balance ثبت شد).
        //    v69fix: revert v69 — بخش ۴ fullReturn درست شد، پس این بخش به v68 برگردد.
        if (chequeClearedRefund > 0 && !fullReturn) {
          double remainingClearedRefund = chequeClearedRefund;
          for (final cq in chqRows) {
            if (remainingClearedRefund <= 0.0001) break;
            final st = cq['status'] as String? ?? 'pending';
            if (st != 'cleared') continue;
            final cqId = cq['id'] as int;
            final cqAmt = (cq['amount'] as num?)?.toDouble() ?? 0;
            if (cqAmt <= 0) continue;
            final give = cqAmt < remainingClearedRefund ? cqAmt : remainingClearedRefund;  // min
            // حذف/کاهش account_transaction چک
            final cqTxns = await db.query('account_transactions',
              where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', cqId]);
            for (final ct in cqTxns) {
              final ctAccId = ct['account_id'] as int?;
              final ctAmt = (ct['amount'] as num?)?.toDouble() ?? 0;
              if (ctAccId != null && ctAmt > 0) {
                final ctGive = ctAmt < give ? ctAmt : give;
                await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?',
                  [ctGive, now, ctAccId]);
                if (ctGive >= ctAmt - 0.0001) {
                  await db.delete('account_transactions', where: 'id = ?', whereArgs: [ct['id']]);
                } else {
                  await db.rawUpdate('UPDATE account_transactions SET amount = amount - ? WHERE id = ?',
                    [ctGive, ct['id']]);
                }
              }
            }
            // کاهش مبلغ چک cleared
            await db.rawUpdate('UPDATE cheques SET amount = amount - ? WHERE id = ?', [give, cqId]);
            remainingClearedRefund -= give;
          }
        }

        // ۸) کاهش sale.paid به اندازه کل برگشتی پرداختی (نقد + چک cleared)
        //    v66fix: چک‌های pending در sale.paid حساب نشده‌اند (فقط در زمان وصول اضافه می‌شوند)،
        //    پس نباید chequePendingRefund از sale.paid کم شود — وگرنه sale.paid منفی می‌شود.
        //    v71fix: در fullReturn، sale.paid ثابت می‌ماند (پول نقدی + چک cleared نزد ماست،
        //    فاکتور تسویه شده و پول برنگردانده شده). فقط در partial، sale.paid کاهش می‌یابد.
        if (!fullReturn) {
          final totalPaidRefund = cashRefund + chequeClearedRefund;
          if (totalPaidRefund > 0) {
            await db.rawUpdate('UPDATE sales SET paid = paid - ?, updated_at = ? WHERE id = ?',
              [totalPaidRefund, now, saleId]);
          }
        }
      }
      return rid;
    });
    // v75-dev بخش ۳: سند حسابداری برگشت از فروش
    if (returnTotalForJournal > 0) {
      try {
        // خواندن اطلاعات فاکتور برای journal
        final saleRows = await DB.query('sales', where: 'id = ?', whereArgs: [saleId], limit: 1);
        if (saleRows.isNotEmpty) {
          saleCodeForJournal = saleRows.first['code'] as String?;
          customerIdForJournal = saleRows.first['customer_id'] as int?;
          saleTotalForJournal = (saleRows.first['total'] as num?)?.toDouble() ?? 0;
          if (customerIdForJournal != null) {
            final custRows = await DB.query('customers', where: 'id = ?', whereArgs: [customerIdForJournal], limit: 1);
            customerNameForJournal = custRows.isNotEmpty ? custRows.first['name'] as String? : null;
          }
        }
        // refundAmount: مبلغ برگشتی به مشتری (نقدی) — برای ساده‌سازی، کل return total به‌عنوان بدهی ما
        // (در fullReturn: balance = -total؛ در partial: cashRefund به بانک برگشت می‌شود)
        // اینجا فقط total را به‌عنوان مبلغ برگشتی ثبت می‌کنیم (بدهی ما = total)
        await LedgerService.saleReturnJournal(
          returnId: id, date: H.today(), code: code,
          refundAmount: 0,  // نقدی به‌صورت جداگانه در account_transactions ثبت شده
          total: returnTotalForJournal,
          customerName: customerNameForJournal, customerId: customerIdForJournal,
        );
      } catch (e) {
        debugPrint('saleReturnJournal خطا: $e');
      }
    }
    await _loadMaterials(); await _loadCustomers(); await _loadAccounts(); await _loadCheques(); notifyListeners();
    return id;
  }

  // ---- ثبت برگشت از خرید ----
  // اقلام برگشتی از انبار خارج می‌شوند (FIFO)
  // v64: علاوه بر اصلاح balance، paid فاکتور و account_transactions هم اصلاح می‌شوند
  // تا آمار بدهی/تسویه درست بماند.
  Future<int> createPurchaseReturn(int purchaseId, List<Map<String, dynamic>> items, {String? reason, String? notes, bool allowNegative = true}) async {
    final now = DateTime.now().toIso8601String();
    final code = await DB.nextCode('purchase_returns', 'PR');
    // v75-dev بخش ۳: ذخیره total برای journal
    double returnTotalForJournal = 0;
    String? purchaseCodeForJournal;
    int? supplierIdForJournal;
    String? supplierNameForJournal;
    final id = await DB.transaction((db) async {
      final total = items.fold<double>(0, (s, it) => s + ((it['quantity'] as num) * (it['unit_price'] as num)).toDouble());
      returnTotalForJournal = total;
      final rid = await db.insert('purchase_returns', {
        'code': code, 'purchase_id': purchaseId, 'date': H.today(), 'total': total,
        'reason': reason, 'notes': notes, 'created_at': now, 'updated_at': now,
      });
      for (final it in items) {
        await db.insert('purchase_return_items', {
          'purchase_return_id': rid, 'purchase_item_id': it['purchase_item_id'],
          'material_id': it['material_id'], 'description': it['description'],
          'quantity': it['quantity'], 'unit_id': it['unit_id'], 'unit_price': it['unit_price'],
        });
        final mid = it['material_id'] as int?;
        if (mid != null) {
          await StockService.stockOut(db, mid, (it['quantity'] as num).toDouble(),
            it['unit_id'] as int?, refType: 'purchase_return', refId: rid,
            notes: 'برگشت خرید $code', allowNegative: allowNegative);
        }
      }
      // اصلاح مانده تأمین‌کننده
      final pur = await db.query('purchases', where: 'id = ?', whereArgs: [purchaseId]);
      final supplierId = pur.isEmpty ? null : pur.first['supplier_id'] as int?;
      final purTotal = (pur.first['total'] as num?)?.toDouble() ?? 0;
      final purPaid = (pur.first['paid'] as num?)?.toDouble() ?? 0;
      // v74fix باه ۶: در fullReturn، «جمع کل فاکتور = طلب ما از تأمین‌کننده».
      // یعنی suppliers.balance = -total (منفی = طلب ما = تأمین‌کننده به ما بده).
      // شامل: پرداخت‌شده (نقدی/چک cleared که نزد تأمین‌کننده است) + باقی‌مانده (بدهی قبلی ما).
      // accounts.balance ثابت می‌ماند (پول نقد نزد تأمین‌کننده، ولی به‌عنوان طلب ما ثبت می‌شود).
      // چک‌های pending هم به‌عنوان لغو/برگشتی به طلب ما برمی‌گردند (تذکر کاربر).
      //
      // محاسبه: قبل از برگشت، suppliers.balance = +X (X = بدهی باقی‌مانده ما = total - paid).
      // برای رسیدن به -total: balance_new = -total → delta = -total - X = -(total + X) = -(2*total - paid).
      // یعنی suppliers.balance -= (2*total - paid) در fullReturn، و -= total در partial.
      final bool isFullReturn = purTotal > 0 && (total / purTotal) >= 0.999;
      if (supplierId != null) {
        final balanceDelta = isFullReturn
          ? (total + (purTotal - purPaid))   // fullReturn: balance = -total
          : total;                            // partial: حذف بدهی به اندازه total
        await db.rawUpdate('UPDATE suppliers SET balance = balance - ?, updated_at = ? WHERE id = ?', [balanceDelta, now, supplierId]);
      }
      // v72fix: آینه‌سازی با createSaleReturn v71.
      // v74fix باه ۶: در fullReturn (ratio >= 0.999): purchase.paid ثابت، accounts ثابت،
      //   چک‌های pending لغو می‌شوند (status='cancelled').
      //   (پول نقد نزد تأمین‌کننده می‌ماند = طلب ما = suppliers.balance = -total)
      // در partial: cashRefund به accounts برمی‌گردد، چک pending به نسبت کاهش، چک cleared
      //   به نسبت کاهش + account_transactions چک اصلاح، purchase.paid -= (cashRefund + chequeClearedRefund).
      if (purTotal > 0 && purPaid > 0) {
        final ratioClamped = (total / purTotal).clamp(0.0, 1.0);
        final bool fullReturn = ratioClamped >= 0.999;
        // نقدی پرداختی = جمع account_transactions با ref_type='purchase' (مثبت)
        // منهای برگشت‌های قبلی (ref_type='purchase_return'، منفی)
        final payRows = await db.query('account_transactions',
          where: 'ref_type = ? AND ref_id = ?', whereArgs: ['purchase', purchaseId]);
        final payReturnRows = await db.query('account_transactions',
          where: 'ref_type = ? AND ref_id = ?', whereArgs: ['purchase_return', rid]);
        final cashPaidIn = payRows.fold<double>(0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0));
        final cashPaidOut = payReturnRows.fold<double>(0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0));
        final cashPaid = (cashPaidIn - cashPaidOut.abs()).clamp(0.0, double.infinity);
        // چک cleared پرداختی متصل به این خرید
        final chqClearedRows = await db.query('cheques',
          where: 'purchase_id = ? AND status = ?', whereArgs: [purchaseId, 'cleared']);
        double chequesClearedAmt = chqClearedRows.fold<double>(0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0));
        // چک pending پرداختی متصل
        final chqPendingRows = await db.query('cheques',
          where: 'purchase_id = ? AND status = ?', whereArgs: [purchaseId, 'pending']);
        double chequesPendingAmt = chqPendingRows.fold<double>(0, (s, r) => s + ((r['amount'] as num?)?.toDouble() ?? 0));
        final totalPaid = cashPaid + chequesClearedAmt + chequesPendingAmt;
        final give = (totalPaid * ratioClamped).clamp(0.0, double.infinity);
        if (!fullReturn) {
          // بخش ۵: نقدی پرداختی برگشتی (به نسبت)
          final cashRefund = (give * (cashPaid / (totalPaid > 0 ? totalPaid : 1))).clamp(0.0, cashPaid);
          if (cashRefund > 0 && payRows.isNotEmpty) {
            final accId = payRows.first['account_id'] as int?;
            if (accId != null) {
              await db.insert('account_transactions', {
                'account_id': accId, 'type': 'in', 'amount': cashRefund,
                'date': H.today(), 'ref_type': 'purchase_return', 'ref_id': rid,
                'counterparty_type': 'supplier',
                'counterparty_id': supplierId,
                'counterparty_name': (await db.query('suppliers', where: 'id = ?', whereArgs: [supplierId ?? -1])).isEmpty ? null : (await db.query('suppliers', where: 'id = ?', whereArgs: [supplierId])).first['name'] as String?,
                'notes': 'برگشت خرید $code', 'created_at': now,
              });
              await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?', [cashRefund, now, accId]);
            }
          }
          // بخش ۶: چک pending پرداختی — به نسبت کاهش مبلغ
          final chequePendingRefund = (give * (chequesPendingAmt / (totalPaid > 0 ? totalPaid : 1))).clamp(0.0, chequesPendingAmt);
          if (chequePendingRefund > 0) {
            double remainingPendingRefund = chequePendingRefund;
            for (final cq in chqPendingRows) {
              if (remainingPendingRefund <= 0.01) break;
              final cqId = cq['id'] as int;
              final ctAmt = (cq['amount'] as num?)?.toDouble() ?? 0;
              final rRed = ctAmt < remainingPendingRefund ? ctAmt : remainingPendingRefund;
              await db.rawUpdate('UPDATE cheques SET amount = amount - ? WHERE id = ?', [rRed, cqId]);
              remainingPendingRefund -= rRed;
            }
          }
          // بخش ۷: چک cleared پرداختی — به نسبت کاهش + account_transactions اصلاح
          final chequeClearedRefund = (give * (chequesClearedAmt / (totalPaid > 0 ? totalPaid : 1))).clamp(0.0, chequesClearedAmt);
          if (chequeClearedRefund > 0) {
            double remainingClearedRefund = chequeClearedRefund;
            for (final cq in chqClearedRows) {
              if (remainingClearedRefund <= 0.01) break;
              final cqId = cq['id'] as int;
              final ctAmt = (cq['amount'] as num?)?.toDouble() ?? 0;
              final cqGive = ctAmt < remainingClearedRefund ? ctAmt : remainingClearedRefund;
              // اصلاح account_transactions چک (ردیف type='out' با amount مثبت)
              final cqTxns = await db.query('account_transactions',
                where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', cqId]);
              for (final t in cqTxns) {
                final tAmt = (t['amount'] as num?)?.toDouble() ?? 0;
                final tAccId = t['account_id'] as int?;
                if (tAccId != null && tAmt > 0) {
                  // پول به حساب ما برگردد (چون چک پرداختی بود، accounts -= amount در وصول شده بود)
                  final refundAmt = tAmt < cqGive ? tAmt : cqGive;
                  await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
                    [refundAmt, now, tAccId]);
                  if (tAmt <= cqGive + 0.01) {
                    await db.delete('account_transactions', where: 'id = ?', whereArgs: [t['id']]);
                  } else {
                    await db.rawUpdate('UPDATE account_transactions SET amount = amount - ? WHERE id = ?',
                      [refundAmt, t['id']]);
                  }
                }
              }
              await db.rawUpdate('UPDATE cheques SET amount = amount - ? WHERE id = ?', [cqGive, cqId]);
              remainingClearedRefund -= cqGive;
            }
          }
          // بخش ۸: کاهش purchase.paid به اندازه cashRefund + chequeClearedRefund
          final totalPaidRefund = (give * ((cashPaid + chequesClearedAmt) / (totalPaid > 0 ? totalPaid : 1))).clamp(0.0, cashPaid + chequesClearedAmt);
          if (totalPaidRefund > 0) {
            await db.rawUpdate('UPDATE purchases SET paid = MAX(paid - ?, 0), updated_at = ? WHERE id = ?',
              [totalPaidRefund, now, purchaseId]);
          }
        }
        // v74fix باه ۸: در fullReturn، چک‌های pending این خرید را لغو کن (status='cancelled')
        // این چک‌ها دیگر پرداخت نخواهند شد و در balance ثبت نشده‌اند (pending اثر فوری ندارد).
        // مبلغ چک به‌عنوان بخشی از «طلب ما از تأمین‌کننده = total» در suppliers.balance ثبت شد.
        if (fullReturn) {
          final allChqRows = await db.query('cheques',
            where: 'purchase_id = ?', whereArgs: [purchaseId]);
          for (final cq in allChqRows) {
            final st = cq['status'] as String? ?? 'pending';
            if (st == 'pending' || st == 'bounced') {
              final cqId = cq['id'] as int;
              await db.rawUpdate('UPDATE cheques SET status = ?, notes = ? WHERE id = ?',
                ['cancelled', 'لغو به‌دلیل برگشت کامل خرید $code', cqId]);
            }
          }
        }
      }
      return rid;
    });
    // v75-dev بخش ۳: سند حسابداری برگشت از خرید
    if (returnTotalForJournal > 0) {
      try {
        final purRows = await DB.query('purchases', where: 'id = ?', whereArgs: [purchaseId], limit: 1);
        if (purRows.isNotEmpty) {
          purchaseCodeForJournal = purRows.first['code'] as String?;
          supplierIdForJournal = purRows.first['supplier_id'] as int?;
          if (supplierIdForJournal != null) {
            final supRows = await DB.query('suppliers', where: 'id = ?', whereArgs: [supplierIdForJournal], limit: 1);
            supplierNameForJournal = supRows.isNotEmpty ? supRows.first['name'] as String? : null;
          }
        }
        await LedgerService.purchaseReturnJournal(
          returnId: id, date: H.today(), code: code,
          refundAmount: 0, total: returnTotalForJournal,
          supplierName: supplierNameForJournal, supplierId: supplierIdForJournal,
        );
      } catch (e) {
        debugPrint('purchaseReturnJournal خطا: $e');
      }
    }
    await _loadMaterials(); await _loadSuppliers(); await _loadAccounts(); notifyListeners();
    return id;
  }
  // v75-dev بخش ۷: افزودن waste_type (material/production/finished/natural_loss/abnormal)
  // و cost_value (بهای واقعی FIFO) + سند حسابداری دوبل.
  Future<int> recordWaste(int materialId, double qty, int? unitId, {int? productionId, String? reason, String? stage, bool allowNegative = true, String wasteType = 'abnormal'}) async {
    final now = DateTime.now().toIso8601String();
    final code = await DB.nextCode('wastes', 'WS');
    int wid = 0;
    double costValue = 0;
    await DB.transaction((db) async {
      wid = await db.insert('wastes', {
        'code': code, 'material_id': materialId, 'production_id': productionId,
        'quantity': qty, 'unit_id': unitId, 'reason': reason, 'stage': stage,
        'waste_type': wasteType, 'cost_value': 0,
        'date': H.today(), 'notes': null, 'created_at': now,
      });
      // خروج ضایعات از انبار (FIFO) — بهای واقعی برمی‌گردد
      costValue = await StockService.stockOut(db, materialId, qty, unitId,
        refType: 'waste', refId: wid, notes: 'ضایعات $code', allowNegative: allowNegative);
      // ذخیره بهای واقعی در wastes
      await db.rawUpdate('UPDATE wastes SET cost_value = ? WHERE id = ?', [costValue, wid]);
    });
    // v75-dev بخش ۳: سند حسابداری ضایعات (بدهکار هزینه/بستانکار موجودی)
    // اگر costValue > 0. اگر خطا بدهد، log کن ولی عملیات اصلی را نگه دار.
    if (costValue > 0) {
      try {
        final mat = materialById(materialId);
        await LedgerService.wasteJournal(
          wasteId: wid, date: H.today(), code: code,
          costValue: costValue, wasteType: wasteType,
          materialName: mat?.name, materialId: materialId,
        );
      } catch (e) {
        // در توسعه: log کن. در تولید: عملیات اصلی همچنان صحیح است.
        debugPrint('wasteJournal خطا: $e');
      }
    }
    await _loadMaterials(); notifyListeners();
    return wid;
  }

  // v48fix6: حذف ضایعات + برگشت ماده به انبار
  // v75-dev بخش ۷: سند معکوس ضایعات (بدون حذف مستقیم journal).
  Future<void> deleteWaste(int wasteId) async {
    final costValue = <double>[0];
    await DB.transaction((db) async {
      final rows = await db.query('wastes', where: 'id = ?', whereArgs: [wasteId]);
      if (rows.isEmpty) return;
      final w = rows.first;
      final mid = w['material_id'] as int?;
      final qty = (w['quantity'] as num?)?.toDouble() ?? 0;
      final unitId = w['unit_id'] as int?;
      costValue[0] = (w['cost_value'] as num?)?.toDouble() ?? 0;
      // برگشت ضایعات به انبار (reverse stockOut)
      if (mid != null && qty > 0) {
        await StockService.reverseConsumption(db, 'waste', wasteId);
      }
      await db.delete('wastes', where: 'id = ?', whereArgs: [wasteId]);
    });
    // v75-dev بخش ۳: سند معکوس ضایعات (اگر سند اصلی وجود داشت)
    if (costValue[0] > 0) {
      try {
        final jeRows = await DB.query('journal_entries',
          where: "ref_type = 'waste' AND ref_id = ?", whereArgs: [wasteId]);
        if (jeRows.isNotEmpty) {
          await LedgerService.reverse(jeRows.first['id'] as int,
            description: 'برگشت ضایعات #$wasteId');
        }
      } catch (e) {
        debugPrint('reverse waste journal خطا: $e');
      }
    }
    await _loadMaterials(); notifyListeners();
  }

  // ===================== MOLDS =====================
  Future<void> _loadMolds() async {
    final rows = await DB.query('molds', orderBy: 'name');
    molds = rows.map(Mold.fromMap).toList();
  }
  Future<int> addMold(Mold m) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('molds', {...m.toMap(), 'created_at': now, 'updated_at': now});
    await _loadMolds(); notifyListeners();
    return id;
  }
  Future<void> updateMold(Mold m) async {
    final now = DateTime.now().toIso8601String();
    await DB.update('molds', {...m.toMap(), 'updated_at': now}, 'id = ?', [m.id]);
    await _loadMolds(); notifyListeners();
  }
  Future<void> deleteMold(int id) async {
    // قالب‌های پیش‌فرض محافظت‌شده، قابل حذف نیستند
    final m = moldById(id);
    if (m != null && DB.protectedMoldCodes.contains(m.code)) return;
    await DB.delete('molds', 'id = ?', [id]);
    await _loadMolds(); notifyListeners();
  }
  Mold? moldById(int? id) => molds.where((x) => x.id == id).toList().firstOrNull;

  // ===================== RECIPES =====================
  Future<void> _loadRecipes() async {
    final rows = await DB.query('recipes', orderBy: 'name');
    recipes = rows.map(Recipe.fromMap).toList();
  }
  Future<int> addRecipe(Recipe r) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('recipes', {...r.toMap(), 'created_at': now, 'updated_at': now});
    await _loadRecipes(); notifyListeners();
    return id;
  }
  Future<void> updateRecipe(Recipe r, {List<RecipeItem>? newItems, String? changeNote}) async {
    final now = DateTime.now().toIso8601String();
    // ثبت تاریخچه: snapshot از وضعیت فعلی قبل از تغییر
    await _recordRecipeHistory(r.id!, changeNote);
    // به‌روزرسانی با افزایش نسخه (از map مستقیم استفاده می‌شود تا مشکل کلمه کلیدی yield پیش نیاید)
    final map = r.toMap();
    map['version'] = (r.version) + 1;
    map['updated_at'] = now;
    await DB.update('recipes', map, 'id = ?', [r.id]);
    if (newItems != null) {
      await DB.delete('recipe_items', 'recipe_id = ?', [r.id]);
      for (final it in newItems) {
        await DB.insert('recipe_items', {'recipe_id': r.id, 'material_id': it.materialId, 'quantity': it.quantity, 'unit_id': it.unitId, 'waste_percent': it.wastePercent});
      }
    }
    await _loadRecipes(); notifyListeners();
  }
  // ثبت snapshot از فرمول و اقلامش در تاریخچه
  Future<void> _recordRecipeHistory(int recipeId, String? note) async {
    final recipe = await DB.rawFirst('SELECT * FROM recipes WHERE id = ?', [recipeId]);
    if (recipe == null) return;
    final items = await DB.query('recipe_items', where: 'recipe_id = ?', whereArgs: [recipeId]);
    final snapshot = {'recipe': recipe, 'items': items};
    final now = DateTime.now().toIso8601String();
    final version = (recipe['version'] as int?) ?? 1;
    await DB.insert('recipe_history', {
      'recipe_id': recipeId, 'version': version,
      'snapshot': snapshot.toString(), 'change_note': note,
      'changed_by': 'user', 'created_at': now,
    });
  }
  // لیست تاریخچه فرمول
  Future<List<Map<String, dynamic>>> recipeHistory(int recipeId) async {
    return DB.query('recipe_history', where: 'recipe_id = ?', whereArgs: [recipeId], orderBy: 'id DESC');
  }
  Future<void> deleteRecipe(int id) async {
    await DB.delete('recipes', 'id = ?', [id]);
    await DB.delete('recipe_items', 'recipe_id = ?', [id]);
    await _loadRecipes(); notifyListeners();
  }
  Recipe? recipeById(int? id) => recipes.where((x) => x.id == id).toList().firstOrNull;
  Future<List<RecipeItem>> recipeItems(int recipeId) async {
    final rows = await DB.query('recipe_items', where: 'recipe_id = ?', whereArgs: [recipeId]);
    return rows.map(RecipeItem.fromMap).toList();
  }
  Future<void> saveRecipeItems(int recipeId, List<RecipeItem> items) async {
    await DB.delete('recipe_items', 'recipe_id = ?', [recipeId]);
    for (final it in items) {
      await DB.insert('recipe_items', RecipeItem(recipeId: recipeId, materialId: it.materialId,
        quantity: it.quantity, unitId: it.unitId, wastePercent: it.wastePercent).toMap());
    }
  }

  // ---- v14: مدیریت دسته‌بندی فرمول‌ها (افزودن/حذف/ویرایش) ----
  List<Map<String, dynamic>> _recipeCategories = [];
  List<Map<String, dynamic>> get recipeCategories => _recipeCategories;
  Future<void> _loadRecipeCategories() async {
    _recipeCategories = await DB.query('recipe_categories', orderBy: 'sort_order ASC, id ASC');
  }
  Future<List<Map<String, dynamic>>> allRecipeCategories() async =>
    DB.query('recipe_categories', orderBy: 'sort_order ASC, id ASC');
  Future<int> addRecipeCategory(String code, String name, {int sortOrder = 0}) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('recipe_categories', {
      'code': code, 'name': name, 'sort_order': sortOrder, 'created_at': now,
    });
    await _loadRecipeCategories(); notifyListeners();
    return id;
  }
  Future<void> updateRecipeCategory(int id, {String? code, String? name, int? sortOrder}) async {
    final map = <String, dynamic>{};
    if (code != null) map['code'] = code;
    if (name != null) map['name'] = name;
    if (sortOrder != null) map['sort_order'] = sortOrder;
    if (map.isEmpty) return;
    await DB.update('recipe_categories', map, 'id = ?', [id]);
    await _loadRecipeCategories(); notifyListeners();
  }
  Future<void> deleteRecipeCategory(int id) async {
    // حذف دسته‌بندی؛ فرمول‌های دارای این دسته به null/سایر تبدیل می‌شوند
    await DB.delete('recipe_categories', 'id = ?', [id]);
    await _loadRecipeCategories(); notifyListeners();
  }

  // ===================== CUSTOMERS =====================
  Future<void> _loadCustomers() async {
    final rows = await DB.query('customers', orderBy: 'name');
    customers = rows.map(Customer.fromMap).toList();
  }
  Future<int> addCustomer(Customer c) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('customers', {...c.toMap(), 'created_at': now, 'updated_at': now});
    await _loadCustomers(); notifyListeners();
    return id;
  }
  Future<void> updateCustomer(Customer c) async {
    final now = DateTime.now().toIso8601String();
    await DB.update('customers', {...c.toMap(), 'updated_at': now}, 'id = ?', [c.id]);
    await _loadCustomers(); notifyListeners();
  }
  Future<void> deleteCustomer(int id) async {
    await DB.delete('customers', 'id = ?', [id]);
    await _loadCustomers(); notifyListeners();
  }
  Customer? customerById(int? id) => customers.where((x) => x.id == id).toList().firstOrNull;

  // ===================== SUPPLIERS =====================
  Future<void> _loadSuppliers() async {
    final rows = await DB.query('suppliers', orderBy: 'name');
    suppliers = rows.map(Supplier.fromMap).toList();
  }
  Future<int> addSupplier(Supplier s) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('suppliers', {...s.toMap(), 'created_at': now, 'updated_at': now});
    await _loadSuppliers(); notifyListeners();
    return id;
  }
  Future<void> updateSupplier(Supplier s) async {
    final now = DateTime.now().toIso8601String();
    await DB.update('suppliers', {...s.toMap(), 'updated_at': now}, 'id = ?', [s.id]);
    await _loadSuppliers(); notifyListeners();
  }
  Future<void> deleteSupplier(int id) async {
    await DB.delete('suppliers', 'id = ?', [id]);
    await _loadSuppliers(); notifyListeners();
  }
  Supplier? supplierById(int? id) => suppliers.where((x) => x.id == id).toList().firstOrNull;

  // ===================== NOTIFICATIONS =====================
  Future<void> _loadNotifications() async {
    final rows = await DB.query('notifications', orderBy: 'id DESC', limit: 200);
    notifications = rows.map(AppNotification.fromMap).toList();
  }
  Future<int> addNotification(AppNotification n) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('notifications', {...n.toMap(), 'created_at': now});
    await _loadNotifications(); notifyListeners();
    // v34: نوتیفیکیشن سیستمی گوشی (برای اعلان‌های جدید)
    // نکته: اعلان‌های «موجودی کم» در _checkLowStockAlerts جداگانه نوتیف می‌شوند تا body کامل‌تر باشد.
    if (n.refType != 'low_stock') {
      await NotificationService.notifyAppNotification(n.title, n.body ?? '', id: 200 + (id & 0x3FF));
    }
    return id;
  }
  Future<void> markNotificationRead(int id) async {
    await DB.update('notifications', {'is_read': 1}, 'id = ?', [id]);
    await _loadNotifications(); notifyListeners();
  }
  Future<void> deleteNotification(int id) async {
    await DB.delete('notifications', 'id = ?', [id]);
    await _loadNotifications(); notifyListeners();
  }
  int get unreadCount => notifications.where((n) => !n.isRead).length;

  Future<void> _checkLowStockAlerts() async {
    for (final m in materials) {
      if (m.stock <= m.minStock && m.minStock > 0) {
        final exists = await DB.rawFirst(
          "SELECT id FROM notifications WHERE ref_type='low_stock' AND ref_id=? AND date=?",
          [m.id, H.today()]);
        if (exists == null) {
          await addNotification(AppNotification(
            title: 'هشدار موجودی: ${m.name}',
            body: 'موجودی ${H.qty(m.stock, unitName(m.unitId))} به حداقل رسیده است',
            type: 'warning', refType: 'low_stock', refId: m.id,
            priority: 2, date: H.today(),
          ));
          // v34: نوتیفیکیشن سیستمی گوشی (در notification shade اندروید)
          await NotificationService.notifyLowStock(m.name, m.stock, m.minStock);
        }
      }
    }
  }

  // v48fix6: یادآوری رویدادهای تقویم — وقتی برنامه باز می‌شود، رویدادهای امروز
  // و گذشته‌ای که هنوز انجام نشده‌اند را به‌عنوان اعلان داخلی اضافه می‌کند
  // و یک نوتیفیکیشن گوشی هم می‌زند (در notification shade اندروید).
  Future<void> _checkCalendarEventReminders() async {
    final today = Jalali.now();
    final todayStr = '${today.year}/${today.month.toString().padLeft(2, '0')}/${today.day.toString().padLeft(2, '0')}';
    // رویدادهای امروز و گذشته که status != 'done'
    for (final e in events) {
      if (e.status == 'done') continue;
      // مقایسه تاریخ شمسی (رشته)
      if (e.date.compareTo(todayStr) > 0) continue;  // آینده
      // آیا قبلاً اعلان امروز ثبت شده؟
      final exists = await DB.rawFirst(
        "SELECT id FROM notifications WHERE ref_type='calendar_event' AND ref_id=? AND date=?",
        [e.id, todayStr]);
      if (exists == null) {
        await addNotification(AppNotification(
          title: 'یادآوری رویداد: ${e.title}',
          body: '${e.date}${e.time != null ? " • ${e.time}" : ""}${e.description != null && e.description!.isNotEmpty ? " — ${e.description}" : ""}',
          type: 'info', refType: 'calendar_event', refId: e.id!,
          priority: 2, date: todayStr,
        ));
        // نوتیفیکیشن گوشی
        await NotificationService.notifyCalendarEvent(
          e.title,
          e.description ?? (e.time != null ? 'زمان: ${e.time}' : 'امروز'),
          id: 300 + (e.id! & 0x3FF),
        );
      }
    }
    // v52: یادآوری چک‌های pending که سررسید امروز یا گذشته‌اند
    for (final c in cheques) {
      if ((c['status'] as String? ?? 'pending') != 'pending') continue;
      final due = c['due_date'] as String? ?? '';
      if (due.isEmpty || due.compareTo(todayStr) > 0) continue;  // آینده یا بدون تاریخ
      final cid = c['id'] as int;
      final exists = await DB.rawFirst(
        "SELECT id FROM notifications WHERE ref_type='cheque_due' AND ref_id=? AND date=?",
        [cid, todayStr]);
      if (exists == null) {
        final isReceipt = c['type'] == 'receipt';
        final amt = H.money((c['amount'] as num?)?.toDouble() ?? 0);
        final party = c['party_name'] as String? ?? '';
        await addNotification(AppNotification(
          title: isReceipt ? 'سررسید چک دریافتی: ${c['code'] ?? ""}' : 'سررسید چک پرداختی: ${c['code'] ?? ""}',
          body: 'مبلغ: $amt — $party — سررسید: ${H.faDigits(due)}',
          type: isReceipt ? 'success' : 'warning', refType: 'cheque_due', refId: cid,
          priority: 3, date: todayStr,
        ));
        await NotificationService.notifyCalendarEvent(
          isReceipt ? 'سررسید چک دریافتی' : 'سررسید چک پرداختی',
          '${c['code'] ?? ""} — مبلغ: $amt — $party',
          id: 400 + (cid & 0x3FF),
        );
      }
    }
  }

  // ===================== CALENDAR EVENTS =====================
  Future<void> _loadEvents() async {
    final rows = await DB.query('calendar_events', orderBy: 'date ASC');
    events = rows.map(CalendarEvent.fromMap).toList();
  }
  Future<int> addEvent(CalendarEvent e) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('calendar_events', {...e.toMap(), 'created_at': now});
    await _loadEvents(); notifyListeners();
    // v34: نوتیفیکیشن سیستمی گوشی برای رویداد جدید تقویم
    await NotificationService.notifyCalendarEvent(
      e.title,
      e.description ?? (e.time != null ? 'زمان: ${e.time}' : 'بدون زمان'),
      id: id,
    );
    return id;
  }
  Future<void> updateEvent(CalendarEvent e) async {
    await DB.update('calendar_events', e.toMap(), 'id = ?', [e.id]);
    await _loadEvents(); notifyListeners();
  }
  Future<void> deleteEvent(int id) async {
    await DB.delete('calendar_events', 'id = ?', [id]);
    await _loadEvents(); notifyListeners();
  }
  List<CalendarEvent> eventsOn(String jalaliDate) => events.where((e) => e.date == jalaliDate).toList();
  // v52: چک‌های pending را به CalendarEvent تبدیل می‌کند (read-only)
  List<CalendarEvent> _chequeEvents() {
    final pending = cheques.where((c) => (c['status'] as String? ?? 'pending') == 'pending');
    return pending.map((c) {
      final isReceipt = c['type'] == 'receipt';
      final due = c['due_date'] as String? ?? '';
      return CalendarEvent(
        id: 9000 + (c['id'] as int),
        title: '${isReceipt ? "وصول چک" : "پرداخت چک"} ${c['code'] ?? ""}',
        description: 'مبلغ: ${H.money((c['amount'] as num?)?.toDouble() ?? 0)} — ${c['party_name'] ?? ""}',
        date: due,
        type: 'cheque',
        status: 'pending',
        refType: 'cheque',
        refId: c['id'] as int?,
        color: isReceipt ? 'success' : 'warning',
      );
    }).toList();
  }
  // v52: رویدادهای یک تاریخ شامل چک‌های pending (برای تقویم و اعلان‌ها)
  List<CalendarEvent> eventsOnWithCheques(String jalaliDate) {
    return [...eventsOn(jalaliDate), ..._chequeEvents().where((e) => e.date == jalaliDate)];
  }
  // v52: رویدادهای پیش‌رو شامل چک‌های pending
  List<CalendarEvent> upcomingEventsWithCheques(int days) {
    final today = Jalali.now();
    final end = today + days;
    final todayStr = '${today.year}/${today.month.toString().padLeft(2, '0')}/${today.day.toString().padLeft(2, '0')}';
    final endStr = '${end.year}/${end.month.toString().padLeft(2, '0')}/${end.day.toString().padLeft(2, '0')}';
    final all = [...events, ..._chequeEvents()];
    return all.where((e) => e.date.compareTo(todayStr) >= 0 && e.date.compareTo(endStr) <= 0).toList();
  }
  // ---- v48fix3: مناسبت‌های تقویم (شمسی ثابت + قمری قابل تنظیم) ----
  // مناسبت‌ها در فرمت 'month/day' ذخیره می‌شوند (بدون سال) تا هر سال تکرار شوند.
  // cal_type: 'shamsi' (ثابت) یا 'lunar' (قمری، قابل تنظیم توسط کاربر).
  List<Map<String, dynamic>> _holidaysCache = [];
  Future<void> _loadHolidays() async {
    _holidaysCache = await DB.query('calendar_holidays', orderBy: 'date ASC');
  }
  // مناسبت‌های یک تاریخ شمسی (jalaliDate به‌فرمت 'yyyy/mm/dd')
  // v48fix5: تطبیق مناسبت — نرمال‌سازی padLeft (مثلاً '1404/01/01' → '1/1')
  // باگ قبلی: _fmt تاریخ را با padLeft می‌ساخت ولی در جدول بدون padLeft ذخیره بود.
  // شامل مناسبت‌های شمسی (مستقیم) و قمری (تبدیل‌شده به شمسی سال جاری)
  List<Map<String, dynamic>> holidaysOn(String jalaliDate) {
    if (jalaliDate.isEmpty) return [];
    final parts = jalaliDate.split('/');
    if (parts.length < 3) return [];
    final mm = int.tryParse(parts[1]) ?? 0;
    final dd = int.tryParse(parts[2]) ?? 0;
    final md = '$mm/$dd';  // 'm/d' (بدون padLeft)
    final result = <Map<String, dynamic>>[];
    // ---- مناسبت‌های شمسی (تطبیق مستقیم) ----
    result.addAll(_holidaysCache.where((h) {
      final hp = (h['date'] as String).split('/');
      if (hp.length < 2) return false;
      final hm = int.tryParse(hp[0]) ?? 0;
      final hd = int.tryParse(hp[1]) ?? 0;
      return '$hm/$hd' == md && h['cal_type'] == 'shamsi';
    }));
    // ---- مناسبت‌های قمری (تبدیل به شمسی سال جاری) ----
    final jalaliYear = int.tryParse(parts[0]) ?? Jalali.now().year;
    final lunarMap = H.lunarHolidaysToJalali(_holidaysCache.where((h) => h['cal_type'] == 'lunar').toList(), year: jalaliYear);
    final jalaliKey = '$jalaliYear/${mm.toString().padLeft(2, '0')}/${dd.toString().padLeft(2, '0')}';
    result.addAll(lunarMap[jalaliKey] ?? []);
    return result;
  }
  // همه مناسبت‌های شمسی (برای مدیریت)
  List<Map<String, dynamic>> get shamsiHolidays => _holidaysCache.where((h) => h['cal_type'] == 'shamsi').toList();
  List<Map<String, dynamic>> get lunarHolidays => _holidaysCache.where((h) => h['cal_type'] == 'lunar').toList();
  Future<int> addHoliday(Map<String, dynamic> h) async {
    final id = await DB.insert('calendar_holidays', {...h, 'created_at': DateTime.now().toIso8601String()});
    await _loadHolidays(); notifyListeners();
    return id;
  }
  Future<void> updateHoliday(Map<String, dynamic> h) async {
    await DB.update('calendar_holidays', h, 'id = ?', [h['id']]);
    await _loadHolidays(); notifyListeners();
  }
  Future<void> deleteHoliday(int id) async {
    await DB.delete('calendar_holidays', 'id = ?', [id]);
    await _loadHolidays(); notifyListeners();
  }
  // ---- v48fix3: چک‌های دریافتی/پرداختی ----
  // type: 'receipt' (دریافتی) یا 'payment' (پرداختی)
  // status: 'pending' (در جریان), 'cleared' (وصول‌شده), 'bounced' (برگشتی), 'cancelled' (باطل)
  List<Map<String, dynamic>> cheques = [];
  Future<void> _loadCheques() async {
    cheques = await DB.query('cheques', orderBy: 'due_date ASC');
  }
  Future<int> addCheque(Map<String, dynamic> c) async {
    final id = await DB.insert('cheques', {...c, 'created_at': DateTime.now().toIso8601String()});
    await _loadCheques(); notifyListeners();
    // v75-dev بخش ۵: رفع باگ D1 — اگر چک با status='cleared' ایجاد شد، اثر حسابداری ثبت شود.
    // قبلاً addCheque فقط INSERT می‌کرد و اگر کاربر از dropdown وضعیت cleared را انتخاب
    // می‌کرد، هیچ تراکنش مالی ثبت نمی‌شد.
    final status = c['status'] as String? ?? 'pending';
    if (status == 'cleared') {
      try {
        final amount = (c['amount'] as num?)?.toDouble() ?? 0;
        if (amount > 0) {
          final isReceipt = c['type'] == 'receipt';
          // تاریخ چک یا امروز
          final dateStr = c['due_date'] as String? ?? H.today();
          // پیدا کردن کد حساب: اگر account_id در c هست (ولی addCheque معمولاً بدون account_id)
          // fallback به 1020 (بانک)
          await LedgerService.chequeClearedJournal(
            chequeId: id, date: dateStr, code: c['code'] as String? ?? 'CHQ-$id',
            amount: amount, isReceipt: isReceipt,
            partyName: c['party_name'] as String?,
            partyId: c['party_id'] as int?,
            accountCode: '1020',
          );
        }
      } catch (e) {
        debugPrint('addCheque cleared journal خطا: $e');
      }
    }
    return id;
  }
  Future<void> updateCheque(Map<String, dynamic> c) async {
    await DB.update('cheques', c, 'id = ?', [c['id']]);
    await _loadCheques(); notifyListeners();
  }
  Future<void> deleteCheque(int id) async {
    await DB.delete('cheques', 'id = ?', [id]);
    await _loadCheques(); notifyListeners();
  }
  // v74fix باه ۴/۵: بایگانی نرم (soft archive) برای فاکتورها و چک‌ها.
  // فاکتورهای بایگانی‌شده از لیست اصلی فیلتر می‌شوند ولی در تب «بایگانی» قابل مشاهده‌اند.
  // چک‌های وصول‌شده (cleared) فقط قابل بایگانی هستند (نه ویرایش status).
  // شرط بایگانی فاکتور: باید تسویه‌شده باشد (remaining ≤ 0.01) تا داده‌های مالی کامل باشند.
  // شرط بایگانی چک: باید status='cleared' یا 'cancelled' یا 'bounced' باشد (نه pending).
  Future<void> archiveSale(int saleId) async {
    await DB.transaction((db) async {
      // بررسی شرط: فاکتور باید تسویه یا کامل‌برگشت باشد
      final rows = await db.query('sales', where: 'id = ?', whereArgs: [saleId]);
      if (rows.isEmpty) return;
      final total = (rows.first['total'] as num?)?.toDouble() ?? 0;
      final paid = (rows.first['paid'] as num?)?.toDouble() ?? 0;
      final returnsRows = await db.query('sale_returns', where: 'sale_id = ?', whereArgs: [saleId]);
      final returnsTotal = returnsRows.fold<double>(0, (s, r) => s + ((r['total'] as num?)?.toDouble() ?? 0));
      final effectiveTotal = (total - returnsTotal).clamp(0.0, double.infinity);
      if (effectiveTotal > 0.01 && (effectiveTotal - paid).abs() > 0.5) {
        throw Exception('فاکتور تسویه نشده است — ابتدا تسویه کنید سپس بایگانی کنید');
      }
      await db.rawUpdate('UPDATE sales SET is_archived = 1, updated_at = ? WHERE id = ?',
        [DateTime.now().toIso8601String(), saleId]);
    });
    notifyListeners();
  }
  Future<void> unarchiveSale(int saleId) async {
    await DB.transaction((db) async {
      await db.rawUpdate('UPDATE sales SET is_archived = 0, updated_at = ? WHERE id = ?',
        [DateTime.now().toIso8601String(), saleId]);
    });
    notifyListeners();
  }
  Future<void> archivePurchase(int purchaseId) async {
    await DB.transaction((db) async {
      final rows = await db.query('purchases', where: 'id = ?', whereArgs: [purchaseId]);
      if (rows.isEmpty) return;
      final total = (rows.first['total'] as num?)?.toDouble() ?? 0;
      final paid = (rows.first['paid'] as num?)?.toDouble() ?? 0;
      final returnsRows = await db.query('purchase_returns', where: 'purchase_id = ?', whereArgs: [purchaseId]);
      final returnsTotal = returnsRows.fold<double>(0, (s, r) => s + ((r['total'] as num?)?.toDouble() ?? 0));
      final effectiveTotal = (total - returnsTotal).clamp(0.0, double.infinity);
      if (effectiveTotal > 0.01 && (effectiveTotal - paid).abs() > 0.5) {
        throw Exception('رسید خرید تسویه نشده است — ابتدا تسویه کنید سپس بایگانی کنید');
      }
      await db.rawUpdate('UPDATE purchases SET is_archived = 1, updated_at = ? WHERE id = ?',
        [DateTime.now().toIso8601String(), purchaseId]);
    });
    notifyListeners();
  }
  Future<void> unarchivePurchase(int purchaseId) async {
    await DB.transaction((db) async {
      await db.rawUpdate('UPDATE purchases SET is_archived = 0, updated_at = ? WHERE id = ?',
        [DateTime.now().toIso8601String(), purchaseId]);
    });
    notifyListeners();
  }
  Future<void> archiveCheque(int chequeId) async {
    await DB.transaction((db) async {
      final rows = await db.query('cheques', where: 'id = ?', whereArgs: [chequeId]);
      if (rows.isEmpty) return;
      final status = rows.first['status'] as String? ?? 'pending';
      if (status == 'pending') {
        throw Exception('چک در جریان است — ابتدا وصل/برگشت/باطل کنید سپس بایگانی کنید');
      }
      await db.rawUpdate('UPDATE cheques SET is_archived = 1 WHERE id = ?', [chequeId]);
    });
    await _loadCheques(); notifyListeners();
  }
  Future<void> unarchiveCheque(int chequeId) async {
    await DB.transaction((db) async {
      await db.rawUpdate('UPDATE cheques SET is_archived = 0 WHERE id = ?', [chequeId]);
    });
    await _loadCheques(); notifyListeners();
  }
  // تغییر وضعیت چک (pending → cleared/bounced/cancelled)
  // v48fix5: وقتی چک «وصول‌شده» می‌شود، تراکنش مالی در صندوق/حساب ثبت می‌شود
  // و مانده مشتری/تأمین‌کننده اصلاح می‌گردد.
  Future<void> setChequeStatus(int id, String status, {int? accountId}) async {
    final cheque = cheques.firstWhere((c) => c['id'] == id, orElse: () => <String, dynamic>{});
    final oldStatus = cheque['status'] as String? ?? 'pending';
    if (oldStatus == status) return; // تغییری نیست
    final amount = (cheque['amount'] as num?)?.toDouble() ?? 0;
    final isReceipt = cheque['type'] == 'receipt';
    await DB.transaction((db) async {
      await db.update('cheques', {'status': status}, where: 'id = ?', whereArgs: [id]);
      // v75-dev بخش ۵: ثبت سابقه تغییر وضعیت چک در cheque_status_history
      await db.insert('cheque_status_history', {
        'cheque_id': id, 'old_status': oldStatus, 'new_status': status,
        'changed_at': DateTime.now().toIso8601String(), 'notes': null,
      });
      // اگر از cleared به وضعیت دیگر برگردیم، باید تراکنش قبلی را حذف کنیم
      if (oldStatus == 'cleared' && status != 'cleared') {
        // v72fix: برگشت اثر وصول — accounts و sale.paid/purchase.paid و balance برعکس می‌شوند.
        // نکته علامت: در وصول چک دریافتی (receipt) accounts += amount شده، پس reverse: accounts -= tAmt.
        // در وصول چک پرداختی (payment) accounts -= amount شده، پس reverse: accounts += tAmt.
        // در هر دو حالت account_transactions.amount مثبت ذخیره شده، پس باید با isReceipt علامت را تشخیص دهیم.
        final oldTxns = await db.query('account_transactions',
          where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', id]);
        for (final t in oldTxns) {
          final tAccId = t['account_id'] as int?;
          final tAmt = (t['amount'] as num?)?.toDouble() ?? 0;
          if (tAccId != null && tAmt > 0) {
            // receipt: accounts -= tAmt (برعکس += در وصول)
            // payment: accounts += tAmt (برعکس -= در وصول)
            final sign = isReceipt ? -1.0 : 1.0;
            await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
              [sign * tAmt, DateTime.now().toIso8601String(), tAccId]);
          }
        }
        await db.delete('account_transactions', where: 'ref_type = ? AND ref_id = ?', whereArgs: ['cheque', id]);
        // برگشت اثر روی مانده مشتری/تأمین‌کننده
        if (isReceipt && cheque['party_type'] == 'customer' && cheque['party_id'] != null) {
          // balance += amount (برعکس -= در زمان وصول)
          await db.rawUpdate('UPDATE customers SET balance = balance + ? WHERE id = ?', [amount, cheque['party_id']]);
          // sale.paid -= amount (برعکس += در زمان وصول)
          if (cheque['sale_id'] != null) {
            await db.rawUpdate('UPDATE sales SET paid = MAX(paid - ?, 0), updated_at = ? WHERE id = ?',
              [amount, DateTime.now().toIso8601String(), cheque['sale_id']]);
          }
        } else if (!isReceipt && cheque['party_type'] == 'supplier' && cheque['party_id'] != null) {
          // v72fix: چک پرداختی وصول شده بود → بدهی ما کاهش یافته بود؛ حالا برگشت → بدهی ما بیشتر.
          // (convention: suppliers.balance مثبت = بدهی ما. reverse برعکس وصول: balance += amount.)
          await db.rawUpdate('UPDATE suppliers SET balance = balance + ? WHERE id = ?', [amount, cheque['party_id']]);
          // v66fix: برگشت purchase.paid (در زمان وصول، purchase.paid += amount شده بود)
          if (cheque['purchase_id'] != null) {
            await db.rawUpdate('UPDATE purchases SET paid = MAX(paid - ?, 0), updated_at = ? WHERE id = ?',
              [amount, DateTime.now().toIso8601String(), cheque['purchase_id']]);
          }
        }
      }
      // اگر به cleared می‌رسد، تراکنش ثبت کن
      if (status == 'cleared' && oldStatus != 'cleared') {
        // v71fix: چک وصول‌شده همیشه به بانک می‌رود (accounts += amount).
        // حتی اگر فاکتور برگشت‌خورده باشد، چک واقعاً نقد شده و پول نزد ماست.
        // در گزارش «بدهی ما» این پول (نقدی + چک cleared) به‌عنوان بدهی ما به مشتری دیده می‌شود.
        final accId = accountId ?? (accounts.isNotEmpty ? accounts.first['id'] as int : null);
        if (accId != null) {
          // ثبت تراکنش در صندوق/حساب
          await db.insert('account_transactions', {
            'account_id': accId,
            'type': isReceipt ? 'in' : 'out',
            'amount': amount,
            'date': H.today(),
            'ref_type': 'cheque',
            'ref_id': id,
            'counterparty_type': cheque['party_type'],
            'counterparty_id': cheque['party_id'],
            'counterparty_name': cheque['party_name'],
            'notes': 'وصول چک ${cheque['code']}',
            'created_at': DateTime.now().toIso8601String(),
          });
          // به‌روزرسانی موجودی حساب
          await db.rawUpdate('UPDATE accounts SET balance = balance + ? WHERE id = ?', [isReceipt ? amount : -amount, accId]);
        }
        // اصلاح مانده مشتری/تأمین‌کننده
        if (isReceipt && cheque['party_type'] == 'customer' && cheque['party_id'] != null) {
          // v71fix: همیشه balance -= amount (پول دریافت شد) و sale.paid += amount.
          await db.rawUpdate('UPDATE customers SET balance = balance - ? WHERE id = ?', [amount, cheque['party_id']]);
          if (cheque['sale_id'] != null) {
            await db.rawUpdate('UPDATE sales SET paid = paid + ?, updated_at = ? WHERE id = ?',
              [amount, DateTime.now().toIso8601String(), cheque['sale_id']]);
          }
        } else if (!isReceipt && cheque['party_type'] == 'supplier' && cheque['party_id'] != null) {
          // v72fix: چک پرداختی وصول شد → ما پول را به تأمین‌کننده دادیم → بدهی ما کاهش.
          // (convention: suppliers.balance مثبت = بدهی ما. پس balance -= amount.)
          await db.rawUpdate('UPDATE suppliers SET balance = balance - ? WHERE id = ?', [amount, cheque['party_id']]);
          // v58fix: به‌روزرسانی paid در جدول purchases (اگر چک به خرید متصل است)
          if (cheque['purchase_id'] != null) {
            await db.rawUpdate('UPDATE purchases SET paid = paid + ?, updated_at = ? WHERE id = ?',
              [amount, DateTime.now().toIso8601String(), cheque['purchase_id']]);
          }
        }
      }
      // v74fix باه ۸: اگر چک برگشت خورد (bounced)، مبلغ چک به‌عنوان طلب/بدهی ثبت شود.
      // - چک دریافتی (receipt) bounced → customers.balance += amount (طلب ما از مشتری).
      //   اگر فاکتور متصل هنوز طلب/بدهی دارد، مبلغ چک به باقی‌مانده فاکتور برمی‌گردد
      //   (sale.paid کاهش می‌یابد چون چک دیگر پرداخت محسوب نمی‌شود).
      // - چک پرداختی (payment) bounced → suppliers.balance += amount (بدهی ما به تأمین‌کننده).
      //   اگر خرید متصل دارد، purchase.paid کاهش می‌یابد.
      // نکته: چک pending قبلاً در sale.paid/purchase.paid حساب نشده (فقط cleared).
      // ولی اگر فاکتور قبلاً برگشت کامل خورده و customers.balance = -total شده،
      // این چک که حالا bounced باید به بدهی ما اضافه شود (customers.balance += amount).
      if (status == 'bounced' && oldStatus != 'bounced') {
        if (isReceipt && cheque['party_type'] == 'customer' && cheque['party_id'] != null) {
          // طلب ما از مشتری افزایش می‌یابد (customers.balance += amount)
          await db.rawUpdate('UPDATE customers SET balance = balance + ?, updated_at = ? WHERE id = ?',
            [amount, DateTime.now().toIso8601String(), cheque['party_id']]);
          // اگر فاکتور متصل دارد و هنوز در سیستم است، sale.paid کاهش یابد (چک دیگر پرداخت نیست)
          // نکته: اگر چک pending بود، sale.paid قبلاً شامل این مبلغ نبود (مطابق v73fix).
          // ولی اگر چک cleared بود، oldStatus='cleared' و بلوک بالا (reverse) قبلاً sale.paid را کاهش داده.
          // پس اینجا فقط برای چک pending→bounced یک بار customers.balance += amount انجام می‌شود.
        } else if (!isReceipt && cheque['party_type'] == 'supplier' && cheque['party_id'] != null) {
          // بدهی ما به تأمین‌کننده افزایش می‌یابد (suppliers.balance += amount)
          await db.rawUpdate('UPDATE suppliers SET balance = balance + ?, updated_at = ? WHERE id = ?',
            [amount, DateTime.now().toIso8601String(), cheque['party_id']]);
        }
      }
    });
    // v75-dev بخش ۵: سند حسابداری برای تغییر وضعیت چک (cleared/bounced).
    // فقط اگر status جدید cleared یا bounced باشد (نه cancelled/pending).
    if (amount > 0) {
      try {
        final chqCode = cheque['code'] as String? ?? 'CHQ-$id';
        if (status == 'cleared' && oldStatus != 'cleared') {
          // انتخاب کد حساب: اگر accountId پاس داده شده، از accounts.code آن استفاده کن؛ وگرنه '1020' (بانک)
          String accCode = '1020';
          if (accountId != null) {
            final accRows = await DB.query('accounts', where: 'id = ?', whereArgs: [accountId], limit: 1);
            if (accRows.isNotEmpty) {
              final accType = accRows.first['type'] as String? ?? 'cash';
              accCode = accType == 'bank' ? '1020' : (accType == 'card' ? '1030' : '1010');
            }
          }
          await LedgerService.chequeClearedJournal(
            chequeId: id, date: H.today(), code: chqCode,
            amount: amount, isReceipt: isReceipt,
            partyName: cheque['party_name'] as String?,
            partyId: cheque['party_id'] as int?,
            accountCode: accCode,
          );
        } else if (status == 'bounced' && oldStatus != 'bounced') {
          await LedgerService.chequeBouncedJournal(
            chequeId: id, date: H.today(), code: chqCode,
            amount: amount, isReceipt: isReceipt,
            partyName: cheque['party_name'] as String?,
            partyId: cheque['party_id'] as int?,
          );
        }
      } catch (e) {
        debugPrint('chequeJournal خطا: $e');
      }
    }
    await _loadCheques(); await _loadAccounts(); await _loadCustomers(); await _loadSuppliers(); notifyListeners();
  }

  // ---- v48fix5: مدیریت حساب‌ها/صندوق ----
  List<Map<String, dynamic>> accounts = [];
  Future<void> _loadAccounts() async {
    accounts = await DB.query('accounts', where: 'is_active = 1', orderBy: 'id ASC');
  }
  double accountBalance(int id) {
    final a = accounts.firstWhere((a) => a['id'] == id, orElse: () => <String, dynamic>{});
    return (a['balance'] as num?)?.toDouble() ?? 0;
  }
  double get totalAccountsBalance => accounts.fold<double>(0, (s, a) => s + ((a['balance'] as num?)?.toDouble() ?? 0));
  Future<int> addAccount(Map<String, dynamic> a) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.insert('accounts', {...a, 'created_at': now, 'updated_at': now});
    await _loadAccounts(); notifyListeners();
    return id;
  }
  Future<void> updateAccount(Map<String, dynamic> a) async {
    await DB.update('accounts', {...a, 'updated_at': DateTime.now().toIso8601String()}, 'id = ?', [a['id']]);
    await _loadAccounts(); notifyListeners();
  }
  // v48fix6: حذف حساب با شروط — اگر موجودی غیرصفر یا تراکنش دارد، رد می‌شود
  Future<void> deleteAccount(int id) async {
    final acc = accounts.firstWhere((a) => a['id'] == id, orElse: () => <String, dynamic>{});
    final balance = (acc['balance'] as num?)?.toDouble() ?? 0;
    if (balance.abs() > 0.5) {
      throw Exception('این حساب موجودی ${H.money(balance)} دارد و قابل حذف نیست. ابتدا موجودی را صفر کنید.');
    }
    final txnCount = await DB.count('account_transactions', where: 'account_id = ?', whereArgs: [id]);
    if (txnCount > 0) {
      throw Exception('این حساب $txnCount تراکنش ثبت‌شده دارد و قابل حذف نیست. (سابقه حفظ می‌شود)');
    }
    await DB.delete('accounts', 'id = ?', [id]);
    await _loadAccounts(); notifyListeners();
  }

  // v48fix7: بستن حساب (آرشیو) — از لیست فعال حذف می‌شود ولی سابقه حفظ می‌شود
  // شرط: موجودی باید صفر باشد (در غیر این صورت انتقال به حساب دیگر لازم است)
  Future<void> closeAccount(int id) async {
    final acc = accounts.firstWhere((a) => a['id'] == id, orElse: () => <String, dynamic>{});
    final balance = (acc['balance'] as num?)?.toDouble() ?? 0;
    if (balance.abs() > 0.5) {
      throw Exception('این حساب موجودی ${H.money(balance)} دارد. ابتدا موجودی را به حساب دیگر منتقل کنید.');
    }
    await DB.update('accounts', {'is_active': 0, 'updated_at': DateTime.now().toIso8601String()}, 'id = ?', [id]);
    await _loadAccounts(); notifyListeners();
  }

  // v48fix7: باز کردن حساب بسته‌شده
  Future<void> reopenAccount(int id) async {
    await DB.update('accounts', {'is_active': 1, 'updated_at': DateTime.now().toIso8601String()}, 'id = ?', [id]);
    await _loadAccounts(); notifyListeners();
  }

  // v48fix7: همه حساب‌ها (فعال + بسته‌شده) برای مدیریت
  Future<List<Map<String, dynamic>>> allAccounts() async {
    return await DB.query('accounts', orderBy: 'is_active DESC, id ASC');
  }
  Future<List<Map<String, dynamic>>> accountTransactions(int accountId) =>
    DB.query('account_transactions', where: 'account_id = ?', whereArgs: [accountId], orderBy: 'id DESC LIMIT 200');
  // ---- v48fix5: جابجایی بین حساب‌ها (انتقال وجه) ----
  Future<void> transferBetweenAccounts(int fromId, int toId, double amount, {String? note}) async {
    if (amount <= 0) throw Exception('مبلغ انتقال باید مثبت باشد');
    if (fromId == toId) throw Exception('حساب مبدأ و مقصد یکسان است');
    // v75-dev بخش ۴: کنترل مانده منفی
    final fromRows = await DB.query('accounts', where: 'id = ?', whereArgs: [fromId], limit: 1);
    if (fromRows.isNotEmpty) {
      final fromBal = (fromRows.first['balance'] as num?)?.toDouble() ?? 0;
      if (fromBal < amount) {
        throw Exception('مانده حساب مبدأ کافی نیست (موجود: ${H.money(fromBal)}، درخواستی: ${H.money(amount)})');
      }
    }
    final now = DateTime.now().toIso8601String();
    int transferId = 0;
    await DB.transaction((db) async {
      // کسر از مبدأ
      await db.insert('account_transactions', {
        'account_id': fromId, 'type': 'transfer', 'amount': -amount, 'date': H.today(),
        'ref_type': 'transfer', 'counterparty_type': 'account', 'counterparty_id': toId,
        'notes': note ?? 'انتقال به حساب دیگر', 'created_at': now,
      });
      await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?', [amount, now, fromId]);
      // افزودن به مقصد
      final txnId = await db.insert('account_transactions', {
        'account_id': toId, 'type': 'transfer', 'amount': amount, 'date': H.today(),
        'ref_type': 'transfer', 'counterparty_type': 'account', 'counterparty_id': fromId,
        'notes': note ?? 'دریافت از حساب دیگر', 'created_at': now,
      });
      transferId = txnId;
      await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?', [amount, now, toId]);
    });
    // v75-dev بخش ۳: سند حسابداری انتقال وجه
    try {
      final code = await DB.nextCode('journal_entries', 'TR');
      // پیدا کردن کد حساب از accounts.code
      final fromAcc = await DB.query('accounts', where: 'id = ?', whereArgs: [fromId], limit: 1);
      final toAcc = await DB.query('accounts', where: 'id = ?', whereArgs: [toId], limit: 1);
      final fromCode = (fromAcc.isNotEmpty ? (fromAcc.first['type'] as String?) : 'cash') == 'bank' ? '1020' : '1010';
      final toCode = (toAcc.isNotEmpty ? (toAcc.first['type'] as String?) : 'cash') == 'bank' ? '1020' : '1010';
      await LedgerService.transferJournal(
        transferId: transferId, date: H.today(), code: code,
        amount: amount, fromAccountCode: fromCode, toAccountCode: toCode,
      );
    } catch (e) {
      debugPrint('transferJournal خطا: $e');
    }
    await _loadAccounts(); notifyListeners();
  }
  // ---- v48fix5: ورود/خروج دستی وجه به/از صندوق ----
  Future<void> manualAccountMove(int accountId, double amount, {String? note, bool isIn = true}) async {
    final now = DateTime.now().toIso8601String();
    await DB.transaction((db) async {
      await db.insert('account_transactions', {
        'account_id': accountId, 'type': isIn ? 'in' : 'out', 'amount': isIn ? amount : -amount,
        'date': H.today(), 'ref_type': 'manual',
        'notes': note ?? (isIn ? 'ورود دستی وجه' : 'خروج دستی وجه'), 'created_at': now,
      });
      await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
        [isIn ? amount : -amount, now, accountId]);
    });
    await _loadAccounts(); notifyListeners();
  }
  // v74fix باه ۴/۵: چک‌های بایگانی‌شده از لیست اصلی فیلتر می‌شوند.
  List<Map<String, dynamic>> get receiptCheques => cheques.where((c) => c['type'] == 'receipt' && (c['is_archived'] as int? ?? 0) == 0).toList();
  List<Map<String, dynamic>> get paymentCheques => cheques.where((c) => c['type'] == 'payment' && (c['is_archived'] as int? ?? 0) == 0).toList();
  List<Map<String, dynamic>> get archivedCheques => cheques.where((c) => (c['is_archived'] as int? ?? 0) == 1).toList();
  // چک‌های دریافتی که سررسیدشان نزدیک است (N روز آینده)
  List<Map<String, dynamic>> chequesDueSoon(int days) {
    final today = Jalali.now();
    final end = today + days;
    final todayStr = '${today.year}/${today.month.toString().padLeft(2, '0')}/${today.day.toString().padLeft(2, '0')}';
    final endStr = '${end.year}/${end.month.toString().padLeft(2, '0')}/${end.day.toString().padLeft(2, '0')}';
    return cheques.where((c) {
      if (c['type'] != 'receipt' || c['status'] != 'pending') return false;
      final due = c['due_date'] as String?;
      if (due == null) return false;
      return due.compareTo(todayStr) >= 0 && due.compareTo(endStr) <= 0;
    }).toList();
  }
  List<CalendarEvent> upcomingEvents(int days) {
    final today = Jalali.now();
    final end = today + days;
    final todayStr = '${today.year}/${today.month.toString().padLeft(2, '0')}/${today.day.toString().padLeft(2, '0')}';
    final endStr = '${end.year}/${end.month.toString().padLeft(2, '0')}/${end.day.toString().padLeft(2, '0')}';
    return events.where((e) => e.date.compareTo(todayStr) >= 0 && e.date.compareTo(endStr) <= 0).toList();
  }

  // ===================== STORE INFO =====================
  Future<void> _loadStoreInfo() async {
    final r = await DB.rawFirst('SELECT * FROM store_info WHERE id = 1');
    if (r != null) storeInfo = StoreInfo.fromMap(r);
  }
  Future<void> saveStoreInfo(StoreInfo si) async {
    final now = DateTime.now().toIso8601String();
    await DB.update('store_info', {...si.toMap(), 'updated_at': now}, 'id = ?', [si.id]);
    await _loadStoreInfo(); notifyListeners();
  }

  // ===================== آمار داشبورد =====================
  int get lowStockCount => materials.where((m) => m.stock <= m.minStock).length;
  double get inventoryValue => materials.fold(0, (s, m) => s + m.stock * m.cost);
  Future<int> countRows(String t) => DB.count(t);
  Future<double> sumWhere(String table, String column) async {
    final r = await DB.rawFirst('SELECT COALESCE(SUM($column),0) s FROM $table');
    return (r?['s'] as num?)?.toDouble() ?? 0;
  }
  Future<Map<String, double>> monthlySales() async {
    // v71fix: فروش ماهانه = SUM(sales.total) - SUM(sale_returns.total)
    // تا فاکتور برگشت‌خورده فروش را به‌اشتباه بالا نبرد.
    // دو کوئری جدا: فروش و برگشت، سپس تفریق بر اساس ماه.
    final salesRows = await DB.rawQuery(
      "SELECT substr(date,1,7) m, SUM(total) s FROM sales GROUP BY m ORDER BY m DESC LIMIT 6");
    final retRows = await DB.rawQuery(
      "SELECT substr(sr.date,1,7) m, SUM(sr.total) s FROM sale_returns sr "
      "WHERE substr(sr.date,1,7) IN (SELECT substr(date,1,7) FROM sales GROUP BY substr(date,1,7) ORDER BY substr(date,1,7) DESC LIMIT 6) "
      "GROUP BY m");
    final retMap = {for (var r in retRows) (r['m'] as String): (r['s'] as num?)?.toDouble() ?? 0};
    final out = <String, double>{};
    for (var r in salesRows) {
      final m = r['m'] as String;
      final sales = (r['s'] as num?)?.toDouble() ?? 0;
      final ret = retMap[m] ?? 0;
      out[m] = (sales - ret).clamp(0.0, double.infinity);
    }
    return out;
  }
  Future<List<Map<String, dynamic>>> recentRows(String t, int n) =>
    DB.query(t, orderBy: 'id DESC', limit: n);

  // ===================== هزینه‌های جاری (v13) =====================
  Future<List<Map<String, dynamic>>> expenses({String? category, String? fromDate, String? toDate}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (category != null && category != 'all') { where.add('category = ?'); args.add(category); }
    if (fromDate != null) { where.add('date >= ?'); args.add(fromDate); }
    if (toDate != null) { where.add('date <= ?'); args.add(toDate); }
    final w = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    return DB.rawQuery('SELECT * FROM expenses $w ORDER BY date DESC, id DESC', args);
  }

  Future<double> totalExpenses({String? fromDate, String? toDate, String? category}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (fromDate != null) { where.add('date >= ?'); args.add(fromDate); }
    if (toDate != null) { where.add('date <= ?'); args.add(toDate); }
    if (category != null && category != 'all') { where.add('category = ?'); args.add(category); }
    final w = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final r = await DB.rawFirst('SELECT COALESCE(SUM(amount),0) s FROM expenses $w', args);
    return (r?['s'] as num?)?.toDouble() ?? 0;
  }

  Future<Map<String, double>> expensesByCategory({String? fromDate, String? toDate}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (fromDate != null) { where.add('date >= ?'); args.add(fromDate); }
    if (toDate != null) { where.add('date <= ?'); args.add(toDate); }
    final w = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = await DB.rawQuery('SELECT category, SUM(amount) s FROM expenses $w GROUP BY category ORDER BY s DESC', args);
    return {for (var r in rows) (r['category'] as String): (r['s'] as num?)?.toDouble() ?? 0};
  }

  // v48fix7: هزینه جاری → کسر از حساب انتخابی + ثبت تراکنش
  Future<int> addExpense(Map<String, dynamic> row) async {
    final now = DateTime.now().toIso8601String();
    final id = await DB.transaction((db) async {
      final eid = await db.insert('expenses', row);
      final accountId = row['account_id'] as int?;
      final amt = (row['amount'] as num?)?.toDouble() ?? 0;
      if (accountId != null && amt > 0) {
        await db.insert('account_transactions', {
          'account_id': accountId, 'type': 'out', 'amount': amt, 'date': row['date'] ?? H.today(),
          'ref_type': 'expense', 'ref_id': eid, 'counterparty_type': null, 'counterparty_id': null,
          'counterparty_name': null, 'notes': 'هزینه: ${row['title']} (${row['code']})', 'created_at': now,
        });
        await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?',
          [amt, now, accountId]);
      }
      return eid;
    });
    // v75-dev بخش ۳: سند حسابداری هزینه (بدهکار هزینه / بستانکار صندوق/بانک)
    try {
      final amt = (row['amount'] as num?)?.toDouble() ?? 0;
      if (amt > 0) {
        final accountId = row['account_id'] as int?;
        String accCode = '1010';
        if (accountId != null) {
          final accRows = await DB.query('accounts', where: 'id = ?', whereArgs: [accountId], limit: 1);
          if (accRows.isNotEmpty) {
            final accType = accRows.first['type'] as String? ?? 'cash';
            accCode = accType == 'bank' ? '1020' : (accType == 'card' ? '1030' : '1010');
          }
        }
        // دسته‌بندی هزینه → کد حساب ۶xxx (ساده: همه به 6140 «سایر هزینه‌ها»)
        await LedgerService.expenseJournal(
          expenseId: id, date: row['date'] as String? ?? H.today(),
          code: row['code'] as String? ?? 'EX-$id', amount: amt,
          accountCode: accCode, description: row['title'] as String?,
        );
      }
    } catch (e) {
      debugPrint('expenseJournal خطا: $e');
    }
    await _loadAccounts();
    notifyListeners();
    return id;
  }

  Future<int> updateExpense(Map<String, dynamic> row, int id) async {
    final now = DateTime.now().toIso8601String();
    await DB.transaction((db) async {
      // برگشت تراکنش قبلی (اگر بود)
      final old = (await db.query('expenses', where: 'id = ?', whereArgs: [id]));
      if (old.isNotEmpty) {
        final oldAcc = old.first['account_id'] as int?;
        final oldAmt = (old.first['amount'] as num?)?.toDouble() ?? 0;
        if (oldAcc != null && oldAmt > 0) {
          await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
            [oldAmt, now, oldAcc]);
        }
      }
      await db.delete('account_transactions', where: 'ref_type = ? AND ref_id = ?',
        whereArgs: ['expense', id]);
      await db.update('expenses', row, where: 'id = ?', whereArgs: [id]);
      final newAcc = row['account_id'] as int?;
      final newAmt = (row['amount'] as num?)?.toDouble() ?? 0;
      if (newAcc != null && newAmt > 0) {
        await db.insert('account_transactions', {
          'account_id': newAcc, 'type': 'out', 'amount': newAmt, 'date': row['date'] ?? H.today(),
          'ref_type': 'expense', 'ref_id': id, 'counterparty_type': null, 'counterparty_id': null,
          'counterparty_name': null, 'notes': 'هزینه: ${row['title']} (${row['code']})', 'created_at': now,
        });
        await db.rawUpdate('UPDATE accounts SET balance = balance - ?, updated_at = ? WHERE id = ?',
          [newAmt, now, newAcc]);
      }
    });
    await _loadAccounts();
    notifyListeners();
    return 1;
  }

  // v48fix7: حذف هزینه → برگشت مبلغ به حساب
  Future<int> deleteExpense(int id) async {
    final now = DateTime.now().toIso8601String();
    await DB.transaction((db) async {
      final rows = await db.query('expenses', where: 'id = ?', whereArgs: [id]);
      if (rows.isNotEmpty) {
        final acc = rows.first['account_id'] as int?;
        final amt = (rows.first['amount'] as num?)?.toDouble() ?? 0;
        if (acc != null && amt > 0) {
          await db.rawUpdate('UPDATE accounts SET balance = balance + ?, updated_at = ? WHERE id = ?',
            [amt, now, acc]);
        }
      }
      await db.delete('account_transactions', where: 'ref_type = ? AND ref_id = ?',
        whereArgs: ['expense', id]);
      await db.delete('expenses', where: 'id = ?', whereArgs: [id]);
    });
    await _loadAccounts();
    notifyListeners();
    return 1;
  }

  // ===================== آیکون دسترسی سریع داشبورد (v13) =====================
  // v45: نامحدود (کاربر هر تعداد آیکون بخواهد می‌تواند اضافه کند).
  static const int maxDashboardShortcuts = 999; // v45: نامحدود
  Future<bool> addDashboardShortcut(String moduleId) async {
    if (dashboardShortcuts.contains(moduleId)) return true;
    final now = DateTime.now().toIso8601String();
    await DB.insert('dashboard_shortcuts', {
      'module_id': moduleId,
      'sort_order': dashboardShortcuts.length,
      'created_at': now,
    });
    dashboardShortcuts = [...dashboardShortcuts, moduleId];
    notifyListeners();
    return true;
  }

  Future<void> removeDashboardShortcut(String moduleId) async {
    await DB.delete('dashboard_shortcuts', 'module_id = ?', [moduleId]);
    dashboardShortcuts = dashboardShortcuts.where((m) => m != moduleId).toList();
    notifyListeners();
  }

  Future<void> reorderDashboardShortcuts(List<String> newOrder) async {
    dashboardShortcuts = newOrder;
    for (int i = 0; i < newOrder.length; i++) {
      await DB.rawExec('UPDATE dashboard_shortcuts SET sort_order = ? WHERE module_id = ?', [i, newOrder[i]]);
    }
    notifyListeners();
  }
}
