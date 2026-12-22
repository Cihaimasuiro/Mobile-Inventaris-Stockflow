import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/errors/app_exception.dart';
import 'package:stokflow/core/errors/error_messages.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/inputs.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/shared/form_error_banner.dart';

/// Bottom sheet ubah profil toko & pemilik (khusus `OWNER`).
/// Perubahan disimpan lokal di perangkat dan dipertahankan saat logout/login ulang.
class EditProfileSheet extends StatefulWidget {
  const EditProfileSheet({required this.session, required this.onSave, super.key});

  final AuthSession session;
  final Future<void> Function(UpdateProfileInput input) onSave;

  @override
  State<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<EditProfileSheet> {
  late final TextEditingController _businessName;
  late final TextEditingController _userName;
  late final TextEditingController _address;
  String? _businessType;
  bool _saving = false;
  Map<String, String> _fieldErrors = const {};
  String? _formError;

  @override
  void initState() {
    super.initState();
    _businessName = TextEditingController(text: widget.session.businessName);
    _userName = TextEditingController(text: widget.session.userName);
    _address = TextEditingController(text: widget.session.address ?? '');
    final initialType = widget.session.businessType?.trim();
    _businessType = kBusinessTypes.any((e) => e.$1 == initialType) ? initialType : null;
  }

  @override
  void dispose() {
    _businessName.dispose();
    _userName.dispose();
    _address.dispose();
    super.dispose();
  }

  void _clearFieldError(String key) {
    if (!_fieldErrors.containsKey(key) && _formError == null) return;
    setState(() {
      _fieldErrors = Map<String, String>.of(_fieldErrors)..remove(key);
      _formError = null;
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    final trimmedBiz = _businessName.text.trim();
    final trimmedUser = _userName.text.trim();
    final local = <String, String>{
      if (trimmedBiz.isEmpty) 'businessName': 'Nama toko wajib diisi.',
      if (trimmedUser.isEmpty) 'userName': 'Nama pemilik wajib diisi.',
    };
    if (local.isNotEmpty) {
      setState(() {
        _fieldErrors = local;
        _formError = null;
      });
      return;
    }

    setState(() {
      _saving = true;
      _fieldErrors = const {};
      _formError = null;
    });
    try {
      await widget.onSave(
        UpdateProfileInput(
          userName: trimmedUser,
          businessName: trimmedBiz,
          businessType: _businessType,
          address: _address.text.trim().isEmpty ? null : _address.text.trim(),
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ValidationException catch (e) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = e.fieldErrors;
        _formError = e.fieldErrors.isEmpty ? e.message : null;
        _saving = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _formError = messageOf(e);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final insetBottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, insetBottom + 16),
        child: SingleChildScrollView(
          child: Column(
            key: const Key('edit-profile-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Ubah Profil Toko',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                  ),
                  IconButton(
                    key: const Key('edit-profile-close'),
                    tooltip: 'Tutup',
                    onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close, size: 20, color: AppColors.muted),
                  ),
                ],
              ),
              if (_formError != null) ...[FormErrorBanner(message: _formError!), const SizedBox(height: 10)],
              const SizedBox(height: 4),
              TextField(
                key: const Key('edit-profile-business-name'),
                controller: _businessName,
                maxLength: 120,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _clearFieldError('businessName'),
                decoration: InputDecoration(
                  labelText: 'Nama Toko',
                  counterText: '',
                  errorText: _fieldErrors['businessName'],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('edit-profile-user-name'),
                controller: _userName,
                maxLength: 100,
                textInputAction: TextInputAction.next,
                onChanged: (_) => _clearFieldError('userName'),
                decoration: InputDecoration(
                  labelText: 'Nama Pemilik',
                  counterText: '',
                  errorText: _fieldErrors['userName'],
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                key: const Key('edit-profile-business-type'),
                initialValue: _businessType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Jenis Usaha (opsional)'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Belum diatur')),
                  for (final item in kBusinessTypes) DropdownMenuItem<String?>(value: item.$1, child: Text(item.$2)),
                ],
                onChanged: _saving ? null : (v) => setState(() => _businessType = v),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('edit-profile-address'),
                controller: _address,
                maxLength: 300,
                minLines: 1,
                maxLines: 2,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Alamat Toko (opsional)',
                  counterText: '',
                  errorText: _fieldErrors['address'],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Kode toko ${widget.session.businessCode} tetap agar awalan nomor transaksi konsisten. Perubahan disimpan lokal di perangkat.',
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.35),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('edit-profile-save'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: _saving ? null : _submit,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.white),
                      )
                    : const Text('Simpan Perubahan'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
