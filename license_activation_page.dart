// ============================================================
// license_activation_page.dart - صفحه فعال‌سازی قفل نرم‌افزار
// ============================================================
// v40: این صفحه اولین بار بعد از نصب برنامه نمایش داده می‌شود.
// کاربر باید کد فعال‌سازی (که از تولیدکننده دریافت کرده) را وارد کند.
// کد فقط روی همان گوشی که Android ID آن با کد تولیدی مطابقت داشته باشد، کار می‌کند.
//
// پس از فعال‌سازی موفق، کاربر می‌تواند از تمام قابلیت‌های برنامه استفاده کند.
// قبل از فعال‌سازی، دکمه‌های فروش/تولید/خرید در صفحه اصلی غیرفعال می‌شوند.
//
// برای محدود کردن نصب روی یک گوشی:
//  - کاربر کد دستگاه خود را از طریق «دریافت کد دستگاه» کپی می‌کند
//  - کد را به تولیدکننده می‌دهد
//  - تولیدکننده با ابزار مخصوص، کد فعال‌سازی مخصوص همان Android ID تولید می‌کند
//  - کاربر کد فعال‌سازی را در این صفحه وارد می‌کند
// ============================================================
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/constants.dart';
import '../core/license_service.dart';
import '../core/theme.dart';
import '../widgets/widgets.dart';

class LicenseActivationPage extends StatefulWidget {
  final VoidCallback onActivated;
  const LicenseActivationPage({super.key, required this.onActivated});

  @override State<LicenseActivationPage> createState() => _LicenseActivationPageState();
}

class _LicenseActivationPageState extends State<LicenseActivationPage> {
  final _licenseCtrl = TextEditingController();
  String _androidId = '';
  bool _loading = true;
  bool _validating = false;
  String? _error;

  @override void initState() {
    super.initState();
    _loadAndroidId();
  }

  Future<void> _loadAndroidId() async {
    final id = await LicenseService.getAndroidId();
    if (mounted) setState(() { _androidId = id; _loading = false; });
  }

  Future<void> _activate() async {
    final key = _licenseCtrl.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'کد فعال‌سازی را وارد کنید');
      return;
    }
    setState(() { _validating = true; _error = null; });
    try {
      final valid = await LicenseService.validateLicenseKey(key);
      if (!valid) {
        setState(() { _validating = false; _error = 'کد فعال‌سازی معتبر نیست یا برای این دستگاه صادر نشده است.'; });
        return;
      }
      await LicenseService.activate(key);
      if (mounted) {
        showSuccess(context, 'نرم‌افزار با موفقیت فعال شد');
        widget.onActivated();
      }
    } catch (e) {
      if (mounted) setState(() { _validating = false; _error = 'خطا: $e'; });
    }
  }

  Future<void> _copyAndroidId() async {
    await Clipboard.setData(ClipboardData(text: _androidId));
    if (mounted) showSuccess(context, 'کد دستگاه کپی شد — آن را به تولیدکننده ارسال کنید');
  }

  @override Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: isDark ? const Color(0xFF1A1410) : const Color(0xFFF5EFE6),
        body: SafeArea(
          child: _loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 40),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.moduleColors['store']!.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.lock_outline_rounded, size: 64, color: AppColors.moduleColors['store']),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'فعال‌سازی نرم‌افزار',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.primaryColor),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'برای استفاده از نرم‌افزار، کد فعال‌سازی خود را وارد کنید. این کد فقط روی همین گوشی کار می‌کند.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: Color(0xFF8B7E6A)),
                    ),
                    const SizedBox(height: 28),
                    // ---- کد دستگاه ----
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Icon(Icons.phone_android_rounded, size: 18, color: AppColors.moduleColors['materials']),
                              const SizedBox(width: 6),
                              const Text('کد دستگاه شما (Android ID)', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, fontWeight: FontWeight.w700)),
                            ]),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(color: const Color(0xFFF0E8DA), borderRadius: BorderRadius.circular(6)),
                              child: SelectableText(
                                _androidId,
                                style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF5A4F40)),
                              ),
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _copyAndroidId,
                                icon: const Icon(Icons.copy_rounded, size: 16),
                                label: const Text('کپی کد دستگاه', style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 12)),
                                style: OutlinedButton.styleFrom(foregroundColor: AppColors.moduleColors['materials']!),
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'این کد را به تولیدکننده ارسال کنید تا کد فعال‌سازی مخصوص همین گوشی را دریافت کنید.',
                              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 10, color: Color(0xFFA89880)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // ---- فرم کد فعال‌سازی ----
                    TextField(
                      controller: _licenseCtrl,
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 18, fontWeight: FontWeight.w700, letterSpacing: 2),
                      decoration: InputDecoration(
                        labelText: 'کد فعال‌سازی',
                        hintText: 'XXXX-XXXX',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        prefixIcon: const Icon(Icons.vpn_key_rounded),
                      ),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\-]'))],
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 12, color: AppColors.danger, fontWeight: FontWeight.w700),
                        ),
                      ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: _validating ? null : _activate,
                        icon: _validating
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.check_circle_rounded),
                        label: Text(
                          _validating ? 'در حال بررسی...' : 'فعال‌سازی',
                          style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryColor, foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    // ---- توضیح محدودیت نصب ----
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.warning.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.warning.withOpacity(0.3)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline_rounded, color: AppColors.warning, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'نرم‌افزار فقط روی همین گوشی قابل فعال‌سازی است. در صورت تغییر گوشی، باید کد فعال‌سازی جدیدی برای Android ID جدید دریافت کنید.',
                              style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 11, color: AppColors.warning, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ),
      ),
    );
  }
}
