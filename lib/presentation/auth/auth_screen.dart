import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/router/app_router.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/core/theme/app_theme.dart';
import 'package:stokflow/core/utils/transaction_number.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';
import 'package:stokflow/presentation/shared/motion.dart';
import 'package:stokflow/presentation/shared/stokflow_logo.dart';

/// Layar 01: Masuk dan Daftar Baru (+ buat toko). FR-01 sampai FR-03.
/// Setelah sukses, navigasi dilakukan auth guard di router (sesi berubah), bukan di sini.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

enum _Mode { login, register }

/// Pilihan jenis usaha UMKM saat registrasi (PRD Sec 7 & 13.1).
const List<(String value, String label)> kBusinessTypes = [
  ('ritel', 'Ritel / Kelontong'),
  ('fnb', 'Kuliner / F&B'),
  ('grosir', 'Grosir / Agen'),
  ('fashion', 'Fashion & Aksesoris'),
  ('bangunan', 'Bangunan & Elektronik'),
  ('lainnya', 'Lainnya'),
];

/// Email (ada `@` dan domain) atau nomor HP (9-15 digit; spasi, `-`, `+` diabaikan).
bool looksLikeEmailOrPhone(String raw) {
  final v = raw.trim();
  if (v.contains('@')) return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v);
  return RegExp(r'^\d{9,15}$').hasMatch(v.replaceAll(RegExp(r'[\s\-+]'), ''));
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _identifier = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _businessName = TextEditingController();
  final _businessCode = TextEditingController();

  _Mode _mode = _Mode.login;
  String _businessType = kBusinessTypes.first.$1;
  bool _showPassword = false;
  bool _submitting = false;
  Map<String, String> _fieldErrors = const {};
  String? _formError;

  @override
  void dispose() {
    for (final c in [_identifier, _password, _name, _businessName, _businessCode]) {
      c.dispose();
    }
    super.dispose();
  }

  void _switchMode(_Mode mode) => setState(() {
    _mode = mode;
    _fieldErrors = const {};
    _formError = null;
  });

  void _clearFieldError(String key) {
    if (!_fieldErrors.containsKey(key) && _formError == null) return;
    setState(() {
      _fieldErrors = Map<String, String>.of(_fieldErrors)..remove(key);
      _formError = null;
    });
  }

  Map<String, String> _validate() {
    final identifier = _identifier.text.trim();
    final password = _password.text;
    return {
      if (identifier.isEmpty)
        'identifier': 'Nomor HP atau email wajib diisi.'
      else if (!looksLikeEmailOrPhone(identifier))
        'identifier': 'Masukkan nomor HP atau email yang valid.',
      if (password.isEmpty)
        'password': 'PIN / kata sandi wajib diisi.'
      else if (password.length < 6)
        'password': 'Kata sandi minimal 6 karakter.',
      if (_mode == _Mode.register) ...{
        if (_name.text.trim().isEmpty) 'name': 'Nama pemilik wajib diisi.',
        if (_businessName.text.trim().isEmpty) 'businessName': 'Nama toko wajib diisi.',
        if (!isValidBusinessCode(_businessCode.text))
          'businessCode': 'Kode toko 2-10 karakter, huruf besar atau angka.',
      },
    };
  }

  Future<void> _submit() async {
    final local = _validate();
    setState(() {
      _fieldErrors = local;
      _formError = null;
    });
    if (local.isNotEmpty) return;

    setState(() => _submitting = true);
    final auth = ref.read(authRepositoryProvider);
    try {
      if (_mode == _Mode.login) {
        await auth.login(identifier: _identifier.text.trim(), password: _password.text);
      } else {
        await auth.register(
          RegisterInput(
            name: _name.text.trim(),
            identifier: _identifier.text.trim(),
            password: _password.text,
            businessName: _businessName.text.trim(),
            businessCode: _businessCode.text,
            businessType: _businessType,
          ),
        );
      }
    } on ValidationException catch (e) {
      const visible = {'identifier', 'password', 'name', 'businessName', 'businessCode', 'businessType'};
      final onFields = {
        for (final entry in e.fieldErrors.entries)
          if (visible.contains(entry.key)) entry.key: entry.value,
      };
      if (mounted) {
        setState(() {
          _fieldErrors = onFields;
          _formError = onFields.length == e.fieldErrors.length ? null : e.message;
        });
      }
    } on AppException catch (e) {
      if (mounted) setState(() => _formError = messageOf(e));
    } on Object catch (e) {
      if (mounted) setState(() => _formError = messageOf(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final register = _mode == _Mode.register;
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _BrandHeader(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ModeTabs(mode: _mode, onChanged: _switchMode),
                    const SizedBox(height: 20),
                    if (_formError != null) ...[
                      FormErrorBanner(key: const Key('auth-form-error'), message: _formError!),
                      const SizedBox(height: 14),
                    ],
                    if (register) ...[
                      _LabeledField(
                        fieldKey: const Key('auth-name'),
                        label: 'Nama Pemilik',
                        hint: 'Contoh: Budi Santoso',
                        controller: _name,
                        error: _fieldErrors['name'],
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.name],
                        formatters: [LengthLimitingTextInputFormatter(120)],
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => _clearFieldError('name'),
                      ),
                      const SizedBox(height: 14),
                    ],
                    _LabeledField(
                      fieldKey: const Key('auth-identifier'),
                      label: 'Nomor HP atau Email',
                      hint: '0812-3456-7890 atau email',
                      controller: _identifier,
                      error: _fieldErrors['identifier'],
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.username, AutofillHints.email, AutofillHints.telephoneNumber],
                      textInputAction: TextInputAction.next,
                      onChanged: (_) {
                        setState(() {
                          if (_fieldErrors.containsKey('identifier')) {
                            _fieldErrors = Map<String, String>.of(_fieldErrors)..remove('identifier');
                          }
                          _formError = null;
                        });
                      },
                      suffix: looksLikeEmailOrPhone(_identifier.text)
                          ? const Center(
                              widthFactor: 1,
                              child: Padding(
                                padding: EdgeInsets.only(right: 14),
                                child: Text(
                                  'Valid',
                                  style: TextStyle(
                                    color: AppColors.primaryText,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(height: 14),
                    _LabeledField(
                      fieldKey: const Key('auth-password'),
                      label: 'PIN / Kata Sandi',
                      hint: 'Minimal 6 karakter',
                      controller: _password,
                      error: _fieldErrors['password'],
                      obscure: !_showPassword,
                      autofillHints: [register ? AutofillHints.newPassword : AutofillHints.password],
                      textInputAction: register ? TextInputAction.next : TextInputAction.done,
                      onChanged: (_) => _clearFieldError('password'),
                      onSubmitted: register ? null : (_) => _submit(),
                      suffix: TextButton(
                        key: const Key('auth-toggle-password'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.primaryText,
                          minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => setState(() => _showPassword = !_showPassword),
                        child: AnimatedSwitcher(
                          duration: AppMotion.duration(context, AppMotion.micro),
                          child: Text(_showPassword ? 'Sembunyikan' : 'Tampilkan', key: ValueKey(_showPassword)),
                        ),
                      ),
                    ),
                    if (!register && ref.watch(featureFlagsProvider).enableOtpAuth)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          key: const Key('auth-forgot-password'),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.primaryText,
                            minimumSize: const Size(kMinTouchTarget, kMinTouchTarget),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                          onPressed: _submitting ? null : () => context.push(AppRoutes.forgotPassword),
                          child: const Text('Lupa kata sandi?'),
                        ),
                      ),
                    if (register) ...[
                      const SizedBox(height: 14),
                      _LabeledField(
                        fieldKey: const Key('auth-business-name'),
                        label: 'Nama Toko',
                        hint: 'Contoh: Toko Maju Jaya',
                        controller: _businessName,
                        error: _fieldErrors['businessName'],
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.organizationName],
                        formatters: [LengthLimitingTextInputFormatter(120)],
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => _clearFieldError('businessName'),
                      ),
                      const SizedBox(height: 14),
                      _BusinessTypeDropdown(
                        value: _businessType,
                        error: _fieldErrors['businessType'],
                        enabled: !_submitting,
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() {
                            _businessType = value;
                            if (_fieldErrors.containsKey('businessType')) {
                              _fieldErrors = Map<String, String>.of(_fieldErrors)..remove('businessType');
                            }
                            _formError = null;
                          });
                        },
                      ),
                      const SizedBox(height: 14),
                      _LabeledField(
                        fieldKey: const Key('auth-business-code'),
                        label: 'Kode Toko',
                        hint: 'Contoh: TMJ01',
                        controller: _businessCode,
                        error: _fieldErrors['businessCode'],
                        helper: 'Contoh: TMJ01. Dipakai pada nomor transaksi dan tidak bisa diubah.',
                        formatters: [
                          FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                          TextInputFormatter.withFunction(
                            (old, value) => value.copyWith(text: value.text.toUpperCase()),
                          ),
                          LengthLimitingTextInputFormatter(10),
                        ],
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => _clearFieldError('businessCode'),
                        onSubmitted: (_) => _submit(),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('auth-submit'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                      ),
                      onPressed: _submitting ? null : _submit,
                      child: MorphingButtonContent(
                        loading: _submitting,
                        label: register ? 'Buat Toko & Masuk' : 'Masuk ke Toko',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 24, 20, 28),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.primaryDark],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(12)),
                child: const StokflowLogo(key: Key('auth-logo'), size: 34),
              ),
              const SizedBox(width: 10),
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'StokFlow',
                    style: TextStyle(
                      color: AppColors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  Text('Inventaris UMKM', style: TextStyle(color: AppColors.primaryTint, fontSize: 11.5)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Text(
            'Kelola stok toko\nlebih cepat.',
            style: TextStyle(
              color: AppColors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
              height: 1.15,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Catat barang masuk dan keluar langsung dari HP.',
            style: TextStyle(color: AppColors.primaryTint, fontSize: 13.5, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _ModeTabs extends StatelessWidget {
  const _ModeTabs({required this.mode, required this.onChanged});

  final _Mode mode;
  final ValueChanged<_Mode> onChanged;

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.duration(context, AppMotion.control);

    Widget tab(Key key, String label, _Mode value) {
      final selected = mode == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(999),
            onTap: () => onChanged(value),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kMinTouchTarget),
              child: Center(
                child: AnimatedDefaultTextStyle(
                  duration: duration,
                  curve: AppMotion.easeOut,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppColors.white : AppColors.inkSoft,
                  ),
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: AppColors.surfaceAlt, borderRadius: BorderRadius.circular(999)),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              key: const Key('auth-mode-pill-align'),
              alignment: mode == _Mode.login ? Alignment.centerLeft : Alignment.centerRight,
              duration: duration,
              curve: AppMotion.easeOut,
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 1,
                child: DecoratedBox(
                  key: const Key('auth-mode-pill'),
                  decoration: BoxDecoration(color: AppColors.primaryDark, borderRadius: BorderRadius.circular(999)),
                ),
              ),
            ),
          ),
          Row(
            children: [
              tab(const Key('tab-login'), 'Masuk', _Mode.login),
              tab(const Key('tab-register'), 'Daftar Baru', _Mode.register),
            ],
          ),
        ],
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.fieldKey,
    required this.label,
    required this.controller,
    this.hint,
    this.error,
    this.helper,
    this.obscure = false,
    this.suffix,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.autofillHints,
    this.formatters,
    this.onChanged,
    this.onSubmitted,
  });

  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? error;
  final String? helper;
  final bool obscure;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
        ),
        const SizedBox(height: 6),
        TextField(
          key: fieldKey,
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          textCapitalization: textCapitalization,
          autofillHints: autofillHints,
          inputFormatters: formatters,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: hint,
            errorText: error,
            errorMaxLines: 2,
            helperText: helper,
            helperMaxLines: 2,
            suffixIcon: suffix,
            suffixIconConstraints: const BoxConstraints(minHeight: kMinTouchTarget),
          ),
        ),
      ],
    );
  }
}

class _BusinessTypeDropdown extends StatelessWidget {
  const _BusinessTypeDropdown({required this.value, required this.onChanged, this.error, this.enabled = true});

  final String value;
  final ValueChanged<String?> onChanged;
  final String? error;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Jenis Usaha',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.inkSoft),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          key: const Key('auth-business-type'),
          initialValue: value,
          isExpanded: true,
          itemHeight: kControlHeight,
          icon: Icon(Icons.keyboard_arrow_down, color: enabled ? AppColors.inkSoft : AppColors.subtle),
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: enabled ? AppColors.ink : AppColors.muted),
          decoration: InputDecoration(
            errorText: error,
            filled: true,
            fillColor: enabled ? AppColors.white : AppColors.surfaceAlt,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          items: [
            for (final (code, label) in kBusinessTypes)
              DropdownMenuItem<String>(
                value: code,
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: enabled ? onChanged : null,
        ),
      ],
    );
  }
}
