import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:goes_to_financial_freedom/main.dart';
import 'package:goes_to_financial_freedom/models.dart';
import 'package:goes_to_financial_freedom/screens/asset_screens.dart';
import 'package:goes_to_financial_freedom/screens/categories_screen.dart';
import 'package:goes_to_financial_freedom/screens/debt_screens.dart';
import 'package:goes_to_financial_freedom/screens/home_screen.dart';
import 'package:goes_to_financial_freedom/screens/tools_screens.dart';
import 'package:goes_to_financial_freedom/screens/tx_form_screen.dart';
import 'package:goes_to_financial_freedom/screens/wallets_screen.dart';
import 'package:goes_to_financial_freedom/screens/report_screen.dart';
import 'package:goes_to_financial_freedom/screens/projection_screen.dart';
import 'package:goes_to_financial_freedom/screens/settings_screen.dart';
import 'package:goes_to_financial_freedom/screens/trend_screen.dart';
import 'package:goes_to_financial_freedom/store.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _seed() async {
  SharedPreferences.setMockInitialValues({});
  await initializeDateFormatting('id_ID');
  final s = AppStore.I;
  await s.load();
  final cash = s.cashWallets.first;
  final salary = s.categoriesOf(TxType.income).first;
  final food = s.categoriesOf(TxType.expense).first;
  final now = DateTime.now();
  for (var m = 0; m < 8; m++) {
    final d = DateTime(now.year, now.month - m, 5);
    await s.upsertTxn(Txn(id: newId(), type: TxType.income, amount: 5000000 + m * 250000,
        walletId: cash.id, categoryId: salary.id, date: d));
    await s.upsertTxn(Txn(id: newId(), type: TxType.expense, amount: 3000000 + m * 100000,
        walletId: cash.id, categoryId: food.id, date: d, note: 'makan'));
  }
  final asset = Wallet(id: newId(), name: 'Dagangan iPhone', icon: 'smartphone_box',
      color: 0xFF5E35B1, kind: 'asset');
  await s.upsertWallet(asset);
  await s.upsertItem(Item(id: 'i1', walletId: asset.id, name: 'iPhone 13',
      buyPrice: 9000000, buyDate: now.subtract(const Duration(days: 10)),
      buyWalletId: cash.id, targetPrice: 10500000, sold: true, sellPrice: 10000000,
      sellDate: now, sellWalletId: cash.id));
}

Widget _wrap(Widget w) =>
    MaterialApp(theme: FinFreeApp.theme(Brightness.light), home: w);

void main() {
  setUp(_seed);

  for (final mode in TrendMode.values) {
    testWidgets('TrendScreen $mode renders', (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.75;
      await t.pumpWidget(_wrap(TrendScreen(mode: mode)));
      await t.pumpAndSettle();
      expect(find.text('Riwayat Bulanan'), findsOneWidget);
      await t.tap(find.text('12 bln'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Bulan sebelumnya'));
      await t.pumpAndSettle();
      final e = t.takeException();
      if (e is FlutterError) {
        debugPrint('EXC: ${e.toStringDeep()}');
      }
      expect(e, isNull);
    });
  }

  testWidgets('Home & item detail render', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    await t.pumpWidget(_wrap(const HomeScreen()));
    await t.pumpAndSettle();
    await t.tap(find.text('Dompet'));
    await t.pumpAndSettle();
    await t.pumpWidget(_wrap(const ItemDetailScreen(itemId: 'i1')));
    await t.pumpAndSettle();
    expect(find.text('UNTUNG'), findsOneWidget);
    final assetId = AppStore.I.assetWallets.first.id;
    await t.pumpWidget(_wrap(AssetWalletScreen(walletId: assetId)));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('Terjual ('));
    await t.pumpAndSettle();
    expect(find.text('iPhone 13'), findsOneWidget);
  });

  testWidgets('kategori baru langsung muncul tanpa refresh', (t) async {
    await t.pumpWidget(_wrap(const CategoriesScreen()));
    await t.pumpAndSettle();
    expect(find.text('Kopi Susu'), findsNothing);
    await AppStore.I.upsertCategory(Category(
        id: newId(), name: 'Kopi Susu', type: TxType.expense,
        icon: 'coffee', color: 0xFF6D4C41));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Kopi Susu'), 200,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
    expect(find.text('Kopi Susu'), findsOneWidget);
  });

  testWidgets('kategori masuk & keluar: untung/minus per bulan', (t) async {
    final s = AppStore.I;
    final cash = s.cashWallets.first;
    final c = Category(id: 'laundry', name: 'Usaha Laundry',
        type: TxType.income, icon: 'business', color: 0xFF1E88E5, both: true);
    await s.upsertCategory(c);
    expect(s.categoriesOf(TxType.expense).contains(c), isTrue);
    expect(s.categoriesOf(TxType.income).contains(c), isTrue);
    final now = DateTime.now();
    await s.upsertTxn(Txn(id: newId(), type: TxType.income, amount: 2000000,
        walletId: cash.id, categoryId: c.id, date: now));
    await s.upsertTxn(Txn(id: newId(), type: TxType.expense, amount: 2500000,
        walletId: cash.id, categoryId: c.id, date: now));
    final n = s.categoryNet(s.currentPeriod, c.id);
    expect(n.net, -500000);

    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    await t.pumpWidget(_wrap(TrendScreen(mode: TrendMode.profit, categoryId: c.id)));
    await t.pumpAndSettle();
    expect(find.textContaining('Untung/rugi Usaha Laundry'), findsOneWidget);
    await t.tap(find.text('Masuk'));
    await t.pumpAndSettle();
    await t.pumpWidget(_wrap(const CategoriesScreen()));
    await t.pumpAndSettle();
    expect(s.categoryUsage(c.id, type: TxType.expense), 1);
    expect(s.categoryUsage(c.id, type: TxType.income), 1);
    final list = find.descendant(
        of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.text('Usaha Laundry'), 200, scrollable: list);
    expect(find.textContaining('Keluar periode ini Rp'), findsOneWidget);
    expect(find.textContaining('Minus Rp'), findsWidgets);
    await t.tap(find.text('Pemasukan').last);
    await t.pumpAndSettle();
    final list2 = find.descendant(
        of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(find.text('Usaha Laundry'), 200, scrollable: list2);
    expect(find.textContaining('Masuk periode ini Rp'), findsOneWidget);
  });

  testWidgets('huruf HP diperbesar (1.15x) tidak bikin teks meluber', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    for (final w in <Widget>[
      const HomeScreen(),
      const TrendScreen(),
      const TrendScreen(mode: TrendMode.expense),
      const CategoriesScreen(),
      const ItemDetailScreen(itemId: 'i1'),
    ]) {
      await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(1.15)),
            child: w,
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: '$w');
    }
  });

  testWidgets('ganti tema warna & mode gelap, tersimpan', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    final s = AppStore.I;
    await t.pumpWidget(const FinFreeApp());
    await t.pumpAndSettle();
    await t.tap(find.text('Atur'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Tema warna'), 200,
        scrollable: find
            .descendant(
                of: find.byType(SettingsScreen),
                matching: find.byType(Scrollable))
            .first);
    await t.tap(find.text('Tema warna'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ungu'));
    await t.tap(find.text('Gelap'));
    await t.pumpAndSettle();
    expect(s.themeColor.value, 0xFF8E24AA);
    expect(s.themeMode.value, 'dark');
    final ctx = t.element(find.byType(SettingsScreen));
    expect(Theme.of(ctx).brightness, Brightness.dark);
    expect(t.takeException(), isNull);

    // tersimpan: muat ulang dari penyimpanan
    s.themeColor.value = 0;
    s.themeMode.value = 'system';
    await s.load();
    expect(s.themeColor.value, 0xFF8E24AA);
    expect(s.themeMode.value, 'dark');

    // layar utama aman di mode gelap
    for (final w in <Widget>[
      const HomeScreen(),
      const TrendScreen(),
      const ItemDetailScreen(itemId: 'i1'),
    ]) {
      await t.pumpWidget(MaterialApp(
          theme: FinFreeApp.theme(Brightness.dark, s.themeColor.value),
          home: w));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: '$w');
    }
  });

  testWidgets('layar baru: utang, anggaran, rutin, qty — tanpa teks meluber',
      (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    final s = AppStore.I;
    final cash = s.cashWallets.first;
    final cat = s.categoriesOf(TxType.expense).first..budget = 3000000;
    await s.upsertCategory(cat);
    await s.upsertDebt(Debt(id: 'd1', kind: 'receivable',
        person: 'Budi Santoso Wijaya', amount: 2500000,
        date: DateTime.now(), walletId: cash.id,
        dueDate: DateTime.now().subtract(const Duration(days: 3)),
        note: 'DP iPhone 13 Pro Max', payments: [
          DebtPayment(id: 'p1', amount: 500000, date: DateTime.now(),
              walletId: cash.id),
        ]));
    await s.upsertDebt(Debt(id: 'd2', kind: 'payable', person: 'Supplier',
        amount: 1000000, date: DateTime.now()));
    await s.upsertRecurring(Recurring(id: 'r1', type: TxType.expense,
        amount: 750000, categoryId: cat.id, walletId: cash.id,
        freq: 'monthly', day: 28, startDate: DateTime.now(),
        lastRun: DateTime.now(), note: 'Cicilan motor'));
    final asset = s.assetWallets.first;
    await s.upsertItem(Item(id: 'q1', walletId: asset.id,
        name: 'Casing iPhone 15 Pro Max MagSafe', qty: 12,
        buyPrice: 1200000, buyDate: DateTime.now(), targetPrice: 1800000));

    for (final w in <Widget>[
      const DebtsScreen(),
      const DebtsScreen(receivable: false),
      const DebtDetailScreen(debtId: 'd1'),
      const BudgetsScreen(),
      const RecurringScreen(),
      const SettingsScreen(),
      const WalletsScreen(),
      const TxFormScreen(),
      const ItemDetailScreen(itemId: 'q1'),
      AssetWalletScreen(walletId: asset.id),
      const HomeScreen(),
    ]) {
      await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(1.15)),
            child: w,
          ),
        ),
      ));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: '$w');
    }

    // lembar jual sebagian & bayar cicilan terbuka tanpa error
    await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: const ItemDetailScreen(itemId: 'q1')));
    await t.pumpAndSettle();
    expect(find.textContaining('×12'), findsWidgets);
    await t.tap(find.text('Jual (stok 12)'));
    await t.pumpAndSettle();
    expect(find.text('12 / 12'), findsOneWidget);
    // tukar tambah: isian barang yang diterima muncul
    await t.tap(find.text('Tukar tambah / barter'));
    await t.pumpAndSettle();
    expect(find.text('Barang yang diterima'), findsOneWidget);
    expect(find.textContaining('Pembeli menambah uang'), findsOneWidget);
    expect(t.takeException(), isNull);

    Navigator.of(t.element(find.text('Barang yang diterima'))).pop();
    await t.pumpAndSettle();

    // jual dengan tukar tambah → riwayat keluar-masuk
    final q1 = s.item('q1')!;
    await s.sellItem(q1, qty: 2, price: 400000, date: DateTime.now(),
        walletId: cash.id, buyer: 'Pelanggan setia toko',
        tradeIn: Item(id: 'tz', walletId: asset.id,
            name: 'Casing bekas iPhone 14 Pro Max', buyPrice: 150000,
            buyDate: DateTime.now(),
            phone: PhoneSpec(model: 'iPhone 14 Pro Max', storage: '1TB',
                region: 'Beacukai', bh: 82,
                minus: ['Retak kaca belakang', 'Face ID mati', 'Dent'],
                note: 'dent halus di frame kiri bawah dekat speaker')));
    await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(1.15)),
            child: AssetWalletScreen(walletId: asset.id),
          ),
        )));
    await t.pumpAndSettle();
    await t.tap(find.text('Keluar-masuk'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.textContaining('Masuk • Casing iPhone'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Masuk • Casing bekas'), findsOneWidget);
    expect(find.textContaining('Keluar • Casing iPhone'), findsOneWidget);
    expect(find.textContaining('Masuk • Casing iPhone 15 Pro Max MagSafe ×12'),
        findsOneWidget); // pecahan jual sebagian digabung lagi
    expect(t.takeException(), isNull);
    await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: const ItemDetailScreen(itemId: 'tz')));
    await t.pumpAndSettle();
    expect(find.text('Spesifikasi iPhone'), findsOneWidget);
    expect(find.text('BH 82%'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Didapat dari'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Didapat dari'), findsOneWidget);
    expect(t.takeException(), isNull);
    // kartu barang dengan chip spesifikasi
    await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: AssetWalletScreen(walletId: asset.id)));
    await t.pumpAndSettle();
    expect(find.text('Beacukai'), findsWidgets);
    expect(t.takeException(), isNull);

    // form barang iPhone: pilih tipe, storage, iBox, BH, minus → nama otomatis
    await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(1.15)),
            child: ItemFormScreen(walletId: asset.id),
          ),
        )));
    await t.pumpAndSettle();
    expect(find.text('Tipe iPhone'), findsOneWidget); // dompet iPhone → mode iPhone
    await t.tap(find.text('Pilih tipe…'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '13 pro max');
    await t.pumpAndSettle();
    await t.tap(find.text('iPhone 13 Pro Max'));
    await t.pumpAndSettle();
    await t.tap(find.text('256GB'));
    await t.tap(find.text('iBox'));
    await t.enterText(find.widgetWithText(TextField, 'Battery health (BH)'), '78');
    await t.pumpAndSettle();
    expect(find.textContaining('Service'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Dent'), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Dent'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'iPhone 13 Pro Max 256GB'),
        findsOneWidget);
    expect(t.takeException(), isNull);

    await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: const DebtDetailScreen(debtId: 'd1')));
    await t.pumpAndSettle();
    await t.tap(find.text('Terima bayaran'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Catat → Jual barang langsung, tanpa membuka dompet aset',
      (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    final s = AppStore.I;
    final asset = s.assetWallets.first;
    await s.upsertItem(Item(id: 's1', walletId: asset.id,
        name: 'iPhone 12 128GB', buyPrice: 5000000, buyDate: DateTime.now(),
        targetPrice: 6000000,
        phone: PhoneSpec(model: 'iPhone 12', storage: '128GB',
            region: 'iBox', bh: 88)));
    await t.pumpWidget(_wrap(const HomeScreen()));
    await t.pumpAndSettle();
    await t.tap(find.text('Catat'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('quick-sell')));
    await t.pumpAndSettle();
    // form Catat tertutup, daftar stok terbuka (barang terjual tidak tampil)
    expect(find.text('Catat Transaksi'), findsNothing);
    expect(find.text('iPhone 12 128GB'), findsOneWidget);
    expect(find.text('iPhone 13'), findsNothing);
    await t.enterText(find.byType(TextField).first, 'ibox');
    await t.pumpAndSettle();
    await t.tap(find.text('iPhone 12 128GB'));
    await t.pumpAndSettle();
    expect(find.text('Simpan penjualan'), findsOneWidget);
    await t.tap(find.text('Simpan penjualan'));
    await t.pumpAndSettle();
    expect(s.item('s1')!.sold, isTrue);
    expect(s.item('s1')!.profit, 1000000);
    expect(t.takeException(), isNull);

    // ringkasan jual-beli di Laporan
    await t.pumpWidget(MaterialApp(
        theme: FinFreeApp.theme(Brightness.light),
        home: Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: const TextScaler.linear(1.15)),
            child: const ReportScreen(),
          ),
        )));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Laba bersih'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Jual-beli aset'), findsOneWidget);
    expect(find.text('Total semuanya'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(_wrap(const HomeScreen()));
    await t.pumpAndSettle();

    // Beli barang → langsung ke form tambah barang
    await t.tap(find.text('Catat'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('quick-buy')));
    await t.pumpAndSettle();
    expect(find.text('Tambah Barang'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('pilih bulan & tahun langsung dari label periode', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    final year = DateTime.now().year;
    await t.pumpWidget(_wrap(const ReportScreen()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('period-label')));
    await t.pumpAndSettle();
    expect(find.text('$year'), findsOneWidget);
    expect(find.text('Rentang tanggal'), findsOneWidget); // khusus Laporan
    await t.tap(find.byTooltip('Tahun sebelumnya'));
    await t.pumpAndSettle();
    await t.tap(find.text('Mar'));
    await t.pumpAndSettle();
    expect(find.textContaining('Maret ${year - 1}'), findsWidgets);
    expect(t.takeException(), isNull);

    // di Catatan juga bisa, lalu kembali ke "Bulan ini"
    await t.pumpWidget(_wrap(const HomeScreen()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('period-label')));
    await t.pumpAndSettle();
    expect(find.text('Rentang tanggal'), findsNothing);
    await t.tap(find.text('Jan'));
    await t.pumpAndSettle();
    expect(find.textContaining('Januari $year'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('period-label')));
    await t.pumpAndSettle();
    await t.tap(find.text('Bulan ini'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Proyeksi: tambah rencana, tabel, rincian bulan, asumsi', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    await t.pumpWidget(_wrap(const ProjectionScreen()));
    await t.pumpAndSettle();
    expect(find.text('Kekayaan bersih akhir'), findsOneWidget);

    await t.tap(find.text('Rencana'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('plan-name')), 'Menikah');
    await t.enterText(find.byKey(const ValueKey('plan-amount')), '50000000');
    await t.tap(find.byKey(const ValueKey('plan-save')));
    await t.pumpAndSettle();
    expect(AppStore.I.plans.single.name, 'Menikah');

    final list = find.byType(Scrollable).first;
    final tile = find.byKey(ValueKey('plan-${AppStore.I.plans.single.id}'));
    await t.scrollUntilVisible(tile, 300, scrollable: list);
    expect(tile, findsOneWidget);

    await t.scrollUntilVisible(find.text('Tabel'), -300, scrollable: list);
    await t.tap(find.text('Tabel'));
    await t.pumpAndSettle();
    expect(find.text('Kekayaan bersih'), findsWidgets);
    await t.tap(find.text('Ringkas'));
    await t.pumpAndSettle();
    final cur = find.byKey(ValueKey('month-${DateTime.now().year}-${DateTime.now().month}'));
    await t.ensureVisible(cur);
    await t.pumpAndSettle();
    await t.tap(cur);
    await t.pumpAndSettle();
    expect(find.text('Kas awal'), findsOneWidget);
    Navigator.of(t.element(find.text('Kas awal'))).pop();
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Asumsi proyeksi'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('safe-cash')), '15000000');
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(AppStore.I.projection.safeCash, 15000000);
    await t.scrollUntilVisible(find.text('Batas kas aman'), -300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Batas kas aman'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Proyeksi ada di menu bawah', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    await t.pumpWidget(_wrap(const HomeScreen()));
    await t.pumpAndSettle();
    await t.tap(find.text('Proyeksi'));
    await t.pumpAndSettle();
    expect(find.text('Sumber data'), findsNothing); // di bawah, belum terlihat
    expect(find.text('Kas akhir', findRichText: false), findsNothing);
    expect(find.textContaining('Kas akhir'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Proyeksi: utang macet → atur cicilan bulanan → sisa turun', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    final s = AppStore.I;
    await s.upsertDebt(Debt(id: 'u1', kind: 'payable', person: 'Bank',
        amount: 28000000, date: DateTime.now()));
    await t.pumpWidget(_wrap(const ProjectionScreen()));
    await t.pumpAndSettle();
    final list = find.byType(Scrollable).first;
    final tile = find.byKey(const ValueKey('debt-u1'));
    await t.scrollUntilVisible(tile, 300, scrollable: list);
    expect(find.textContaining('Tidak berkurang'), findsOneWidget);

    await t.tap(tile);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('debt-monthly')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('plan-amount')), '4000000');
    await t.pumpAndSettle();
    expect(find.textContaining('±7 kali'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('plan-save')));
    await t.pumpAndSettle();

    final p = s.plans.single;
    expect(p.debtId, 'u1');
    expect(p.every, 1);
    await t.scrollUntilVisible(tile, 300, scrollable: list);
    expect(find.textContaining('Tidak berkurang'), findsNothing);
    expect(find.textContaining('Lunas'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('Proyeksi 2 tahun: filter tahun & label keterangan', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.75;
    final s = AppStore.I;
    final now = DateTime.now();
    await s.upsertPlan(PlanItem(id: 'n', name: 'Menikah', kind: PlanKind.expense,
        amount: 50000000, start: DateTime(now.year + 1, 5)));
    await s.upsertPlan(PlanItem(id: 'g', name: 'Gaji', kind: PlanKind.income,
        amount: 8000000, start: DateTime(now.year, now.month + 1), every: 1));
    await t.pumpWidget(MaterialApp(
      theme: FinFreeApp.theme(Brightness.light),
      home: Builder(
          builder: (c) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.15)),
              child: const ProjectionScreen())),
    ));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('s/d Des ${now.year + 2}'));
    await t.pumpAndSettle();
    await t.tap(find.text('s/d Des ${now.year + 2}'));
    await t.pumpAndSettle();
    expect(s.projection.horizon, -2);

    final list = find.byType(Scrollable).first;
    final chip = find.byKey(ValueKey('year-${now.year + 1}'));
    await t.scrollUntilVisible(chip, 300, scrollable: list);
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(find.byKey(ValueKey('year-${now.year + 2}')), findsOneWidget);
    final pill = find.textContaining('Menikah −');
    await t.scrollUntilVisible(pill, 200, scrollable: list);
    expect(pill, findsOneWidget);
    expect(find.textContaining('Rutin'), findsWidgets);

    await t.scrollUntilVisible(find.text('Tabel'), -300, scrollable: list);
    await t.tap(find.text('Tabel'));
    await t.pumpAndSettle();
    expect(find.text('Menikah'), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
