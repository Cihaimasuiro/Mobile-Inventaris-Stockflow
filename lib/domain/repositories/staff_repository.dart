import '../entities/enums.dart';
import '../entities/staff_member.dart';

/// Kontrak manajemen akun staf per bisnis (PRD Fase 2, khusus Owner).
abstract interface class StaffRepository {
  /// Daftar staf bisnis ini, urut status aktif dahulu lalu nama A-Z.
  Stream<List<StaffMember>> watchStaff({bool includeInactive = true});

  /// Tambah staf baru (`role: STAFF`, `status: ACTIVE`, default `canViewCostPrice = false`).
  /// Throw: [ForbiddenException], [ValidationException], [ConflictException].
  Future<StaffMember> createStaff({required String name, required String identifier, bool canViewCostPrice = false});

  /// Aktifkan / nonaktifkan staf (soft status, tidak pernah hard delete).
  /// Throw: [ForbiddenException], [NotFoundException].
  Future<StaffMember> setStatus(String id, StaffStatus status);

  /// Atur izin melihat harga modal (HPP) per staf (PRD Fase 2 Section 13.2).
  /// Throw: [ForbiddenException], [NotFoundException].
  Future<StaffMember> setCanViewCostPrice(String id, bool canViewCostPrice);
}
