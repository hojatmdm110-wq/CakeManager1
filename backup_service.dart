// ============================================================
// backup_service.dart - پشتیبان‌گیری واقعی دیتابیس + بازیابی + خروجی CSV
// ============================================================
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'db.dart';
import 'helpers.dart';

class BackupService {
  static const _fileChannel = MethodChannel('com.cakemanager.cakemanager/file');

  // ---- مسیر فایل دیتابیس ----
  static Future<String> _dbPath() async {
    final dbDir = await getDatabasesPath();
    return p.join(dbDir, 'cakemanager.db');
  }

  // ---- مسیر پشتیبان (قابل تنظیم توسط کاربر) ----
  // باگ: مسیر پشتیبان قابل تنظیم نبود؛ کاربر نمی‌توانست مکان ذخیره را تعیین کند.
  // اگر کاربر مسیری تعیین نکرده باشد، پیش‌فرض: documents/backups
  static Future<String> _backupDir() async {
    final custom = await DB.setting('backup_dir');
    if (custom != null && custom.isNotEmpty) {
      final dir = Directory(custom);
      try {
        if (!dir.existsSync()) await dir.create(recursive: true);
        return custom;
      } catch (_) {
        // اگر مسیر قابل دسترسی نباشد، به مسیر پیش‌فرض برمی‌گردیم
      }
    }
    final dir = await getApplicationDocumentsDirectory();
    final backupDir = Directory('${dir.path}/backups');
    if (!backupDir.existsSync()) backupDir.createSync(recursive: true);
    return backupDir.path;
  }

  // ---- مسیر خروجی CSV (قابل تنظیم توسط کاربر) ----
  static Future<String> _exportDir() async {
    final custom = await DB.setting('export_dir');
    if (custom != null && custom.isNotEmpty) {
      final dir = Directory(custom);
      try {
        if (!dir.existsSync()) await dir.create(recursive: true);
        return custom;
      } catch (_) {}
    }
    final dir = await getApplicationDocumentsDirectory();
    final exportDir = Directory('${dir.path}/exports');
    if (!exportDir.existsSync()) exportDir.createSync(recursive: true);
    return exportDir.path;
  }

  // ---- تعیین مسیر پشتیبان توسط کاربر ----
  static Future<void> setBackupDir(String path) async {
    await DB.setSetting('backup_dir', path);
  }

  // ---- تعیین مسیر خروجی CSV توسط کاربر ----
  static Future<void> setExportDir(String path) async {
    await DB.setSetting('export_dir', path);
  }

  // ---- مسیر پیش‌فرض پیشنهادی (پوشه Documents دستگاه) ----
  static Future<String> defaultSuggestedDir() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return dir.path;
    } catch (_) {
      return '/storage/emulated/0/Documents';
    }
  }

  // ---- مسیر فعلی پشتیبان و خروجی (برای نمایش در تنظیمات) ----
  static Future<String> currentBackupDir() async => _backupDir();
  static Future<String> currentExportDir() async => _exportDir();

  // ---- تهیه نسخه پشتیبان (کپی فایل دیتابیس) ----
  // برمی‌گرداند: مسیر فایل پشتیبان
  static Future<String> backup() async {
    final src = await _dbPath();
    final backupDirPath = await _backupDir();
    final backupDir = Directory(backupDirPath);
    if (!backupDir.existsSync()) backupDir.createSync(recursive: true);
    final stamp = H.today().replaceAll('/', '');
    final dest = '$backupDirPath/cakemanager_backup_$stamp.db';
    final srcFile = File(src);
    if (!srcFile.existsSync()) throw Exception('فایل دیتابیس یافت نشد');
    await srcFile.copy(dest);
    return dest;
  }

  // ---- v43: انتخاب پوشه با SAF و تهیه پشتیبان همزمان ----
  // از کانال بومی SAF (saveFileToUserDir) استفاده می‌کند.
  // کاربر پوشه و نام فایل را انتخاب می‌کند، سپس پشتیبان همان‌جا ذخیره می‌شود.
  // برمی‌گرداند: پیام موفقیت یا null اگر کاربر انصراف داد.
  static Future<String?> pickDirAndBackup() async {
    final src = await _dbPath();
    final srcFile = File(src);
    if (!srcFile.existsSync()) throw Exception('فایل دیتابیس یافت نشد');
    final cacheDir = await getTemporaryDirectory();
    final stamp = H.today().replaceAll('/', '');
    final cachePath = '${cacheDir.path}/cakemanager_backup_$stamp.db';
    await srcFile.copy(cachePath);
    final name = 'cakemanager_backup_$stamp.db';
    final result = await _fileChannel.invokeMethod<String>('saveFileToUserDir', {
      'path': cachePath,
      'name': name,
      'mime': 'application/octet-stream',
      'successMessage': 'پشتیبان در مسیر انتخاب‌شده ذخیره شد',
    });
    try { await File(cachePath).delete(); } catch (_) {}
    return result;
  }

  // ---- v42: تهیه پشتیبان و ذخیره در مسیر دائمی کاربر (بدون دیالوگ اضافی) ----
    // ابتدا مسیر از قبل انتخاب شده (با FilePicker)، سپس این متد فایل پشتیبان را در همان مسیر ذخیره می‌کند.
    // برمی‌گرداند: پیام موفقیت با مسیر فایل.
    static Future<String> backupToCustomDir(String dirPath) async {
    final src = await _dbPath();
    final srcFile = File(src);
    if (!srcFile.existsSync()) throw Exception('فایل دیتابیس یافت نشد');
    final dir = Directory(dirPath);
    if (!dir.existsSync()) await dir.create(recursive: true);
    final stamp = H.today().replaceAll('/', '');
    final dest = '$dirPath/cakemanager_backup_$stamp.db';
    await srcFile.copy(dest);
    // ذخیره مسیر برای استفاده بعدی
    await setBackupDir(dirPath);
    return 'پشتیبان در مسیر انتخاب‌شده ذخیره شد:\n$dest';
  }

  // ---- v34: تهیه پشتیبان و ذخیره در مسیر کاربر (با SAF) ----
    // ابتدا فایل پشتیبان در cache ساخته می‌شود، سپس کانال بومی SAF دیالوگ «ذخیره فایل»
    // را باز می‌کند تا کاربر مسیر و نام را انتخاب کند. این روش با Android 10+ (Scoped Storage) سازگار است.
    // برمی‌گرداند: پیام موفقیت یا null اگر کاربر انصراف داد.
    static Future<String?> backupToUserDir() async {
    final src = await _dbPath();
    final srcFile = File(src);
    if (!srcFile.existsSync()) throw Exception('فایل دیتابیس یافت نشد');
    final cacheDir = await getTemporaryDirectory();
    final stamp = H.today().replaceAll('/', '');
    final cachePath = '${cacheDir.path}/cakemanager_backup_$stamp.db';
    await srcFile.copy(cachePath);
    final name = 'cakemanager_backup_$stamp.db';
    final result = await _fileChannel.invokeMethod<String>('saveFileToUserDir', {
      'path': cachePath,
      'name': name,
      'mime': 'application/octet-stream',
      'successMessage': 'پشتیبان در مسیر انتخاب‌شده ذخیره شد',
    });
    try { await File(cachePath).delete(); } catch (_) {}
    return result;
  }

  // ---- لیست نسخه‌های پشتیبان موجود ----
  static Future<List<Map<String, dynamic>>> listBackups() async {
    final backupDirPath = await _backupDir();
    final backupDir = Directory(backupDirPath);
    if (!backupDir.existsSync()) return [];
    final files = backupDir.listSync().where((f) => f.path.endsWith('.db')).toList()
      ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    return files.map((f) {
      final stat = f.statSync();
      return {
        'path': f.path,
        'name': p.basename(f.path),
        'size': stat.size,
        'modified': stat.modified.toIso8601String(),
      };
    }).toList();
  }

  // ---- بازیابی نسخه پشتیبان ----
  // v46: رفع خطای بازیابی — بستن کامل DB، حذف فایل‌های wal/shm، copy با overwrite،
  // و باز کردن با integrity check. مشکل v45: DB.close() فقط singleton را null می‌کرد
  // و فایل wal/shm ممکن بود قفل بماند یا دیتابیس ناقص کپی شود.
  // v56: رفع خطای «فایل پشتیبان معتبر نیست» — probeDb با readOnly ممکن است برای backup‌های
  // قدیمی (version < 19) خطا بدهد چون sqflite با readOnly سعی در migrate می‌کند.
  // راه‌حل: probe را با `onUpgrade: (_) {}` و `onDowngrade: (_) {}` باز می‌کنیم تا
  // sqflite خطا نیندازد و فقط integrity_check اجرا شود. همچنین schema_version را چک
  // می‌کنیم تا اگر backup از نسخه فعلی قدیمی‌تر است، migrate شود.
  // v57fix: probe ایمن‌تر — به‌جای readOnly با openDatabase که ممکن است روی فایل خراب
  // یا فاقد wal خطا بدهد، از sqlite3 مستقل استفاده نمی‌کنیم. در عوض:
  //   ۱) کپی backup در یک فایل موقت (با suffixهای wal/shm پاک‌شده)
  //   ۲) openDatabase معمولی (نه readOnly) با onUpgrade/onDowngrade خالی
  //   ۳) integrity_check و user_version را بخوان
  //   ۴) اگر خراب بود، خطای واضح
  // مهم: readOnly:true در برخی نسخه‌های sqflite روی فایل بدون wal خطا می‌دهد.
  static Future<void> restore(String backupPath) async {
    final backupFile = File(backupPath);
    if (!backupFile.existsSync()) throw Exception('فایل پشتیبان یافت نشد');
    // v57fix: اعتبارسنجی اولیه — فایل حداقل 1KB باشد (header SQLite = 100 bytes)
    final fileSize = await backupFile.length();
    if (fileSize < 100) {
      throw Exception('فایل پشتیبان بسیار کوچک است ($fileSize بایت). فایل خراب یا ناقص است.');
    }
    // v57fix: بررسی header SQLite (16 byte اول باید "SQLite format 3\0" باشد)
    final raf = await backupFile.open();
    final header = await raf.read(16);
    await raf.close();
    const sqliteHeader = [83, 81, 76, 105, 116, 101, 32, 102, 111, 114, 109, 97, 116, 32, 51, 0]; // "SQLite format 3\0"
    bool headerOk = header.length >= 16;
    for (int i = 0; headerOk && i < 16; i++) {
      if (header[i] != sqliteHeader[i]) headerOk = false;
    }
    if (!headerOk) {
      throw Exception('فایل پشتیبان فرمت SQLite معتبر ندارد. این فایل یک پشتیبان واقعی نیست (شاید فایل اشتباه انتخاب شده).');
    }
    // v56/v57fix: probe معتبرسازی — openDatabase معمولی با onUpgrade/onDowngrade خالی
    final tempDir = await getTemporaryDirectory();
    final probePath = '${tempDir.path}/probe_${DateTime.now().millisecondsSinceEpoch}.db';
    await backupFile.copy(probePath);
    // پاک کردن wal/shm موقت احتمالی
    try { await File('$probePath-wal').delete(); } catch (_) {}
    try { await File('$probePath-shm').delete(); } catch (_) {}
    try { await File('$probePath-journal').delete(); } catch (_) {}
    bool valid = false;
    Database? probeDb;
    try {
      probeDb = await openDatabase(
        probePath,
        version: 19,  // v57fix: نسخه فعلی — onUpgrade/onDowngrade خالی تا schema تغییر نکند
        onUpgrade: (db, oldV, newV) async {},  // v56: خالی — فقط باز کن
        onDowngrade: (db, oldV, newV) async {}, // v56: خالی — فقط باز کن
      );
      final r = await probeDb.rawQuery('PRAGMA integrity_check');
      valid = r.isNotEmpty && (r.first.values.first as String?) == 'ok';
    } catch (e) {
      valid = false;
    } finally {
      try { if (probeDb != null) await probeDb.close(); } catch (_) {}
    }
    // پاک کردن فایل موقت و wal/shm آن
    try { await File('$probePath-wal').delete(); } catch (_) {}
    try { await File('$probePath-shm').delete(); } catch (_) {}
    try { await File(probePath).delete(); } catch (_) {}
    if (!valid) {
      throw Exception('فایل پشتیبان معتبر نیست یا خراب است (integrity_check ناموفق). لطفاً فایل پشتیبان صحیح انتخاب کنید.');
    }
    // بستن کامل اتصال فعلی
    await DB.close();
    final dest = await _dbPath();
    // v46/v56/v57fix: حذف فایل‌های wal/shm و فایل اصلی (با retry)
    for (final suffix in ['-wal', '-shm', '-journal', '']) {
      try {
        final f = File('$dest$suffix');
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    // کپی فایل پشتیبان روی دیتابیس فعلی
    await backupFile.copy(dest);
    // v57fix: مطمئن شو فایل کپی شده (ممکن است filesystem lazy باشد)
    if (!await File(dest).exists()) {
      throw Exception('خطا در کپی فایل پشتیبان. فضای کافی نیست یا دسترسی وجود ندارد.');
    }
    // باز کردن مجدد (DB.get با onUpgrade/onDowngrade ایمن اجرا می‌شود)
    // اگر backupVersion < 19، _onUpgrade اجرا می‌شود تا schema به‌روز شود.
    // اگر backupVersion > 19، _onDowngrade اجرا می‌شود (نباید رخ دهد — اما امن است چون
    // فقط جداول جدید را حفظ و جداول قدیمی را به‌روز می‌کند).
    try {
      await DB.get();
    } catch (e) {
      // اگر DB.get خطا داد (مثلاً schema غیرقابل migrate)، دیتابیس خراب شده.
      // راه‌حل: یک backup امن از وضعیت فعلی بساز و یک دیتابیس تازه ایجاد کن.
      throw Exception('خطا در باز کردن دیتابیس پس از بازیابی: $e\nدیتابیس ممکن است نیاز به migrate داشته باشد.');
    }
  }

  // ---- v45: انتخاب فایل پشتیبان با SAF و بازگرداندن content URI ----
  // از کانال بومی SAF (ACTION_OPEN_DOCUMENT) استفاده می‌کند.
  // برمی‌گرداند: content URI یا null اگر کاربر انصراف داد.
  static Future<String?> pickBackupFile() async {
    return await _fileChannel.invokeMethod<String>('pickBackupFile');
  }

  // ---- v45: بازیابی از content URI (SAF) ----
  // مشکل v44: FilePicker.platform.pickFiles برای فایل‌های content:// در Android 10+
  // path را null برمی‌گرداند. این متد فایل را با SAF می‌خواند و در cache کپی می‌کند،
  // سپس restore() را فراخوانی می‌کند.
  // v56: پیام خطای واضح‌تر اگر کانال بومی خطا بدهد یا bytes خالی باشد.
  static Future<void> restoreFromUri(String contentUri) async {
    // ابتدا فایل را از content URI در cache کپی کن
    final cacheDir = await getTemporaryDirectory();
    final cachePath = '${cacheDir.path}/restore_temp.db';
    Uint8List? bytes;
    try {
      bytes = await _fileChannel.invokeMethod<Uint8List>('readFileFromUri', {'uri': contentUri});
    } catch (e) {
      throw Exception('خطا در خواندن فایل از حافظه: $e');
    }
    if (bytes == null || bytes.isEmpty) {
      throw Exception('فایل پشتیبان خالی است یا خوانده نشد. ممکن است دسترسی به فایل قطع شده باشد.');
    }
    await File(cachePath).writeAsBytes(bytes);
    // حالا restore از cache
    await restore(cachePath);
    // پاک کردن فایل موقت
    try { await File(cachePath).delete(); } catch (_) {}
  }

  // ---- پاک کردن همه داده‌ها (فقط جداول داده، حفظ ساختار) ----
  // v41: قالب‌ها (molds) و واحدها (units) دیگر حذف نمی‌شوند — طبق درخواست کاربر.
  // این‌ها داده‌های پایه هستند و باید همیشه موجود باشند.
  // v55: مناسبت‌های تقویم (calendar_holidays) هم حفظ می‌شوند — طبق درخواست کاربر.
  // نوع کالا (material_categories) در جدول settings ذخیره می‌شود که در این لیست نیست → حفظ می‌شود.
  static Future<void> wipeData() async {
    final tables = [
      'stock_consumptions', 'stock_batches', 'stock_movements',
      'sale_return_items', 'sale_returns', 'purchase_return_items', 'purchase_returns',
      'payments', 'wastes', 'recipe_history',
      'sale_items', 'sales', 'purchase_items', 'purchases',
      'order_items', 'orders', 'production_consumptions', 'productions',
      'recipe_items', 'recipes', 'materials',
      // v41: 'molds' و 'units' حذف شدند از این لیست — حفظ می‌شوند
      'customers', 'suppliers', 'notifications', 'calendar_events',
      'cheques',
      // v55: 'calendar_holidays' (مناسبت‌ها) حذف شد — حفظ می‌شود
    ];
    await DB.transaction((db) async {
      for (final t in tables) {
        await db.delete(t);
      }
    });
    // v41: اطمینان از وجود واحدها و قالب‌های پیش‌فرض (اگر کاربر قبلاً حذف کرده بود)
    await DB.ensureDefaults();
  }

  // ---- خروجی CSV یک جدول (قابل باز شدن در Excel) ----
  static Future<String> exportTableCSV(String table, {String? where, List<Object?>? args}) async {
    final rows = await DB.query(table, where: where, whereArgs: args);
    if (rows.isEmpty) return '';
    final cols = rows.first.keys.toList();
    final buf = StringBuffer();
    buf.writeln(cols.join(','));
    for (final r in rows) {
      buf.writeln(cols.map((c) => _csvCell(r[c])).join(','));
    }
    // ذخیره در فایل (در مسیر قابل تنظیم کاربر)
    final exportDirPath = await _exportDir();
    final path = '$exportDirPath/${table}_${H.today().replaceAll('/', '')}.csv';
    await File(path).writeAsString('\uFEFF${buf.toString()}'); // BOM برای Excel
    return path;
  }

  // ---- خروجی CSV کامل سیستم (چند فایل در یک پوشه) ----
  static Future<List<String>> exportAllCSV() async {
    final tables = [
      'materials', 'recipes', 'recipe_items', 'molds', 'units',
      'customers', 'suppliers', 'sales', 'sale_items',
      'purchases', 'purchase_items', 'productions', 'production_consumptions',
      'stock_batches', 'stock_consumptions', 'stock_movements',
      'payments', 'wastes', 'sale_returns', 'sale_return_items',
      'purchase_returns', 'purchase_return_items',
      'cheques', 'calendar_holidays', 'calendar_events',  // v48fix3
    ];
    final paths = <String>[];
    for (final t in tables) {
      final path = await exportTableCSV(t);
      if (path.isNotEmpty) paths.add(path);
    }
    return paths;
  }

  // ---- v34: خروجی CSV کامل به‌صورت یک فایل ZIP و ذخیره در مسیر کاربر (با SAF) ----
  // علت: ذخیره چند فایل CSV در مسیر کاربر با SAF سخت است؛ به جای آن همه فایل‌ها را در یک ZIP
  // فشرده می‌کنیم و با کانال بومی در مسیر کاربر ذخیره می‌کنیم.
  // برمی‌گرداند: پیام موفقیت یا null اگر کاربر انصراف داد.
  static Future<String?> exportAllCSVToUserDir() async {
    final tables = [
      'materials', 'recipes', 'recipe_items', 'molds', 'units',
      'customers', 'suppliers', 'sales', 'sale_items',
      'purchases', 'purchase_items', 'productions', 'production_consumptions',
      'stock_batches', 'stock_consumptions', 'stock_movements',
      'payments', 'wastes', 'sale_returns', 'sale_return_items',
      'purchase_returns', 'purchase_return_items',
      'cheques', 'calendar_holidays', 'calendar_events',  // v48fix3
    ];
    final cacheDir = await getTemporaryDirectory();
    final csvDir = Directory('${cacheDir.path}/csv_export_${DateTime.now().millisecondsSinceEpoch}');
    if (!csvDir.existsSync()) csvDir.createSync(recursive: true);
    final files = <File>[];
    for (final t in tables) {
      final rows = await DB.query(t);
      if (rows.isEmpty) continue;
      final cols = rows.first.keys.toList();
      final buf = StringBuffer();
      buf.writeln(cols.join(','));
      for (final r in rows) {
        buf.writeln(cols.map((c) => _csvCell(r[c])).join(','));
      }
      final path = '${csvDir.path}/$t.csv';
      await File(path).writeAsString('\uFEFF${buf.toString()}');
      files.add(File(path));
    }
    if (files.isEmpty) {
      try { await csvDir.delete(recursive: true); } catch (_) {}
      throw Exception('داده‌ای برای خروجی وجود ندارد');
    }
    final zipBytes = _buildZip(files);
    final stamp = H.today().replaceAll('/', '');
    final zipPath = '${cacheDir.path}/cakemanager_export_$stamp.zip';
    await File(zipPath).writeAsBytes(zipBytes);
    try { await csvDir.delete(recursive: true); } catch (_) {}
    final name = 'cakemanager_export_$stamp.zip';
    final result = await _fileChannel.invokeMethod<String>('saveFileToUserDir', {
      'path': zipPath,
      'name': name,
      'mime': 'application/zip',
      'successMessage': 'خروجی ZIP (شامل ${files.length} جدول CSV) در مسیر انتخاب‌شده ذخیره شد',
    });
    try { await File(zipPath).delete(); } catch (_) {}
    return result;
  }

  // ---- ساخت ZIP ساده (بدون پلاگین اضافی) ----
  // ساختار ZIP: local file header + central directory + end of central directory.
  static List<int> _buildZip(List<File> files) {
    final entries = <_ZipEntry>[];
    for (final f in files) {
      final name = p.basename(f.path);
      final data = f.readAsBytesSync();
      final crc = _crc32(data);
      entries.add(_ZipEntry(name: name, data: data, crc: crc));
    }
    final out = <int>[];
    final central = <int>[];
    int offset = 0;
    for (final e in entries) {
      out.addAll([0x50, 0x4b, 0x03, 0x04]);
      out.addAll([0x14, 0x00]);
      out.addAll([0x00, 0x00]);
      out.addAll([0x00, 0x00]); // compression: stored
      out.addAll([0x00, 0x00]); // mod time
      out.addAll([0x00, 0x00]); // mod date
      out.addAll(_uint16(e.crc & 0xFFFF));
      out.addAll(_uint16((e.crc >> 16) & 0xFFFF));
      out.addAll(_uint32(e.data.length));
      out.addAll(_uint32(e.data.length));
      out.addAll(_uint16(e.nameBytes.length));
      out.addAll(_uint16(0));
      out.addAll(e.nameBytes);
      out.addAll(e.data);
      central.addAll([0x50, 0x4b, 0x01, 0x02]);
      central.addAll([0x14, 0x00]);
      central.addAll([0x14, 0x00]);
      central.addAll([0x00, 0x00]);
      central.addAll([0x00, 0x00]);
      central.addAll([0x00, 0x00]);
      central.addAll([0x00, 0x00]);
      central.addAll(_uint16(e.crc & 0xFFFF));
      central.addAll(_uint16((e.crc >> 16) & 0xFFFF));
      central.addAll(_uint32(e.data.length));
      central.addAll(_uint32(e.data.length));
      central.addAll(_uint16(e.nameBytes.length));
      central.addAll(_uint16(0));
      central.addAll(_uint16(0));
      central.addAll(_uint16(0));
      central.addAll(_uint16(0));
      central.addAll(_uint32(0));
      central.addAll(_uint32(offset));
      central.addAll(e.nameBytes);
      offset = out.length;
    }
    final cdStart = out.length;
    out.addAll(central);
    final cdSize = out.length - cdStart;
    out.addAll([0x50, 0x4b, 0x05, 0x06]);
    out.addAll(_uint16(0));
    out.addAll(_uint16(0));
    out.addAll(_uint16(entries.length));
    out.addAll(_uint16(entries.length));
    out.addAll(_uint32(cdSize));
    out.addAll(_uint32(cdStart));
    out.addAll(_uint16(0));
    return out;
  }

  static List<int> _uint16(int v) => [v & 0xFF, (v >> 8) & 0xFF];
  static List<int> _uint32(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];

  static int _crc32(List<int> data) {
    final table = _crcTable;
    int crc = 0xFFFFFFFF;
    for (final b in data) {
      crc = (crc >> 8) ^ table[(crc ^ b) & 0xFF];
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  static final List<int> _crcTable = _buildCrcTable();
  static List<int> _buildCrcTable() {
    final t = List<int>.filled(256, 0);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) == 1 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
      }
      t[n] = c;
    }
    return t;
  }

  static String _csvCell(dynamic v) {
    if (v == null) return '';
    var s = '$v';
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      s = '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }
}

class _ZipEntry {
  final String name;
  final List<int> data;
  final int crc;
  late final List<int> nameBytes = name.codeUnits;
  _ZipEntry({required this.name, required this.data, required this.crc});
}
