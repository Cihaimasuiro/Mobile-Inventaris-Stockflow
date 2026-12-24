import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/auth/otp_verification_screen.dart';
import 'package:stokflow/presentation/shared/back_navigation.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';
import 'package:stokflow/presentation/shared/motion.dart';

/// Layar Lupa & Reset Kata Sandi berbasis OTP (PRD Fase 2: FR-26, Section 13.6).
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _identifier = TextEditingController();
  final _otpCode = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();

  Timer? _cooldownTimer;
  int _cooldownSeconds = 0;
  bool _otpSent = false;
  bool _showPassword = false;
  bool _submitting = false;
  Map<String, String> _fieldErrors = const {};
  String? _formError;
  String? _infoMessage;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _identifier.dispose();
    _otpCode.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  void _clearError(String key) {
    if (!_fieldErrors.containsKey(key) && _formError == null) return;
    setState(() {
      _fieldErrors = Map<String, String>.of(_fieldErrors)..remove(key);
      _formError = null;
    });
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

  Future<void> _sendOtp() async {
    final dest = _identifier.text.trim();
    if (dest.isEmpty || !looksLikeEmailOrPhone(dest)) {
      setState(() {
        _fieldErrors = {'destination': 'Masukkan email atau nomor HP yang valid.'};
        _formError = null;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _fieldErrors = const {};
      _formError = null;
      _infoMessage = null;
    });
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .sendOtp(destination: dest, purpose: OtpPurpose.resetPassword);
      if (!mounted) return;
      setState(() {
        _otpSent = true;
        _infoMessage = 'Kode OTP dikirim ke ${maskOtpDestination(result.destination)} (berlaku 5 menit).';
      });
      _startCooldown(result.cooldownSeconds);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formError = messageOf(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitReset() async {
    final dest = _identifier.text.trim();
    final code = _otpCode.text.trim();
    final password = _newPassword.text;
    final confirm = _confirmPassword.text;

    final errors = <String, String>{
      if (!RegExp(r'^\d{6}$').hasMatch(code)) 'code': 'Masukkan 6 digit kode OTP.',
      if (password.length < 6) 'newPassword': 'Kata sandi baru minimal 6 karakter.',
      if (confirm != password) 'confirmPassword': 'Konfirmasi kata sandi tidak cocok.',
    };
    if (errors.isNotEmpty) {
      setState(() {
        _fieldErrors = errors;
        _formError = null;
      });
      return;
    }

    setState(() {
      _submitting = true;
      _fieldErrors = const {};
      _formError = null;
    });
    try {
      await ref.read(authRepositoryProvider).resetPasswordWithOtp(destination: dest, code: code, newPassword: password);
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Kata sandi berhasil diperbarui. Silakan masuk kembali.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      popOrGo(context, AppRoutes.login);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formError = messageOf(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        leading: BackButton(onPressed: () => popOrGo(context, AppRoutes.login)),
        title: const Text('Lupa Kata Sandi'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(kCardRadius),
                border: Border.all(color: AppColors.line),
              ),
              child: Text(
                _otpSent
                    ? 'Masukkan kode OTP 6 digit yang dikirim ke ${maskOtpDestination(_identifier.text)} beserta kata sandi baru Anda.'
                    : 'Masukkan email atau nomor HP terdaftar untuk menerima kode OTP reset kata sandi.',
                style: const TextStyle(fontSize: 13, color: AppColors.muted, height: 1.4),
              ),
            ),
            const SizedBox(height: 16),
            if (_formError != null) ...[
              FormErrorBanner(key: const Key('forgot-error-banner'), message: _formError!),
              const SizedBox(height: 12),
            ],
            if (_infoMessage != null) ...[
              Container(
                key: const Key('forgot-info-banner'),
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
            if (!_otpSent) ...[
              const Text(
                'Email atau Nomor HP',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('forgot-identifier'),
                controller: _identifier,
                enabled: !_submitting,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                onChanged: (_) => _clearError('destination'),
                onSubmitted: (_) => _sendOtp(),
                decoration: InputDecoration(
                  hintText: '0812-3456-7890 atau email',
                  errorText: _fieldErrors['destination'],
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('forgot-send-otp'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                ),
                onPressed: _submitting ? null : _sendOtp,
                child: MorphingButtonContent(loading: _submitting, label: 'Kirim Kode OTP'),
              ),
            ] else ...[
              const Text(
                'Kode OTP (6 digit)',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('forgot-otp-code'),
                controller: _otpCode,
                enabled: !_submitting,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 6,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                onChanged: (_) => _clearError('code'),
                decoration: InputDecoration(hintText: '000000', errorText: _fieldErrors['code']),
              ),
              const SizedBox(height: 14),
              const Text(
                'Kata Sandi Baru',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('forgot-new-password'),
                controller: _newPassword,
                enabled: !_submitting,
                obscureText: !_showPassword,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _clearError('newPassword'),
                decoration: InputDecoration(
                  hintText: 'Minimal 6 karakter',
                  errorText: _fieldErrors['newPassword'],
                  suffixIcon: TextButton(
                    style: TextButton.styleFrom(minimumSize: const Size(kMinTouchTarget, kMinTouchTarget)),
                    onPressed: () => setState(() => _showPassword = !_showPassword),
                    child: Text(_showPassword ? 'Tutup' : 'Lihat', style: const TextStyle(fontSize: 12.5)),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Ulangi Kata Sandi Baru',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('forgot-confirm-password'),
                controller: _confirmPassword,
                enabled: !_submitting,
                obscureText: !_showPassword,
                textInputAction: TextInputAction.done,
                onChanged: (_) => _clearError('confirmPassword'),
                onSubmitted: (_) => _submitReset(),
                decoration: InputDecoration(
                  hintText: 'Masukkan ulang kata sandi baru',
                  errorText: _fieldErrors['confirmPassword'],
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('forgot-submit'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                ),
                onPressed: _submitting ? null : _submitReset,
                child: MorphingButtonContent(loading: _submitting, label: 'Simpan Kata Sandi Baru'),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton(
                    key: const Key('forgot-change-destination'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _submitting
                        ? null
                        : () {
                            _cooldownTimer?.cancel();
                            setState(() {
                              _otpSent = false;
                              _cooldownSeconds = 0;
                              _otpCode.clear();
                              _formError = null;
                              _infoMessage = null;
                              _fieldErrors = const {};
                            });
                          },
                    child: const Text('Ubah Tujuan', style: TextStyle(fontSize: 13)),
                  ),
                  TextButton(
                    key: const Key('forgot-resend-otp'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: (_submitting || _cooldownSeconds > 0) ? null : _sendOtp,
                    child: Text(
                      _cooldownSeconds > 0 ? 'Kirim ulang (${_cooldownSeconds}d)' : 'Kirim Ulang OTP',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
