import 'format.dart';
import 'models.dart';
import 'store.dart';

/// Asal sebuah baris proyeksi.
enum ProjSource { recurring, plan, debtDue, trade, actual }

/// Satu pergerakan di bulan proyeksi.
class ProjLine {
  final String label;
  final ProjSource source;
  final int kas; // + masuk / − keluar dari uang
  final int aset; // perubahan nilai aset non-kas
  final int utang; // perubahan sisa utang (− = berkurang)
  final int piutang; // perubahan sisa piutang
  final String? planId;
  const ProjLine(this.label, this.source,
      {this.kas = 0, this.aset = 0, this.utang = 0, this.piutang = 0, this.planId});
}

class ProjMonth {
  final DateTime month;
  final int kasStart;
  final int kas, aset, utang, piutang;
  final List<ProjLine> lines;
  final List<String> notes;

  /// true = bulan yang sudah lewat (angka nyata dari catatan).
  final bool actual;

  /// Sisa tiap utang/piutang di akhir bulan (kunci: id utang, atau
  /// "plan:ID" untuk cicilan tanpa catatan utang).
  final Map<String, int> debtLeft;
  const ProjMonth({
    required this.month,
    required this.kasStart,
    required this.kas,
    required this.aset,
    required this.utang,
    required this.piutang,
    required this.lines,
    required this.notes,
    this.debtLeft = const {},
    this.actual = false,
  });

  int get net => kas + aset + piutang - utang;

  /// Arus kas bersih bulan ini.
  int get flow => kas - kasStart;
  int get inflow => lines.where((l) => l.kas > 0).fold(0, (s, l) => s + l.kas);
  int get outflow => lines.where((l) => l.kas < 0).fold(0, (s, l) => s - l.kas);

  /// Pergerakan istimewa bulan ini (bukan rutin bulanan): rencana sekali /
  /// berkala, jual-beli aset, pelunasan, jatuh tempo.
  List<ProjLine> get events => actual
      ? ([...lines.where((l) => l.kas != 0)]
            ..sort((a, b) => b.kas.abs().compareTo(a.kas.abs())))
          .take(3)
          .toList()
      : [
        for (final l in lines)
          if (l.source == ProjSource.debtDue ||
              (l.source == ProjSource.plan &&
                  (AppStore.I.plan(l.planId)?.every ?? 0) != 1))
            l
      ];

  /// Total rutin bulanan (gaji, biaya hidup, cicilan, laba jual-beli).
  ({int masuk, int keluar}) get routine {
    final ev = events.toSet();
    var a = 0, b = 0;
    for (final l in lines) {
      if (ev.contains(l)) continue;
      if (l.kas > 0) a += l.kas;
      if (l.kas < 0) b -= l.kas;
    }
    return (masuk: a, keluar: b);
  }

  /// Catatan lunas utang/piutang.
  List<String> get paidOffNotes =>
      notes.where((n) => n.endsWith('lunas')).toList();

  /// Keterangan singkat (untuk tabel).
  String get caption => [
        for (final l in events) l.label,
        ...paidOffNotes,
      ].join(', ');

  /// Bulan dengan pengeluaran besar (≥ 20% kas awal bulan) atau kas minus.
  bool get heavy =>
      kas < 0 || (flow < 0 && kasStart > 0 && -flow * 5 >= kasStart);
}

/// Perjalanan satu utang/piutang selama proyeksi.
class DebtTrack {
  final String key; // id utang atau "plan:ID"
  final String name;
  final bool receivable;
  final int start; // sisa sekarang
  final int end; // sisa di akhir proyeksi
  final DateTime? paidOff; // bulan lunas (null = belum lunas)
  final List<PlanItem> plans; // rencana yang membayarnya
  final DateTime? dueMonth; // dilunasi sekaligus saat jatuh tempo
  const DebtTrack({
    required this.key,
    required this.name,
    required this.receivable,
    required this.start,
    required this.end,
    required this.paidOff,
    required this.plans,
    this.dueMonth,
  });

  /// Tidak ada apa pun yang mengurangi sisa utang ini.
  bool get stuck => start > 0 && end == start;
}

class Projection {
  final int kas, aset, utang, piutang; // posisi saat ini (nyata)
  final List<DebtTrack> debts;

  /// Bulan-bulan yang sudah lewat (mulai Januari tahun lalu).
  final List<ProjMonth> history;
  final int tradeProfit; // laba jual-beli/bulan yang dipakai
  final List<ProjMonth> months;
  const Projection({
    required this.kas,
    required this.aset,
    required this.utang,
    required this.piutang,
    required this.tradeProfit,
    required this.months,
    this.debts = const [],
    this.history = const [],
  });

  int get netNow => kas + aset + piutang - utang;
  ProjMonth get last => months.last;

  /// Riwayat + proyeksi, berurutan.
  List<ProjMonth> get all => [...history, ...months];
  ProjMonth get lowest =>
      months.reduce((a, b) => b.kas < a.kas ? b : a);
}

/// Hitung proyeksi bulanan dari saldo nyata saat ini + transaksi rutin +
/// jatuh tempo utang + laba jual-beli + rencana pengguna.
/// Baris pertama = bulan berjalan (hanya yang belum tercatat).
Projection buildProjection(AppStore s, {DateTime? now}) {
  now ??= DateTime.now();
  final cfg = s.projection;
  final today = DateTime(now.year, now.month, now.day);
  final first = DateTime(now.year, now.month);
  // horizon > 0 = jumlah bulan; 0 = s/d Des tahun depan; −N = s/d Des +N tahun
  final last = cfg.horizon <= 0
      ? DateTime(now.year + (cfg.horizon == 0 ? 1 : -cfg.horizon), 12)
      : DateTime(now.year, now.month + cfg.horizon - 1);

  var kas = s.totalBalance, aset = s.totalAssets;
  final open = s.debts.where((d) => !d.settled).toList();
  final left = {for (final d in open) d.id: d.remaining};
  // cicilan tanpa catatan utang tapi punya sisa utang sendiri
  final ownDebt = [
    for (final p in s.plans)
      if (p.active && p.kind == PlanKind.debt && p.debtId == null && p.principal > 0) p
  ];
  for (final p in ownDebt) {
    left['plan:${p.id}'] = p.principal;
  }
  int sumLeft(bool recv) =>
      open
          .where((d) => d.isReceivable == recv)
          .fold(0, (a, d) => a + (left[d.id] ?? 0)) +
      (recv ? 0 : ownDebt.fold(0, (a, p) => a + (left['plan:${p.id}'] ?? 0)));
  final startUtang = sumLeft(false), startPiutang = sumLeft(true);
  final months = <ProjMonth>[];
  final soldPlan = <String>{};
  final plannedDebts = {
    for (final p in s.plans)
      if (p.active && p.kind == PlanKind.debt && p.debtId != null) p.debtId!
  };
  final trade = s.projectedTradeProfit;
  // laba jual-beli yang sudah terjadi bulan ini (dikurangkan di bulan pertama)
  final realized = s
      .flowSummary(Period(first, DateTime(first.year, first.month + 1)))
      .profit;

  for (var m = first; !m.isAfter(last); m = DateTime(m.year, m.month + 1)) {
    final next = DateTime(m.year, m.month + 1);
    final lines = <ProjLine>[];
    final notes = <String>[];

    // 1. transaksi rutin yang sudah diatur di aplikasi
    if (cfg.includeRecurring) {
      for (final r in s.recurrings.where((r) => r.active)) {
        if (r.type == TxType.transfer) continue;
        if (s.wallet(r.walletId)?.isAsset ?? false) continue;
        final n = r
            .dueDates(next.subtract(const Duration(days: 1)))
            .where((d) => !d.isBefore(m) && d.isAfter(today))
            .length;
        if (n == 0) continue;
        final label = r.note.isNotEmpty
            ? r.note
            : (s.category(r.categoryId)?.name ?? 'Transaksi rutin');
        final v = r.amount * n;
        lines.add(ProjLine(label, ProjSource.recurring,
            kas: r.type == TxType.income ? v : -v));
      }
    }

    // 2. rencana pengguna
    void payDebt(Debt d, int want, String label, ProjSource src, String? planId) {
      final pay = want.clamp(0, left[d.id] ?? 0);
      if (pay <= 0) return;
      left[d.id] = left[d.id]! - pay;
      lines.add(d.isReceivable
          ? ProjLine(label, src, kas: pay, piutang: -pay, planId: planId)
          : ProjLine(label, src, kas: -pay, utang: -pay, planId: planId));
      if (left[d.id] == 0) {
        notes.add(d.isReceivable ? 'Piutang ${d.person} lunas' : 'Utang ${d.person} lunas');
      }
    }

    for (final p in s.plans.where((p) => p.occursIn(m))) {
      final periodic = p.every != 1;
      switch (p.kind) {
        case PlanKind.income:
          lines.add(ProjLine(p.name, ProjSource.plan, kas: p.amount, planId: p.id));
        case PlanKind.expense:
          lines.add(ProjLine(p.name, ProjSource.plan, kas: -p.amount, planId: p.id));
        case PlanKind.debt:
          final d = s.debt(p.debtId);
          final own = 'plan:${p.id}';
          if (p.debtId == null && left.containsKey(own)) {
            final pay = p.amount.clamp(0, left[own]!);
            if (pay > 0) {
              left[own] = left[own]! - pay;
              lines.add(ProjLine(p.name, ProjSource.plan,
                  kas: -pay, utang: -pay, planId: p.id));
              if (left[own] == 0) notes.add('${p.name} lunas');
            }
            continue;
          } else if (p.debtId == null) {
            lines.add(ProjLine(p.name, ProjSource.plan, kas: -p.amount, planId: p.id));
          } else {
            if (d != null && left.containsKey(d.id)) {
              payDebt(d, p.amount, p.name, ProjSource.plan, p.id);
            }
            continue; // catatan "lunas" sudah ditangani
          }
        case PlanKind.sell:
          var cost = p.cost;
          if (p.itemId != null) {
            final it = s.item(p.itemId);
            if (it == null || it.sold || soldPlan.contains(it.id)) continue;
            soldPlan.add(it.id);
            cost = it.totalCost;
          }
          lines.add(ProjLine(p.name, ProjSource.plan,
              kas: p.amount, aset: -cost, planId: p.id));
        case PlanKind.buy:
          lines.add(ProjLine(p.name, ProjSource.plan,
              kas: -p.amount, aset: p.amount, planId: p.id));
      }
      if (periodic) notes.add(p.name);
    }

    // 3. jatuh tempo utang/piutang (tanpa rencana cicilan)
    if (cfg.includeDebtDue) {
      for (final d in open) {
        if (d.dueDate == null || plannedDebts.contains(d.id)) continue;
        var due = DateTime(d.dueDate!.year, d.dueDate!.month);
        if (due.isBefore(first)) due = first; // sudah lewat → bulan ini
        if (due != m) continue;
        final before = notes.length;
        payDebt(d, left[d.id] ?? 0,
            '${d.isReceivable ? 'Piutang' : 'Utang'} ${d.person} jatuh tempo',
            ProjSource.debtDue, null);
        if (notes.length == before) {
          notes.add('Jatuh tempo ${d.person}');
        }
      }
    }

    // 4. laba jual-beli aset yang terus berputar
    var tp = trade;
    if (m == first && tp > 0) tp = (tp - realized).clamp(0, tp);
    if (tp != 0) {
      final keep = (tp * cfg.reinvestPct / 100).round();
      lines.add(ProjLine('Laba jual-beli aset', ProjSource.trade,
          kas: tp - keep, aset: keep));
    }

    final kasStart = kas;
    for (final l in lines) {
      kas += l.kas;
      aset += l.aset;
    }
    months.add(ProjMonth(
      month: m,
      kasStart: kasStart,
      kas: kas,
      aset: aset,
      utang: sumLeft(false),
      piutang: sumLeft(true),
      lines: lines,
      notes: notes,
      debtLeft: Map.of(left),
    ));
  }

  DateTime? paidOff(String key) {
    for (final m in months) {
      if ((m.debtLeft[key] ?? 1) == 0) return m.month;
    }
    return null;
  }

  final tracks = <DebtTrack>[
    for (final d in open)
      DebtTrack(
        key: d.id,
        name: '${d.isReceivable ? 'Piutang' : 'Utang'} ${d.person}',
        receivable: d.isReceivable,
        start: d.remaining,
        end: months.last.debtLeft[d.id] ?? 0,
        paidOff: paidOff(d.id),
        plans: [
          for (final p in s.plans)
            if (p.kind == PlanKind.debt && p.debtId == d.id) p
        ],
        dueMonth: cfg.includeDebtDue &&
                d.dueDate != null &&
                !plannedDebts.contains(d.id)
            ? DateTime(d.dueDate!.year, d.dueDate!.month)
            : null,
      ),
    for (final p in ownDebt)
      DebtTrack(
        key: 'plan:${p.id}',
        name: p.name,
        receivable: false,
        start: p.principal,
        end: months.last.debtLeft['plan:${p.id}'] ?? 0,
        paidOff: paidOff('plan:${p.id}'),
        plans: [p],
      ),
  ];

  return Projection(
    kas: s.totalBalance,
    aset: s.totalAssets,
    utang: startUtang,
    piutang: startPiutang,
    tradeProfit: trade,
    months: months,
    debts: tracks,
    history: buildHistory(s, first),
  );
}

/// Angka nyata tiap akhir bulan, dari Januari tahun lalu sampai bulan lalu
/// (dimulai dari bulan pertama yang punya catatan).
List<ProjMonth> buildHistory(AppStore s, DateTime current) {
  var from = DateTime(current.year - 1, 1);
  final dates = [
    for (final t in s.txns) t.date,
    for (final i in s.items) i.buyDate,
    for (final d in s.debts) d.date,
  ];
  if (dates.isEmpty) return [];
  final earliest = dates.reduce((a, b) => a.isBefore(b) ? a : b);
  final e = DateTime(earliest.year, earliest.month);
  if (e.isAfter(from)) from = e;
  if (!from.isBefore(current)) return [];

  final cash = {for (final w in s.cashWallets) w.id};
  final assetW = {for (final w in s.assetWallets) w.id};
  int delta(Txn t) => switch (t.type) {
        TxType.income => cash.contains(t.walletId) ? t.amount : 0,
        TxType.expense => cash.contains(t.walletId) ? -t.amount : 0,
        TxType.transfer => (cash.contains(t.toWalletId) ? t.amount : 0) -
            (cash.contains(t.walletId) ? t.amount : 0),
      };
  String label(Txn t) {
    if (t.itemId != null) return 'Jual-beli aset';
    if (t.debtId != null) return 'Utang/piutang';
    if (t.type == TxType.transfer) return 'Transfer';
    return s.category(t.categoryId)?.name ?? 'Lainnya';
  }

  var kas = s.cashWallets.fold(0, (a, w) => a + w.initialBalance);
  for (final t in s.txns) {
    if (t.date.isBefore(from)) kas += delta(t);
  }

  int asetAt(DateTime end) {
    var v = 0;
    for (final i in s.items) {
      if (!assetW.contains(i.walletId) || !i.buyDate.isBefore(end)) continue;
      if (i.sold && i.sellDate != null && i.sellDate!.isBefore(end)) continue;
      v += i.buyPrice +
          i.costs.where((c) => c.date.isBefore(end)).fold(0, (a, c) => a + c.amount);
    }
    return v;
  }

  int debtAt(DateTime end, bool recv) {
    var v = 0;
    for (final d in s.debts) {
      if (d.isReceivable != recv || !d.date.isBefore(end)) continue;
      final paid = d.payments
          .where((p) => p.date.isBefore(end))
          .fold(0, (a, p) => a + p.amount);
      if (d.amount > paid) v += d.amount - paid;
    }
    return v;
  }

  final out = <ProjMonth>[];
  for (var m = from; m.isBefore(current); m = DateTime(m.year, m.month + 1)) {
    final next = DateTime(m.year, m.month + 1);
    final by = <String, int>{};
    final kasStart = kas;
    for (final t in s.txns) {
      if (t.date.isBefore(m) || !t.date.isBefore(next)) continue;
      final d = delta(t);
      if (d == 0) continue;
      kas += d;
      by[label(t)] = (by[label(t)] ?? 0) + d;
    }
    out.add(ProjMonth(
      month: m,
      kasStart: kasStart,
      kas: kas,
      aset: asetAt(next),
      utang: debtAt(next, false),
      piutang: debtAt(next, true),
      lines: [
        for (final e in by.entries)
          if (e.value != 0) ProjLine(e.key, ProjSource.actual, kas: e.value)
      ],
      notes: const [],
      actual: true,
    ));
  }
  return out;
}
