import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/core/di/providers.dart';
import 'package:stokflow/core/theme/app_colors.dart';
import 'package:stokflow/domain/entities/auth_session.dart';
import 'package:stokflow/domain/entities/enums.dart';
import 'package:stokflow/presentation/audit/audit_log_screen.dart';
import 'package:stokflow/presentation/auth/auth_screen.dart';
import 'package:stokflow/presentation/catalog/add_product_screen.dart';
import 'package:stokflow/presentation/catalog/home_screen.dart';
import 'package:stokflow/presentation/catalog/product_detail_screen.dart';
import 'package:stokflow/presentation/history/history_screen.dart';
import 'package:stokflow/presentation/history/transaction_detail_screen.dart';
import 'package:stokflow/presentation/opname/stock_opname_screen.dart';
import 'package:stokflow/presentation/profile/profile_screen.dart';
import 'package:stokflow/presentation/reports/reports_screen.dart';
import 'package:stokflow/presentation/scanner/scanner_screen.dart';
import 'package:stokflow/presentation/shared/app_shell.dart';
import 'package:stokflow/presentation/shared/stokflow_logo.dart';
import 'package:stokflow/presentation/staff/staff_management_screen.dart';
import 'package:stokflow/presentation/transactions/transaction_cart_screen.dart';

/// Semua route aplikasi StokFlow UMKM MVP (Layar 01 sampai 08 & Profil).
abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String login = '/login';
  static const String home = '/home';
  static const String history = '/history';
  static const String profile = '/profile';
  static const String reports = '/reports';
  static const String auditLogs = '/audit-logs';
  static const String staff = '/staff';
  static const String stockOpname = '/stock-opname';
  static const String scan = '/scan';
  static const String newProduct = '/products/new';
  static const String newTransaction = '/transactions/new';

  static String product(String id) => '/products/$id';

  static String transaction(String id) => '$history/$id';
}

/// Auth guard (murni agar mudah dites): belum tahu sesi -> splash; belum login -> login;
/// sudah login tapi di login/splash -> beranda.
String? appRedirect({required AsyncValue<AuthSession?> session, required String location}) {
  if (session.isLoading && !session.hasValue) {
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }
  final loggedIn = session.value != null;
  if (!loggedIn) return location == AppRoutes.login ? null : AppRoutes.login;
  if (location == AppRoutes.login || location == AppRoutes.splash) return AppRoutes.home;
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  final refresh = ValueNotifier<int>(0);
  ref.listen(sessionProvider, (_, _) => refresh.value++);

  final router = GoRouter(
    navigatorKey: rootKey,
    initialLocation: AppRoutes.home,
    refreshListenable: refresh,
    redirect: (context, state) => appRedirect(session: ref.read(sessionProvider), location: state.matchedLocation),
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const _Splash()),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const AuthScreen()),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: AppRoutes.history, builder: (_, _) => const HistoryScreen())],
          ),
        ],
      ),
      GoRoute(
        path: '${AppRoutes.history}/:id',
        parentNavigatorKey: rootKey,
        builder: (_, state) => TransactionDetailScreen(transactionId: state.pathParameters['id']!),
      ),
      GoRoute(path: AppRoutes.profile, parentNavigatorKey: rootKey, builder: (_, _) => const ProfileScreen()),
      GoRoute(path: AppRoutes.reports, parentNavigatorKey: rootKey, builder: (_, _) => const ReportsScreen()),
      GoRoute(path: AppRoutes.auditLogs, parentNavigatorKey: rootKey, builder: (_, _) => const AuditLogScreen()),
      GoRoute(path: AppRoutes.staff, parentNavigatorKey: rootKey, builder: (_, _) => const StaffManagementScreen()),
      GoRoute(path: AppRoutes.stockOpname, parentNavigatorKey: rootKey, builder: (_, _) => const StockOpnameScreen()),
      GoRoute(
        path: AppRoutes.scan,
        parentNavigatorKey: rootKey,
        builder: (_, state) => ScannerScreen(pickOnly: state.uri.queryParameters['mode'] == 'pick'),
      ),
      GoRoute(
        path: AppRoutes.newProduct,
        parentNavigatorKey: rootKey,
        builder: (_, state) => AddProductScreen(initialBarcode: state.uri.queryParameters['barcode']),
      ),
      GoRoute(
        path: '/products/:id',
        parentNavigatorKey: rootKey,
        builder: (_, state) => ProductDetailScreen(productId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.newTransaction,
        parentNavigatorKey: rootKey,
        builder: (_, state) => TransactionCartScreen(
          initialType: state.uri.queryParameters['type'] == 'STOCK_IN'
              ? TransactionType.stockIn
              : TransactionType.stockOut,
          initialProductId: state.uri.queryParameters['productId'],
        ),
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.white,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StokflowLogo(key: Key('splash-logo'), size: 84),
            SizedBox(height: 12),
            Text(
              'StokFlow',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.ink, letterSpacing: -0.3),
            ),
            SizedBox(height: 20),
            SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          ],
        ),
      ),
    );
  }
}
