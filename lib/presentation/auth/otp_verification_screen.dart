import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';
import 'package:stokflow/presentation/shared/motion.dart';

/// Menyamarkan tujuan OTP agar aman ditampilkan di layar (mis. `bu***@toko.id` atau `0812****890`).
String maskOtpDestination(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '-';
  final atIndex = trimmed.indexOf('@');
  if (atIndex > 0) {
    final local = trimmed.substring(0, atIndex);
    final domain = trimmed.substring(atIndex);
    final keep = local.length <= 2 ? 1 : 2;
    return '${local.substring(0, keep)}***$domain';
  }
  if (trimmed.length > 7) {
    return '${trimmed.substring(0, 4)}****${trimmed.substring(trimmed.length - 3)}';
  }
  return trimmed;
}

/// Layar Verifikasi OTP Registrasi (PRD Fase 2: FR-23, FR-24, FR-25, Section 13.6).
/// Router menahan akun yang belum terverifikasi (`!session.isVerified`) di layar ini hingga OTP valid.
class OtpVerificationScreen extends ConsumerStatefulWidget {
  const OtpVerificationScreen({super.key});

  @override
  ConsumerState<OtpVerificationScreen> createState() => _OtpVerificationScreenState();
}

class _OtpVerificationScreenState extends ConsumerState<OtpVerificationScreen> {
  final _code = TextEditingController();
  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  bool _verifying = false;
  bool _resending = false;
  String? _fieldError;
  String? _formError;
  String? _infoMessage;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    if (seconds <= 0) {
      setState(() => _cooldownSeconds = 0);
      return;
    }
    setState(() => _cooldownSeconds = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds--);
      }
    });
  }

  Future<void> _verify(String destination) async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _fieldError = 'Masukkan 6 digit kode OTP.';
        _formError = null;
      });
      return;
    }

    setState(() {
      _verifying = true;
      _fieldError = null;
      _formError = null;
    });
    try {
      await ref.read(authRepositoryProvider).verifyRegistrationOtp(destination: destination, code: code);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _fieldError = e.fieldErrors['code'];
        _formError = e.fieldErrors['code'] == null ? e.message : null;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formError = messageOf(e));
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _resend(String destination) async {
    if (_resending || _cooldownSeconds > 0) return;
    setState(() {
      _resending = true;
      _formError = null;
      _infoMessage = null;
    });
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .sendOtp(destination: destination, purpose: OtpPurpose.register);
      if (!mounted) return;
      setState(() => _infoMessage = 'Kode OTP baru dikirim ke ${maskOtpDestination(result.destination)}.');
      _startCooldown(result.cooldownSeconds);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formError = messageOf(e));
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  Future<void> _logout() async {
    if (_verifying) return;
    await ref.read(authRepositoryProvider).logout();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final destination = session?.identifier?.trim() ?? '';
    final channel = OtpChannel.fromDestination(destination);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('Verifikasi Akun'), automaticallyImplyLeading: false),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(kCardRadius),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Masukkan Kode OTP 6 Digit',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Kode verifikasi dikirim melalui ${channel.label} ke ${maskOtpDestination(destination)}. '
                    'Berlaku 5 menit dan hanya dapat dipakai satu kali.',
                    key: const Key('otp-destination-summary'),
                    style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_formError != null) ...[
              FormErrorBanner(key: const Key('otp-error-banner'), message: _formError!),
              const SizedBox(height: 12),
            ],
            if (_infoMessage != null) ...[
              Container(
                key: const Key('otp-info-banner'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(kRadius),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                ),
                child: Text(
                  _infoMessage!,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.primaryText),
                ),
              ),
              const SizedBox(height: 12),
            ],
            const Text(
              'Kode OTP',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('otp-code-input'),
              controller: _code,
              enabled: !_verifying,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              textInputAction: TextInputAction.done,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 8,
                color: AppColors.ink,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
              onChanged: (_) {
                if (_fieldError != null || _formError != null) {
                  setState(() {
                    _fieldError = null;
                    _formError = null;
                  });
                }
              },
              onSubmitted: (_) => _verify(destination),
              decoration: InputDecoration(
                hintText: '000000',
                hintStyle: const TextStyle(letterSpacing: 8, color: AppColors.subtle),
                errorText: _fieldError,
                errorMaxLines: 2,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              key: const Key('otp-verify-button'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: _verifying ? null : () => _verify(destination),
              child: MorphingButtonContent(loading: _verifying, label: 'Verifikasi & Masuk'),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  key: const Key('otp-resend-button'),
                  style: TextButton.styleFrom(minimumSize: const Size(kMinTouchTarget, kMinTouchTarget)),
                  onPressed: (_resending || _cooldownSeconds > 0 || destination.isEmpty)
                      ? null
                      : () => _resend(destination),
                  child: Text(
                    _cooldownSeconds > 0 ? 'Kirim ulang (${_cooldownSeconds}d)' : 'Kirim Ulang Kode OTP',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('otp-logout-button'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.muted,
                minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
              ),
              onPressed: _verifying ? null : _logout,
              child: const Text('Keluar / Ganti Akun', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }
}
