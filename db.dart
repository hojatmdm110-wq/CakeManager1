// ============================================================
// db.dart - پایگاه‌داده SQLite (نسخه ۳: FIFO، اعلان، تقویم، فروشگاه)
// ============================================================
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

class DB {
  static Database? _db;
  static const int _version = 26;

  static Future<Database> get() async {
    if (_db != null) return _db!;
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'cakemanager.db');
    _db = await openDatabase(path, version: _version, onCreate: _onCreate, onUpgrade: _onUpgrade, onDowngrade: _onDowngrade, onConfigure: (db) async {
      await db.execute('PRAGMA foreign_keys = ON');
    });
    return _db!;
  }

  static Future<void> _onCreate(Database db, int v) async {
    final batch = db.batch();
    final now = DateTime.now().toIso8601String();

    // ---- واحد‌ها ----
    batch.execute('''CREATE TABLE units(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE, name TEXT NOT NULL, symbol TEXT,
      type TEXT NOT NULL, is_base INTEGER NOT NULL DEFAULT 0,
      factor REAL NOT NULL DEFAULT 1, base_id INTEGER,
      is_active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');

    // ---- مواد اولیه ----
    batch.execute('''CREATE TABLE materials(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE, name TEXT NOT NULL, type TEXT NOT NULL,
      unit_id INTEGER, stock REAL NOT NULL DEFAULT 0, min_stock REAL NOT NULL DEFAULT 0,
      cost REAL NOT NULL DEFAULT 0, sell_price REAL NOT NULL DEFAULT 0,
      barcode TEXT, expiry_date TEXT, supplier_id INTEGER,
      is_active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');

    // ---- حرکات انبار (گردش کلی) ----
    batch.execute('''CREATE TABLE stock_movements(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      material_id INTEGER NOT NULL, type TEXT NOT NULL,
      quantity REAL NOT NULL, unit_id INTEGER,
      unit_price REAL NOT NULL DEFAULT 0,
      ref_type TEXT, ref_id INTEGER,
      batch_no TEXT, expiry_date TEXT,
      balance_after REAL NOT NULL DEFAULT 0,
      date TEXT NOT NULL, notes TEXT,
      created_at TEXT NOT NULL)''');

    // ---- محموله‌های انبار (لایه‌های FIFO) ----
    // هر ورودی به انبار یک لایه با مانده مستقل می‌سازد
    batch.execute('''CREATE TABLE stock_batches(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      material_id INTEGER NOT NULL,
      quantity_in REAL NOT NULL,
      quantity_remaining REAL NOT NULL,
      unit_id INTEGER,
      unit_price REAL NOT NULL DEFAULT 0,
      batch_no TEXT, expiry_date TEXT,
      ref_type TEXT, ref_id INTEGER,
      date TEXT NOT NULL,
      created_at TEXT NOT NULL)''');
    batch.execute('CREATE INDEX idx_batches_material ON stock_batches(material_id)');
    batch.execute('CREATE INDEX idx_batches_remaining ON stock_batches(quantity_remaining)');

    // ---- مصرف مواد (خروج FIFO از کدام لایه) ----
    // هر خروج ممکن است از چند لایه تأمین شود؛ هر سطر یک بخش از خروج است
    batch.execute('''CREATE TABLE stock_consumptions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      batch_id INTEGER NOT NULL,
      material_id INTEGER NOT NULL,
      quantity REAL NOT NULL,
      unit_price REAL NOT NULL DEFAULT 0,
      ref_type TEXT, ref_id INTEGER,
      date TEXT NOT NULL,
      created_at TEXT NOT NULL)''');
    batch.execute('CREATE INDEX idx_consumptions_ref ON stock_consumptions(ref_type, ref_id)');
    batch.execute('CREATE INDEX idx_consumptions_material ON stock_consumptions(material_id)');

    // ---- برگشت از فروش ----
    batch.execute('''CREATE TABLE sale_returns(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL, sale_id INTEGER NOT NULL, date TEXT NOT NULL,
      total REAL NOT NULL DEFAULT 0, reason TEXT, notes TEXT,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    batch.execute('''CREATE TABLE sale_return_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_return_id INTEGER NOT NULL, sale_item_id INTEGER,
      material_id INTEGER, description TEXT,
      quantity REAL NOT NULL, unit_id INTEGER, unit_price REAL NOT NULL,
      FOREIGN KEY (sale_return_id) REFERENCES sale_returns(id) ON DELETE CASCADE)''');

    // ---- برگشت از خرید ----
    batch.execute('''CREATE TABLE purchase_returns(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL, purchase_id INTEGER NOT NULL, date TEXT NOT NULL,
      total REAL NOT NULL DEFAULT 0, reason TEXT, notes TEXT,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    batch.execute('''CREATE TABLE purchase_return_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_return_id INTEGER NOT NULL, purchase_item_id INTEGER,
      material_id INTEGER, description TEXT,
      quantity REAL NOT NULL, unit_id INTEGER, unit_price REAL NOT NULL,
      FOREIGN KEY (purchase_return_id) REFERENCES purchase_returns(id) ON DELETE CASCADE)''');

    // ---- پرداخت‌ها / تسویه حساب ----
    batch.execute('''CREATE TABLE payments(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL, type TEXT NOT NULL,
      party_type TEXT NOT NULL, party_id INTEGER,
      ref_type TEXT, ref_id INTEGER,
      amount REAL NOT NULL, method TEXT,
      date TEXT NOT NULL, notes TEXT,
      created_at TEXT NOT NULL)''');

    // ---- تاریخچه / نسخه‌بندی فرمول ----
    batch.execute('''CREATE TABLE recipe_history(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      recipe_id INTEGER NOT NULL, version INTEGER NOT NULL,
      snapshot TEXT NOT NULL,
      change_note TEXT, changed_by TEXT,
      created_at TEXT NOT NULL)''');

    // ---- ضایعات ثبت‌شده ----
    batch.execute('''CREATE TABLE wastes(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL, material_id INTEGER, production_id INTEGER,
      quantity REAL NOT NULL, unit_id INTEGER,
      reason TEXT, stage TEXT,
      waste_type TEXT NOT NULL DEFAULT 'abnormal',  -- v75-dev: material/production/finished/natural_loss/abnormal
      cost_value REAL NOT NULL DEFAULT 0,           -- v75-dev: بهای واقعی FIFO ضایعات
      date TEXT NOT NULL, notes TEXT,
      created_at TEXT NOT NULL)''');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_wastes_type ON wastes(waste_type)');

    // ---- قالب‌ها ----
    batch.execute('''CREATE TABLE molds(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE, name TEXT NOT NULL, shape_type TEXT NOT NULL,
      dimension_a REAL, dimension_b REAL, dimension_c REAL,
      effective_capacity REAL, servings_per_mold INTEGER DEFAULT 1,
      is_active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');

    // ---- فرمول‌ها + نسخه‌بندی ----
    batch.execute('''CREATE TABLE recipes(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL, name TEXT NOT NULL, category TEXT,
      servings INTEGER NOT NULL DEFAULT 1, mold_id INTEGER,
      prep_time INTEGER, bake_time INTEGER,
      yield REAL, sale_price REAL NOT NULL DEFAULT 0, notes TEXT,
      instructions TEXT,
      is_active INTEGER NOT NULL DEFAULT 1,
      version INTEGER NOT NULL DEFAULT 1, parent_id INTEGER,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    batch.execute('''CREATE TABLE recipe_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      recipe_id INTEGER NOT NULL, material_id INTEGER NOT NULL,
      quantity REAL NOT NULL, unit_id INTEGER, waste_percent REAL NOT NULL DEFAULT 0,
      FOREIGN KEY (recipe_id) REFERENCES recipes(id) ON DELETE CASCADE)''');
    // ---- v14: دسته‌بندی فرمول‌ها (قابل مدیریت توسط کاربر) ----
    batch.execute('''CREATE TABLE recipe_categories(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL)''');
    // v48fix2: seed مقادیر اولیه دسته‌بندی فرمول (هم در نصب تازه، هم در migration)
    final rcNow = DateTime.now().toIso8601String();
    for (final e in [
      ['cake', 'کیک', 1], ['pastry', 'شیرینی', 2], ['bread', 'نان', 3],
      ['dessert', 'دسر', 4], ['cupcake', 'کیک فنجانی', 5], ['muffin', 'مافین', 6],
      ['cookie', 'شیرینی خشک', 7], ['chocolate', 'شکلاتی', 8], ['other', 'سایر', 9],
    ]) {
      batch.insert('recipe_categories', {'code': e[0], 'name': e[1], 'sort_order': e[2], 'created_at': rcNow},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    // ---- تولید ----
    // produced_qty = تعداد کیک/محصول تولیدشده (عدد) که هنگام تکمیل تولید به انبار کیک منتقل می‌شود.
    batch.execute('''CREATE TABLE productions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL, recipe_id INTEGER NOT NULL, mold_id INTEGER,
      servings INTEGER NOT NULL DEFAULT 1, produced_qty REAL NOT NULL DEFAULT 0,
      planned_date TEXT, start_time TEXT, end_time TEXT,
      status TEXT NOT NULL DEFAULT 'planned', yield_actual REAL,
      operator_id INTEGER, notes TEXT,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    batch.execute('''CREATE TABLE production_consumptions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      production_id INTEGER NOT NULL, material_id INTEGER NOT NULL,
      quantity REAL NOT NULL, unit_id INTEGER)''');

    // ---- مشتریان ----
    batch.execute('''CREATE TABLE customers(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE, name TEXT NOT NULL, type TEXT NOT NULL DEFAULT 'individual',
      phone TEXT, mobile TEXT, address TEXT, national_id TEXT, economic_code TEXT, postal_code TEXT,
      credit_limit REAL DEFAULT 0, balance REAL NOT NULL DEFAULT 0,
      notes TEXT, is_active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');

    // ---- تأمین‌کنندگان ----
    batch.execute('''CREATE TABLE suppliers(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE, name TEXT NOT NULL,
      phone TEXT, mobile TEXT, address TEXT, economic_code TEXT,
      balance REAL NOT NULL DEFAULT 0, notes TEXT, is_active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');

    // ---- سفارش‌ها ----
    batch.execute('''CREATE TABLE orders(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE, customer_id INTEGER, date TEXT NOT NULL,
      delivery_date TEXT, status TEXT NOT NULL DEFAULT 'pending',
      total REAL NOT NULL DEFAULT 0, discount REAL NOT NULL DEFAULT 0, paid REAL NOT NULL DEFAULT 0,
      notes TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    batch.execute('''CREATE TABLE order_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      order_id INTEGER NOT NULL, recipe_id INTEGER, description TEXT,
      quantity REAL NOT NULL, unit_price REAL NOT NULL, discount REAL DEFAULT 0,
      FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE)''');

    // ---- فروش/فاکتور ----
    batch.execute('''CREATE TABLE sales(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE, customer_id INTEGER, order_id INTEGER,
      date TEXT NOT NULL, total REAL NOT NULL DEFAULT 0, discount REAL NOT NULL DEFAULT 0,
      tax REAL NOT NULL DEFAULT 0, paid REAL NOT NULL DEFAULT 0, payment_method TEXT,
      invoice_type TEXT NOT NULL DEFAULT 'simple',
      notes TEXT, is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    batch.execute('''CREATE TABLE sale_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id INTEGER NOT NULL, recipe_id INTEGER, material_id INTEGER, description TEXT,
      quantity REAL NOT NULL, unit_id INTEGER, unit_price REAL NOT NULL,
      cost_price REAL NOT NULL DEFAULT 0, suggested_price REAL NOT NULL DEFAULT 0,
      tax REAL NOT NULL DEFAULT 0,
      FOREIGN KEY (sale_id) REFERENCES sales(id) ON DELETE CASCADE)''');

    // ---- سایر هزینه‌های فاکتور (نام + مبلغ، تعریف‌شده توسط کاربر) ----
    batch.execute('''CREATE TABLE sale_charges(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      sale_id INTEGER NOT NULL, title TEXT NOT NULL, amount REAL NOT NULL DEFAULT 0,
      FOREIGN KEY (sale_id) REFERENCES sales(id) ON DELETE CASCADE)''');

    // ---- خرید ----
    batch.execute('''CREATE TABLE purchases(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE, supplier_id INTEGER, date TEXT NOT NULL,
      total REAL NOT NULL DEFAULT 0, discount REAL NOT NULL DEFAULT 0,
      tax REAL NOT NULL DEFAULT 0, paid REAL NOT NULL DEFAULT 0, payment_method TEXT,
      invoice_no TEXT, notes TEXT, account_id INTEGER,  -- v58fix: حساب برداشت
      is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    batch.execute('''CREATE TABLE purchase_items(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      purchase_id INTEGER NOT NULL, material_id INTEGER,
      quantity REAL NOT NULL, unit_id INTEGER, unit_price REAL NOT NULL, expiry_date TEXT,
      FOREIGN KEY (purchase_id) REFERENCES purchases(id) ON DELETE CASCADE)''');

    // ---- اعلانات ----
    batch.execute('''CREATE TABLE notifications(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL, body TEXT, type TEXT NOT NULL DEFAULT 'info',
      ref_type TEXT, ref_id INTEGER,
      is_read INTEGER NOT NULL DEFAULT 0, priority INTEGER NOT NULL DEFAULT 0,
      date TEXT NOT NULL, created_at TEXT NOT NULL)''');

    // ---- تقویم/رویداد ----
    batch.execute('''CREATE TABLE calendar_events(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL, description TEXT,
      date TEXT NOT NULL, end_date TEXT, time TEXT,
      type TEXT NOT NULL DEFAULT 'reminder',
      status TEXT NOT NULL DEFAULT 'pending',
      ref_type TEXT, ref_id INTEGER,
      color TEXT, created_at TEXT NOT NULL)''');
    // v15: جدول مناسبت‌های تقویم (شمسی ثابت + قمری قابل تنظیم)
    batch.execute('''CREATE TABLE calendar_holidays(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      date TEXT NOT NULL,
      cal_type TEXT NOT NULL DEFAULT 'shamsi',
      is_official INTEGER NOT NULL DEFAULT 1,
      note TEXT,
      created_at TEXT NOT NULL)''');
    batch.execute('CREATE INDEX idx_holidays_date ON calendar_holidays(date)');
    // درج مناسبت‌های شمسی ثابت پیش‌فرض
    for (final e in [
      ['1/1', 'نوروز', 'shamsi', 'جشن نوروز'],
      ['1/2', 'نوروز', 'shamsi', 'جشن نوروز'],
      ['1/3', 'نوروز', 'shamsi', 'جشن نوروز'],
      ['1/4', 'نوروز', 'shamsi', 'جشن نوروز'],
      ['1/12', 'روز جمهوری اسلامی', 'shamsi', ''],
      ['1/13', 'سیزده‌بدر', 'shamsi', ''],
      ['3/14', 'رحلت امام خمینی', 'shamsi', ''],
      ['3/15', 'قیام ۱۵ خرداد', 'shamsi', ''],
      ['11/22', 'پیروزی انقلاب اسلامی', 'shamsi', ''],
      ['12/29', 'روز ملی شدن صنعت نفت', 'shamsi', ''],
    ]) {
      batch.insert('calendar_holidays', {
        'date': e[0], 'title': e[1], 'cal_type': e[2], 'is_official': 1, 'note': e[3],
        'created_at': DateTime.now().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    // v48fix2: درج مناسبت‌های قمری ثابت پیش‌فرض (مثل شمسی)
    // تاریخ‌ها به فرمت month/day قمری
    for (final e in [
      ['9/1', 'تاسوعا', 'lunar', 'تاسوعای حسینی'],
      ['10/1', 'عاشورا', 'lunar', 'عاشورای حسینی'],
      ['20/2', 'اربعین حسینی', 'lunar', 'چهلم شهادت امام حسین'],
      ['28/2', 'رحلت پیامبر و شهادت امام حسن', 'lunar', ''],
      ['8/3', 'شهادت امام رضا', 'lunar', ''],
      ['17/3', 'میلاد پیامبر و امام صادق', 'lunar', ''],
      ['27/4', 'مبعث پیامبر', 'lunar', ''],
      ['3/6', 'شهادت حضرت فاطمه', 'lunar', ''],
      ['25/7', 'شهادت امام موسی کاظم', 'lunar', ''],
      ['15/9', 'میلاد امام علی و روز پدر', 'lunar', ''],
      ['21/9', 'شهادت امام علی', 'lunar', ''],
      ['1/10', 'عید فطر', 'lunar', 'جشن پایان ماه رمضان'],
      ['2/10', 'تعطیلی عید فطر', 'lunar', ''],
      ['3/10', 'تعطیلی عید فطر', 'lunar', ''],
      ['25/10', 'شهادت امام رضا', 'lunar', ''],
      ['18/12', 'عید غدیر خم', 'lunar', ''],
      ['20/12', 'تعطیلی عید غدیر', 'lunar', ''],
      ['28/12', 'میلاد امام زمان و شب یلدا', 'lunar', ''],
    ]) {
      batch.insert('calendar_holidays', {
        'date': e[0], 'title': e[1], 'cal_type': e[2], 'is_official': 1, 'note': e[3],
        'created_at': DateTime.now().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    // v16: جدول چک‌های دریافتی/پرداختی
    batch.execute('''CREATE TABLE cheques(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL,
      type TEXT NOT NULL DEFAULT 'receipt',
      party_type TEXT NOT NULL DEFAULT 'customer',
      party_id INTEGER,
      party_name TEXT,
      amount REAL NOT NULL DEFAULT 0,
      cheque_no TEXT, bank TEXT, branch TEXT,
      issue_date TEXT, due_date TEXT,
      status TEXT NOT NULL DEFAULT 'pending',
      sale_id INTEGER, purchase_id INTEGER,
      notes TEXT, image_path TEXT, is_archived INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL)''');
    batch.execute('CREATE INDEX idx_cheques_status ON cheques(status)');
    batch.execute('CREATE INDEX idx_cheques_due ON cheques(due_date)');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_cheques_archived ON cheques(is_archived)');

    // ---- v48fix5: حساب‌ها/صندوق (cash accounts) و تراکنش‌های آن‌ها ----
    // برای اتصال چک‌های وصول‌شده، پرداخت‌ها، و جابجایی بین حساب‌ها.
    batch.execute('''CREATE TABLE accounts(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL,
      name TEXT NOT NULL,
      type TEXT NOT NULL DEFAULT 'cash',  -- cash/bank/card
      balance REAL NOT NULL DEFAULT 0,
      is_active INTEGER NOT NULL DEFAULT 1,
      notes TEXT,
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL)''');
    batch.execute('''CREATE TABLE account_transactions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      account_id INTEGER NOT NULL,
      type TEXT NOT NULL DEFAULT 'in',  -- in/out/transfer
      amount REAL NOT NULL DEFAULT 0,
      date TEXT NOT NULL,
      ref_type TEXT,  -- cheque/sale/purchase/transfer/manual
      ref_id INTEGER,
      counterparty_type TEXT,  -- customer/supplier/account
      counterparty_id INTEGER,
      counterparty_name TEXT,
      notes TEXT,
      created_at TEXT NOT NULL,
      FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE)''');
    batch.execute('CREATE INDEX idx_acc_txn_account ON account_transactions(account_id)');
    batch.execute('CREATE INDEX idx_acc_txn_ref ON account_transactions(ref_type, ref_id)');

    // ---- اطلاعات فروشگاه (لوگو، امضا، مهر) ----
    batch.execute('''CREATE TABLE store_info(
      id INTEGER PRIMARY KEY,
      name TEXT NOT NULL, owner TEXT, economic_code TEXT, national_id TEXT, postal_code TEXT,
      phone TEXT, mobile TEXT, address TEXT,
      logo_path TEXT, signature_path TEXT, stamp_path TEXT,
      tax_rate REAL NOT NULL DEFAULT 0.09,
      is_active INTEGER NOT NULL DEFAULT 1,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');

    // ---- هزینه‌های جاری (دسته‌بندی‌شده) ----
    batch.execute('''CREATE TABLE expenses(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE,
      category TEXT NOT NULL DEFAULT 'other',
      title TEXT NOT NULL,
      amount REAL NOT NULL DEFAULT 0,
      date TEXT NOT NULL,
      notes TEXT,
      account_id INTEGER,
      created_at TEXT NOT NULL)''');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses(date)');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_expenses_category ON expenses(category)');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_expenses_account ON expenses(account_id)');

    // ---- آیکون‌های دسترسی سریع داشبورد (انتخاب کاربر) ----
    batch.execute('''CREATE TABLE dashboard_shortcuts(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      module_id TEXT NOT NULL,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL)''');

    // ---- v73: دفتر کل (General Ledger) — اصول حسابداری دوبل-اِنتری ----
    // هر عملیات مالی = یک سند (journal_entry) با چند خط (journal_line) که
    // مجموع debit = مجموع credit. این جدول به‌عنوان audit trail و ترازنامه
    // استفاده می‌شود. اعداد موجودی (accounts.balance, customers.balance, etc.)
    // همچنان در جداول اصلی نگه‌داری می‌شوند (سریع برای خواندن)، ولی هر تغییر باید
    // از طریق LedgerService.post() عبور کند تا journal هم ضبط شود.
    batch.execute('''CREATE TABLE journal_entries(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL,
      date TEXT NOT NULL,
      ref_type TEXT,           -- sale/purchase/cheque/expense/transfer/settlement/waste/production/manual
      ref_id INTEGER,
      description TEXT,
      posted INTEGER NOT NULL DEFAULT 1,
      reverse_of INTEGER,       -- v75-dev: ارجاع به سند معکوس (NULL برای سند اصلی)
      created_at TEXT NOT NULL)''');
    batch.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_journal_entries_code ON journal_entries(code)');
    batch.execute('CREATE INDEX idx_journal_entries_ref ON journal_entries(ref_type, ref_id)');
    batch.execute('CREATE INDEX idx_journal_entries_date ON journal_entries(date)');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_journal_entries_reverse ON journal_entries(reverse_of)');
    batch.execute('''CREATE TABLE journal_lines(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      journal_id INTEGER NOT NULL,
      account_code TEXT NOT NULL,   -- کد حساب از chart of accounts (مثل 1000, 4000)
      account_name TEXT,             -- نام حساب (denormalized برای گزارش)
      debit REAL NOT NULL DEFAULT 0,
      credit REAL NOT NULL DEFAULT 0,
      party_type TEXT,               -- customer/supplier/account (برای تفکیک)
      party_id INTEGER,
      created_at TEXT NOT NULL,
      FOREIGN KEY (journal_id) REFERENCES journal_entries(id) ON DELETE CASCADE)''');
    batch.execute('CREATE INDEX idx_journal_lines_journal ON journal_lines(journal_id)');
    batch.execute('CREATE INDEX idx_journal_lines_account ON journal_lines(account_code)');

    // ---- تنظیمات (key-value) ----
    batch.execute('''CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)''');

    // ---- بار اولیه واحدهای پایه ----
    batch.insert('units', {'code': 'kg', 'name': 'کیلوگرم', 'symbol': 'kg', 'type': 'weight', 'is_base': 1, 'factor': 1, 'is_active': 1, 'created_at': now, 'updated_at': now});
    batch.insert('units', {'code': 'g', 'name': 'گرم', 'symbol': 'g', 'type': 'weight', 'is_base': 0, 'factor': 0.001, 'base_id': 1, 'is_active': 1, 'created_at': now, 'updated_at': now});
    batch.insert('units', {'code': 'liter', 'name': 'لیتر', 'symbol': 'L', 'type': 'volume', 'is_base': 1, 'factor': 1, 'is_active': 1, 'created_at': now, 'updated_at': now});
    batch.insert('units', {'code': 'ml', 'name': 'میلی‌لیتر', 'symbol': 'ml', 'type': 'volume', 'is_base': 0, 'factor': 0.001, 'base_id': 3, 'is_active': 1, 'created_at': now, 'updated_at': now});
    batch.insert('units', {'code': 'piece', 'name': 'عدد', 'symbol': 'عدد', 'type': 'count', 'is_base': 1, 'factor': 1, 'is_active': 1, 'created_at': now, 'updated_at': now});

    // ---- تنظیمات پیش‌فرض ----
    batch.insert('settings', {'key': 'bakery_name', 'value': 'قنادی نمونه'});
    batch.insert('settings', {'key': 'tax_rate', 'value': '0.09'});
    batch.insert('settings', {'key': 'currency', 'value': 'تومان'});
    batch.insert('settings', {'key': 'currency_symbol', 'value': 'ت'});
    batch.insert('settings', {'key': 'color_palette', 'value': 'caramel'});
    batch.insert('settings', {'key': 'dark_mode', 'value': '0'});
    batch.insert('settings', {'key': 'vat_enabled', 'value': '0'});
    batch.insert('settings', {'key': 'negative_sales', 'value': '0'});
    batch.insert('settings', {'key': 'backup_on_exit', 'value': '0'});
    batch.insert('settings', {'key': 'invoice_orientation', 'value': 'portrait'});
    batch.insert('settings', {'key': 'invoice_size', 'value': 'A4'});
    batch.insert('settings', {'key': 'default_invoice_type', 'value': 'simple'});
    batch.insert('settings', {'key': 'show_logo', 'value': '1'});
    batch.insert('settings', {'key': 'show_signature', 'value': '1'});
    batch.insert('settings', {'key': 'show_stamp', 'value': '1'});
    batch.insert('settings', {'key': 'show_seller', 'value': '1'});
    batch.insert('settings', {'key': 'invoice_footer_text', 'value': 'کالاها با مسئولیت خریدار تحویل گردید. مرجوعی فقط تا ۲۴ ساعت پس از تحویل.'});
    // ---- تنظیمات طراحی فاکتور (v13: ویرایشگر گرافیکی) ----
    batch.insert('settings', {'key': 'invoice_primary_color', 'value': ''});
    batch.insert('settings', {'key': 'invoice_accent_color', 'value': ''});
    batch.insert('settings', {'key': 'invoice_logo_size', 'value': '60'});
    batch.insert('settings', {'key': 'invoice_font_family', 'value': 'Vazirmatn'});
    batch.insert('settings', {'key': 'invoice_font_size_body', 'value': '10'});
    batch.insert('settings', {'key': 'invoice_font_size_title', 'value': '16'});
    batch.insert('settings', {'key': 'invoice_section_order', 'value': ''});
    batch.insert('settings', {'key': 'invoice_show_header', 'value': '1'});
    batch.insert('settings', {'key': 'invoice_show_logo', 'value': '1'});
    batch.insert('settings', {'key': 'invoice_show_items_table', 'value': '1'});
    batch.insert('settings', {'key': 'invoice_show_summary', 'value': '1'});
    batch.insert('settings', {'key': 'invoice_show_signature', 'value': '1'});
    batch.insert('settings', {'key': 'invoice_show_footer', 'value': '1'});

    // ---- فروشگاه پیش‌فرض ----
    batch.insert('store_info', {'id': 1, 'name': 'قنادی نمونه', 'tax_rate': 0.09, 'is_active': 1, 'created_at': now, 'updated_at': now});

    // ---- واحدها و قالب‌های پیش‌فرض (همیشه موجود، حتی بعد از پاک‌کردن داده) ----
    for (final u in defaultUnits()) {
      batch.insert('units', {...u, 'created_at': now, 'updated_at': now}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final m in defaultMolds()) {
      batch.insert('molds', {...m, 'created_at': now, 'updated_at': now}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    // v48fix5: صندوق پیش‌فرض برای نصب‌های تازه
    batch.insert('accounts', {'code': 'CASH-1', 'name': 'صندوق اصلی', 'type': 'cash', 'balance': 0, 'is_active': 1, 'notes': 'صندوق پیش‌فرض برنامه', 'created_at': now, 'updated_at': now}, conflictAlgorithm: ConflictAlgorithm.ignore);

    // ---- v75-dev: پایه حسابداری دوبل (جدول‌های جدید برای نصب‌های تازه) ----
    // جدول chart_of_accounts با سلسله‌مراتب
    batch.execute('''CREATE TABLE chart_of_accounts(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      code TEXT NOT NULL UNIQUE,
      name TEXT NOT NULL,
      type TEXT NOT NULL DEFAULT 'asset',
      parent_id INTEGER,
      is_active INTEGER NOT NULL DEFAULT 1,
      is_postable INTEGER NOT NULL DEFAULT 1,
      notes TEXT,
      created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
    batch.execute('CREATE INDEX idx_coa_code ON chart_of_accounts(code)');
    batch.execute('CREATE INDEX idx_coa_parent ON chart_of_accounts(parent_id)');
    // seed حساب‌های استاندارد (طبق قرارداد ledger_service.dart)
    final coaDefaults = [
      ['1010', 'صندوق', 'asset', null],
      ['1020', 'بانک', 'asset', null],
      ['1030', 'کارتی', 'asset', null],
      ['1100', 'اسناد دریافتنی (چک‌های دریافتی)', 'asset', null],
      ['1200', 'حساب‌های دریافتنی (مشتریان)', 'asset', null],
      ['1300', 'موجودی مواد و کالا', 'asset', null],
      ['1310', 'موجودی مواد اولیه', 'asset', 1300],
      ['1320', 'موجودی محصولات تولیدی', 'asset', 1300],
      ['1330', 'موجودی کالای خریداری', 'asset', 1300],
      ['1500', 'دارایی‌های ثابت', 'asset', null],
      ['2010', 'اسناد پرداختنی (چک‌های پرداختی)', 'liability', null],
      ['2100', 'حساب‌های پرداختنی (تأمین‌کنندگان)', 'liability', null],
      ['2200', 'هزینه‌های پرداختنی', 'liability', null],
      ['3000', 'سرمایه اولیه', 'equity', null],
      ['3100', 'سود انباشته', 'equity', null],
      ['3200', 'سود/زیان دوره جاری', 'equity', null],
      ['4000', 'فروش', 'revenue', null],
      ['4100', 'برگشت از فروش', 'revenue', null],
      ['4200', 'تخفیف فروش', 'revenue', null],
      ['4300', 'سایر درآمدها', 'revenue', null],
      ['5000', 'بهای تمام‌شده کالای فروش‌رفته', 'expense', null],
      ['5100', 'بهای تمام‌شده تولید', 'expense', null],
      ['6000', 'هزینه ضایعات غیرعادی', 'expense', null],
      ['6100', 'هزینه‌های جاری', 'expense', null],
      ['6110', 'دستمزد', 'expense', 6100],
      ['6120', 'اجاره', 'expense', 6100],
      ['6130', 'آب/برق/گاز', 'expense', 6100],
      ['6140', 'سایر هزینه‌ها', 'expense', 6100],
      ['6200', 'هزینه‌های مالی', 'expense', null],
    ];
    for (final d in coaDefaults) {
      batch.insert('chart_of_accounts', {
        'code': d[0], 'name': d[1], 'type': d[2],
        'parent_id': d[3],
        'is_active': 1, 'is_postable': 1,
        'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    // UNIQUE روی journal_entries.code + ستون reverse_of
    batch.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_journal_entries_code ON journal_entries(code)');
    // تاریخچه تغییرات وضعیت چک
    batch.execute('''CREATE TABLE IF NOT EXISTS cheque_status_history(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      cheque_id INTEGER NOT NULL,
      old_status TEXT,
      new_status TEXT NOT NULL,
      changed_at TEXT NOT NULL,
      notes TEXT,
      FOREIGN KEY (cheque_id) REFERENCES cheques(id) ON DELETE CASCADE)''');
    batch.execute('CREATE INDEX IF NOT EXISTS idx_chqhist_cheque ON cheque_status_history(cheque_id)');

    await batch.commit(noResult: true);
  }

  // واحدهای پیش‌فرض قنادی (code یکتا است → INSERT OR IGNORE جلوی تکرار را می‌گیرد)
  static List<Map<String, dynamic>> defaultUnits() => [
    {'code': 'g', 'name': 'گرم', 'symbol': 'g', 'type': 'mass', 'is_base': 1, 'factor': 1.0, 'is_active': 1},
    {'code': 'kg', 'name': 'کیلوگرم', 'symbol': 'kg', 'type': 'mass', 'is_base': 0, 'factor': 1000.0, 'is_active': 1},
    {'code': 'mg', 'name': 'میلی‌گرم', 'symbol': 'mg', 'type': 'mass', 'is_base': 0, 'factor': 0.001, 'is_active': 1},
    {'code': 'l', 'name': 'لیتر', 'symbol': 'L', 'type': 'volume', 'is_base': 1, 'factor': 1.0, 'is_active': 1},
    {'code': 'ml', 'name': 'میلی‌لیتر', 'symbol': 'ml', 'type': 'volume', 'is_base': 0, 'factor': 0.001, 'is_active': 1},
    {'code': 'pcs', 'name': 'عدد', 'symbol': 'عدد', 'type': 'count', 'is_base': 1, 'factor': 1.0, 'is_active': 1},
    {'code': 'dozen', 'name': 'جین', 'symbol': 'دز', 'type': 'count', 'is_base': 0, 'factor': 12.0, 'is_active': 1},
    {'code': 'pack', 'name': 'بسته', 'symbol': 'بسته', 'type': 'count', 'is_base': 0, 'factor': 1.0, 'is_active': 1},
    {'code': 'tray', 'name': 'شانه', 'symbol': 'شانه', 'type': 'count', 'is_base': 0, 'factor': 1.0, 'is_active': 1},
    {'code': 'box', 'name': 'جعبه', 'symbol': 'جعبه', 'type': 'count', 'is_base': 0, 'factor': 1.0, 'is_active': 1},
    {'code': 'cm', 'name': 'سانتی‌متر', 'symbol': 'cm', 'type': 'length', 'is_base': 1, 'factor': 1.0, 'is_active': 1},
    {'code': 'm', 'name': 'متر', 'symbol': 'm', 'type': 'length', 'is_base': 0, 'factor': 100.0, 'is_active': 1},
  ];

  // قالب‌های پیش‌فرض قنادی
  static List<Map<String, dynamic>> defaultMolds() => [
    {'code': 'round20', 'name': 'قالب گرد ۲۰', 'shape_type': 'round', 'dimension_a': 20.0, 'dimension_b': null, 'dimension_c': null, 'effective_capacity': 0.8, 'servings_per_mold': 6, 'is_active': 1},
    {'code': 'round25', 'name': 'قالب گرد ۲۵', 'shape_type': 'round', 'dimension_a': 25.0, 'dimension_b': null, 'dimension_c': null, 'effective_capacity': 1.5, 'servings_per_mold': 10, 'is_active': 1},
    {'code': 'round30', 'name': 'قالب گرد ۳۰', 'shape_type': 'round', 'dimension_a': 30.0, 'dimension_b': null, 'dimension_c': null, 'effective_capacity': 2.2, 'servings_per_mold': 14, 'is_active': 1},
    {'code': 'square20', 'name': 'قالب مربع ۲۰', 'shape_type': 'square', 'dimension_a': 20.0, 'dimension_b': null, 'dimension_c': null, 'effective_capacity': 1.2, 'servings_per_mold': 8, 'is_active': 1},
    {'code': 'rect30x20', 'name': 'قالب مستطیل ۳۰×۲۰', 'shape_type': 'rectangle', 'dimension_a': 30.0, 'dimension_b': 20.0, 'dimension_c': null, 'effective_capacity': 1.8, 'servings_per_mold': 12, 'is_active': 1},
    {'code': 'heart22', 'name': 'قالب قلبی ۲۲', 'shape_type': 'heart', 'dimension_a': 22.0, 'dimension_b': null, 'dimension_c': null, 'effective_capacity': 1.0, 'servings_per_mold': 8, 'is_active': 1},
    {'code': 'muffin12', 'name': 'قالب مافین ۱۲تایی', 'shape_type': 'custom', 'dimension_a': null, 'dimension_b': null, 'dimension_c': null, 'effective_capacity': 0.6, 'servings_per_mold': 12, 'is_active': 1},
    {'code': 'cupcake', 'name': 'قالب کاپ‌کیک', 'shape_type': 'custom', 'dimension_a': 5.0, 'dimension_b': null, 'dimension_c': null, 'effective_capacity': 0.08, 'servings_per_mold': 1, 'is_active': 1},
  ];

  // کدهای واحد/قالب محافظت‌شده (غیرقابل حذف)
  static final Set<String> protectedUnitCodes = defaultUnits().map((u) => u['code'] as String).toSet();
  static final Set<String> protectedMoldCodes = defaultMolds().map((m) => m['code'] as String).toSet();

  // اطمینان از وجود واحدها و قالب‌های پیش‌فرض (فراخوانی از Store.init — پشتیبانِ پاک‌کردن داده)
  static Future<void> ensureDefaults() async {
    final db = await get();
    final now = DateTime.now().toIso8601String();
    for (final u in defaultUnits()) {
      await db.insert('units', {...u, 'created_at': now, 'updated_at': now}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final m in defaultMolds()) {
      await db.insert('molds', {...m, 'created_at': now, 'updated_at': now}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  static Future<void> _onUpgrade(Database db, int oldV, int newV) async {
    // ---- نسخه ۱۳: هزینه‌های جاری دسته‌بندی‌شده + آیکون‌های دسترسی سریع داشبورد + تنظیمات طراحی فاکتور ----
    if (oldV < 13) {
      // جدول هزینه‌های جاری (دسته‌بندی‌شده: اجاره/حقوق/آب‌برق/گاز/تلفن/تبلیغات/نگهداری/سایر)
      await db.execute('''CREATE TABLE IF NOT EXISTS expenses(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        category TEXT NOT NULL DEFAULT 'other',
        title TEXT NOT NULL,
        amount REAL NOT NULL DEFAULT 0,
        date TEXT NOT NULL,
        notes TEXT,
        created_at TEXT NOT NULL)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses(date)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_expenses_category ON expenses(category)');
      // آیکون‌های دسترسی سریع کاربر در داشبورد (انتخاب از ماژول‌ها، نامحدود، چیدمان grid)
      await db.execute('''CREATE TABLE IF NOT EXISTS dashboard_shortcuts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        module_id TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL)''');
      // تنظیمات طراحی فاکتور (ویرایشگر گرافیکی)
      for (final e in [
        ['invoice_primary_color', ''],          // رنگ اصلی فاکتور (خالی = رنگ پیش‌فرض پالت)
        ['invoice_accent_color', ''],            // رنگ تأکیدی فاکتور
        ['invoice_logo_size', '60'],             // اندازه لوگو (px)
        ['invoice_font_family', 'Vazirmatn'],    // خانواده فونت فاکتور
        ['invoice_font_size_body', '10'],        // اندازه فونت بدنه
        ['invoice_font_size_title', '16'],       // اندازه فونت عنوان
        ['invoice_section_order', ''],           // ترتیب بخش‌ها (CSV خالی = پیش‌فرض)
        ['invoice_show_header', '1'],
        ['invoice_show_logo', '1'],
        ['invoice_show_seller', '1'],
        ['invoice_show_customer', '1'],
        ['invoice_show_items_table', '1'],
        ['invoice_show_summary', '1'],
        ['invoice_show_signature', '1'],
        ['invoice_show_footer', '1'],
      ]) {
        await db.insert('settings', {'key': e[0], 'value': e[1]}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    // ---- نسخه ۱۴: جدول دسته‌بندی فرمول‌ها (قابل افزودن/حذف/ویرایش توسط کاربر) ----
    // کاربر می‌خواست دسته‌بندی فرمول‌ها را خودش مدیریت کند (افزودن/حذف/ویرایش).
    if (oldV < 14) {
      await db.execute('''CREATE TABLE IF NOT EXISTS recipe_categories(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL)''');
      // درج دسته‌بندی‌های پیش‌فرض اگر جدول خالی است
      final now = DateTime.now().toIso8601String();
      for (final e in [
        ['cake', 'کیک', 1], ['pastry', 'شیرینی', 2], ['bread', 'نان', 3],
        ['dessert', 'دسر', 4], ['other', 'سایر', 5],
      ]) {
        await db.insert('recipe_categories', {'code': e[0], 'name': e[1], 'sort_order': e[2], 'created_at': now},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    // ---- نسخه ۱۵: جدول مناسبت‌های تقویم (شمسی ثابت + قمری قابل تنظیم) ----
    // کاربر می‌خواست مناسبت‌ها در تقویم نمایش داده شوند و مناسبت‌های قمری قابل تنظیم باشند.
    if (oldV < 15) {
      await db.execute('''CREATE TABLE IF NOT EXISTS calendar_holidays(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        date TEXT NOT NULL,
        cal_type TEXT NOT NULL DEFAULT 'shamsi',
        is_official INTEGER NOT NULL DEFAULT 1,
        note TEXT,
        created_at TEXT NOT NULL)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_holidays_date ON calendar_holidays(date)');
      // درج مناسبت‌های شمسی ثابت پیش‌فرض
      final now15 = DateTime.now().toIso8601String();
      for (final e in [
        ['1/1', 'نوروز', 'shamsi', 'جشن نوروز'],
        ['1/2', 'نوروز', 'shamsi', 'جشن نوروز'],
        ['1/3', 'نوروز', 'shamsi', 'جشن نوروز'],
        ['1/4', 'نوروز', 'shamsi', 'جشن نوروز'],
        ['1/12', 'روز جمهوری اسلامی', 'shamsi', ''],
        ['1/13', 'سیزده‌بدر', 'shamsi', ''],
        ['3/14', 'رحلت امام خمینی', 'shamsi', ''],
        ['3/15', 'قیام ۱۵ خرداد', 'shamsi', ''],
        ['11/22', 'پیروزی انقلاب اسلامی', 'shamsi', ''],
        ['12/29', 'روز ملی شدن صنعت نفت', 'shamsi', ''],
      ]) {
        await db.insert('calendar_holidays', {
          'date': e[0], 'title': e[1], 'cal_type': e[2], 'is_official': 1, 'note': e[3], 'created_at': now15,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    // ---- نسخه ۱۶: جدول چک‌های دریافتی/پرداختی ----
    // کاربر درخواست کرد چک‌های دریافتی قابل مدیریت باشند (وضعیت، سررسید، وصول/برگشت).
    if (oldV < 16) {
      await db.execute('''CREATE TABLE IF NOT EXISTS cheques(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'receipt',
        party_type TEXT NOT NULL DEFAULT 'customer',
        party_id INTEGER,
        party_name TEXT,
        amount REAL NOT NULL DEFAULT 0,
        cheque_no TEXT, bank TEXT, branch TEXT,
        issue_date TEXT, due_date TEXT,
        status TEXT NOT NULL DEFAULT 'pending',
        sale_id INTEGER, purchase_id INTEGER,
        notes TEXT, image_path TEXT,
        created_at TEXT NOT NULL)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_cheques_status ON cheques(status)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_cheques_due ON cheques(due_date)');
    }
    // ---- نسخه ۱۷: افزودن ستون instructions (دستور پخت) به جدول recipes ----
    if (oldV < 17) {
      await db.execute('ALTER TABLE recipes ADD COLUMN instructions TEXT');
    }
    // ---- نسخه ۱۸: جدول‌های حساب‌ها/صندوق و تراکنش‌های آن‌ها ----
    if (oldV < 18) {
      await db.execute('''CREATE TABLE accounts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL, name TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'cash',
        balance REAL NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        notes TEXT,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
      await db.execute('''CREATE TABLE account_transactions(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        account_id INTEGER NOT NULL,
        type TEXT NOT NULL DEFAULT 'in',
        amount REAL NOT NULL DEFAULT 0,
        date TEXT NOT NULL,
        ref_type TEXT, ref_id INTEGER,
        counterparty_type TEXT, counterparty_id INTEGER, counterparty_name TEXT,
        notes TEXT, created_at TEXT NOT NULL,
        FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE)''');
      await db.execute('CREATE INDEX idx_acc_txn_account ON account_transactions(account_id)');
      await db.execute('CREATE INDEX idx_acc_txn_ref ON account_transactions(ref_type, ref_id)');
      // ایجاد صندوق پیش‌فرض
      final now = DateTime.now().toIso8601String();
      await db.insert('accounts', {'code': 'CASH-1', 'name': 'صندوق اصلی', 'type': 'cash', 'balance': 0, 'is_active': 1, 'notes': 'صندوق پیش‌فرض برنامه', 'created_at': now, 'updated_at': now});
    }
    // ---- نسخه ۱۹: هزینه جاری → کسر از حساب انتخابی + ستون account_id ----
    if (oldV < 19) {
      await _addColumn(db, 'expenses', 'account_id', 'INTEGER');
      // v48fix2: افزودن دسته‌بندی‌های فرمول جدید (کیک فنجانی/مافین/شیرینی خشک/شکلاتی)
      // با ignore تکراری‌ها را رد می‌کند
      final rcNow = DateTime.now().toIso8601String();
      for (final e in [
        ['cake', 'کیک', 1], ['pastry', 'شیرینی', 2], ['bread', 'نان', 3],
        ['dessert', 'دسر', 4], ['cupcake', 'کیک فنجانی', 5], ['muffin', 'مافین', 6],
        ['cookie', 'شیرینی خشک', 7], ['chocolate', 'شکلاتی', 8], ['other', 'سایر', 9],
      ]) {
        await db.insert('recipe_categories', {'code': e[0], 'name': e[1], 'sort_order': e[2], 'created_at': rcNow},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      // v48fix2: افزودن مناسبت‌های قمری ثابت پیش‌فرض (برای کاربران قبلی)
      final lhNow = DateTime.now().toIso8601String();
      for (final e in [
        ['9/1', 'تاسوعا', 'lunar', 'تاسوعای حسینی'],
        ['10/1', 'عاشورا', 'lunar', 'عاشورای حسینی'],
        ['20/2', 'اربعین حسینی', 'lunar', 'چهلم شهادت امام حسین'],
        ['28/2', 'رحلت پیامبر و شهادت امام حسن', 'lunar', ''],
        ['8/3', 'شهادت امام رضا', 'lunar', ''],
        ['17/3', 'میلاد پیامبر و امام صادق', 'lunar', ''],
        ['27/4', 'مبعث پیامبر', 'lunar', ''],
        ['3/6', 'شهادت حضرت فاطمه', 'lunar', ''],
        ['25/7', 'شهادت امام موسی کاظم', 'lunar', ''],
        ['15/9', 'میلاد امام علی و روز پدر', 'lunar', ''],
        ['21/9', 'شهادت امام علی', 'lunar', ''],
        ['1/10', 'عید فطر', 'lunar', 'جشن پایان ماه رمضان'],
        ['2/10', 'تعطیلی عید فطر', 'lunar', ''],
        ['3/10', 'تعطیلی عید فطر', 'lunar', ''],
        ['25/10', 'شهادت امام رضا', 'lunar', ''],
        ['18/12', 'عید غدیر خم', 'lunar', ''],
        ['20/12', 'تعطیلی عید غدیر', 'lunar', ''],
        ['28/12', 'میلاد امام زمان و شب یلدا', 'lunar', ''],
      ]) {
        await db.insert('calendar_holidays', {
          'date': e[0], 'title': e[1], 'cal_type': e[2], 'is_official': 1, 'note': e[3], 'created_at': lhNow,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    // ---- نسخه ۲۰: v58fix — افزودن ستون account_id به جدول purchases ----
    // کاربر می‌خواست در رسید خرید، حسابی که از آن برداشت می‌شود مشخص باشد.
    // این ستون اختیاری است (NULL) تا خریدهای قدیمی بدون حساب هم کار کنند.
    if (oldV < 20) {
      await _addColumn(db, 'purchases', 'account_id', 'INTEGER');
    }
    // ---- نسخه ۲۱: v59b — شکست تولیدات قدیمی produced_qty>1 به N رکورد produced_qty=1 ----
    // درخواست کاربر: «برای هر تولید کیک یک کارت داشته باشیم» — یعنی هر کیک یک کارت جدا.
    // تولیدات قدیمی (که produced_qty=N داشتند) به N رکورد produced_qty=1 شکسته می‌شوند.
    // برای هر رکورد قدیمی:
    //   1) N رکورد جدید production با produced_qty=1 (همان code/recipe/servings/status)
    //   2) production_consumptions: رکورد اصلی نگه داشته می‌شود برای اولین، بقیه کپی می‌شوند
    //   3) stock_batches لایه production: به‌جای یک لایه با quantity_remaining=R، N لایه با
    //      quantity_remaining=R/N (به‌طور متناسب) — این یعنی هر کیک می‌تواند جدا فروخته/برگشت بخورد
    //   4) stock_consumptions و sale_items/sale_return_items به لایه‌های جدید وصل می‌شوند (به اولین)
    // NOTE: این migration فقط برای تولیدات done با produced_qty>1 اجرا می‌شود. تولیدات دیگر
    // (planned/in_progress/returned/wasted) نیز شکسته می‌شوند ولی برای سادگی فقط done.
    if (oldV < 21) {
      // پیدا کردن تولیدات با produced_qty > 1
      final oldProductions = await db.rawQuery(
        "SELECT id, code, recipe_id, mold_id, servings, produced_qty, planned_date, status, yield_actual, notes, created_at, updated_at FROM productions WHERE produced_qty > 1 ORDER BY id ASC");
      for (final p in oldProductions) {
        final pid = p['id'] as int;
        final n = (p['produced_qty'] as num).toDouble().round();
        if (n < 2) continue;
        // اطلاعات لایه production این تولید
        final batches = await db.query('stock_batches',
          where: "ref_type = 'production' AND ref_id = ?", whereArgs: [pid]);
        // به‌روزرسانی رکورد اصلی به produced_qty=1 (اولین کیک)
        await db.rawUpdate("UPDATE productions SET produced_qty = 1 WHERE id = ?", [pid]);
        // ساخت N-1 رکورد جدید (برای کیک‌های 2..N)
        final List<int> newPids = [];
        for (int i = 1; i < n; i++) {
          final newPid = await db.insert('productions', {
            'code': p['code'], 'recipe_id': p['recipe_id'], 'mold_id': p['mold_id'],
            'servings': p['servings'], 'produced_qty': 1,
            'planned_date': p['planned_date'],
            'status': p['status'], 'yield_actual': p['yield_actual'],
            'notes': p['notes'], 'created_at': p['created_at'], 'updated_at': p['updated_at'],
          });
          newPids.add(newPid);
        }
        // کپی production_consumptions به رکوردهای جدید (همان مقدار، نه تقسیم‌شده — چون
        // consumeForProduction هر کیک را جدا محاسبه می‌کند، ولی تولیدات قدیمی کل مواد را
        // در یک رکورد داشتند. برای دقت، مقدار هر کیک = کل/N می‌گذاریم.)
        for (final newPid in newPids) {
          final cons = await db.query('production_consumptions',
            where: 'production_id = ?', whereArgs: [pid]);
          for (final c in cons) {
            await db.insert('production_consumptions', {
              'production_id': newPid,
              'material_id': c['material_id'],
              'quantity': (c['quantity'] as num).toDouble() / n,
              'unit_id': c['unit_id'],
            });
          }
        }
        // تقسیم لایه‌های stock_batches: اگر یک لایه با quantity=R داریم، آن را R/N برای
        // رکورد اصلی + برای هر رکورد جدید یک لایه با quantity=R/N می‌سازیم.
        // چون N کیک = N لایه با هر کدام 1/N مقدار.
        for (final b in batches) {
          final bid = b['id'] as int;
          final totalRem = (b['quantity_remaining'] as num?)?.toDouble() ?? 0;
          // v59c-fix: ستون quantity در stock_batches وجود ندارد — فقط quantity_in هست.
          final totalQty = (b['quantity_in'] as num?)?.toDouble() ?? 0;
          final perRem = totalRem / n;
          final perQty = totalQty / n;
          // به‌روزرسانی لایه اصلی به 1/N
          await db.rawUpdate(
            "UPDATE stock_batches SET quantity_remaining = ?, quantity_in = ? WHERE id = ?",
            [perRem, perQty, bid]);
          // ساخت N-1 لایه جدید برای کیک‌های دیگر (به هر production_id)
          // v59c-fix: استفاده از unit_price و quantity_in (نه cost و quantity) —
          // این ستون‌ها در stock_batches وجود ندارند و باعث crash migration می‌شدند.
          for (final newPid in newPids) {
            await db.insert('stock_batches', {
              'material_id': b['material_id'],
              'quantity_in': perQty, 'unit_id': b['unit_id'],
              'unit_price': b['unit_price'],
              'quantity_remaining': perRem,
              'ref_type': 'production', 'ref_id': newPid,
              'batch_no': b['batch_no'], 'expiry_date': b['expiry_date'],
              'created_at': b['created_at'],
            });
          }
        }
        // stock_consumptions لایه production این تولید را به رکورد اصلی نگه داریم (به لایه اصلی وصل است).
        // چون sale_items به consumption وصل است (نه به لایه مستقیم)، نیاز به تغییر نداریم.
        // اما برای دقت، sale_items که این production فروخته باید به یکی از لایه‌ها وصل بماند.
        // (این پیچیده‌تر است — فعلاً فقط consumption‌ها به همان لایه اصلی وصل می‌مانند.)
      }
    }
    // ---- نسخه ۲۲: بازسازی sale.paid / purchase.paid (رفع باگ دوبار شمردن چک) ----
    // مشکل: در نسخه‌های قبل، sale.paid در زمان فروش شامل مبلغ چک‌های pending بود و
    // وقتی چک نقد می‌شد، دوباره به sale.paid اضافه می‌شد (دوبار). این migration
    // sale.paid را بازسازی می‌کند: مجموع نقدی (account_transactions ref_type='sale')
    // + مجموع چک‌های cleared (cheques WHERE sale_id و status='cleared').
    // همین کار برای purchase.paid هم انجام می‌شود.
    if (oldV < 22) {
      final now = DateTime.now().toIso8601String();
      // بازسازی sale.paid
      final sales = await db.query('sales');
      for (final s in sales) {
        final sid = s['id'] as int;
        final cashRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM account_transactions WHERE ref_type = 'sale' AND ref_id = ?",
          [sid]);
        final cashPaid = (cashRows.first['c'] as num?)?.toDouble() ?? 0;
        final chqRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE sale_id = ? AND status = 'cleared'",
          [sid]);
        final chqCleared = (chqRows.first['c'] as num?)?.toDouble() ?? 0;
        final newPaid = (cashPaid + chqCleared).clamp(0.0, double.infinity);
        await db.rawUpdate('UPDATE sales SET paid = ?, updated_at = ? WHERE id = ?',
          [newPaid, now, sid]);
      }
      // بازسازی purchase.paid (نقدی از account_transactions + چک‌های cleared)
      final purchases = await db.query('purchases');
      for (final p in purchases) {
        final pid = p['id'] as int;
        final cashRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM account_transactions WHERE ref_type = 'purchase' AND ref_id = ?",
          [pid]);
        final cashPaid = (cashRows.first['c'] as num?)?.toDouble() ?? 0;
        final chqRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE purchase_id = ? AND status = 'cleared'",
          [pid]);
        final chqCleared = (chqRows.first['c'] as num?)?.toDouble() ?? 0;
        final newPaid = (cashPaid + chqCleared).clamp(0.0, double.infinity);
        await db.rawUpdate('UPDATE purchases SET paid = ?, updated_at = ? WHERE id = ?',
          [newPaid, now, pid]);
      }
    }
    // ---- نسخه ۲۳: بازسازی sale.paid / purchase.paid (v72 آینه‌سازی با v71) ----
    // مشکل: در v70/v71 قدیمی، کاربرانی که از schema 22 با build قدیمی آمده‌اند،
    // sale.paid آن‌ها در برگشت کامل کاهش یافته (بدون منطق v71 که می‌گوید ثابت بماند).
    // این migration همان بازسازی نسخه 22 را دوباره اجرا می‌کند تا با v72 همخوان شود.
    if (oldV < 23) {
      final now = DateTime.now().toIso8601String();
      // بازسازی sale.paid
      final sales = await db.query('sales');
      for (final s in sales) {
        final sid = s['id'] as int;
        final cashRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM account_transactions WHERE ref_type = 'sale' AND ref_id = ?",
          [sid]);
        final cashPaid = (cashRows.first['c'] as num?)?.toDouble() ?? 0;
        final chqRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE sale_id = ? AND status = 'cleared'",
          [sid]);
        final chqCleared = (chqRows.first['c'] as num?)?.toDouble() ?? 0;
        final newPaid = (cashPaid + chqCleared).clamp(0.0, double.infinity);
        await db.rawUpdate('UPDATE sales SET paid = ?, updated_at = ? WHERE id = ?',
          [newPaid, now, sid]);
      }
      // بازسازی purchase.paid
      final purchases = await db.query('purchases');
      for (final p in purchases) {
        final pid = p['id'] as int;
        final cashRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM account_transactions WHERE ref_type = 'purchase' AND ref_id = ?",
          [pid]);
        final cashPaid = (cashRows.first['c'] as num?)?.toDouble() ?? 0;
        final chqRows = await db.rawQuery(
          "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques WHERE purchase_id = ? AND status = 'cleared'",
          [pid]);
        final chqCleared = (chqRows.first['c'] as num?)?.toDouble() ?? 0;
        final newPaid = (cashPaid + chqCleared).clamp(0.0, double.infinity);
        await db.rawUpdate('UPDATE purchases SET paid = ?, updated_at = ? WHERE id = ?',
          [newPaid, now, pid]);
      }
    }
    // ---- نسخه ۲۴: افزودن دفتر کل (journal_entries/journal_lines) — اصول حسابداری ----
    // این جداول به‌عنوان audit trail و ترازنامه استفاده می‌شوند. اعداد موجودی
    // (accounts.balance, customers.balance, suppliers.balance, sale.paid, purchase.paid)
    // همچنان در جداول اصلی باقی می‌مانند. journal به‌صورت موازی برای گزارش‌های
    // ترازنامه و integrity check استفاده می‌شود.
    if (oldV < 24) {
      await db.execute('''CREATE TABLE IF NOT EXISTS journal_entries(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL,
        date TEXT NOT NULL,
        ref_type TEXT,
        ref_id INTEGER,
        description TEXT,
        posted INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_journal_entries_ref ON journal_entries(ref_type, ref_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_journal_entries_date ON journal_entries(date)');
      await db.execute('''CREATE TABLE IF NOT EXISTS journal_lines(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        journal_id INTEGER NOT NULL,
        account_code TEXT NOT NULL,
        account_name TEXT,
        debit REAL NOT NULL DEFAULT 0,
        credit REAL NOT NULL DEFAULT 0,
        party_type TEXT,
        party_id INTEGER,
        created_at TEXT NOT NULL,
        FOREIGN KEY (journal_id) REFERENCES journal_entries(id) ON DELETE CASCADE)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_journal_lines_journal ON journal_lines(journal_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_journal_lines_account ON journal_lines(account_code)');
    }
    // ---- نسخه ۲۵: افزودن ستون is_archived به sales/purchases/cheques (بایگانی نرم) ----
    // v74: بایگانی فاکتورهای تسویه‌شده و چک‌های وصول‌شده بدون حذف سخت.
    // 0 = فعال، 1 = بایگانی‌شده. فاکتورهای بایگانی‌شده از لیست اصلی فیلتر می‌شوند
    // ولی در تب «بایگانی» قابل مشاهده‌اند.
    if (oldV < 25) {
      await _addColumn(db, 'sales', 'is_archived', 'INTEGER NOT NULL DEFAULT 0');
      await _addColumn(db, 'purchases', 'is_archived', 'INTEGER NOT NULL DEFAULT 0');
      await _addColumn(db, 'cheques', 'is_archived', 'INTEGER NOT NULL DEFAULT 0');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_sales_archived ON sales(is_archived)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_purchases_archived ON purchases(is_archived)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_cheques_archived ON cheques(is_archived)');
    }
    // ---- نسخه ۲۶: پایه حسابداری دوبل — chart_of_accounts + UNIQUE code + تاریخچه چک + نوع ضایعات ----
    // v75-dev: اصولی‌سازی حسابداری بدون حذف داده‌های قبلی.
    // ۱) جدول chart_of_accounts با سلسله‌مراتب (parent_id) و code UNIQUE.
    // ۲) UNIQUE روی journal_entries.code (جلوگیری از کد تکراری).
    // ۳) جدول cheque_status_history برای سابقه تغییرات وضعیت چک.
    // ۴) افزودن waste_type و cost_value به جدول wastes (تفکیک افت طبیعی/غیرعادی).
    // ۵) افزودن reverse_of به journal_entries (ارجاع به سند معکوس).
    // نکته: داده‌های قبلی دست‌نخورده باقی می‌مانند — فقط ساختار اضافه می‌شود.
    if (oldV < 26) {
      // ۱) جدول chart_of_accounts (سلسله‌مراتب کل/معین/تفصیلی)
      await db.execute('''CREATE TABLE IF NOT EXISTS chart_of_accounts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'asset',  -- asset/liability/equity/revenue/expense
        parent_id INTEGER,
        is_active INTEGER NOT NULL DEFAULT 1,
        is_postable INTEGER NOT NULL DEFAULT 1,  -- 0=کل (تنها معین قابل ثبت), 1=قابل ثبت
        notes TEXT,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_coa_code ON chart_of_accounts(code)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_coa_parent ON chart_of_accounts(parent_id)');
      // seed حساب‌های استاندارد (طبق قرارداد ledger_service.dart)
      final now = DateTime.now().toIso8601String();
      final defaults = [
        // دارایی (۱xxx)
        ['1010', 'صندوق', 'asset', null],
        ['1020', 'بانک', 'asset', null],
        ['1030', 'کارتی', 'asset', null],
        ['1100', 'اسناد دریافتنی (چک‌های دریافتی)', 'asset', null],
        ['1200', 'حساب‌های دریافتنی (مشتریان)', 'asset', null],
        ['1300', 'موجودی مواد و کالا', 'asset', null],
        ['1310', 'موجودی مواد اولیه', 'asset', '1300'],
        ['1320', 'موجودی محصولات تولیدی', 'asset', '1300'],
        ['1330', 'موجودی کالای خریداری', 'asset', '1300'],
        ['1500', 'دارایی‌های ثابت', 'asset', null],
        // بدهی (۲xxx)
        ['2010', 'اسناد پرداختنی (چک‌های پرداختی)', 'liability', null],
        ['2100', 'حساب‌های پرداختنی (تأمین‌کنندگان)', 'liability', null],
        ['2200', 'هزینه‌های پرداختنی', 'liability', null],
        // حقوق مالکانه (۳xxx)
        ['3000', 'سرمایه اولیه', 'equity', null],
        ['3100', 'سود انباشته', 'equity', null],
        ['3200', 'سود/زیان دوره جاری', 'equity', null],
        // درآمد (۴xxx)
        ['4000', 'فروش', 'revenue', null],
        ['4100', 'برگشت از فروش', 'revenue', null],
        ['4200', 'تخفیف فروش', 'revenue', null],
        ['4300', 'سایر درآمدها', 'revenue', null],
        // بهای تمام‌شده (۵xxx)
        ['5000', 'بهای تمام‌شده کالای فروش‌رفته', 'expense', null],
        ['5100', 'بهای تمام‌شده تولید', 'expense', null],
        // هزینه (۶xxx)
        ['6000', 'هزینه ضایعات غیرعادی', 'expense', null],
        ['6100', 'هزینه‌های جاری', 'expense', null],
        ['6110', 'دستمزد', 'expense', '6100'],
        ['6120', 'اجاره', 'expense', '6100'],
        ['6130', 'آب/برق/گاز', 'expense', '6100'],
        ['6140', 'سایر هزینه‌ها', 'expense', '6100'],
        ['6200', 'هزینه‌های مالی', 'expense', null],
      ];
      for (final d in defaults) {
        await db.insert('chart_of_accounts', {
          'code': d[0], 'name': d[1], 'type': d[2],
          'parent_id': d[3],
          'is_active': 1, 'is_postable': (d[3] == null) ? 1 : 1,
          'created_at': now, 'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      // ۲) UNIQUE روی journal_entries.code (اگر جدول وجود دارد)
      try {
        await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_journal_entries_code ON journal_entries(code)');
      } catch (_) { /* اگر کد تکراری قدیمی هست، ایندکس ساخته نمی‌شود — قبول */ }
      // ۳) افزودن reverse_of به journal_entries (ارجاع به سند معکوس)
      await _addColumn(db, 'journal_entries', 'reverse_of', 'INTEGER');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_journal_entries_reverse ON journal_entries(reverse_of)');
      // ۴) جدول cheque_status_history
      await db.execute('''CREATE TABLE IF NOT EXISTS cheque_status_history(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        cheque_id INTEGER NOT NULL,
        old_status TEXT,
        new_status TEXT NOT NULL,
        changed_at TEXT NOT NULL,
        notes TEXT,
        FOREIGN KEY (cheque_id) REFERENCES cheques(id) ON DELETE CASCADE)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_chqhist_cheque ON cheque_status_history(cheque_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_chqhist_date ON cheque_status_history(changed_at)');
      // ۵) افزودن waste_type و cost_value به wastes
      await _addColumn(db, 'wastes', 'waste_type', "TEXT NOT NULL DEFAULT 'abnormal'");
      await _addColumn(db, 'wastes', 'cost_value', 'REAL NOT NULL DEFAULT 0');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_wastes_type ON wastes(waste_type)');
    }
    // ---- نسخه ۱۲: افزودن ستون produced_qty (تعداد کیک تولیدی) به جدول productions ----
    // کاربر می‌خواست هنگام ثبت تولید، تعداد کیک تولیدی هم مشخص شود
    // تا این تعداد از انبار کیک کسر / به آن اضافه شود.
    if (oldV < 12) {
      await _addColumn(db, 'productions', 'produced_qty', 'REAL NOT NULL DEFAULT 0');
    }
    // ---- نسخه ۱۱: مالیات هر سطر فاکتور (per-item tax) ----
    // باگ: کاربر می‌خواست هر سطر فاکتور مالیات خودش را داشته باشد.
    if (oldV < 11) {
      await _addColumn(db, 'sale_items', 'tax', 'REAL NOT NULL DEFAULT 0');
    }
    // ---- نسخه ۱۰: قیمت فروش فرمول، سایر هزینه‌های فاکتور، فوتر قابل ویرایش، کادر فروشنده ----
    if (oldV < 10) {
      await _addColumn(db, 'recipes', 'sale_price', 'REAL NOT NULL DEFAULT 0');
      await db.execute('''CREATE TABLE IF NOT EXISTS sale_charges(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_id INTEGER NOT NULL, title TEXT NOT NULL, amount REAL NOT NULL DEFAULT 0,
        FOREIGN KEY (sale_id) REFERENCES sales(id) ON DELETE CASCADE)''');
      await db.insert('settings', {'key': 'show_seller', 'value': '1'}, conflictAlgorithm: ConflictAlgorithm.ignore);
      await db.insert('settings', {'key': 'invoice_footer_text', 'value': 'کالاها با مسئولیت خریدار تحویل گردید. مرجوعی فقط تا ۲۴ ساعت پس از تحویل.'}, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    // ---- نسخه ۹: کد اقتصادی و کد پستی مشتری، کد پستی فروشگاه ----
    if (oldV < 9) {
      await _addColumn(db, 'customers', 'economic_code', 'TEXT');
      await _addColumn(db, 'customers', 'postal_code', 'TEXT');
      await _addColumn(db, 'store_info', 'postal_code', 'TEXT');
    }
    if (oldV < 8) {
      // جدول‌های پایه (ایمن برای هر نسخه قدیمی — CREATE IF NOT EXISTS)
      await db.execute('''CREATE TABLE IF NOT EXISTS stock_movements(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        material_id INTEGER NOT NULL, type TEXT NOT NULL,
        quantity REAL NOT NULL, unit_id INTEGER,
        unit_price REAL NOT NULL DEFAULT 0,
        ref_type TEXT, ref_id INTEGER,
        batch_no TEXT, expiry_date TEXT,
        balance_after REAL NOT NULL DEFAULT 0,
        date TEXT NOT NULL, notes TEXT,
        created_at TEXT NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS notifications(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL, body TEXT, type TEXT NOT NULL DEFAULT 'info',
        ref_type TEXT, ref_id INTEGER,
        is_read INTEGER NOT NULL DEFAULT 0, priority INTEGER NOT NULL DEFAULT 0,
        date TEXT NOT NULL, created_at TEXT NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS calendar_events(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL, description TEXT,
        date TEXT NOT NULL, end_date TEXT, time TEXT,
        type TEXT NOT NULL DEFAULT 'reminder',
        status TEXT NOT NULL DEFAULT 'pending',
        ref_type TEXT, ref_id INTEGER,
        color TEXT, created_at TEXT NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS store_info(
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL, owner TEXT, economic_code TEXT, national_id TEXT,
        phone TEXT, mobile TEXT, address TEXT,
        logo_path TEXT, signature_path TEXT, stamp_path TEXT,
        tax_rate REAL NOT NULL DEFAULT 0.09,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
      await _addColumn(db, 'sales', 'invoice_type', 'TEXT NOT NULL DEFAULT \'simple\'');
      await _addColumn(db, 'sale_items', 'material_id', 'INTEGER');
      await _addColumn(db, 'sale_items', 'unit_id', 'INTEGER');
      await _addColumn(db, 'sale_items', 'cost_price', 'REAL NOT NULL DEFAULT 0');
      await _addColumn(db, 'sale_items', 'suggested_price', 'REAL NOT NULL DEFAULT 0');
      await _addColumn(db, 'purchase_items', 'unit_id', 'INTEGER');
      final now = DateTime.now().toIso8601String();
      await db.insert('store_info', {'id': 1, 'name': 'قنادی نمونه', 'tax_rate': 0.09, 'is_active': 1, 'created_at': now, 'updated_at': now},
          conflictAlgorithm: ConflictAlgorithm.ignore);
      for (final e in [
        ['color_palette', 'caramel'], ['dark_mode', '0'], ['vat_enabled', '0'],
        ['negative_sales', '0'], ['backup_on_exit', '0'],
        ['invoice_orientation', 'portrait'], ['invoice_size', 'A4'],
      ]) {
        await db.insert('settings', {'key': e[0], 'value': e[1]}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
    if (oldV < 8) {
      // ---- FIFO واقعی، برگشت‌ها، تسویه، تاریخچه فرمول، ضایعات (ایمن برای هر نسخه) ----
      await db.execute('''CREATE TABLE IF NOT EXISTS stock_batches(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        material_id INTEGER NOT NULL,
        quantity_in REAL NOT NULL,
        quantity_remaining REAL NOT NULL,
        unit_id INTEGER,
        unit_price REAL NOT NULL DEFAULT 0,
        batch_no TEXT, expiry_date TEXT,
        ref_type TEXT, ref_id INTEGER,
        date TEXT NOT NULL,
        created_at TEXT NOT NULL)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_batches_material ON stock_batches(material_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_batches_remaining ON stock_batches(quantity_remaining)');
      await db.execute('''CREATE TABLE IF NOT EXISTS stock_consumptions(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        batch_id INTEGER NOT NULL,
        material_id INTEGER NOT NULL,
        quantity REAL NOT NULL,
        unit_price REAL NOT NULL DEFAULT 0,
        ref_type TEXT, ref_id INTEGER,
        date TEXT NOT NULL,
        created_at TEXT NOT NULL)''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_consumptions_ref ON stock_consumptions(ref_type, ref_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_consumptions_material ON stock_consumptions(material_id)');
      await db.execute('''CREATE TABLE IF NOT EXISTS sale_returns(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL, sale_id INTEGER NOT NULL, date TEXT NOT NULL,
        total REAL NOT NULL DEFAULT 0, reason TEXT, notes TEXT,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS sale_return_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_return_id INTEGER NOT NULL, sale_item_id INTEGER,
        material_id INTEGER, description TEXT,
        quantity REAL NOT NULL, unit_id INTEGER, unit_price REAL NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS purchase_returns(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL, purchase_id INTEGER NOT NULL, date TEXT NOT NULL,
        total REAL NOT NULL DEFAULT 0, reason TEXT, notes TEXT,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS purchase_return_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        purchase_return_id INTEGER NOT NULL, purchase_item_id INTEGER,
        material_id INTEGER, description TEXT,
        quantity REAL NOT NULL, unit_id INTEGER, unit_price REAL NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL, type TEXT NOT NULL,
        party_type TEXT NOT NULL, party_id INTEGER,
        ref_type TEXT, ref_id INTEGER,
        amount REAL NOT NULL, method TEXT,
        date TEXT NOT NULL, notes TEXT,
        created_at TEXT NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS recipe_history(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        recipe_id INTEGER NOT NULL, version INTEGER NOT NULL,
        snapshot TEXT NOT NULL,
        change_note TEXT, changed_by TEXT,
        created_at TEXT NOT NULL)''');
      await db.execute('''CREATE TABLE IF NOT EXISTS wastes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL, material_id INTEGER, production_id INTEGER,
        quantity REAL NOT NULL, unit_id INTEGER,
        reason TEXT, stage TEXT,
        date TEXT NOT NULL, notes TEXT,
        created_at TEXT NOT NULL)''');
      // تنظیمات جدید
      for (final e in [
        ['currency', 'تومان'], ['currency_symbol', 'ت'],
        ['default_invoice_type', 'simple'], ['show_logo', '1'],
        ['show_signature', '1'], ['show_stamp', '1'],
      ]) {
        await db.insert('settings', {'key': e[0], 'value': e[1]}, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      // مهاجرت محموله‌های موجود: ساخت لایه از حرکات ورودی قبلی
      await _migrateExistingStockToBatches(db);
    }
  }

  // مهاجرت: ساخت لایه FIFO از حرکات ورودی قبلی (یک‌بار برای دیتابیس‌های قدیمی)
  static Future<void> _migrateExistingStockToBatches(Database db) async {
    final count = await db.rawQuery('SELECT COUNT(*) c FROM stock_batches');
    if ((count.first['c'] as int) > 0) return; // قبلاً مهاجرت شده
    final ins = await db.query('stock_movements', where: "type = 'in'");
    for (final m in ins) {
      final now = DateTime.now().toIso8601String();
      await db.insert('stock_batches', {
        'material_id': m['material_id'], 'quantity_in': m['quantity'],
        'quantity_remaining': m['quantity'], 'unit_id': m['unit_id'],
        'unit_price': m['unit_price'], 'batch_no': m['batch_no'],
        'expiry_date': m['expiry_date'], 'ref_type': m['ref_type'],
        'ref_id': m['ref_id'], 'date': m['date'] ?? now, 'created_at': now,
      });
    }
  }

  // ---- پایین‌گراد ایمن: اگر دستگاه نسخه بالاتری داشت، اسکما را تمیز بازسازی کن ----
  static Future<void> _onDowngrade(Database db, int oldV, int newV) async {
    final tables = [
      'stock_consumptions', 'stock_batches', 'stock_movements',
      'production_consumptions', 'productions', 'wastes', 'recipe_history',
      'sale_return_items', 'sale_returns', 'purchase_return_items', 'purchase_returns',
      'payments', 'sale_charges', 'sale_items', 'sales', 'purchase_items', 'purchases',
      'order_items', 'orders', 'recipe_items', 'recipes', 'molds',
      'notifications', 'calendar_events', 'materials', 'customers', 'suppliers',
      'expenses', 'dashboard_shortcuts', 'units', 'store_info', 'settings',
    ];
    for (final t in tables) {
      try { await db.execute('DROP TABLE IF EXISTS $t'); } catch (_) {}
    }
    await _onCreate(db, newV);
  }

  // ---- اجرای عملیات اتمیک در تراکنش ----
  static Future<T> transaction<T>(Future<T> Function(Transaction txn) action) async {
    final db = await get();
    return db.transaction(action);
  }

  static Future<void> _addColumn(Database db, String table, String col, String def) async {
    final cols = await db.rawQuery('PRAGMA table_info($table)');
    if (!cols.any((c) => c['name'] == col)) {
      await db.execute('ALTER TABLE $table ADD COLUMN $col $def');
    }
  }

  // ---- متدهای کمکی عمومی ----
  static Future<List<Map<String, dynamic>>> query(String table, {String? where, List<Object?>? whereArgs, String? orderBy, int? limit}) async {
    final db = await get();
    return db.query(table, where: where, whereArgs: whereArgs, orderBy: orderBy, limit: limit);
  }

  static Future<int> insert(String table, Map<String, dynamic> row) async {
    final db = await get();
    return db.insert(table, row);
  }

  static Future<int> update(String table, Map<String, dynamic> row, String where, List<Object?> args) async {
    final db = await get();
    return db.update(table, row, where: where, whereArgs: args);
  }

  static Future<int> delete(String table, String where, List<Object?> args) async {
    final db = await get();
    return db.delete(table, where: where, whereArgs: args);
  }

  static Future<int> count(String table, {String? where, List<Object?>? whereArgs}) async {
    final db = await get();
    final r = await db.rawQuery('SELECT COUNT(*) c FROM $table${where != null ? ' WHERE $where' : ''}', whereArgs);
    return r.first['c'] as int;
  }

  static Future<Map<String, dynamic>?> rawFirst(String sql, [List<Object?>? args]) async {
    final db = await get();
    final r = await db.rawQuery(sql, args);
    return r.isEmpty ? null : r.first;
  }

  static Future<List<Map<String, dynamic>>> rawQuery(String sql, [List<Object?>? args]) async {
    final db = await get();
    return db.rawQuery(sql, args);
  }

  static Future<int> rawExec(String sql, [List<Object?>? args]) async {
    final db = await get();
    return db.rawInsert(sql, args);
  }

  static Future<String> nextCode(String table, String prefix) async {
    final c = await count(table);
    return '$prefix${(c + 1).toString().padLeft(4, '0')}';
  }

  static Future<String?> setting(String key) async {
    final r = await rawFirst("SELECT value FROM settings WHERE key = ?", [key]);
    return r?['value'] as String?;
  }

  static Future<void> setSetting(String key, String value) async {
    final db = await get();
    await db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---- بستن اتصال (برای بازیابی نسخه پشتیبان) ----
  static Future<void> close() async {
    if (_db != null) {
      await _db!.close();
      _db = null;
    }
  }
}
