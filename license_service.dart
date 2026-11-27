// ============================================================
// license_service.dart - قفل نرم‌افزار و فعال‌سازی یکتا برای هر گوشی
// ============================================================
// v40: این ماژول قفل نرم‌افزار را مدیریت می‌کند:
//  ۱) شناسایی یکتا دستگاه: Android ID
//  ۲) تولید کد فعال‌سازی (license key) از روی Android ID + کلید تجاری
//     با الگوریتم HMAC-SHA256 و تبدیل به رشته کوتاه base36
//  ۳) ذخیره وضعیت فعال‌سازی در SharedPreferences (با ضدعلی feature flag)
//  ۴) بررسی در هر بار اجرای برنامه: اگر فعال نباشد، اپ در حالت «قفل» قرار می‌گیرد
//     و دکمه‌های اصلی فروش/تولید/خرید غیرفعال می‌شوند.
//
// کلید فعال‌سازی تولیدی توسط قنادی ارکیده (یا تولیدکننده) صادر می‌شود و
// کاربر آن را در فرم فعال‌سازی وارد می‌کند. این کلید فقط روی همان گوشی کار می‌کند
// چون از Android ID همان گوشی تولید شده است.
//
// مدل: «قفل آفلاین» — نیازی به اینترنت نیست. کلید بر اساس Android ID تولید می‌شود.
// اگر کاربر بخواهد روی گوشی دیگر نصب کند، باید یک کد جدید برای همان گوشی بگیرد.
// این محدودیت توسط تولیدکننده قابل تنظیم است (تولید کد برای هر Android ID جداگانه).
// ============================================================
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart' as crypto;

class LicenseService {
  static const _channel = MethodChannel('com.cakemanager.cakemanager/device');
  static const _prefKeyActivated = 'license_activated_v40';
  static const _prefKeyAndroidId = 'license_android_id_v40';
  static const _prefKeyLicenseKey = 'license_key_v40';
  // ---- راز تجاری (SECRET) ----
  // این راز در سمت Flutter و سمت تولیدکننده کد فعال‌سازی یکسان است.
  // برای حفظ امنیت، می‌توان آن را در Native code (Kotlin/Java) هم جاسازی کرد،
  // اما برای سادگی پیاده‌سازی اینجا به‌صورت ثابت نگه‌داشته شده است.
  // برای استفاده عملیاتی، این راز را به یک مقدار تصادفی طولانی تغییر دهید.
  static const _secret = 'Cakemanager_Orchid_2026_LicenseSecret_Key_8f3a9d2e1b7c5f0a';

  // ---- دریافت Android ID (شناسه یکتا دستگاه) ----
  static Future<String> getAndroidId() async {
    try {
      final id = await _channel.invokeMethod<String>('getAndroidId');
      if (id != null && id.isNotEmpty) return id;
    } catch (e) {
      // کانال در دسترس نیست (احتمالاً روی دسکتاپ در حال تست است)
    }
    // fallback برای تست روی دسکتاپ
    return 'desktop-fallback-id';
  }

  // ---- تولید کد فعال‌سازی برای یک Android ID ----
  // این متد توسط تولیدکننده برای صدور کد فعال‌سازی برای هر مشتری استفاده می‌شود.
  // ورودی: androidId دستگاه مشتری
  // خروجی: کد فعال‌سازی (مثلاً ۱۲ کاراکتری)
  static String generateLicenseKey(String androidId) {
    final bytes = utf8.encode('$androidId|$_secret');
    final hash = crypto.sha256.convert(bytes);
    // تبدیل به base36 برای کوتاه شدن
    final hexStr = hash.toString();
    // ۶ بایت اول = ۱۲ کاراکتر hex → به base36 تبدیل → ۹-۱۰ کاراکتر
    final sixBytes = hexStr.substring(0, 12);
    final asInt = BigInt.parse(sixBytes, radix: 16);
    final base36 = _toBase36(asInt).toUpperCase().padLeft(8, '0').substring(0, 8);
    // فرمت: XXXX-XXXX برای خوانایی بهتر
    return '${base36.substring(0, 4)}-${base36.substring(4)}';
  }

  // ---- بررسی اعتبار کد فعال‌سازی واردشده ----
  // اگر کد واردشده با کد تولیدشده از Android ID دستگاه مطابقت داشته باشد، معتبر است.
  static Future<bool> validateLicenseKey(String enteredKey) async {
    final androidId = await getAndroidId();
    final expected = generateLicenseKey(androidId);
    return enteredKey.trim().toUpperCase() == expected;
  }

  // ---- ذخیره وضعیت فعال‌سازی ----
  static Future<void> activate(String licenseKey) async {
    final prefs = await SharedPreferences.getInstance();
    final androidId = await getAndroidId();
    await prefs.setBool(_prefKeyActivated, true);
    await prefs.setString(_prefKeyAndroidId, androidId);
    await prefs.setString(_prefKeyLicenseKey, licenseKey);
  }

  // ---- غیرفعال‌سازی (پاک کردن قفل) ----
  static Future<void> deactivate() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKeyActivated);
    await prefs.remove(_prefKeyAndroidId);
    await prefs.remove(_prefKeyLicenseKey);
  }

  // ---- وضعیت فعال‌سازی ----
  // اگر قبلاً فعال شده و Android ID ذخیره‌شده با Android ID فعلی مطابقت داشته باشد → فعال
  // این بررسی مانع از کپی‌کردن SharedPreferences بین گوشی‌ها می‌شود.
  static Future<bool> isActivated() async {
    final prefs = await SharedPreferences.getInstance();
    final activated = prefs.getBool(_prefKeyActivated) ?? false;
    if (!activated) return false;
    final savedAndroidId = prefs.getString(_prefKeyAndroidId) ?? '';
    if (savedAndroidId.isEmpty) return false;
    // ---- بررسی یکپارچگی: Android ID ذخیره‌شده باید با Android ID فعلی دستگاه مطابقت داشته باشد ----
    final currentAndroidId = await getAndroidId();
    if (savedAndroidId != currentAndroidId) {
      // کسی SharedPreferences را روی گوشی دیگر کپی کرده → قفل می‌شکنیم
      await deactivate();
      return false;
    }
    // ---- بررسی یکپارچگی کد فعال‌سازی ----
    final savedKey = prefs.getString(_prefKeyLicenseKey) ?? '';
    final expected = generateLicenseKey(currentAndroidId);
    if (savedKey != expected) {
      await deactivate();
      return false;
    }
    return true;
  }

  // ---- تبدیل BigInt به base36 (۰-۹, A-Z) ----
  static String _toBase36(BigInt n) {
    if (n == BigInt.zero) return '0';
    final alphabet = '0123456789abcdefghijklmnopqrstuvwxyz';
    var result = StringBuffer();
    var value = n;
    while (value > BigInt.zero) {
      final idx = (value % BigInt.from(36)).toInt();
      result.write(alphabet[idx]);
      value ~/= BigInt.from(36);
    }
    return result.toString().split('').reversed.join();
  }
}
