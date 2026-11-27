// ============================================================
// app_lock_service.dart - قفل ورود به نرم‌افزار (v41)
// ============================================================
// این ماژول ورود به نرم‌افزار را با اثر انگشت یا پین مدیریت می‌کند.
//  - اگر کاربر پین تنظیم کرده، در هر بار اجرای برنامه باید پین را وارد کند
//    یا با اثر انگشت وارد شود.
//  - اگر پین تنظیم نشده، نرم‌افزار بدون قفل باز می‌شود.
//  - وضعیت فعال‌سازی و پین در SharedPreferences ذخیره می‌شود (با hash SHA-256).
//
// تنظیمات:
//  - app_lock_enabled: آیا قفل ورود فعال است؟
//  - app_lock_pin_hash: هش پین (SHA-256) — پین خام ذخیره نمی‌شود
//  - app_lock_use_biometric: آیا از اثر انگشت استفاده شود؟
// ============================================================
import 'dart:convert';
import 'package:crypto/crypto.dart' as crypto;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:local_auth/local_auth.dart';

class AppLockService {
  static const _prefKeyEnabled = 'app_lock_enabled_v41';
  static const _prefKeyPinHash = 'app_lock_pin_hash_v41';
  static const _prefKeyBiometric = 'app_lock_biometric_v41';

  static final LocalAuthentication _auth = LocalAuthentication();

  // ---- آیا قفل ورود فعال است؟ ----
  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefKeyEnabled) ?? false;
  }

  // ---- آیا پین تنظیم شده؟ ----
  static Future<bool> hasPin() async {
    final prefs = await SharedPreferences.getInstance();
    final hash = prefs.getString(_prefKeyPinHash);
    return hash != null && hash.isNotEmpty;
  }

  // ---- آیا استفاده از اثر انگشت فعال است؟ ----
  static Future<bool> isBiometricEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefKeyBiometric) ?? false;
  }

  // ---- آیا دستگاه از اثر انگشت پشتیبانی می‌کند؟ ----
  // v46: دیگر خطاها ساکت بلعیده نمی‌شوند تا علت واقعی غیرفعال بودن اثر انگشت مشخص شود.
  static Future<bool> canCheckBiometrics() async {
    final ok = await _auth.canCheckBiometrics;
    final supported = await _auth.isDeviceSupported();
    return ok && supported;
  }

  // ---- تنظیم پین (ذخیره هش) ----
  // پین باید ۴ رقم باشد.
  static Future<void> setPin(String pin) async {
    if (pin.length != 4 || !RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw Exception('پین باید ۴ رقم باشد');
    }
    final prefs = await SharedPreferences.getInstance();
    final hash = _hashPin(pin);
    await prefs.setString(_prefKeyPinHash, hash);
    await prefs.setBool(_prefKeyEnabled, true);
  }

  // ---- تغییر پین (نیاز به پین قدیمی) ----
  static Future<bool> changePin(String oldPin, String newPin) async {
    if (!await verifyPin(oldPin)) return false;
    await setPin(newPin);
    return true;
  }

  // ---- حذف پین (غیرفعال‌سازی قفل) ----
  static Future<void> disableLock() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefKeyEnabled);
    await prefs.remove(_prefKeyPinHash);
    await prefs.remove(_prefKeyBiometric);
  }

  // ---- فعال/غیرفعال‌کردن اثر انگشت (پین باید قبلاً تنظیم شده باشد) ----
  static Future<void> setBiometric(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKeyBiometric, enabled);
  }

  // ---- تأیید پین واردشده ----
  static Future<bool> verifyPin(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final storedHash = prefs.getString(_prefKeyPinHash);
    if (storedHash == null) return false;
    return _hashPin(pin) == storedHash;
  }

  // ---- احراز هویت با اثر انگشت (v45) ----
  // برمی‌گرداند: true اگر موفق، false اگر کاربر انصراف داد
  // در صورت خطای واقعی سنسور، exception پرتاب می‌کند (به‌جای بلعیدن)
  // تا کاربر پیام دقیق خطا را ببیند.
  static Future<bool> authenticateWithBiometric() async {
    // v45: ابتدا مطمئن شو دستگاه آماده است
    try {
      final canCheck = await _auth.canCheckBiometrics;
      final supported = await _auth.isDeviceSupported();
      if (!canCheck || !supported) {
        throw Exception('دستگاه از اثر انگشت پشتیبانی نمی‌کند یا هیچ اثر انگشتی ثبت نشده است. لطفاً در تنظیمات گوشی اثر انگشت ثبت کنید.');
      }
    } catch (e) {
      // اگر خود بررسی availability خطا داد
      if (e is Exception) rethrow;
      throw Exception('بررسی اثر انگشت ناموفق بود: $e');
    }
    // v45: biometricOnly: true — فقط اثر انگشت/چهره، نه PIN/pattern
    // این مطمئن‌تر است چون بعضی دستگاه‌ها با fallback به device credential مشکل دارند
    return await _auth.authenticate(
      localizedReason: 'برای ورود به نرم‌افزار، اثر انگشت خود را قرار دهید',
      options: const AuthenticationOptions(
        stickyAuth: true,
        biometricOnly: true,
        useErrorDialogs: true,
      ),
    );
  }

  // ---- هش پین با SHA-256 + salt ثابت ----
  // (این هش یک‌طرفه است — از پین نمی‌توان به هش رسید)
  static String _hashPin(String pin) {
    const salt = 'CakeManager_AppLock_2026_Salt_8f3a9d2e1b7c5f0a';
    final bytes = utf8.encode('$pin|$salt');
    return crypto.sha256.convert(bytes).toString();
  }
}
