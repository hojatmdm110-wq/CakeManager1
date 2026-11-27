// ============================================================
// helpers.dart - توابع کمکی: فرمت، تاریخ شمسی، اعتبارسنجی
// ============================================================
import 'package:intl/intl.dart';
import 'package:shamsi_date/shamsi_date.dart';
import 'db.dart';

class H {
  // واحد پول (از تنظیمات بارگذاری می‌شود، پیش‌فرض تومان)
  static String currencyName = 'تومان';
  static String currencySymbol = 'ت';

  // فرمت عدد با جداکننده هزارگان
  // ورودی می‌تواند عدد، رشته عددی (فارسی/انگلیسی با جداکننده) یا null باشد.
  // هر کاراکتر غیرعددی (مثل "a") نادیده گرفته می‌شود تا در خروجی ظاهر نشود.
  static String num(dynamic v) {
    if (v == null) return '۰';
    double n;
    if (v is double) {
      n = v;
    } else if (v is int) {
      n = v.toDouble();
    } else {
      final cleaned = _asciiDigits(v.toString()).replaceAll(RegExp(r'[^0-9.\-]'), '');
      n = cleaned.isEmpty || cleaned == '-' || cleaned == '.' ? 0 : (double.tryParse(cleaned) ?? 0);
    }
    if (n == n.toInt()) return _faDigits(NumberFormat('#,###').format(n.toInt()));
    return _faDigits(NumberFormat('#,###.##').format(n));
  }

  // فرمت پول با واحد پول تنظیمات
  // نکته: اگر ورودی null، رشته نامعتبر یا کاراکتر غیرعددی (مثل "a") باشد، آن را صفر در نظر می‌گیریم
  // تا هیچ حرف اضافی (مثل "a") در خروجی فاکتور ظاهر نشود.
  static String money(dynamic v) {
    final s = num(v);
    // پاک‌سازی احتمالی: اگر خروجی شامل کاراکتر لاتین غیر از جداکننده‌ها بود، حذف می‌شود
    return '$s $currencySymbol';
  }

  // مبلغ به حروف فارسی (برای فاکتور رسمی)
  static String moneyWords(dynamic v) {
    final n = v is double ? v : (v is int ? v.toDouble() : double.tryParse('$v') ?? 0);
    return '${toWords(n.round())} $currencyName';
  }

  // تبدیل عدد صحیح به حروف فارسی
  static String toWords(int n) {
    if (n == 0) return 'صفر';
    const yekan = ['', 'یک', 'دو', 'سه', 'چهار', 'پنج', 'شش', 'هفت', 'هشت', 'نه'];
    const dahgan = ['', '', 'بیست', 'سی', 'چهل', 'پنجاه', 'شصت', 'هفتاد', 'هشتاد', 'نود'];
    const dah = ['ده', 'یازده', 'دوازده', 'سیزده', 'چهارده', 'پانزده', 'شانزده', 'هفده', 'هجده', 'نوزده'];
    const sadgan = ['', 'صد', 'دویست', 'سیصد', 'چهارصد', 'پانصد', 'ششصد', 'هفتصد', 'هشتصد', 'نهصد'];
    const scales = ['', 'هزار', 'میلیون', 'میلیارد', 'بیلیون'];
    String three(int t) {
      final s = t ~/ 100, r = t % 100;
      final p = <String>[];
      if (s > 0) p.add(sadgan[s]);
      if (r >= 10 && r < 20) {
        p.add(dah[r - 10]);
      } else {
        if (r ~/ 10 > 0) p.add(dahgan[r ~/ 10]);
        if (r % 10 > 0) p.add(yekan[r % 10]);
      }
      return p.join(' و ');
    }
    final g = <int>[];
    var x = n;
    while (x > 0) { g.add(x % 1000); x ~/= 1000; }
    final parts = <String>[];
    for (var i = g.length - 1; i >= 0; i--) {
      if (g[i] == 0) continue;
      parts.add(i == 0 ? three(g[i]) : '${three(g[i])} ${scales[i]}');
    }
    return parts.join(' و ');
  }

  static String moneyShort(dynamic v) {
    double n;
    if (v is double) {
      n = v;
    } else if (v is int) {
      n = v.toDouble();
    } else if (v == null) {
      n = 0;
    } else {
      final cleaned = _asciiDigits(v.toString()).replaceAll(RegExp(r'[^0-9.\-]'), '');
      n = cleaned.isEmpty || cleaned == '-' || cleaned == '.' ? 0 : (double.tryParse(cleaned) ?? 0);
    }
    // برای تومان/ریال نمایش خلاصه با هزار/میلیون
    if (n >= 1000000) return '${_faDigits((n / 1000000).toStringAsFixed(1))} م.$currencySymbol';
    if (n >= 1000) return '${_faDigits((n / 1000).toStringAsFixed(1))} ه.$currencySymbol';
    return '${num(n)} $currencySymbol';
  }

  static String qty(dynamic v, [String? unit]) {
    final s = num(v);
    return unit == null || unit.isEmpty ? s : '$s $unit';
  }

  static String percent(dynamic v) => '${num(v)}٪';

  // تبدیل ارقام انگلیسی به فارسی (public)
  static String _faDigitsPublic(String s) => _faDigits(s);
  static String faDigits(String s) => _faDigits(s);

  // تبدیل ارقام انگلیسی به فارسی
  static String _faDigits(String s) {
    const m = {'0': '۰', '1': '۱', '2': '۲', '3': '۳', '4': '۴', '5': '۵', '6': '۶', '7': '۷', '8': '۸', '9': '۹'};
    return s.split('').map((c) => m[c] ?? c).join();
  }

  // تبدیل ارقام فارسی/عربی به انگلیسی
  static String _asciiDigits(String s) {
    const m = {'۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4', '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
               '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9'};
    return s.split('').map((c) => m[c] ?? c).join();
  }
  static String asciiDigits(String s) => _asciiDigits(s);

  // parse مقاوم: جداکننده هزارگان و ارقام فارسی را حذف می‌کند
  static double? parseDouble(String? s) {
    if (s == null) return null;
    final cleaned = _asciiDigits(s).replaceAll(RegExp(r'[^0-9.\-]'), '');
    if (cleaned.isEmpty || cleaned == '-' || cleaned == '.' || cleaned == '-.') return null;
    return double.tryParse(cleaned);
  }

  static int? parseInt(String? s) {
    if (s == null) return null;
    final cleaned = _asciiDigits(s).replaceAll(RegExp(r'[^0-9\-]'), '');
    if (cleaned.isEmpty || cleaned == '-') return null;
    return int.tryParse(cleaned);
  }

  // تاریخ شمسی امروز
  static String today() {
    final j = Jalali.now();
    return '${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}';
  }

  // تبدیل به شمسی: هم DateTime میلادی و هم رشته شمسی "yyyy/mm/dd" یا ISO را قبول می‌کند.
  // اگر رشته ورودی از قبل شمسی باشد، مستقیم همان را برمی‌گرداند (تاریخ فاکتورها به‌صورت شمسی ذخیره می‌شوند).
  static String toJalali(dynamic v, {bool withTime = false}) {
    if (v == null) return '-';
    DateTime? dt;
    if (v is DateTime) {
      dt = v;
    } else {
      final s = v.toString().trim();
      if (s.isEmpty || s == '-') return '-';
      final ascii = _asciiDigits(s);
      // تشخیص فرمت تاریخ: yyyy/mm/dd یا yyyy-mm-dd
      final dateMatch = RegExp(r'^(\d{4})[/-](\d{1,2})[/-](\d{1,2})').firstMatch(ascii);
      if (dateMatch != null) {
        final y = int.parse(dateMatch.group(1)!);
        final m = int.parse(dateMatch.group(2)!);
        final d = int.parse(dateMatch.group(3)!);
        // تشخیص میلادی در برابر شمسی: سال میلادی بالای ۱۸۰۰ است (شمسی معمولاً ۱۳xx یا ۱۴xx)
        if (y > 1800) {
          // میلادی ISO یا yyyy-mm-dd
          dt = DateTime.tryParse(ascii);
          if (dt == null) return '-';
        } else {
          // شمسی
          try {
            final dateStr = '$y/${m.toString().padLeft(2, '0')}/${d.toString().padLeft(2, '0')}';
            if (!withTime) return _faDigits(dateStr);
            dt = Jalali(y, m, d).toDateTime();
          } catch (_) {
            return '-';
          }
        }
      } else {
        // ممکن است ISO با T باشد (2026-11-16T14:30:00)
        dt = DateTime.tryParse(ascii);
      }
    }
    if (dt == null) return '-';
    final j = Jalali.fromDateTime(dt);
    final d = '${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}';
    if (!withTime) return _faDigits(d);
    final t = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    return '${_faDigits(d)} - ${_faDigits(t)}';
  }

  // تبدیل رشته شمسی (yyyy/mm/dd) به DateTime میلادی
  static DateTime? fromJalali(String s) {
    try {
      final p = s.split('/').map(int.parse).toList();
      if (p.length != 3) return null;
      return Jalali(p[0], p[1], p[2]).toDateTime();
    } catch (_) {
      return null;
    }
  }

  // اعتبارسنجی
  static String? required(String? v) => (v == null || v.trim().isEmpty) ? 'این فیلد الزامی است' : null;
  static String? requiredNum(String? v) {
    if (v == null || v.trim().isEmpty) return 'این فیلد الزامی است';
    if (parseDouble(v) == null) return 'عدد معتبر وارد کنید';
    return null;
  }
  static String? phone(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final r = RegExp(r'^09\d{9}$');
    if (!r.hasMatch(v)) return 'شماره موبایل معتبر نیست (مثال: ۰۹۱۲۳۴۵۶۷۸۹)';
    return null;
  }

  // اولین حرف بزرگ
  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '';
    String firstChar(String s) => s.isEmpty ? '' : String.fromCharCode(s.runes.first);
    if (parts.length == 1) return firstChar(parts[0]);
    return '${firstChar(parts[0])}${firstChar(parts[1])}';
  }

  // خلاصه متن
  static String excerpt(String s, int n) {
    if (s.length <= n) return s;
    return '${s.substring(0, n)}…';
  }

  // رنگ بر اساس موجودی
  static String stockStatus(double stock, double min) {
    if (stock <= 0) return 'ناموجود';
    if (stock <= min) return 'رو به اتمام';
    return 'موجود';
  }

  // v48fix5: تبدیل تاریخ قمری (hijri) به شمسی (jalali)
  // ورودی: 'month/day' قمری (مثلاً '12/18' = عید قمری) یا 'year/month/day'
  // خروجی: لیست تاریخ‌های شمسی (ymd) در سال شمسی جاری که این مناسبت در آن رخ می‌دهد.
  // الگوریتم: تبدیل قمری→جولین (Kuwaiti/tabular)، سپس جولین→میلادی→شمسی.
  // توجه: این تبدیل تقریبی است (tabular Islamic، ممکن است ±۱ روز با observational متفاوت باشد).
  static List<String> lunarToJalaliThisYear(String lunarMd, {int? year}) {
    try {
      final parts = lunarMd.split('/');
      if (parts.length < 2) return [];
      final hMonth = int.tryParse(parts[0]) ?? 0;
      final hDay = int.tryParse(parts[1]) ?? 0;
      if (hMonth < 1 || hMonth > 12 || hDay < 1 || hDay > 30) return [];
      // سال شمسی جاری → سال میلادی متناظر (فرمول: jalaliYear + 621)
      final jalaliNow = Jalali.now();
      final jalaliYear = year ?? jalaliNow.year;
      final gregorianYear = jalaliYear + 621;
      // تخمین hYear: سال قمری ≈ (سال میلادی - 622) × 33/32
      // (چون 33 سال قمری ≈ 32 سال میلادی)
      final hYearGuess = ((gregorianYear - 622) * 33 / 32).round();
      final results = <String>[];
      for (final tryHYear in [hYearGuess - 1, hYearGuess, hYearGuess + 1]) {
        final g = _gregorianFromJd(_jdFromHijri(tryHYear, hMonth, hDay));
        if (g.year == gregorianYear) {
          final j = g.toJalali();
          results.add('${j.year}/${j.month.toString().padLeft(2, '0')}/${j.day.toString().padLeft(2, '0')}');
        }
      }
      return results;
    } catch (_) {
      return [];
    }
  }

  // v48fix5: الگوریتم Kuwaiti (tabular Islamic) — قمری→جولین
  static int _jdFromHijri(int hy, int hm, int hd) {
    return hd + _floor(29.5001 * (hm - 1)) + (hy - 1) * 354 +
      _floor((3 + 11 * hy) / 30) + 1948439;
  }
  // جولین→میلادی
  static Gregorian _gregorianFromJd(int jd) {
    int l = jd + 68569;
    final n = (4 * l) ~/ 146097;
    l = l - (146097 * n + 3) ~/ 4;
    final i = (4000 * (l + 1)) ~/ 1461001;
    l = l - (1461 * i) ~/ 4 + 31;
    final j = (80 * l) ~/ 2447;
    final day = l - (2447 * j) ~/ 80;
    l = j ~/ 11;
    final month = j + 2 - 12 * l;
    final year = 100 * (n - 49) + i + l;
    return Gregorian(year, month, day);
  }
  static int _floor(double v) => v.floor();

  // v48fix5: تبدیل تاریخ قمری به شمسی برای نمایش در تقویم
  // ورودی: لیست مناسبت‌های قمری (هر کدام 'date' = 'month/day')
  // خروجی: map از تاریخ شمسی (ymd با padLeft) → لیست مناسبت‌های قمری آن روز
  static Map<String, List<Map<String, dynamic>>> lunarHolidaysToJalali(List<Map<String, dynamic>> lunarHolidays, {int? year}) {
    final result = <String, List<Map<String, dynamic>>>{};
    for (final h in lunarHolidays) {
      final lunarDate = h['date'] as String? ?? '';
      final jalaliDates = lunarToJalaliThisYear(lunarDate, year: year);
      for (final jd in jalaliDates) {
        result.putIfAbsent(jd, () => []).add(h);
      }
    }
    return result;
  }
}

// ============================================================
// v73: توابع کمکی حسابداری اصولی (Accounting helpers)
// ============================================================
// هدف: یکپارچه‌سازی فرمول‌های تکراری در ۶+ نقطه از کد تا باگ‌ها حذف شوند.
// هر تابع یک منبع حقیقت (single source of truth) برای محاسبه است.

class Acc {
  /// «فروش خالص» در بازه [fromDate, toDate] = SUM(sales.total) - SUM(sale_returns.total).
  /// این فرمول در داشبورد (_flowSales, _salesTotal)، گزارش سود-زیان (revenue)،
  /// گزارش مشتریان (total_purchases) و گزارش فروش (admin) یکپارچه شده.
  static Future<double> netSales({String? fromDate, String? toDate}) async {
    String where = '';
    List<dynamic> args = [];
    if (fromDate != null && toDate != null) {
      where = ' WHERE date >= ? AND date <= ?';
      args = [fromDate, toDate];
    } else if (fromDate != null) {
      where = ' WHERE date >= ?';
      args = [fromDate];
    } else if (toDate != null) {
      where = ' WHERE date <= ?';
      args = [toDate];
    }
    final row = await DB.rawFirst(
      "SELECT (COALESCE((SELECT SUM(total) FROM sales$where), 0) "
      "- COALESCE((SELECT SUM(total) FROM sale_returns$where), 0)) AS s",
      [...args, ...args]);
    return (row?['s'] as num?)?.toDouble() ?? 0;
  }

  /// «خرید خالص» در بازه = SUM(purchases.total) - SUM(purchase_returns.total).
  static Future<double> netPurchases({String? fromDate, String? toDate}) async {
    String where = '';
    List<dynamic> args = [];
    if (fromDate != null && toDate != null) {
      where = ' WHERE date >= ? AND date <= ?';
      args = [fromDate, toDate];
    } else if (fromDate != null) {
      where = ' WHERE date >= ?';
      args = [fromDate];
    } else if (toDate != null) {
      where = ' WHERE date <= ?';
      args = [toDate];
    }
    final row = await DB.rawFirst(
      "SELECT (COALESCE((SELECT SUM(total) FROM purchases$where), 0) "
      "- COALESCE((SELECT SUM(total) FROM purchase_returns$where), 0)) AS s",
      [...args, ...args]);
    return (row?['s'] as num?)?.toDouble() ?? 0;
  }

  /// «دریافتی واقعی» فاکتور فروش = نقدی (account_transactions ref_type='sale') + چک cleared.
  /// این فرمول در گزارش sales و گزارش profit یکپارچه شده (مطابق v22/v23).
  static Future<double> saleCollected(int saleId) async {
    final cashRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(amount), 0) AS c FROM account_transactions "
      "WHERE ref_type = 'sale' AND ref_id = ?",
      [saleId]);
    final cashIn = (cashRow?['c'] as num?)?.toDouble() ?? 0;
    final chqRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques "
      "WHERE sale_id = ? AND status = 'cleared'",
      [saleId]);
    final chqCleared = (chqRow?['c'] as num?)?.toDouble() ?? 0;
    return (cashIn.abs() + chqCleared).clamp(0.0, double.infinity);
  }

  /// «دریافتی نمایشی» فاکتور = collected + چک pending (برای نمایش «باقی‌مانده»).
  static Future<double> saleCollectedDisplay(int saleId) async {
    final collected = await saleCollected(saleId);
    final chqRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques "
      "WHERE sale_id = ? AND status = 'pending'",
      [saleId]);
    final chqPending = (chqRow?['c'] as num?)?.toDouble() ?? 0;
    return (collected + chqPending).clamp(0.0, double.infinity);
  }

  /// محاسبه effectiveTotal, effectivePaid, remaining, fullyReturned برای یک فاکتور.
  /// در v71/v72 این فرمول در ۵+ نقطه تکرار شده بود.
  static Future<Map<String, double>> saleEffective(int saleId) async {
    final saleRow = await DB.rawFirst(
      "SELECT s.total AS total, s.paid AS paid, "
      "COALESCE((SELECT SUM(sr.total) FROM sale_returns sr WHERE sr.sale_id = s.id), 0) AS returns "
      "FROM sales s WHERE s.id = ?",
      [saleId]);
    final total = (saleRow?['total'] as num?)?.toDouble() ?? 0;
    final paid = (saleRow?['paid'] as num?)?.toDouble() ?? 0;
    final returns = (saleRow?['returns'] as num?)?.toDouble() ?? 0;
    final effectiveTotal = (total - returns).clamp(0.0, double.infinity);
    final effectivePaid = await saleCollectedDisplay(saleId);
    final fullyReturned = effectiveTotal <= 0.01;
    double remaining;
    if (fullyReturned) {
      // در برگشت کامل، باقی‌مانده = طلب ما به مشتری = |customers.balance|
      final custRow = await DB.rawFirst(
        "SELECT c.balance AS bal FROM sales s JOIN customers c ON c.id = s.customer_id WHERE s.id = ?",
        [saleId]);
      remaining = ((custRow?['bal'] as num?)?.toDouble() ?? 0).abs();
    } else {
      remaining = (effectiveTotal - effectivePaid).clamp(0.0, double.infinity);
    }
    return {
      'total': total, 'paid': paid, 'returns': returns,
      'effectiveTotal': effectiveTotal, 'effectivePaid': effectivePaid,
      'remaining': remaining,
      'fullyReturned': fullyReturned ? 1.0 : 0.0,
    };
  }

  /// محاسبه effective برای خرید (آینه saleEffective).
  static Future<Map<String, double>> purchaseEffective(int purchaseId) async {
    final purRow = await DB.rawFirst(
      "SELECT p.total AS total, p.paid AS paid, "
      "COALESCE((SELECT SUM(pr.total) FROM purchase_returns pr WHERE pr.purchase_id = p.id), 0) AS returns "
      "FROM purchases p WHERE p.id = ?",
      [purchaseId]);
    final total = (purRow?['total'] as num?)?.toDouble() ?? 0;
    final paid = (purRow?['paid'] as num?)?.toDouble() ?? 0;
    final returns = (purRow?['returns'] as num?)?.toDouble() ?? 0;
    final effectiveTotal = (total - returns).clamp(0.0, double.infinity);
    // collected = نقدی + چک cleared
    final cashRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(ABS(amount)), 0) AS c FROM account_transactions "
      "WHERE ref_type = 'purchase' AND ref_id = ?",
      [purchaseId]);
    final cashOut = (cashRow?['c'] as num?)?.toDouble() ?? 0;
    final chqRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques "
      "WHERE purchase_id = ? AND status = 'cleared'",
      [purchaseId]);
    final chqCleared = (chqRow?['c'] as num?)?.toDouble() ?? 0;
    final chqPendRow = await DB.rawFirst(
      "SELECT COALESCE(SUM(amount), 0) AS c FROM cheques "
      "WHERE purchase_id = ? AND status = 'pending'",
      [purchaseId]);
    final chqPending = (chqPendRow?['c'] as num?)?.toDouble() ?? 0;
    final effectivePaid = (cashOut + chqCleared + chqPending).clamp(0.0, double.infinity);
    final fullyReturned = effectiveTotal <= 0.01;
    double remaining;
    if (fullyReturned) {
      final supRow = await DB.rawFirst(
        "SELECT p.supplier_id AS sid, sup.balance AS bal FROM purchases p "
        "JOIN suppliers sup ON sup.id = p.supplier_id WHERE p.id = ?",
        [purchaseId]);
      remaining = ((supRow?['bal'] as num?)?.toDouble() ?? 0).abs();
    } else {
      remaining = (effectiveTotal - effectivePaid).clamp(0.0, double.infinity);
    }
    return {
      'total': total, 'paid': paid, 'returns': returns,
      'effectiveTotal': effectiveTotal, 'effectivePaid': effectivePaid,
      'remaining': remaining,
      'fullyReturned': fullyReturned ? 1.0 : 0.0,
    };
  }

  /// مجموع بدهی مشتریان به ما (customers.balance > 0).
  static Future<double> totalReceivables() async {
    final row = await DB.rawFirst(
      "SELECT COALESCE(SUM(balance), 0) AS s FROM customers WHERE balance > 0");
    return (row?['s'] as num?)?.toDouble() ?? 0;
  }

  /// مجموع بدهی ما به تأمین‌کنندگان (suppliers.balance > 0).
  static Future<double> totalPayables() async {
    final row = await DB.rawFirst(
      "SELECT COALESCE(SUM(balance), 0) AS s FROM suppliers WHERE balance > 0");
    return (row?['s'] as num?)?.toDouble() ?? 0;
  }

  /// مجموع موجودی صندوق/بانک (accounts.balance).
  static Future<double> totalCash() async {
    final row = await DB.rawFirst(
      "SELECT COALESCE(SUM(balance), 0) AS s FROM accounts WHERE is_active = 1");
    return (row?['s'] as num?)?.toDouble() ?? 0;
  }

  /// ارزش انبار = SUM(materials.stock × materials.cost) برای مواد.
  static Future<double> inventoryValue() async {
    final row = await DB.rawFirst(
      "SELECT COALESCE(SUM(stock * cost), 0) AS s FROM materials WHERE stock > 0");
    return (row?['s'] as num?)?.toDouble() ?? 0;
  }
}
