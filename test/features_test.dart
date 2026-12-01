import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:goes_to_financial_freedom/format.dart';
import 'package:goes_to_financial_freedom/models.dart';
import 'package:goes_to_financial_freedom/projection.dart';
import 'package:goes_to_financial_freedom/storage.dart';
import 'package:goes_to_financial_freedom/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _fresh() async {
  SharedPreferences.setMockInitialValues({});
  final s = AppStore.I;
  s.backend = PrefsBackend();
  await s.load();
  return s;
}

void main() {
  test('penyimpanan hanya menulis baris yang berubah', () async {
    final s = await _fresh();
    final b = s.backend as PrefsBackend;
    final cash = s.cashWallets.first;
    for (var i = 0; i < 50; i++) {
      await s.upsertTxn(Txn(id: newId(), type: TxType.expense, amount: 1000,
          walletId: cash.id, date: DateTime.now()));
    }
    b.writes = 0;
    await s.upsertTxn(Txn(id: newId(), type: TxType.expense, amount: 2000,
        walletId: cash.id, date: DateTime.now()));
    // 1 transaksi baru (+ pengaturan "terakhir dipakai" bila berubah)
    expect(b.writes, lessThanOrEqualTo(2));
    // dimuat ulang dari penyimpanan → utuh
    await s.load();
    expect(s.txns.length, 51);
  });

  test('cadangan ke file lalu pulihkan → data kembali utuh', () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    await s.upsertTxn(Txn(id: 't1', type: TxType.income, amount: 750000,
        walletId: cash.id, date: DateTime(2026, 5, 1), note: 'gaji'));
    await s.upsertDebt(Debt(id: 'd1', kind: 'receivable', person: 'Budi',
        amount: 100000, date: DateTime(2026, 5, 2)));
    await s.setThemeColor(0xFF6A1B9A);
    final raw = await s.exportBackup();
    final info = AppStore.inspectBackup(raw);
    expect(info.txns, s.txns.length);

    await s.resetAll();
    expect(s.txns, isEmpty);
    await s.importBackup(raw);
    expect(s.txns.single.note, 'gaji');
    expect(s.debt('d1')?.person, 'Budi');
    expect(s.themeColor.value, 0xFF6A1B9A);
    await s.load(); // tersimpan permanen
    expect(s.txns.single.amount, 750000);

    expect(() => AppStore.inspectBackup('{"app":"lain"}'),
        throwsFormatException);
  });

  test('piutang & utang: saldo berubah, laporan pemasukan tidak', () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    cash.initialBalance = 1000000;
    await s.upsertWallet(cash);
    final p = s.currentPeriod;

    final d = Debt(id: newId(), kind: 'receivable', person: 'Andi',
        amount: 300000, date: DateTime.now(), walletId: cash.id,
        dueDate: DateTime.now().subtract(const Duration(days: 1)));
    await s.upsertDebt(d);
    expect(s.walletBalance(cash.id), 700000);
    expect(s.totalReceivable, 300000);
    expect(d.overdue, isTrue);

    d.payments.add(DebtPayment(id: newId(), amount: 100000,
        date: DateTime.now(), walletId: cash.id));
    await s.upsertDebt(d);
    expect(s.walletBalance(cash.id), 800000);
    expect(d.remaining, 200000);

    d.payments.add(DebtPayment(id: newId(), amount: 200000,
        date: DateTime.now(), walletId: cash.id));
    await s.upsertDebt(d);
    expect(d.settled, isTrue);
    expect(s.walletBalance(cash.id), 1000000);
    expect(s.totalReceivable, 0);

    // utang: uang masuk saat pinjam, keluar saat bayar
    final u = Debt(id: newId(), kind: 'payable', person: 'Supplier',
        amount: 500000, date: DateTime.now(), walletId: cash.id);
    await s.upsertDebt(u);
    expect(s.walletBalance(cash.id), 1500000);
    expect(s.totalPayable, 500000);

    // tidak tercatat sebagai pemasukan/pengeluaran
    final list = s.txnsIn(p);
    expect(s.sumOf(list, TxType.income), 0);
    expect(s.sumOf(list, TxType.expense), 0);

    await s.deleteDebt(u.id);
    expect(s.walletBalance(cash.id), 1000000);
  });

  test('transaksi rutin: tercatat otomatis termasuk yang terlewat', () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    final cat = s.categoriesOf(TxType.expense).first;
    final r = Recurring(id: newId(), type: TxType.expense, amount: 150000,
        categoryId: cat.id, walletId: cash.id, freq: 'monthly', day: 5,
        startDate: DateTime(2026, 1, 5), lastRun: DateTime(2026, 1, 5),
        note: 'Cicilan');
    s.recurrings.add(r);
    await s.runRecurringNow(DateTime(2026, 4, 10));
    final made = s.txns.where((t) => t.recurringId == r.id).toList();
    expect(made.map((t) => t.date.month).toSet(), {2, 3, 4});
    // dijalankan lagi hari yang sama → tidak dobel
    await s.runRecurringNow(DateTime(2026, 4, 10));
    expect(s.txns.where((t) => t.recurringId == r.id).length, 3);
    expect(r.nextDue(DateTime(2026, 4, 10)), DateTime(2026, 5, 5));

    final w = Recurring(id: newId(), type: TxType.income, amount: 1,
        walletId: cash.id, freq: 'weekly', day: DateTime.monday,
        startDate: DateTime(2026, 6, 1));
    expect(w.dueDates(DateTime(2026, 6, 15)).length, 3); // 1, 8, 15 Juni
  });

  test('anggaran: pengeluaran per periode', () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    final cat = s.categoriesOf(TxType.expense).first..budget = 1000000;
    await s.upsertCategory(cat);
    await s.upsertTxn(Txn(id: newId(), type: TxType.expense, amount: 850000,
        categoryId: cat.id, walletId: cash.id, date: DateTime.now()));
    expect(s.budgetCategories.map((c) => c.id), contains(cat.id));
    expect(s.spentIn(s.currentPeriod, cat.id), 850000);
    expect(s.spentIn(s.currentPeriod.shift(-1, 1), cat.id), 0);
  });

  test('barang qty: jual sebagian, modal dibagi proporsional', () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    cash.initialBalance = 1000000;
    await s.upsertWallet(cash);
    final asset = Wallet(id: newId(), name: 'Casing', icon: 'inventory',
        color: 1, kind: 'asset');
    await s.upsertWallet(asset);
    final it = Item(id: newId(), walletId: asset.id, name: 'Casing iPhone',
        qty: 5, buyPrice: 100000, buyDate: DateTime.now(),
        buyWalletId: cash.id, targetPrice: 150000,
        costs: [ItemCost(id: newId(), name: 'Ongkir', amount: 10000,
            date: DateTime.now(), walletId: cash.id)]);
    await s.upsertItem(it);
    expect(it.unitCost, 22000);
    expect(s.walletBalance(cash.id), 890000);

    final part = await s.sellItem(it, qty: 2, price: 70000,
        date: DateTime.now(), walletId: cash.id);
    expect(part.qty, 2);
    expect(part.totalCost, 44000); // 40.000 + ongkir 4.000
    expect(part.profit, 26000);
    expect(it.qty, 3);
    expect(it.totalCost, 66000);
    expect(it.targetPrice, 90000);
    expect(s.walletBalance(asset.id), 66000);
    expect(s.walletBalance(cash.id), 890000 + 70000);
    final sum = s.assetSummary(asset.id);
    expect((sum.stockCount, sum.soldCount, sum.profit), (3, 2, 26000));

    // jual sisa semuanya
    final rest = await s.sellItem(it, qty: 3, price: 99000,
        date: DateTime.now(), walletId: cash.id);
    expect(rest.id, it.id);
    expect(it.sold, isTrue);
    expect(s.walletBalance(asset.id), 0);
  });

  test('jual-beli keluar masuk: uang↔barang dan tukar tambah barang↔barang',
      () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    cash.initialBalance = 10000000;
    await s.upsertWallet(cash);
    final asset = Wallet(id: newId(), name: 'iPhone', icon: 'inventory',
        color: 1, kind: 'asset');
    await s.upsertWallet(asset);

    // uang keluar → barang masuk
    final x = Item(id: newId(), walletId: asset.id, name: 'iPhone 13',
        buyPrice: 6000000, buyDate: DateTime(2026, 5, 1), buyWalletId: cash.id);
    await s.upsertItem(x);
    expect(s.walletBalance(cash.id), 4000000);
    expect(s.walletBalance(asset.id), 6000000);

    // dijual 7jt: dibayar iPhone 11 (nilai 3jt) + uang 4jt
    final y = Item(id: newId(), walletId: asset.id, name: 'iPhone 11',
        buyPrice: 3000000, buyDate: DateTime(2026, 5, 3));
    await s.sellItem(x, qty: 1, price: 7000000, date: DateTime(2026, 5, 3),
        walletId: cash.id, buyer: 'Rina', tradeIn: y);
    expect(x.profit, 1000000);
    expect(x.cashReceived, 4000000);
    expect(s.walletBalance(cash.id), 8000000); // hanya uang yang masuk
    expect(s.walletBalance(asset.id), 3000000); // iPhone 11 masuk stok
    expect(s.item(y.id)?.supplier, 'Rina');
    expect(s.tradeSource(y)?.id, x.id);
    final p = s.currentPeriod;
    final may = s.txnsIn(Period(DateTime(2026, 5, 1), DateTime(2026, 6, 1)));
    expect(s.sumOf(may, TxType.income), 1000000); // laba saja
    expect(p, isNotNull);

    // riwayat: 2 masuk, 1 keluar
    final moves = s.stockMoves(asset.id);
    expect(moves.where((m) => m.inbound).length, 2);
    expect(moves.where((m) => !m.inbound).single.cash, 4000000);

    // koreksi nilai tukar → uang tetap, harga jual menyesuaikan
    y.buyPrice = 2500000;
    await s.upsertItem(y);
    expect(x.sellPrice, 6500000);
    expect(s.walletBalance(cash.id), 8000000);

    // tukar dengan barang lebih mahal: saya yang menambah uang
    final z = Item(id: newId(), walletId: asset.id, name: 'iPhone 15',
        buyPrice: 9000000, buyDate: DateTime(2026, 5, 5));
    await s.sellItem(y, qty: 1, price: 3000000, date: DateTime(2026, 5, 5),
        walletId: cash.id, tradeIn: z);
    expect(y.cashReceived, -6000000);
    expect(s.walletBalance(cash.id), 2000000);
    expect(s.walletBalance(asset.id), 9000000);

    // batal jual x ditolak karena iPhone 11 hasil tukarnya sudah dijual
    expect(await s.cancelSale(x), isFalse);
    expect(await s.cancelSale(y), isTrue); // iPhone 15 keluar lagi
    expect(s.item(z.id), isNull);
    expect(s.walletBalance(cash.id), 8000000);
    expect(await s.cancelSale(x), isTrue);
    expect(s.item(y.id), isNull);
    expect(s.walletBalance(cash.id), 4000000);
    expect(s.walletBalance(asset.id), 6000000);
  });

  test('spesifikasi iPhone tersimpan & ikut terbawa saat jual sebagian', () async {
    final s = await _fresh();
    final asset = Wallet(id: newId(), name: 'iPhone', icon: 'inventory',
        color: 1, kind: 'asset');
    await s.upsertWallet(asset);
    final spec = PhoneSpec(model: 'iPhone 13 Pro', storage: '256GB',
        region: 'iBox', bh: 86, minus: ['Dent'], note: 'pojok kanan');
    expect(spec.title, 'iPhone 13 Pro 256GB');
    expect(spec.summary, 'iBox • BH 86% • Dent • pojok kanan');
    final it = Item(id: 'p1', walletId: asset.id, name: spec.title, qty: 2,
        buyPrice: 20000000, buyDate: DateTime.now(), phone: spec);
    await s.upsertItem(it);
    await s.load();
    final back = s.item('p1')!;
    expect(back.phone?.region, 'iBox');
    expect(back.phone?.minus, ['Dent']);
    final part = await s.sellItem(back, qty: 1, price: 11000000,
        date: DateTime.now());
    expect(part.phone?.bh, 86);
    // data lama "Inter" otomatis jadi "WiFi Only"
    expect(PhoneSpec.fromJson({'region': 'Inter'}).region, 'WiFi Only');
    // barang lama tanpa spesifikasi tetap terbaca
    expect(Item.fromJson(Item(id: 'x', walletId: 'w', name: 'Casing',
            buyPrice: 1, buyDate: DateTime.now()).toJson()).phone, isNull);
  });

  test('ringkasan: jual-beli aset, lain-lain, dan total', () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    final asset = Wallet(id: newId(), name: 'iPhone', icon: 'inventory',
        color: 1, kind: 'asset');
    await s.upsertWallet(asset);
    final d = DateTime(2026, 5, 10);
    final p = Period(DateTime(2026, 5, 1), DateTime(2026, 6, 1));
    final a = Item(id: newId(), walletId: asset.id, name: 'iPhone 13',
        buyPrice: 6000000, buyDate: d, buyWalletId: cash.id,
        costs: [ItemCost(id: newId(), name: 'Servis', amount: 200000,
            date: d, walletId: cash.id)]);
    await s.upsertItem(a);
    await s.upsertItem(Item(id: newId(), walletId: asset.id, name: 'Casing',
        qty: 3, buyPrice: 300000, buyDate: d, buyWalletId: cash.id));
    await s.sellItem(a, qty: 1, price: 7000000, date: d, walletId: cash.id,
        tradeIn: Item(id: newId(), walletId: asset.id, name: 'iPhone 11',
            buyPrice: 2000000, buyDate: d));
    final cat = s.categoriesOf(TxType.expense).first;
    await s.upsertTxn(Txn(id: newId(), type: TxType.expense, amount: 500000,
        categoryId: cat.id, walletId: cash.id, date: d));
    await s.upsertTxn(Txn(id: newId(), type: TxType.income, amount: 100000,
        walletId: cash.id, date: d));

    final f = s.flowSummary(p);
    expect((f.buy, f.buyUnits), (6300000, 4));
    expect((f.tradeIn, f.tradeInUnits), (2000000, 1));
    expect(f.costs, 200000);
    expect((f.sales, f.salesUnits, f.tradePaid), (7000000, 1, 2000000));
    expect((f.cogs, f.profit), (6200000, 800000));
    expect(f.turnover, 6300000 + 2000000 + 200000 + 7000000);
    expect((f.otherIn, f.otherOut), (100000, 500000));
    expect(f.totalIn, 7100000);
    expect(f.totalOut, 6300000 + 2000000 + 200000 + 500000);
    expect(f.netProfit, 400000);
    // laba bersih = selisih pemasukan − pengeluaran di laporan biasa
    final list = s.txnsIn(p);
    expect(s.sumOf(list, TxType.income) - s.sumOf(list, TxType.expense),
        f.netProfit);
    expect(s.flowSummary(Period(DateTime(2026, 6, 1), DateTime(2026, 7, 1)))
        .hasTrade, isFalse);
  });

  test('cadangan otomatis mingguan: menimpa file yang sama', () async {
    final s = await _fresh();
    final files = <String, String>{}; // nama → isi (tiruan folder Download)
    var writes = 0;
    AppStore.autoBackupWriter = (name, bytes) async {
      writes++;
      files[name] = String.fromCharCodes(bytes);
      return 'Download/FinFree/$name';
    };
    final d0 = DateTime(2026, 12, 1, 9);
    // data kosong → belum perlu dicadangkan
    expect(await s.runAutoBackupIfDue(now: d0), isFalse);

    final cash = s.cashWallets.first;
    await s.upsertTxn(Txn(id: 'a1', type: TxType.expense, amount: 1000,
        walletId: cash.id, date: d0));
    expect(await s.runAutoBackupIfDue(now: d0), isTrue);
    expect(s.autoBackupLocation,
        'Download/FinFree/${AppStore.autoBackupFile}');
    expect(s.lastBackupAt, d0); // pengingat cadangan ikut reset

    // dibuka lagi 3 hari kemudian → belum waktunya
    await s.upsertTxn(Txn(id: 'a2', type: TxType.expense, amount: 2000,
        walletId: cash.id, date: d0));
    expect(await s.runAutoBackupIfDue(now: d0.add(const Duration(days: 3))),
        isFalse);
    // 7 hari kemudian → dicadangkan lagi, file yang SAMA ditimpa
    expect(await s.runAutoBackupIfDue(now: d0.add(const Duration(days: 7))),
        isTrue);
    expect(writes, 2);
    expect(files.keys, [AppStore.autoBackupFile]);
    expect(AppStore.inspectBackup(files.values.single).txns, 2);

    // tombol "perbarui sekarang" tetap jalan walau belum 7 hari
    expect(await s.runAutoBackupIfDue(
            now: d0.add(const Duration(days: 8)), force: true),
        isTrue);
    expect(writes, 3);

    // dimatikan → tidak otomatis lagi; tersimpan setelah aplikasi dibuka ulang
    await s.setAutoBackup(false);
    expect(await s.runAutoBackupIfDue(now: d0.add(const Duration(days: 30))),
        isFalse);
    await s.load();
    expect(s.autoBackup, isFalse);
    expect(s.lastAutoBackupAt, d0.add(const Duration(days: 8)));
  });

  test('proyeksi: gaji, cicilan, UKT, nikah, jual aset', () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    cash.initialBalance = 50000000;
    await s.upsertWallet(cash);
    await s.upsertDebt(Debt(id: 'utang', kind: 'payable', person: 'Bank',
        amount: 28000000, date: DateTime(2026, 11, 1)));
    s.projection.tradeMode = 'off';
    s.projection.horizon = 0;
    PlanItem pl(String n, PlanKind k, int amt, DateTime st, int every,
            {String? debtId}) =>
        PlanItem(id: newId(), name: n, kind: k, amount: amt, start: st,
            every: every, debtId: debtId);
    await s.upsertPlan(pl('Gaji', PlanKind.income, 8200000, DateTime(2027, 1), 1));
    await s.upsertPlan(pl('Hidup', PlanKind.expense, 2000000, DateTime(2026, 12), 1));
    await s.upsertPlan(pl('Cicilan', PlanKind.debt, 4000000, DateTime(2027, 1), 1,
        debtId: 'utang'));
    await s.upsertPlan(pl('Menikah', PlanKind.expense, 50000000, DateTime(2027, 5), 0));
    await s.upsertPlan(pl('UKT adik', PlanKind.expense, 7500000, DateTime(2027, 2), 6));

    final pr = buildProjection(s, now: DateTime(2026, 12, 15));
    expect(pr.months.length, 13); // Des 2026 – Des 2027
    expect(pr.months.first.kas, 48000000);
    expect(pr.months[1].utang, 24000000);
    expect(pr.months[2].kas, 44900000); // UKT Feb
    expect(pr.months[2].notes, contains('UKT adik'));
    final mei = pr.months[5];
    expect(mei.kas, 1500000);
    expect(mei.heavy, isTrue);
    expect(pr.lowest.month, DateTime(2027, 5));
    expect(pr.months[7].utang, 0); // lunas Juli
    expect(pr.months[7].notes.join(), contains('lunas'));
    expect(pr.months[8].flow, -1300000); // UKT Agu, cicilan sudah selesai
    expect(pr.last.kas, 29400000);
    expect(pr.last.net, 29400000);
    expect(pr.netNow, 22000000);

    // jual barang stok: kas naik harga jual, aset turun sebesar modal
    final aw = Wallet(id: 'aw', name: 'Stok', icon: 'box', color: 0xFF5E35B1,
        kind: 'asset');
    await s.upsertWallet(aw);
    await s.upsertItem(Item(id: 'hp', walletId: 'aw', name: 'iPhone 13',
        buyPrice: 9000000, buyDate: DateTime(2026, 12, 1)));
    await s.upsertPlan(PlanItem(id: 'jual', name: 'Jual iPhone',
        kind: PlanKind.sell, amount: 10500000, start: DateTime(2027, 1),
        itemId: 'hp'));
    final pr2 = buildProjection(s, now: DateTime(2026, 12, 15));
    expect(pr2.months[0].aset, 9000000);
    expect(pr2.months[1].aset, 0);
    expect(pr2.months[1].kas - pr.months[1].kas, 10500000);

    // laba jual-beli manual, separuh diputar ke stok
    s.projection
      ..tradeMode = 'manual'
      ..tradeManual = 2000000
      ..reinvestPct = 50;
    final pr3 = buildProjection(s, now: DateTime(2026, 12, 15));
    expect(pr3.months[2].aset - pr2.months[2].aset, 3000000); // 3 bln × 1 jt
  });

  test('cadangan membawa rencana proyeksi; cadangan lama tetap bisa dimuat',
      () async {
    final s = await _fresh();
    final cash = s.cashWallets.first;
    await s.upsertTxn(Txn(id: 't1', type: TxType.income, amount: 500000,
        walletId: cash.id, date: DateTime(2026, 5, 1)));
    await s.upsertPlan(PlanItem(id: 'p1', name: 'Menikah',
        kind: PlanKind.expense, amount: 50000000, start: DateTime(2027, 5)));
    s.projection.safeCash = 15000000;
    await s.setProjection(s.projection);
    final raw = await s.exportBackup();

    await s.resetAll();
    expect(s.plans, isEmpty);
    await s.importBackup(raw);
    expect(s.plan('p1')?.name, 'Menikah');
    expect(s.projection.safeCash, 15000000);
    await s.load();
    expect(s.plan('p1')?.start, DateTime(2027, 5));

    // file cadangan versi sebelum ada fitur proyeksi
    final old = jsonDecode(raw) as Map<String, dynamic>;
    old.remove('plans');
    (old['settings'] as Map).remove('projection');
    await s.importBackup(jsonEncode(old));
    expect(s.txns.single.id, 't1');
    expect(s.plans, isEmpty);
    expect(s.projection.safeCash, 0);
    expect(buildProjection(s).months, isNotEmpty);
  });

  test('proyeksi utang: macet terdeteksi, cicilan tanpa catatan ikut turun', () async {
    final s = await _fresh();
    s.projection.tradeMode = 'off';
    await s.upsertDebt(Debt(id: 'u', kind: 'payable', person: 'Bank',
        amount: 28000000, date: DateTime(2026, 11, 1)));
    final now = DateTime(2026, 12, 15);

    // tanpa rencana apa pun → sisa utang tetap & ditandai macet
    var pr = buildProjection(s, now: now);
    expect(pr.last.utang, 28000000);
    expect(pr.debts.single.stuck, isTrue);

    // cicilan biasa TANPA tautan & tanpa sisa → hanya pengeluaran
    final c = PlanItem(id: 'c', name: 'Cicilan motor', kind: PlanKind.debt,
        amount: 1000000, start: DateTime(2027, 1), every: 1);
    await s.upsertPlan(c);
    pr = buildProjection(s, now: now);
    expect(pr.last.utang, 28000000);
    expect(pr.debts.length, 1);

    // diberi sisa utang sendiri 3 jt → utang ikut turun lalu berhenti
    c.principal = 3000000;
    await s.upsertPlan(c);
    pr = buildProjection(s, now: now);
    expect(pr.months[0].utang, 31000000);
    expect(pr.months[3].utang, 28000000); // Mar 2027 lunas
    final own = pr.debts.firstWhere((t) => t.key == 'plan:c');
    expect(own.paidOff, DateTime(2027, 3));
    expect(pr.months[4].lines.where((l) => l.planId == 'c'), isEmpty);

    // cicilan bulanan tertaut + pelunasan sebagian sekali
    await s.upsertPlan(PlanItem(id: 'b', name: 'Cicilan Bank', kind: PlanKind.debt,
        amount: 4000000, start: DateTime(2027, 1), every: 1, debtId: 'u'));
    await s.upsertPlan(PlanItem(id: 'x', name: 'Pelunasan', kind: PlanKind.debt,
        amount: 10000000, start: DateTime(2027, 2), debtId: 'u'));
    pr = buildProjection(s, now: now);
    final bank = pr.debts.firstWhere((t) => t.key == 'u');
    expect(bank.stuck, isFalse);
    expect(pr.months[1].debtLeft['u'], 24000000);
    expect(pr.months[2].debtLeft['u'], 10000000); // −4 jt −10 jt
    expect(bank.paidOff, DateTime(2027, 5)); // 10 → 6 → 2 → 0 (bayar 2 jt)
    expect(pr.months[5].lines.firstWhere((l) => l.planId == 'b').kas, -2000000);
    expect(pr.last.utang, 0);
  });

  test('proyeksi 2 tahun: s/d Des +2 tahun, keterangan per bulan', () async {
    final s = await _fresh();
    s.projection
      ..tradeMode = 'off'
      ..horizon = -2;
    await s.upsertPlan(PlanItem(id: 'g', name: 'Gaji', kind: PlanKind.income,
        amount: 8000000, start: DateTime(2027, 1), every: 1));
    await s.upsertPlan(PlanItem(id: 'n', name: 'Menikah', kind: PlanKind.expense,
        amount: 50000000, start: DateTime(2027, 5)));
    await s.upsertPlan(PlanItem(id: 'p', name: 'Pajak mobil', kind: PlanKind.expense,
        amount: 3000000, start: DateTime(2027, 7), every: 12));
    final pr = buildProjection(s, now: DateTime(2026, 12, 15));
    expect(pr.months.length, 25); // Des 2026 – Des 2028
    expect(pr.last.month, DateTime(2028, 12));
    final mei = pr.months[5];
    expect(mei.events.single.label, 'Menikah');
    expect(mei.routine.masuk, 8000000);
    expect(mei.caption, 'Menikah');
    // pajak tahunan muncul lagi di Juli 2028
    expect(pr.months[19].month, DateTime(2028, 7));
    expect(pr.months[19].caption, 'Pajak mobil');
    expect(pr.months[1].events, isEmpty);

    s.projection.horizon = 0;
    expect(buildProjection(s, now: DateTime(2026, 12, 15)).months.length, 13);
  });

  test('riwayat 1 tahun ke belakang dari catatan nyata', () async {
    final s = await _fresh();
    s.projection.tradeMode = 'off';
    final cash = s.cashWallets.first;
    cash.initialBalance = 1000000;
    await s.upsertWallet(cash);
    final salary = s.categoriesOf(TxType.income).first;
    final food = s.categoriesOf(TxType.expense).first;
    await s.upsertTxn(Txn(id: newId(), type: TxType.income, amount: 5000000,
        walletId: cash.id, categoryId: salary.id, date: DateTime(2026, 3, 10)));
    await s.upsertTxn(Txn(id: newId(), type: TxType.expense, amount: 2000000,
        walletId: cash.id, categoryId: food.id, date: DateTime(2026, 4, 5)));
    final aw = Wallet(id: 'aw', name: 'Stok', icon: 'box', color: 0xFF5E35B1,
        kind: 'asset');
    await s.upsertWallet(aw);
    await s.upsertItem(Item(id: 'hp', walletId: 'aw', name: 'iPhone',
        buyPrice: 9000000, buyDate: DateTime(2026, 3, 1), buyWalletId: cash.id,
        sold: true, sellPrice: 10000000, sellDate: DateTime(2026, 5, 2),
        sellWalletId: cash.id));
    final d = Debt(id: 'u', kind: 'payable', person: 'Andi', amount: 6000000,
        date: DateTime(2026, 3, 15), walletId: cash.id);
    d.payments.add(DebtPayment(id: newId(), amount: 2000000,
        date: DateTime(2026, 4, 20), walletId: cash.id));
    await s.upsertDebt(d);

    final pr = buildProjection(s, now: DateTime(2026, 6, 15));
    final h = pr.history;
    expect(h.map((m) => m.month).toList(),
        [DateTime(2026, 3), DateTime(2026, 4), DateTime(2026, 5)]);
    expect(h.every((m) => m.actual), isTrue);
    expect(h[0].kas, 3000000); // 1 + 5 − 9 (beli) + 6 (pinjam)
    expect(h[0].aset, 9000000);
    expect(h[0].utang, 6000000);
    expect(h[1].kas, -1000000); // −2 makan −2 bayar utang
    expect(h[1].utang, 4000000);
    expect(h[2].kas, 9000000); // +10 hasil jual
    expect(h[2].aset, 0);
    expect(h[2].events.first.label, 'Jual-beli aset');
    // proyeksi tersambung dengan riwayat
    expect(pr.months.first.kasStart, h.last.kas);
    expect(pr.all.length, h.length + pr.months.length);
    expect(pr.last.month, DateTime(2028, 12)); // bawaan: 2 tahun ke depan

    // data lebih tua dari Januari tahun lalu tidak ditampilkan
    await s.upsertTxn(Txn(id: newId(), type: TxType.income, amount: 1,
        walletId: cash.id, categoryId: salary.id, date: DateTime(2023, 1, 1)));
    final pr2 = buildProjection(s, now: DateTime(2026, 6, 15));
    expect(pr2.history.first.month, DateTime(2025, 1));
    expect(pr2.history.length, 17); // Jan 2025 – Mei 2026
  });

  test('periode helper tetap benar', () {
    final p = Period.cycle(DateTime(2026, 3, 10), 25);
    expect(p.start, DateTime(2026, 2, 25));
  });
}
