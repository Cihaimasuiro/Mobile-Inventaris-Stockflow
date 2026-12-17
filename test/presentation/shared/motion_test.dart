import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stokflow/presentation/shared/motion.dart';

void main() {
  testWidgets('AppMotion.duration menciut ke Duration.zero saat disableAnimations aktif', (tester) async {
    late Duration normalDuration;
    late Duration reducedDuration;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            normalDuration = AppMotion.duration(context, AppMotion.control);
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Builder(
                builder: (reducedContext) {
                  reducedDuration = AppMotion.duration(reducedContext, AppMotion.control);
                  return const SizedBox.shrink();
                },
              ),
            );
          },
        ),
      ),
    );

    expect(normalDuration, AppMotion.control);
    expect(reducedDuration, Duration.zero);
  });

  testWidgets('TactileTap mengecil saat ditekan lalu kembali ke skala 1.0 tanpa memblokir tap', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: TactileTap(
              pressedScale: 0.95,
              child: InkWell(
                key: const Key('tactile-target'),
                onTap: () => tapped = true,
                child: const SizedBox(width: 100, height: 48, child: Text('Ketuk')),
              ),
            ),
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(tester.getCenter(find.byKey(const Key('tactile-target'))));
    await tester.pump();
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 0.95);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1.0);
    expect(tapped, isTrue);
  });

  testWidgets('MotionShake berhenti rapi pada pumpAndSettle dan dilewati saat reduce motion aktif', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MotionShake(trigger: 'err-1', child: Text('Error')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Error'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: MotionShake(trigger: 'err-2', child: Text('Error Reduced')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Error Reduced'), findsOneWidget);
  });

  testWidgets('RollingIntText memperbarui nilai angka dan menjaga textKey pada widget Text', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RollingIntText(value: 10, textKey: Key('stock-num'), suffix: ' pcs'),
        ),
      ),
    );
    expect(tester.widget<Text>(find.byKey(const Key('stock-num'))).data, '10 pcs');

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RollingIntText(value: 25, textKey: Key('stock-num'), suffix: ' pcs'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('stock-num'))).data, '25 pcs');
  });

  testWidgets('MorphingButtonContent beralih mulus antara label teks dan spinner', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: MorphingButtonContent(loading: false, label: 'Simpan')),
      ),
    );
    expect(find.text('Simpan'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: MorphingButtonContent(loading: true, label: 'Simpan')),
      ),
    );
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('CopyableIconButton menyalin teks, menampilkan centang, lalu kembali ke ikon salin', (tester) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CopyableIconButton(value: 'uuid-123', copiedMessage: 'Tersalin'),
        ),
      ),
    );

    expect(find.byIcon(Icons.copy_outlined), findsOneWidget);
    await tester.tap(find.byType(CopyableIconButton));
    await tester.pump();
    expect(copied, 'uuid-123');
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.text('Tersalin'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.copy_outlined), findsOneWidget);
  });

  testWidgets('CatalogSkeletonList dan HistorySkeletonList merender aman termasuk pada reduce motion', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: CatalogSkeletonList(itemCount: 3))));
    expect(find.byKey(const Key('catalog-skeleton')), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(body: HistorySkeletonList(itemCount: 3)),
        ),
      ),
    );
    expect(find.byKey(const Key('history-skeleton')), findsOneWidget);
  });
}
