// ============================================================
// lock_screen_page.dart - صفحه قفل ورود با اثر انگشت/پین (v41)
// ============================================================
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/app_lock_service.dart';
import '../core/constants.dart';
import '../core/theme.dart';

class LockScreenPage extends StatefulWidget {
  final VoidCallback onUnlocked;
  const LockScreenPage({super.key, required this.onUnlocked});
  @override State<LockScreenPage> createState() => _LockScreenPageState();
}

class _LockScreenPageState extends State<LockScreenPage> {
  String _enteredPin = '';
  String _error = '';
  bool _loading = false;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;

  @override void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final bio = await AppLockService.canCheckBiometrics();
    final bioEnabled = await AppLockService.isBiometricEnabled();
    if (mounted) {
      setState(() {
        _biometricAvailable = bio;
        _biometricEnabled = bioEnabled;
      });
      // اگر اثر انگشت فعال است، خودکار احراز هویت کن
      if (bio && bioEnabled) {
        _tryBiometric();
      }
    }
  }

  Future<void> _tryBiometric() async {
    setState(() { _loading = true; _error = ''; });
    try {
      final ok = await AppLockService.authenticateWithBiometric();
      if (ok) {
        widget.onUnlocked();
        return;
      }
      // v45: اگر کاربر انصراف داد یا اثر انگشت مطابقت نداشت، پیام واضح
      if (mounted) setState(() => _error = 'اثر انگشت مطابقت نداشت یا انصراف دادید. پین را وارد کنید.');
    } catch (e) {
      if (mounted) setState(() => _error = 'خطا در خواندن اثر انگشت: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onDigitPressed(String digit) {
    if (_enteredPin.length >= 4) return;
    setState(() {
      _enteredPin += digit;
      _error = '';
    });
    if (_enteredPin.length == 4) {
      _verifyPin();
    }
  }

  Future<void> _verifyPin() async {
    setState(() { _loading = true; });
    final ok = await AppLockService.verifyPin(_enteredPin);
    setState(() { _loading = false; });
    if (ok) {
      widget.onUnlocked();
    } else {
      setState(() {
        _error = 'پین اشتباه است';
        _enteredPin = '';
      });
    }
  }

  void _onDelete() {
    if (_enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _error = '';
    });
  }

  @override Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppTheme.primaryColor,
        body: SafeArea(child: Column(children: [
          const Spacer(flex: 2),
          // ---- لوگو و عنوان ----
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.18),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.cake_rounded, color: Colors.white, size: 56),
          ),
          const SizedBox(height: 16),
          const Text('دستیار قنادی ارکیده',
            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 6),
          const Text('برای ورود پین خود را وارد کنید',
            style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, color: Colors.white70)),
          const SizedBox(height: 28),
          // ---- نمایش نقاط پین ----
          Row(mainAxisAlignment: MainAxisAlignment.center, children: List.generate(4, (i) {
            final filled = i < _enteredPin.length;
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 8),
              width: 18, height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: filled ? Colors.white : Colors.transparent,
                border: Border.all(color: Colors.white, width: 2),
              ),
            );
          })),
          const SizedBox(height: 16),
          // ---- خطای پین ----
          SizedBox(height: 24, child: _error.isEmpty
            ? const SizedBox()
            : Text(_error, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, color: Colors.white, fontWeight: FontWeight.w700))),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(padding: EdgeInsets.all(8), child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)))
          else ...[
            // ---- کیپد اعداد ----
            _buildKeypad(),
            const SizedBox(height: 20),
            // ---- دکمه اثر انگشت (اگر موجود و فعال است) ----
            if (_biometricAvailable && _biometricEnabled)
              TextButton.icon(
                onPressed: _tryBiometric,
                icon: const Icon(Icons.fingerprint_rounded, color: Colors.white, size: 28),
                label: const Text('ورود با اثر انگشت',
                  style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
          ],
          const Spacer(flex: 1),
        ]),
        ),
      ),
    );
  }

  Widget _buildKeypad() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 30),
      child: Column(children: [
        for (final row in [['1','2','3'], ['4','5','6'], ['7','8','9'], ['', '0', 'del']]) ...[
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (final d in row)
              if (d.isEmpty)
                const SizedBox(width: 64, height: 64)
              else if (d == 'del')
                _keyButton(Icons.backspace_rounded, _onDelete, isIcon: true)
              else
                _keyButton(d, () => _onDigitPressed(d)),
          ]),
          const SizedBox(height: 12),
        ],
      ]),
    );
  }

  Widget _keyButton(dynamic label, VoidCallback onTap, {bool isIcon = false}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(32),
      child: Container(
        width: 64, height: 64,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.15),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withOpacity(0.3), width: 1),
        ),
        child: Center(child: isIcon
          ? Icon(label as IconData, color: Colors.white, size: 24)
          : Text(label as String, style: const TextStyle(fontFamily: 'Vazirmatn', fontSize: 26, fontWeight: FontWeight.w700, color: Colors.white))),
      ),
    );
  }
}
