import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Kembali ke layar sebelumnya bila ada riwayat navigasi; jika dibuka langsung via deep link,
/// arahkan ke [fallbackRoute] agar pengguna selalu punya jalan pulang.
void popOrGo(BuildContext context, String fallbackRoute) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallbackRoute);
  }
}
