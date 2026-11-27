// ============================================================
// stock_service.dart - موتور FIFO واقعی (لایه‌های محموله + مصرف برگشت‌پذیر)
// ============================================================
// منطق:
//  - ورود به انبار = ساخت یک لایه (batch) با مانده مستقل
//  - خروج = مصرف از قدیمی‌ترین لایه (FIFO)، با ثبت اینکه از کدام لایه برداشت شد
//  - برگشت خروج (حذف فروش/تولید) = حذف مصرف‌ها و بازگرداندن مانده به همان لایه‌ها
//  - برگشت ورود (حذف خرید) = حذف لایه و کاهش موجودی به اندازه مانده باقی‌مانده
//  - بهای تمام‌شده واقعی هر سند = مجموع (مقدار × فی) از جدول مصرف‌ها
// ============================================================
import 'package:sqflite/sqflite.dart' show DatabaseExecutor;
import 'db.dart';
import 'helpers.dart';

class StockService {
  // ---- ورود به انبار: ساخت لایه جدید ----
  // برمی‌گرداند: id لایه ایجادشده
  static Future<int> stockIn(DatabaseExecutor db, int materialId, double qty, int? unitId, double unitPrice,
      {String? refType, int? refId, String? batchNo, String? expiryDate, String? notes}) async {
    if (qty <= 0) return 0;
    final now = DateTime.now().toIso8601String();
    final date = H.today();
    final batchId = await db.insert('stock_batches', {
      'material_id': materialId, 'quantity_in': qty, 'quantity_remaining': qty,
      'unit_id': unitId, 'unit_price': unitPrice, 'batch_no': batchNo,
      'expiry_date': expiryDate, 'ref_type': refType, 'ref_id': refId,
      'date': date, 'created_at': now,
    });
    // به‌روزرسانی موجودی و بهای ماده
    final mat = await db.rawQuery('SELECT stock, cost FROM materials WHERE id = ?', [materialId]);
    final oldStock = mat.isEmpty ? 0.0 : (mat.first['stock'] as num).toDouble();
    final newStock = oldStock + qty;
    final updates = <String, dynamic>{'stock': newStock, 'updated_at': now};
    if (unitPrice > 0) updates['cost'] = unitPrice;
    await db.update('materials', updates, where: 'id = ?', whereArgs: [materialId]);
    // ثبت حرکت گردش
    await db.insert('stock_movements', {
      'material_id': materialId, 'type': 'in', 'quantity': qty, 'unit_id': unitId,
      'unit_price': unitPrice, 'ref_type': refType, 'ref_id': refId,
      'batch_no': batchNo, 'expiry_date': expiryDate, 'balance_after': newStock,
      'date': date, 'notes': notes, 'created_at': now,
    });
    return batchId;
  }

  // ---- خروج FIFO از قدیمی‌ترین لایه ----
  // برمی‌گرداند: بهای تمام‌شده واقعی این خروج (مجموع مصرف از لایه‌ها)
  // پرتاب خطا اگر موجودی کافی نباشد و allowNegative=false
  static Future<double> stockOut(DatabaseExecutor db, int materialId, double qty, int? unitId,
      {String? refType, int? refId, String? notes, bool allowNegative = false}) async {
    if (qty <= 0) return 0;
    final mat = await db.rawQuery('SELECT stock, cost, min_stock FROM materials WHERE id = ?', [materialId]);
    if (mat.isEmpty) throw Exception('ماده اولیه یافت نشد');
    final stock = (mat.first['stock'] as num).toDouble();
    if (!allowNegative && stock < qty) {
      throw Exception('موجودی کافی نیست (موجود: ${H.num(stock)})');
    }
    final now = DateTime.now().toIso8601String();
    final date = H.today();
    // لایه‌های فعال به ترتیب قدیمی‌ترین
    final batches = await db.rawQuery(
      'SELECT * FROM stock_batches WHERE material_id = ? AND quantity_remaining > 0 ORDER BY date ASC, id ASC',
      [materialId]);
    double remaining = qty;
    double totalCost = 0;
    double lastPrice = (mat.first['cost'] as num?)?.toDouble() ?? 0;
    for (final b in batches) {
      if (remaining <= 0.0001) break;
      final avail = (b['quantity_remaining'] as num).toDouble();
      final take = remaining > avail ? avail : remaining;
      final price = (b['unit_price'] as num).toDouble();
      await db.rawUpdate(
        'UPDATE stock_batches SET quantity_remaining = quantity_remaining - ? WHERE id = ?',
        [take, b['id']]);
      await db.insert('stock_consumptions', {
        'batch_id': b['id'], 'material_id': materialId, 'quantity': take,
        'unit_price': price, 'ref_type': refType, 'ref_id': refId,
        'date': date, 'created_at': now,
      });
      totalCost += take * price;
      lastPrice = price;
      remaining -= take;
    }
    // اگر فروش منفی مجاز است و لایه‌ها تمام شدند، مابقی را با آخرین قیمت ثبت می‌کنیم
    // (موجودی منفی می‌شود ولی بهای مصرف ثبت می‌ماند تا بعداً با ورودی جدید تطبیق یابد)
    if (remaining > 0.0001 && allowNegative) {
      final fallbackPrice = lastPrice > 0 ? lastPrice : ((mat.first['cost'] as num?)?.toDouble() ?? 0);
      await db.insert('stock_consumptions', {
        'batch_id': 0, 'material_id': materialId, 'quantity': remaining,
        'unit_price': fallbackPrice, 'ref_type': refType, 'ref_id': refId,
        'date': date, 'created_at': now,
      });
      totalCost += remaining * fallbackPrice;
    }
    final newStock = stock - qty;
    await db.rawUpdate('UPDATE materials SET stock = ?, updated_at = ? WHERE id = ?', [newStock, now, materialId]);
    await db.insert('stock_movements', {
      'material_id': materialId, 'type': 'out', 'quantity': qty, 'unit_id': unitId,
      'unit_price': qty > 0 ? totalCost / qty : 0, 'ref_type': refType, 'ref_id': refId,
      'balance_after': newStock, 'date': date, 'notes': notes, 'created_at': now,
    });
    return totalCost;
  }

  // ---- برگشت خروج (حذف فروش/تولید): بازگرداندن مصرف به لایه‌ها ----
  static Future<void> reverseConsumption(DatabaseExecutor db, String refType, int refId) async {
    final cons = await db.query('stock_consumptions',
      where: 'ref_type = ? AND ref_id = ?', whereArgs: [refType, refId]);
    for (final c in cons) {
      final bid = c['batch_id'] as int?;
      final q = (c['quantity'] as num).toDouble();
      final mid = c['material_id'] as int;
      if (bid != null && bid > 0) {
        await db.rawUpdate(
          'UPDATE stock_batches SET quantity_remaining = quantity_remaining + ? WHERE id = ?',
          [q, bid]);
      }
      await db.rawUpdate('UPDATE materials SET stock = stock + ? WHERE id = ?', [q, mid]);
    }
    await db.delete('stock_consumptions',
      where: 'ref_type = ? AND ref_id = ?', whereArgs: [refType, refId]);
    await db.delete('stock_movements',
      where: 'ref_type = ? AND ref_id = ? AND type = \'out\'', whereArgs: [refType, refId]);
  }

  // ---- برگشت ورود (حذف خرید): حذف لایه و کاهش موجودی ----
  // فقط به اندازه مانده باقی‌مانده لایه موجودی کم می‌شود (چون ممکن است بخشی مصرف شده باشد)
  static Future<void> reverseStockIn(DatabaseExecutor db, String refType, int refId) async {
    final batches = await db.query('stock_batches',
      where: 'ref_type = ? AND ref_id = ?', whereArgs: [refType, refId]);
    final now = DateTime.now().toIso8601String();
    for (final b in batches) {
      final remaining = (b['quantity_remaining'] as num).toDouble();
      if (remaining > 0) {
        await db.rawUpdate('UPDATE materials SET stock = stock - ?, updated_at = ? WHERE id = ?',
          [remaining, now, b['material_id']]);
      }
    }
    await db.delete('stock_batches',
      where: 'ref_type = ? AND ref_id = ?', whereArgs: [refType, refId]);
    await db.delete('stock_movements',
      where: 'ref_type = ? AND ref_id = ? AND type = \'in\'', whereArgs: [refType, refId]);
  }

  // ---- بهای تمام‌شده واقعی یک سند ----
  static Future<double> documentCost(String refType, int refId) async {
    final r = await DB.rawFirst(
      'SELECT SUM(quantity * unit_price) c FROM stock_consumptions WHERE ref_type = ? AND ref_id = ?',
      [refType, refId]);
    return (r?['c'] as num?)?.toDouble() ?? 0;
  }
  // ---- بهای تمام‌شده واقعی یک سند روی executor تراکنش (برای جلوگیری از deadlock) ----
  // v40: داخل DB.transaction نباید از DB.rawFirst (اتصال سراسری) استفاده کنیم چون
  // تراکنش قفل write دارد و اتصال سراسری منتظر آزاد شدن آن می‌ماند → deadlock.
  static Future<double> documentCostInTxn(DatabaseExecutor db, String refType, int refId) async {
    final r = await db.rawQuery(
      'SELECT SUM(quantity * unit_price) c FROM stock_consumptions WHERE ref_type = ? AND ref_id = ?',
      [refType, refId]);
    if (r.isEmpty) return 0;
    final v = r.first['c'];
    return v == null ? 0.0 : (v as num).toDouble();
  }

  // ---- میانگین قیمت FIFO (بر اساس مانده فعلی لایه‌ها) ----
  static Future<double> fifoAvgCost(int materialId) async {
    // v75-dev بخش ۱: برای کیک تولیدی، «میانگین تاریخی قدیمی» = میانگین وزنی همه‌ی
    // تولیدات معتبر (status='done' در جدول productions). تولیدات لغوشده/برگشتی/باطل
    // فیلتر می‌شوند (JOIN productions روی ref_id + status='done').
    // حتی لایه‌هایی که کامل فروخته رفته‌اند (quantity_remaining=0) در میانگین لحاظ می‌شوند
    // (یعنی میانگین تاریخی، نه میانگین فعلی).
    final m0 = await DB.rawFirst('SELECT type FROM materials WHERE id = ?', [materialId]);
    final mtype = m0?['type'] as String?;
    if (mtype == 'finished') {
      final rp = await DB.rawFirst(
        "SELECT SUM(b.quantity_in * b.unit_price) / NULLIF(SUM(b.quantity_in), 0) c "
        "FROM stock_batches b "
        "LEFT JOIN productions p ON p.id = b.ref_id "
        "WHERE b.material_id = ? AND b.ref_type = 'production' "
        "  AND (p.id IS NULL OR p.status = 'done') "
        "  AND b.unit_price > 0",
        [materialId]);
      final vp = (rp?['c'] as num?)?.toDouble();
      if (vp != null && vp > 0) return vp;
    }
    final r = await DB.rawFirst(
      'SELECT SUM(quantity_remaining * unit_price) / NULLIF(SUM(quantity_remaining), 0) c '
      'FROM stock_batches WHERE material_id = ? AND quantity_remaining > 0 AND unit_price > 0',
      [materialId]);
    final v = (r?['c'] as num?)?.toDouble();
    if (v != null && v > 0) return v;
    // اگر لایه‌ای نمانده، بهای ثبت‌شده ماده
    final m = await DB.rawFirst('SELECT cost FROM materials WHERE id = ?', [materialId]);
    return (m?['cost'] as num?)?.toDouble() ?? 0;
  }

  // v75-dev بخش ۱: میانگین تاریخی وزنی تولیدات معتبر (status='done').
  // میانگین = SUM(qty_in × unit_price) / SUM(qty_in) — شامل لایه‌های فروخته‌شده.
  // این تابع مخصوص کیک تولیدی است و وضعیت تولید را فیلتر می‌کند.
  static Future<double> cakeHistoricalCost(int materialId) async {
    final rp = await DB.rawFirst(
      "SELECT SUM(b.quantity_in * b.unit_price) / NULLIF(SUM(b.quantity_in), 0) c "
      "FROM stock_batches b "
      "LEFT JOIN productions p ON p.id = b.ref_id "
      "WHERE b.material_id = ? AND b.ref_type = 'production' "
      "  AND (p.id IS NULL OR p.status = 'done') "
      "  AND b.unit_price > 0",
      [materialId]);
    return (rp?['c'] as num?)?.toDouble() ?? 0;
  }

  // ---- جدیدترین قیمت ورود به انبار (آخرین لایه/خرید) ----
  static Future<double> latestUnitPrice(int materialId) async {
    // v75-dev بخش ۱: برای کیک تولیدی (type='finished') باید آخرین لایه‌ی production
    // معتبر (status='done') را بگیریم (حتی اگر فروخته رفته و مانده‌اش 0 است).
    // فیلتر unit_price > 0 در کوئری (نه بعد از انتخاب).
    final m0 = await DB.rawFirst('SELECT type FROM materials WHERE id = ?', [materialId]);
    final mtype = m0?['type'] as String?;
    if (mtype == 'finished') {
      final rp = await DB.rawFirst(
        "SELECT b.unit_price FROM stock_batches b "
        "LEFT JOIN productions p ON p.id = b.ref_id "
        "WHERE b.material_id = ? AND b.ref_type = 'production' "
        "  AND (p.id IS NULL OR p.status = 'done') "
        "  AND b.unit_price > 0 "
        "ORDER BY b.id DESC LIMIT 1",
        [materialId]);
      final vp = (rp?['unit_price'] as num?)?.toDouble();
      if (vp != null && vp > 0) return vp;
    }
    // آخرین لایه‌ای که هنوز موجودی دارد با قیمت > 0
    final r = await DB.rawFirst(
      'SELECT unit_price FROM stock_batches WHERE material_id = ? AND unit_price > 0 ORDER BY id DESC LIMIT 1',
      [materialId]);
    final v = (r?['unit_price'] as num?)?.toDouble();
    if (v != null && v > 0) return v;
    // اگر لایه‌ای نیست، جدیدترین حرکت ورودی با قیمت > 0
    final m2 = await DB.rawFirst(
      "SELECT unit_price FROM stock_movements WHERE material_id = ? AND type = 'in' AND unit_price > 0 ORDER BY id DESC LIMIT 1",
      [materialId]);
    final v2 = (m2?['unit_price'] as num?)?.toDouble();
    if (v2 != null && v2 > 0) return v2;
    // در نهایت بهای ثبت‌شده ماده (اگر > 0)
    final m = await DB.rawFirst('SELECT cost FROM materials WHERE id = ?', [materialId]);
    final mc = (m?['cost'] as num?)?.toDouble() ?? 0;
    return mc > 0 ? mc : 0;
  }

  // v75-dev بخش ۱: بازهزینه‌یابی فرمول فعلی محصول با قیمت‌های فعلی مواد.
  // این تابع فرمول فعلی را می‌خواند و برای هر ماده اولیه، latestUnitPrice (آخرین ورود معتبر)
  // را محاسبه می‌کند (با تبدیل واحد صحیح). دستمزد/سربار فقط اگر داده واقعی > 0 باشد.
  // اگر فرمول یا قیمت قابل محاسبه نباشد، 0 برمی‌گرداند (نه تخمینی).
  static Future<double> cakeCurrentCost(int materialId, {int? recipeId}) async {
    final db = await DB.get();
    // پیدا کردن recipe (فرمول فعلی محصول)
    Map<String, dynamic>? recipe;
    if (recipeId != null) {
      final rows = await db.query('recipes', where: 'id = ?', whereArgs: [recipeId], limit: 1);
      if (rows.isNotEmpty) recipe = rows.first;
    } else {
      // پیدا کردن recipe با نام مطابق با نام ماده
      final matRow = await db.rawQuery(
        'SELECT name FROM materials WHERE id = ?', [materialId]);
      if (matRow.isEmpty) return 0;
      final matName = matRow.first['name'] as String? ?? '';
      final rows = await db.query('recipes',
        where: "name = ? AND is_active = 1", whereArgs: [matName],
        orderBy: 'version DESC', limit: 1);
      if (rows.isNotEmpty) recipe = rows.first;
    }
    if (recipe == null) return 0;
    final servings = (recipe['servings'] as num?)?.toDouble() ?? 1;
    if (servings <= 0) return 0;
    // خواندن recipe_items
    final items = await db.query('recipe_items',
      where: 'recipe_id = ?', whereArgs: [recipe['id']]);
    if (items.isEmpty) return 0;
    double totalCost = 0;
    for (final it in items) {
      final mid = it['material_id'] as int?;
      if (mid == null) continue;
      final qty = (it['quantity'] as num?)?.toDouble() ?? 0;
      final wastePct = (it['waste_percent'] as num?)?.toDouble() ?? 0;
      final effectiveQty = qty * (1 + wastePct / 100);
      // v75-dev بخش ۱: تبدیل واحد از recipe_item.unit_id به واحد پایه ماده.
      final recipeUnitId = it['unit_id'] as int?;
      final matUnitRow = await db.rawQuery(
        'SELECT unit_id FROM materials WHERE id = ?', [mid]);
      final matUnitId = (matUnitRow.isNotEmpty
          ? matUnitRow.first['unit_id'] as int?
          : null);
      final convertedQty = await convertUnit(effectiveQty, recipeUnitId, matUnitId);
      // بهای آخرین ورود معتبر این ماده (با فیلتر price>0)
      final unitCost = mid == materialId
          ? 0  // جلوگیری از محاسبه بازگشتی (ماده = خودش)
          : await latestUnitPrice(mid);
      totalCost += convertedQty * unitCost;
    }
    // اگر servings > 1 (تعداد خروجی فرمول)، بهای هر واحد = totalCost / servings
    return servings > 0 ? totalCost / servings : 0;
  }

  // v75-dev بخش ۱: تبدیل واحد مرکزی.
  // تبدیل qty از fromUnit به toUnit براساس factor و base_id (جدول units).
  // اگر fromUnit یا toUnit null باشد، یا type متفاوت دارند، یا factor نامعتبر،
  // qty بدون تغییر برگردانده می‌شود (با فرض برابری واحدها).
  // فرمول: qty_in_base = qty × factor(from) → qty_in_target = qty_in_base / factor(to).
  static Future<double> convertUnit(double qty, int? fromUnitId, int? toUnitId) async {
    if (qty == 0) return 0;
    if (fromUnitId == null || toUnitId == null) return qty;
    if (fromUnitId == toUnitId) return qty;
    final db = await DB.get();
    final fromRows = await db.query('units', where: 'id = ?', whereArgs: [fromUnitId], limit: 1);
    final toRows = await db.query('units', where: 'id = ?', whereArgs: [toUnitId], limit: 1);
    if (fromRows.isEmpty || toRows.isEmpty) return qty;
    final from = fromRows.first;
    final to = toRows.first;
    final fromType = from['type'] as String?;
    final toType = to['type'] as String?;
    // اگر type واحد متفاوت است (مثلاً mass vs volume)، تبدیل نکن
    if (fromType != toType) return qty;
    final fromFactor = (from['factor'] as num?)?.toDouble() ?? 1;
    final toFactor = (to['factor'] as num?)?.toDouble() ?? 1;
    if (fromFactor <= 0 || toFactor <= 0) return qty;
    // qty در واحد مبدا → مقدار در واحد پایه = qty × fromFactor
    // مقدار در واحد مقصد = (qty × fromFactor) / toFactor
    return qty * fromFactor / toFactor;
  }

  // ---- قدیمی‌ترین قیمت موجود در انبار (جلوی صف FIFO) ----
  static Future<double> oldestUnitPrice(int materialId) async {
    // قدیمی‌ترین لایه‌ای که هنوز موجودی دارد (جلوی صف مصرف FIFO)
    final r = await DB.rawFirst(
      'SELECT unit_price FROM stock_batches WHERE material_id = ? AND quantity_remaining > 0 ORDER BY date ASC, id ASC LIMIT 1',
      [materialId]);
    final v = (r?['unit_price'] as num?)?.toDouble();
    if (v != null && v > 0) return v;
    // اگر لایه‌ای نمانده، قدیمی‌ترین ورود
    final m2 = await DB.rawFirst(
      'SELECT unit_price FROM stock_batches WHERE material_id = ? ORDER BY id ASC LIMIT 1',
      [materialId]);
    final v2 = (m2?['unit_price'] as num?)?.toDouble();
    if (v2 != null && v2 > 0) return v2;
    // در نهایت بهای ثبت‌شده ماده
    final m = await DB.rawFirst('SELECT cost FROM materials WHERE id = ?', [materialId]);
    return (m?['cost'] as num?)?.toDouble() ?? 0;
  }

  // ---- لایه‌های فعال یک ماده (برای نمایش) ----
  static Future<List<Map<String, dynamic>>> activeBatches(int materialId) async {
    return DB.query('stock_batches',
      where: 'material_id = ? AND quantity_remaining > 0',
      whereArgs: [materialId], orderBy: 'date ASC, id ASC');
  }

  // ---- موجودی کل از مجموع لایه‌ها (کنترل یکپارچگی) ----
  static Future<double> batchTotalRemaining(int materialId) async {
    final r = await DB.rawFirst(
      'SELECT COALESCE(SUM(quantity_remaining), 0) c FROM stock_batches WHERE material_id = ?',
      [materialId]);
    return (r?['c'] as num?)?.toDouble() ?? 0;
  }

  // ---- گردش کامل یک ماده (ورود/خروج/مصرف) ----
  static Future<List<Map<String, dynamic>>> materialLedger(int materialId) async {
    return DB.query('stock_movements',
      where: 'material_id = ?', whereArgs: [materialId],
      orderBy: 'date ASC, id ASC');
  }
}
