import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sarprasgo/app/app.dart';
import 'package:sarprasgo/core/models/app_user.dart';
import 'package:sarprasgo/core/models/loan.dart';
import 'package:sarprasgo/features/loans/presentation/loans_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async => initializeDateFormatting('id_ID'));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('peminjam dapat membuka katalog dan form pengajuan tanpa overflow di layar sempit', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SarprasGoApp());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Masuk mode demo'));
    await tester.tap(find.text('Masuk mode demo'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Halo, Nadia'), findsOneWidget);
    await tester.tap(find.text('Katalog'));
    await tester.pumpAndSettle();
    expect(find.text('Katalog fasilitas'), findsOneWidget);
    expect(find.text('Proyektor Epson'), findsOneWidget);

    await tester.tap(find.text('Proyektor Epson'));
    await tester.pumpAndSettle();
    expect(find.text('Ajukan peminjaman'), findsOneWidget);

    // Ensure no RenderFlex overflow exception occurred on narrow screen
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byKey(const Key('loan-purpose-input')), 'Praktikum Jaringan');
    await tester.ensureVisible(find.byKey(const Key('submit-loan-button')));
    await tester.tap(find.byKey(const Key('submit-loan-button')));
    await tester.pumpAndSettle();

    expect(find.text('Praktikum Jaringan'), findsOneWidget);
  });

  testWidgets('peminjam dapat menampilkan QR untuk status DISETUJUI dan SEDANG_DIPINJAM', (tester) async {
    final loans = [
      Loan(
        id: 'loan-approved',
        purpose: 'Seminar Disetujui',
        startTime: DateTime.now().add(const Duration(days: 1)),
        endTime: DateTime.now().add(const Duration(days: 1, hours: 2)),
        status: 'DISETUJUI',
      ),
      Loan(
        id: 'loan-borrowed',
        purpose: 'Praktikum Sedang Dipinjam',
        startTime: DateTime.now().subtract(const Duration(hours: 1)),
        endTime: DateTime.now().add(const Duration(hours: 2)),
        status: 'SEDANG_DIPINJAM',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LoansPage(
            isAdmin: false,
            loans: loans,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tampilkan QR'), findsNWidgets(2));
    await tester.tap(find.text('Tampilkan QR').last);
    await tester.pumpAndSettle();
    expect(find.text('QR peminjaman'), findsOneWidget);
    expect(find.byKey(const Key('download-qr-button')), findsOneWidget);
    expect(find.byKey(const Key('copy-qr-button')), findsOneWidget);
  });

  testWidgets('Admin melihat antrean, menolak dengan alasan, dan menyesuaikan stok inventaris', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SarprasGoApp());
    await tester.pumpAndSettle();
    final roleDropdown = find.byWidgetPredicate((widget) => widget is DropdownButtonFormField<AppRole>);
    await tester.ensureVisible(roleDropdown);
    await tester.tap(roleDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Masuk mode demo'));
    await tester.pumpAndSettle();

    expect(find.text('Ringkasan operasional'), findsOneWidget);
    await tester.tap(find.text('Persetujuan'));
    await tester.pumpAndSettle();
    expect(find.text('Antrean pengajuan'), findsOneWidget);
    expect(find.text('Presentasi tugas akhir'), findsOneWidget);

    await tester.tap(find.text('Tolak'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('reject-reason-input')), 'Jadwal bentrok pemeliharaan');
    await tester.tap(find.text('Tolak').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Jadwal bentrok pemeliharaan'), findsOneWidget);

    await tester.tap(find.text('Inventaris'));
    await tester.pumpAndSettle();
    expect(find.text('Proyektor Epson'), findsOneWidget);
    expect(find.text('4 unit'), findsOneWidget);

    await tester.tap(find.byTooltip('Sesuaikan stok').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-reason-input')), 'Pengadaan baru');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('5 unit'), findsOneWidget);
  });

  testWidgets('Petugas Sarpras mensimulasikan serah-terima pengambilan dan pengembalian', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SarprasGoApp());
    await tester.pumpAndSettle();
    final roleDropdown = find.byWidgetPredicate((widget) => widget is DropdownButtonFormField<AppRole>);
    await tester.ensureVisible(roleDropdown);
    await tester.tap(roleDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Petugas Sarpras').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Masuk mode demo'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Serah-terima'), findsWidgets);
    expect(find.byKey(const Key('scan-gallery-button')), findsOneWidget);
    expect(find.byKey(const Key('manual-qr-button')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('simulate-scan-button')));
    await tester.tap(find.byKey(const Key('simulate-scan-button')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Konfirmasi pengambilan'), findsOneWidget);
    await tester.tap(find.text('Konfirmasi'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Simulasi PICKUP selesai'), findsOneWidget);

    await tester.tap(find.text('Pengembalian'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('simulate-scan-button')));
    await tester.tap(find.byKey(const Key('simulate-scan-button')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Konfirmasi pengembalian'), findsOneWidget);
    expect(find.text('Rusak'), findsWidgets);
    expect(find.text('Hilang'), findsWidgets);
    await tester.tap(find.text('Konfirmasi'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Simulasi RETURN selesai'), findsOneWidget);
  });
}
