import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../format.dart';
import '../models.dart';
import '../projection.dart';
import '../store.dart';
import '../widgets.dart';

const kNetColor = Color(0xFF0F9D58);
const kDebtColor = Color(0xFFF4C542);

final _dfMon = DateFormat('MMM', 'id_ID');
final _dfMonY = DateFormat('MMM yyyy', 'id_ID');

/// Rupiah ringkas: "Rp51,8 jt".
String moneyShort(int v) {
  if (AppStore.I.hideBalance) return 'Rp •••';
  final neg = v < 0 ? '−' : '';
  final a = v.abs();
  String f(double x) => NumberFormat('#,##0.#', 'id_ID').format(x);
  if (a >= 1000000000) return '${neg}Rp${f(a / 1e9)} M';
  if (a >= 1000000) return '${neg}Rp${f(a / 1e6)} jt';
  if (a >= 1000) return '${neg}Rp${f(a / 1e3)} rb';
  return '${neg}Rp$a';
}

String planEveryLabel(int every) => switch (every) {
      0 => 'Sekali',
      1 => 'Tiap bulan',
      12 => 'Tiap tahun',
      _ => 'Tiap $every bulan',
    };

String planKindLabel(PlanKind k) => switch (k) {
      PlanKind.income => 'Pemasukan',
      PlanKind.expense => 'Pengeluaran',
      PlanKind.debt => 'Cicilan utang',
      PlanKind.sell => 'Jual aset',
      PlanKind.buy => 'Beli aset',
    };

IconData planKindIcon(PlanKind k) => switch (k) {
      PlanKind.income => Icons.south_west_rounded,
      PlanKind.expense => Icons.north_east_rounded,
      PlanKind.debt => Icons.request_quote_rounded,
      PlanKind.sell => Icons.sell_rounded,
      PlanKind.buy => Icons.add_shopping_cart_rounded,
    };

Color planKindColor(PlanKind k, BuildContext context) => switch (k) {
      PlanKind.income || PlanKind.sell => kIncomeColor,
      PlanKind.expense => kExpenseColor,
      PlanKind.debt => const Color(0xFFE65100),
      PlanKind.buy => Theme.of(context).colorScheme.primary,
    };

/// Tab Proyeksi: perkiraan kas, aset, utang & kekayaan bersih per bulan.
class ProjectionScreen extends StatefulWidget {
  const ProjectionScreen({super.key});

  @override
  State<ProjectionScreen> createState() => _ProjectionScreenState();
}

class _ProjectionScreenState extends State<ProjectionScreen> {
  bool _table = false;
  int? _year = DateTime.now().year; // filter tahun (null = semua)

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: AppStore.I, builder: (context, _) => _build(context));

  Projection? _pr;
  Projection pr0(BuildContext context) => _pr!;

  Widget _build(BuildContext context) {
    final s = AppStore.I;
    final pr = _pr = buildProjection(s);
    final cfg = s.projection;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();

    Widget horizonChip(int h, String label) => ChoiceChip(
          label: Text(label),
          selected: cfg.horizon == h,
          onSelected: (_) {
            cfg.horizon = h;
            s.setProjection(cfg);
          },
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Proyeksi'),
        actions: [
          IconButton(
            tooltip: 'Asumsi proyeksi',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => showAssumptionSheet(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-rencana',
        onPressed: () => openPlanForm(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Rencana'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
        children: [
          Text(
            '${_dfMonY.format(pr.all.first.month)} – '
            '${_dfMonY.format(pr.last.month)}',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              horizonChip(12, '12 bln'),
              const SizedBox(width: 6),
              horizonChip(0, 's/d Des ${now.year + 1}'),
              const SizedBox(width: 6),
              horizonChip(-2, 's/d Des ${now.year + 2}'),
            ]),
          ),
          const SizedBox(height: 8),
          _summary(context, pr),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 12, 8),
              child: Column(children: [
                SizedBox(height: 200, child: ProjectionChart(pr: pr)),
                const SizedBox(height: 6),
                Wrap(spacing: 14, runSpacing: 4, children: [
                  _legend('Kekayaan bersih', kNetColor),
                  _legend('Kas (uang)', cs.primary),
                  _legend('Sisa utang', kDebtColor, box: true),
                  if (pr.history.isNotEmpty)
                    _legend('Arsir = tercatat', cs.onSurface.withValues(alpha: 0.12), box: true),
                  if (cfg.safeCash > 0)
                    _legend('Batas kas aman', kExpenseColor, dashed: true),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Text('Per bulan',
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: false, label: Text('Ringkas')),
                ButtonSegment(value: true, label: Text('Tabel')),
              ],
              selected: {_table},
              onSelectionChanged: (v) => setState(() => _table = v.first),
            ),
          ]),
          const SizedBox(height: 6),
          ..._perMonth(context, pr),
          const SizedBox(height: 12),
          _debts(context, pr),
          const SizedBox(height: 12),
          _sources(context, pr),
          const SizedBox(height: 12),
          _assumptions(context, pr),
        ],
      ),
    );
  }

  Widget _legend(String label, Color c, {bool box = false, bool dashed = false}) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: box ? 12 : 16,
          height: box ? 10 : (dashed ? 2 : 3),
          decoration: BoxDecoration(
              color: dashed ? c.withValues(alpha: 0.6) : c,
              borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11.5)),
      ]);

  Widget _summary(BuildContext context, Projection pr) {
    final low = pr.lowest;
    final safe = AppStore.I.projection.safeCash;
    final lowBad = low.kas < 0 || (safe > 0 && low.kas < safe);
    final delta = pr.last.net - pr.netNow;
    return Row(children: [
      _stat(context, 'Kas akhir ${_dfMonY.format(pr.last.month)}',
          moneyShort(pr.last.kas), pr.last.kas < 0 ? kExpenseColor : kNetColor),
      const SizedBox(width: 6),
      _stat(context, 'Kas terendah (${_dfMon.format(low.month)})',
          moneyShort(low.kas), lowBad ? kExpenseColor : Theme.of(context).colorScheme.primary),
      const SizedBox(width: 6),
      _stat(context, 'Kekayaan bersih akhir', moneyShort(pr.last.net),
          pr.last.net < 0 ? kExpenseColor : kNetColor,
          sub: '${delta >= 0 ? '+' : ''}${moneyShort(delta)} dari sekarang'),
    ]);
  }

  Widget _stat(BuildContext context, String label, String value, Color color,
      {String? sub}) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                maxLines: 2,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800, color: color)),
            ),
            if (sub != null)
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: cs.outline)),
          ]),
        ),
      ),
    );
  }

  List<Widget> _perMonth(BuildContext context, Projection pr) {
    final cs = Theme.of(context).colorScheme;
    final all = pr.all;
    final years = all.map((m) => m.month.year).toSet().toList();
    if (_year != null && !years.contains(_year)) _year = null;
    final shown = years.where((y) => _year == null || y == _year).toList();
    return [
      if (years.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(spacing: 6, children: [
            ChoiceChip(
              label: const Text('Semua'),
              selected: _year == null,
              onSelected: (_) => setState(() => _year = null),
            ),
            for (final y in years)
              ChoiceChip(
                key: ValueKey('year-$y'),
                label: Text('$y'),
                selected: _year == y,
                onSelected: (_) => setState(() => _year = y),
              ),
          ]),
        ),
      for (final y in shown) ...[
        _yearHeader(context, pr, y),
        if (_table)
          ProjectionTable(
              pr: pr, months: all.where((m) => m.month.year == y).toList())
        else
          Card(
            child: Column(children: [
              for (final m in all.where((m) => m.month.year == y))
                _monthRow(context, m),
            ]),
          ),
        const SizedBox(height: 6),
      ],
      if (shown.isEmpty)
        Text('Tidak ada bulan.', style: TextStyle(color: cs.outline)),
    ];
  }

  Widget _yearHeader(BuildContext context, Projection pr, int y) {
    final cs = Theme.of(context).colorScheme;
    final ms = pr.all.where((m) => m.month.year == y).toList();
    final flow = ms.fold(0, (a, m) => a + m.flow);
    final last = ms.last;
    final tag = ms.every((m) => m.actual)
        ? 'tercatat'
        : ms.any((m) => m.actual) || ms.first.month == pr.months.first.month
            ? 'tercatat + proyeksi'
            : 'proyeksi';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
      child: Row(children: [
        Text('$y',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(width: 8),
        Text(tag, style: TextStyle(fontSize: 11, color: cs.outline)),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(children: [
              Text('Arus ',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              Text('${flow > 0 ? '+' : ''}${moneyShort(flow)}',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: flow < 0 ? kExpenseColor : kIncomeColor)),
              Text('  ·  Bersih ',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              Text(moneyShort(last.net),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
      ]),
    );
  }

  /// Label keterangan bulan: kejadian penting berwarna + ringkasan rutin.
  Widget _monthNotes(BuildContext context, ProjMonth m) {
    final cs = Theme.of(context).colorScheme;
    final ev = m.events;
    final r = m.routine;
    final paid = m.paidOffNotes;
    if (ev.isEmpty && paid.isEmpty && r.masuk == 0 && r.keluar == 0) {
      return const SizedBox.shrink();
    }
    Widget pill(String text, Color c, {IconData? icon}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: c),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11, color: c, fontWeight: FontWeight.w600)),
            ),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(left: 46, top: 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (ev.isNotEmpty || paid.isNotEmpty)
          Wrap(spacing: 4, runSpacing: 4, children: [
            for (final l in ev)
              pill(
                  '${l.label} ${l.kas >= 0 ? '+' : '−'}${moneyShort(l.kas.abs())}',
                  l.kas >= 0 ? kIncomeColor : kExpenseColor),
            for (final n in paid)
              pill(n, const Color(0xFF00897B), icon: Icons.verified_rounded),
          ]),
        if (r.masuk != 0 || r.keluar != 0)
          Padding(
            padding: EdgeInsets.only(top: ev.isEmpty && paid.isEmpty ? 0 : 4),
            child: Text.rich(
              TextSpan(style: TextStyle(fontSize: 11, color: cs.outline), children: [
                TextSpan(text: m.actual ? 'Lainnya  ' : 'Rutin  '),
                if (r.masuk != 0)
                  TextSpan(
                      text: '+${moneyShort(r.masuk)}',
                      style: const TextStyle(color: kIncomeColor)),
                if (r.masuk != 0 && r.keluar != 0) const TextSpan(text: '  /  '),
                if (r.keluar != 0)
                  TextSpan(
                      text: '−${moneyShort(r.keluar)}',
                      style: const TextStyle(color: kExpenseColor)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _monthRow(BuildContext context, ProjMonth m) {
    final cs = Theme.of(context).colorScheme;
    final safe = AppStore.I.projection.safeCash;
    final lowKas = m.kas < 0 || (safe > 0 && m.kas < safe);
    return InkWell(
      key: ValueKey('month-${m.month.year}-${m.month.month}'),
      onTap: () => showMonthDetail(context, m),
      child: Container(
        color: m.actual
            ? cs.surfaceContainerHighest.withValues(alpha: 0.35)
            : (m.heavy ? kExpenseColor.withValues(alpha: 0.07) : null),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(
              width: 46,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_dfMon.format(m.month),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                    m.actual
                        ? 'tercatat'
                        : m.month == pr0(context).months.first.month
                            ? 'berjalan'
                            : '${m.month.year}',
                    style: TextStyle(
                        fontSize: 10,
                        color: m.actual
                            ? cs.outline
                            : m.month == pr0(context).months.first.month
                                ? cs.primary
                                : cs.outline,
                        fontWeight: m.actual ? FontWeight.w400 : FontWeight.w600)),
              ]),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(moneyShort(m.kas),
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: lowKas ? kExpenseColor : null)),
                Text(
                  'Aset ${moneyShort(m.aset)}'
                  '${m.utang > 0 ? ' · Utang ${moneyShort(m.utang)}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(moneyShort(m.net),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${m.flow > 0 ? '+' : ''}${moneyShort(m.flow)}',
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: m.flow < 0 ? kExpenseColor : kIncomeColor)),
            ]),
          ]),
          _monthNotes(context, m),
        ]),
      ),
    );
  }

  Widget _debts(BuildContext context, Projection pr) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Text('Utang & cicilan',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        TextButton.icon(
          key: const ValueKey('add-cicilan'),
          onPressed: () => openPlanForm(context,
              template: PlanItem(id: '', name: 'Cicilan', kind: PlanKind.debt,
                  amount: 0, start: _nextMonth(), every: 1)),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Cicilan'),
        ),
      ]),
      if (pr.debts.isEmpty)
        Text('Tidak ada utang. Catat di Dompet → Utang, atau tambah cicilan di sini.',
            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant))
      else
        Card(
          child: Column(children: [
            for (final t in pr.debts) _debtTile(context, t),
          ]),
        ),
    ]);
  }

  Widget _debtTile(BuildContext context, DebtTrack t) {
    final cs = Theme.of(context).colorScheme;
    final monthly = t.plans.where((p) => p.active && p.every == 1).firstOrNull;
    final String info;
    Color infoColor = cs.onSurfaceVariant;
    if (t.paidOff != null) {
      info = 'Lunas ${_dfMonY.format(t.paidOff!)}'
          '${monthly != null ? ' • ${moneyShort(monthly.amount)}/bln' : ''}';
      infoColor = kIncomeColor;
    } else if (t.stuck) {
      info = 'Tidak berkurang — ketuk untuk atur cicilan';
      infoColor = const Color(0xFFE65100);
    } else {
      info = 'Sisa ${moneyShort(t.end)} di akhir proyeksi'
          '${monthly != null ? ' • ${moneyShort(monthly.amount)}/bln' : ''}';
    }
    final frac = t.start <= 0 ? 0.0 : (t.start - t.end) / t.start;
    return InkWell(
      key: ValueKey('debt-${t.key}'),
      onTap: () => showDebtPlanSheet(context, t),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(t.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Text('${moneyShort(t.start)} → ${moneyShort(t.end)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              ]),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: frac.clamp(0.0, 1.0),
                  minHeight: 5,
                  color: t.receivable ? kIncomeColor : kDebtColor,
                  backgroundColor: cs.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 3),
              Text(info, style: TextStyle(fontSize: 11.5, color: infoColor)),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded),
        ]),
      ),
    );
  }

  Widget _sources(BuildContext context, Projection pr) {
    final s = AppStore.I;
    final cfg = s.projection;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final recs = s.recurrings
        .where((r) => r.active && r.type != TxType.transfer)
        .toList();
    final dues = s.debts.where((d) => !d.settled && d.dueDate != null).toList();
    final avg = s.tradeProfitAverage();
    final plans = [...s.plans]..sort((a, b) {
        final c = a.start.compareTo(b.start);
        return c != 0 ? c : a.name.compareTo(b.name);
      });

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Sumber data', style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Text('Diambil otomatis dari catatan Anda. Saldo awal = saldo dompet saat ini.',
          style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
      const SizedBox(height: 6),
      Card(
        child: Column(children: [
          SwitchListTile(
            secondary: const Icon(Icons.event_repeat_rounded),
            title: const Text('Transaksi rutin'),
            subtitle: Text(recs.isEmpty
                ? 'Belum ada (atur di Atur → Transaksi rutin)'
                : '${recs.length} aturan, mis. ${recs.take(2).map((r) => r.note.isNotEmpty ? r.note : (s.category(r.categoryId)?.name ?? '')).join(', ')}'),
            value: cfg.includeRecurring,
            onChanged: (v) {
              cfg.includeRecurring = v;
              s.setProjection(cfg);
            },
          ),
          SwitchListTile(
            secondary: const Icon(Icons.event_busy_rounded),
            title: const Text('Jatuh tempo utang/piutang'),
            subtitle: Text(dues.isEmpty
                ? 'Tidak ada yang bertanggal jatuh tempo'
                : '${dues.length} catatan dilunasi di bulan jatuh temponya'),
            value: cfg.includeDebtDue,
            onChanged: (v) {
              cfg.includeDebtDue = v;
              s.setProjection(cfg);
            },
          ),
          ListTile(
            leading: const Icon(Icons.sync_alt_rounded),
            title: const Text('Laba jual-beli aset'),
            subtitle: Text(switch (cfg.tradeMode) {
              'off' => 'Tidak dihitung',
              'manual' => '${money(cfg.tradeManual)}/bln (manual)',
              _ => avg.months == 0
                  ? 'Belum ada riwayat jual-beli'
                  : '${money(avg.avg)}/bln • rata-rata ${avg.months} bln terakhir',
            } +
                (cfg.reinvestPct > 0 && cfg.tradeMode != 'off'
                    ? '\n${cfg.reinvestPct}% diputar lagi ke stok'
                    : '')),
            isThreeLine: cfg.reinvestPct > 0 && cfg.tradeMode != 'off',
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => showAssumptionSheet(context),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: Text('Rencana (${plans.length})',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        TextButton.icon(
          onPressed: () => openPlanForm(context),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Tambah'),
        ),
      ]),
      if (plans.isEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Isi biaya & pemasukan yang sudah Anda ketahui ke depan.',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in planTemplates())
                  ActionChip(
                    avatar: Icon(planKindIcon(t.kind), size: 16,
                        color: planKindColor(t.kind, context)),
                    label: Text(t.name),
                    onPressed: () => openPlanForm(context, template: t),
                  ),
              ]),
            ]),
          ),
        )
      else
        Card(
          child: Column(children: [
            for (final p in plans) _planTile(context, p),
          ]),
        ),
    ]);
  }

  Widget _planTile(BuildContext context, PlanItem p) {
    final s = AppStore.I;
    final cs = Theme.of(context).colorScheme;
    final c = planKindColor(p.kind, context);
    final when = p.every == 0
        ? _dfMonY.format(p.start)
        : '${planEveryLabel(p.every)} • ${_dfMonY.format(p.start)}'
            '${p.end != null ? ' – ${_dfMonY.format(p.end!)}' : ''}';
    String? link;
    if (p.kind == PlanKind.debt && p.debtId != null) {
      final d = s.debt(p.debtId);
      link = d == null
          ? 'catatan utang dihapus'
          : d.settled
              ? '${d.person} sudah lunas'
              : '${d.person} • sisa ${moneyShort(d.remaining)}';
    }
    if (p.kind == PlanKind.sell && p.itemId != null) {
      final it = s.item(p.itemId);
      link = it == null
          ? 'barang dihapus'
          : it.sold
              ? 'sudah terjual'
              : 'modal ${moneyShort(it.totalCost)}';
    }
    return ListTile(
      key: ValueKey('plan-${p.id}'),
      onTap: () => openPlanForm(context, edit: p),
      leading: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
            color: c.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(10)),
        child: Icon(planKindIcon(p.kind), color: c, size: 17),
      ),
      title: Text(p.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              decoration: p.active ? null : TextDecoration.lineThrough)),
      subtitle: Text([when, if (link != null) link].join(' • '),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        '${p.isInflow ? '+' : '−'}${moneyShort(p.amount)}',
        style: TextStyle(
            fontWeight: FontWeight.w700,
            color: p.active ? c : cs.outline),
      ),
    );
  }

  Widget _assumptions(BuildContext context, Projection pr) {
    final s = AppStore.I;
    final cfg = s.projection;
    final cs = Theme.of(context).colorScheme;
    final parts = <String>[
      'Saldo awal ${money(pr.kas)} (dompet uang saat ini)',
      'Aset non-kas ${money(pr.aset)} (modal stok belum terjual)',
      if (pr.utang > 0) 'Sisa utang ${money(pr.utang)}',
      if (pr.piutang > 0) 'Piutang ${money(pr.piutang)}',
      if (pr.tradeProfit != 0)
        'Laba jual-beli ${money(pr.tradeProfit)}/bln'
            '${cfg.reinvestPct > 0 ? ' (${cfg.reinvestPct}% ke stok)' : ''}',
      for (final p in s.plans.where((p) => p.active))
        '${p.name} ${moneyShort(p.amount)}'
            '${p.every == 0 ? ' (${_dfMon.format(p.start)} ${p.start.year})' : '/${p.every == 1 ? 'bln' : '${p.every} bln'}'}',
      if (cfg.safeCash > 0) 'Batas kas aman ${money(cfg.safeCash)}',
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Asumsi',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Text(parts.join('  ·  '),
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant, height: 1.5)),
      const SizedBox(height: 4),
      Text(
          'Bulan yang sudah lewat (berlatar abu) = angka nyata dari catatan. '
          'Proyeksi hanya perkiraan dan tidak mengubah saldo nyata. '
          'Ketuk bulan untuk melihat rinciannya.',
          style: TextStyle(fontSize: 11, color: cs.outline)),
    ]);
  }
}

// ============================================================================
// Grafik
// ============================================================================

class ProjectionChart extends StatelessWidget {
  final Projection pr;
  const ProjectionChart({super.key, required this.pr});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ms = pr.all;
    final h = pr.history.length;
    final safe = AppStore.I.projection.safeCash;
    final all = [
      for (final m in ms) ...[m.kas, m.net, m.utang],
      if (safe > 0) safe,
    ];
    final maxV = all.fold(0, math.max).toDouble();
    final minV = all.fold(0, math.min).toDouble();
    final span = (maxV - minV) <= 0 ? 1.0 : maxV - minV;
    final step = _niceStep(span / 4);
    List<FlSpot> spots(int Function(ProjMonth) f) => [
          for (var i = 0; i < ms.length; i++) FlSpot(i.toDouble(), f(ms[i]).toDouble())
        ];
    final heavy = ms.indexWhere((m) => !m.actual && m.heavy);

    LineChartBarData line(List<FlSpot> sp, Color c) => LineChartBarData(
          spots: sp,
          color: c,
          barWidth: 2.5,
          isCurved: false,
          dotData: FlDotData(
            getDotPainter: (s, a, b, i) =>
                FlDotCirclePainter(radius: 2.6, color: c, strokeWidth: 0),
          ),
        );

    return LineChart(LineChartData(
      minY: minV < 0 ? (minV / step).floor() * step : 0,
      maxY: ((maxV + span * 0.08) / step).ceil() * step,
      minX: -0.4,
      maxX: ms.length - 0.6,
      gridData: FlGridData(
        drawVerticalLine: false,
        horizontalInterval: step,
        getDrawingHorizontalLine: (v) => FlLine(
            color: v == 0 ? cs.outline : cs.outlineVariant.withValues(alpha: 0.6),
            strokeWidth: v == 0 ? 1 : 0.6),
      ),
      borderData: FlBorderData(show: false),
      rangeAnnotations: RangeAnnotations(verticalRangeAnnotations: [
        if (h > 0)
          VerticalRangeAnnotation(
              x1: -0.4,
              x2: h - 0.5,
              color: cs.onSurface.withValues(alpha: 0.05)),
      ]),
      extraLinesData: ExtraLinesData(horizontalLines: [
        if (safe > 0)
          HorizontalLine(
              y: safe.toDouble(),
              color: kExpenseColor.withValues(alpha: 0.6),
              strokeWidth: 1.2,
              dashArray: [5, 4]),
      ], verticalLines: [
        if (h > 0)
          VerticalLine(
            x: h - 0.5,
            color: cs.outline,
            strokeWidth: 1,
            dashArray: [3, 3],
            label: VerticalLineLabel(
              show: true,
              alignment: Alignment.topRight,
              style: TextStyle(fontSize: 9, color: cs.outline),
              labelResolver: (_) => 'kini',
            ),
          ),
        if (heavy >= 0)
          VerticalLine(
            x: heavy.toDouble(),
            color: kExpenseColor.withValues(alpha: 0.25),
            strokeWidth: 14,
          ),
      ]),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 34,
            interval: step,
            getTitlesWidget: (v, meta) => v == meta.max
                ? const SizedBox.shrink()
                : Text(_axis(v), style: const TextStyle(fontSize: 9.5)),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 30,
            interval: 1,
            getTitlesWidget: (v, meta) {
              final i = v.round();
              if ((v - i).abs() > 0.01 || i < 0 || i >= ms.length) {
                return const SizedBox.shrink();
              }
              final every = (ms.length / 9).ceil();
              if (i % every != 0) return const SizedBox.shrink();
              final jan = ms[i].month.month == 1 || i == 0;
              return Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                    jan && ms.length > 13
                        ? "${_dfMon.format(ms[i].month)}\n'${ms[i].month.year % 100}"
                        : _dfMon.format(ms[i].month),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 9.5, height: 1.1)),
              );
            },
          ),
        ),
      ),
      lineTouchData: LineTouchData(
        touchTooltipData: LineTouchTooltipData(
          fitInsideHorizontally: true,
          fitInsideVertically: true,
          getTooltipItems: (touched) => [
            for (var k = 0; k < touched.length; k++)
              k == 0
                  ? LineTooltipItem(
                      '${_dfMonY.format(ms[touched[k].x.toInt()].month)}\n',
                      const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 11),
                      children: [_tip(touched[k])])
                  : LineTooltipItem('', const TextStyle(fontSize: 0),
                      children: [_tip(touched[k])]),
          ],
        ),
      ),
      lineBarsData: [
        // sisa utang: area bertingkat (seperti batang)
        LineChartBarData(
          spots: spots((m) => m.utang),
          isStepLineChart: true,
          lineChartStepData: const LineChartStepData(stepDirection: 0.5),
          color: kDebtColor,
          barWidth: 0,
          dotData: const FlDotData(show: false),
          belowBarData:
              BarAreaData(show: true, color: kDebtColor.withValues(alpha: 0.75)),
        ),
        line(spots((m) => m.net), kNetColor),
        line(spots((m) => m.kas), cs.primary),
      ],
    ));
  }

  TextSpan _tip(LineBarSpot sp) {
    final name = switch (sp.barIndex) {
      0 => 'Utang',
      1 => 'Bersih',
      _ => 'Kas',
    };
    return TextSpan(
        text: '$name ${moneyShort(sp.y.toInt())}\n',
        style: const TextStyle(
            color: Colors.white, fontSize: 11, fontWeight: FontWeight.w400));
  }

  static double _niceStep(double raw) {
    if (raw <= 0) return 1;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final n = raw / mag;
    final f = n <= 1 ? 1 : n <= 2 ? 2 : n <= 2.5 ? 2.5 : n <= 5 ? 5 : 10;
    return f * mag;
  }

  static String _axis(double v) {
    final a = v.abs();
    String f(double x) => NumberFormat('#,##0.#', 'id_ID').format(x);
    final s = a >= 1e9
        ? '${f(a / 1e9)}M'
        : a >= 1e6
            ? '${f(a / 1e6)}jt'
            : a >= 1e3
                ? '${f(a / 1e3)}rb'
                : f(a);
    return v < 0 ? '−$s' : s;
  }
}

// ============================================================================
// Tabel lengkap (geser ke samping)
// ============================================================================

class ProjectionTable extends StatelessWidget {
  final Projection pr;
  final List<ProjMonth>? months;
  const ProjectionTable({super.key, required this.pr, this.months});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final safe = AppStore.I.projection.safeCash;
    const head = TextStyle(
        color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12);
    const cell = TextStyle(fontSize: 12);
    Widget c(String t, {TextStyle style = cell, bool right = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Text(t,
              style: style,
              textAlign: right ? TextAlign.right : TextAlign.left),
        );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(
              decoration: const BoxDecoration(color: Color(0xFF1F2937)),
              children: [
                c('Bulan', style: head),
                c('Kas (uang)', style: head, right: true),
                c('Aset non-kas', style: head, right: true),
                c('Sisa utang', style: head, right: true),
                c('Kekayaan bersih', style: head, right: true),
                c('Arus bersih', style: head, right: true),
                c('Keterangan', style: head),
              ],
            ),
            for (var i = 0; i < (months ?? pr.months).length; i++)
              _row(context, (months ?? pr.months)[i], i, safe, c, cs),
          ],
        ),
      ),
    );
  }

  TableRow _row(BuildContext context, ProjMonth m, int i, int safe,
      Widget Function(String, {TextStyle style, bool right}) c, ColorScheme cs) {
    final lowKas = m.kas < 0 || (safe > 0 && m.kas < safe);
    final bg = m.heavy
        ? kExpenseColor.withValues(alpha: 0.08)
        : (i.isOdd ? cs.surfaceContainerHighest.withValues(alpha: 0.5) : null);
    Widget tap(Widget w) => InkWell(onTap: () => showMonthDetail(context, m), child: w);
    return TableRow(
      decoration: BoxDecoration(color: bg),
      children: [
        tap(c(_dfMonY.format(m.month))),
        tap(c(money(m.kas),
            right: true,
            style: TextStyle(
                fontSize: 12,
                fontWeight: lowKas ? FontWeight.w700 : FontWeight.w400,
                color: lowKas ? kExpenseColor : null))),
        tap(c(money(m.aset), right: true)),
        tap(c(money(m.utang), right: true)),
        tap(c(money(m.net),
            right: true,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
        tap(c(money(m.flow, sign: true),
            right: true,
            style: TextStyle(
                fontSize: 12,
                color: m.flow < 0 ? kExpenseColor : kIncomeColor))),
        tap(c(m.actual ? 'Tercatat' : m.caption,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))),
      ],
    );
  }
}

// ============================================================================
// Rincian satu bulan
// ============================================================================

Future<void> showMonthDetail(BuildContext context, ProjMonth m) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      final lines = [...m.lines]..sort((a, b) => b.kas.compareTo(a.kas));
      String src(ProjSource s) => switch (s) {
            ProjSource.recurring => 'Transaksi rutin',
            ProjSource.plan => 'Rencana',
            ProjSource.debtDue => 'Jatuh tempo',
            ProjSource.trade => 'Perkiraan dari riwayat',
            ProjSource.actual => 'Tercatat',
          };
      return DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (ctx, ctl) => ListView(
          controller: ctl,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text('${dfMonth.format(m.month)}${m.actual ? ' (tercatat)' : ''}',
                style: Theme.of(ctx)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _pill('Kas awal', money(m.kasStart), cs),
              _pill('Masuk', money(m.inflow), cs, color: kIncomeColor),
              _pill('Keluar', money(m.outflow), cs, color: kExpenseColor),
              _pill('Kas akhir', money(m.kas), cs),
              _pill('Aset', money(m.aset), cs),
              if (m.utang > 0) _pill('Utang', money(m.utang), cs),
              _pill('Bersih', money(m.net), cs, color: kNetColor),
            ]),
            const SizedBox(height: 10),
            if (lines.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Tidak ada pergerakan di bulan ini.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.outline)),
              ),
            for (final l in lines)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: l.planId == null
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        openPlanForm(context, edit: AppStore.I.plan(l.planId));
                      },
                title: Text(l.label),
                subtitle: Text([
                  src(l.source),
                  if (l.aset != 0) 'aset ${money(l.aset, sign: true)}',
                  if (l.utang != 0) 'utang ${money(l.utang, sign: true)}',
                  if (l.piutang != 0) 'piutang ${money(l.piutang, sign: true)}',
                ].join(' • ')),
                trailing: Text(money(l.kas, sign: true),
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: l.kas < 0
                            ? kExpenseColor
                            : l.kas > 0
                                ? kIncomeColor
                                : cs.outline)),
              ),
          ],
        ),
      );
    },
  );
}

Widget _pill(String label, String value, ColorScheme cs, {Color? color}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant)),
        Text(value,
            style: TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: color)),
      ]),
    );

// ============================================================================
// Atur cicilan satu utang
// ============================================================================

Future<void> showDebtPlanSheet(BuildContext context, DebtTrack t) {
  final s = AppStore.I;
  final debtId = t.key.startsWith('plan:') ? null : t.key;
  // cicilan tanpa catatan utang → langsung ubah rencananya
  if (debtId == null) return openPlanForm(context, edit: t.plans.first);
  final d = s.debt(debtId);
  final who = d?.person ?? t.name;
  final monthly = t.plans.where((p) => p.every == 1).firstOrNull;
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      void go(PlanItem? edit, PlanItem? template) {
        Navigator.pop(ctx);
        openPlanForm(context, edit: edit, template: template);
      }

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t.name,
                  style: Theme.of(ctx)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                  'Sisa sekarang ${money(t.start)} → akhir proyeksi ${money(t.end)}'
                  '${t.paidOff != null ? '\nLunas ${dfMonth.format(t.paidOff!)}' : ''}'
                  '${t.dueMonth != null ? '\nTanpa cicilan: dianggap lunas sekaligus saat jatuh tempo (${dfMonth.format(t.dueMonth!)})' : ''}',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5)),
              const SizedBox(height: 8),
              for (final p in t.plans)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(planKindIcon(p.kind),
                      color: p.active ? planKindColor(p.kind, ctx) : cs.outline),
                  title: Text(p.name),
                  subtitle: Text('${planEveryLabel(p.every)} • mulai ${_dfMonY.format(p.start)}'
                      '${p.end != null ? ' s/d ${_dfMonY.format(p.end!)}' : ''}'
                      '${p.active ? '' : ' • tidak dihitung'}'),
                  trailing: Text(moneyShort(p.amount),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => go(p, null),
                ),
              const SizedBox(height: 4),
              FilledButton.icon(
                key: const ValueKey('debt-monthly'),
                onPressed: () => go(
                    monthly,
                    PlanItem(
                        id: '',
                        name: '${t.receivable ? 'Tagihan' : 'Cicilan'} $who',
                        kind: PlanKind.debt,
                        amount: 0,
                        start: _nextMonth(),
                        every: 1,
                        debtId: debtId)),
                icon: const Icon(Icons.event_repeat_rounded),
                label: Text(monthly == null ? 'Atur cicilan bulanan' : 'Ubah cicilan bulanan'),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () => go(
                    null,
                    PlanItem(
                        id: '',
                        name: 'Pelunasan $who',
                        kind: PlanKind.debt,
                        amount: 0,
                        start: _nextMonth(),
                        debtId: debtId)),
                icon: const Icon(Icons.payments_rounded),
                label: const Text('Bayar sebagian / lunasi sekaligus'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

// ============================================================================
// Asumsi
// ============================================================================

Future<void> showAssumptionSheet(BuildContext context) {
  final s = AppStore.I;
  final cfg = ProjectionSettings.fromJson(s.projection.toJson());
  final manual = TextEditingController(text: formatAmountInput(cfg.tradeManual));
  final safe = TextEditingController(text: formatAmountInput(cfg.safeCash));
  final avg = s.tradeProfitAverage();
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Asumsi proyeksi',
                  style: Theme.of(ctx)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              const Text('Laba jual-beli aset per bulan',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'auto', label: Text('Rata-rata')),
                  ButtonSegment(value: 'manual', label: Text('Manual')),
                  ButtonSegment(value: 'off', label: Text('Tidak')),
                ],
                selected: {cfg.tradeMode},
                onSelectionChanged: (v) => setState(() => cfg.tradeMode = v.first),
              ),
              const SizedBox(height: 6),
              if (cfg.tradeMode == 'auto')
                Text(
                    avg.months == 0
                        ? 'Belum ada riwayat jual-beli bulan sebelumnya.'
                        : 'Rata-rata laba ${avg.months} bulan terakhir: ${money(avg.avg)}/bln',
                    style: const TextStyle(fontSize: 12.5)),
              if (cfg.tradeMode == 'manual')
                TextField(
                  key: const ValueKey('trade-manual'),
                  controller: manual,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsFormatter()],
                  decoration: const InputDecoration(
                      prefixText: 'Rp ', labelText: 'Perkiraan laba per bulan'),
                ),
              if (cfg.tradeMode != 'off') ...[
                const SizedBox(height: 10),
                Text('Diputar lagi ke stok: ${cfg.reinvestPct}%',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Slider(
                  value: cfg.reinvestPct.toDouble(),
                  max: 100,
                  divisions: 10,
                  label: '${cfg.reinvestPct}%',
                  onChanged: (v) => setState(() => cfg.reinvestPct = v.round()),
                ),
                Text(
                    'Sisa laba masuk ke kas. Bagian yang diputar menambah nilai '
                    'aset non-kas (stok makin besar).',
                    style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
              ],
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('safe-cash'),
                controller: safe,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsFormatter()],
                decoration: const InputDecoration(
                    prefixText: 'Rp ',
                    labelText: 'Batas kas aman (dana darurat)',
                    helperText: 'Bulan dengan kas di bawah ini ditandai merah'),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    cfg.tradeManual = parseAmount(manual.text);
                    cfg.safeCash = parseAmount(safe.text);
                    s.setProjection(cfg);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Simpan'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// ============================================================================
// Form rencana
// ============================================================================

DateTime _nextMonth() {
  final n = DateTime.now();
  return DateTime(n.year, n.month + 1);
}

/// Contoh rencana untuk memulai cepat.
List<PlanItem> planTemplates() {
  final m = _nextMonth();
  PlanItem t(String name, PlanKind k, int every) =>
      PlanItem(id: '', name: name, kind: k, amount: 0, start: m, every: every);
  return [
    t('Gaji', PlanKind.income, 1),
    t('Biaya hidup', PlanKind.expense, 1),
    t('Cicilan', PlanKind.debt, 1),
    t('THR / bonus', PlanKind.income, 0),
    t('Biaya sekolah', PlanKind.expense, 6),
    t('Pajak kendaraan', PlanKind.expense, 12),
    t('Acara besar', PlanKind.expense, 0),
    t('Jual barang', PlanKind.sell, 0),
  ];
}

Future<void> openPlanForm(BuildContext context, {PlanItem? edit, PlanItem? template}) =>
    Navigator.push(
        context,
        MaterialPageRoute(
            fullscreenDialog: true,
            builder: (_) => PlanFormScreen(edit: edit, template: template)));

class PlanFormScreen extends StatefulWidget {
  final PlanItem? edit;
  final PlanItem? template;
  const PlanFormScreen({super.key, this.edit, this.template});

  @override
  State<PlanFormScreen> createState() => _PlanFormScreenState();
}

class _PlanFormScreenState extends State<PlanFormScreen> {
  late final PlanItem? _src = widget.edit ?? widget.template;
  late PlanKind _kind = _src?.kind ?? PlanKind.expense;
  late final _name = TextEditingController(text: _src?.name ?? '');
  late final _amount =
      TextEditingController(text: formatAmountInput(_src?.amount ?? 0));
  late final _cost = TextEditingController(text: formatAmountInput(_src?.cost ?? 0));
  late final _principal =
      TextEditingController(text: formatAmountInput(_src?.principal ?? 0));
  late int _every = _src?.every ?? 0;
  late DateTime _start = _src?.start ?? _nextMonth();
  late DateTime? _end = _src?.end;
  late String? _debtId = _src?.debtId;
  late String? _itemId = _src?.itemId;
  late bool _active = _src?.active ?? true;

  Future<DateTime?> _pickMonth(DateTime cur) async {
    final d = AppStore.I.cycleStartDay.clamp(1, 28);
    final p = await showMonthPicker(
        context, Period(DateTime(cur.year, cur.month, d), DateTime(cur.year, cur.month + 1, d)));
    return p == null ? null : DateTime(p.start.year, p.start.month);
  }

  void _save() {
    final amount = parseAmount(_amount.text);
    final name = _name.text.trim();
    if (name.isEmpty || amount <= 0) {
      toast(context, 'Isi nama dan nominal dulu');
      return;
    }
    var end = _every == 0 ? null : _end;
    if (end != null && end.isBefore(_start)) end = null;
    AppStore.I.upsertPlan(PlanItem(
      id: widget.edit?.id ?? newId(),
      name: name,
      kind: _kind,
      amount: amount,
      every: _every,
      start: _start,
      end: end,
      debtId: _kind == PlanKind.debt ? _debtId : null,
      itemId: _kind == PlanKind.sell ? _itemId : null,
      cost: _kind == PlanKind.sell && _itemId == null ? parseAmount(_cost.text) : 0,
      principal: _kind == PlanKind.debt && _debtId == null
          ? parseAmount(_principal.text)
          : 0,
      active: _active,
    ));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStore.I;
    final cs = Theme.of(context).colorScheme;
    final debts = s.debts.where((d) => !d.settled || d.id == _debtId).toList();
    final stock = s.items.where((i) => !i.sold || i.id == _itemId).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final debt = s.debt(_debtId);
    final amount = parseAmount(_amount.text);
    int? monthsToPay;
    final owed = _kind != PlanKind.debt
        ? 0
        : debt?.remaining ?? (_debtId == null ? parseAmount(_principal.text) : 0);
    if (owed > 0 && amount > 0 && _every == 1) {
      monthsToPay = (owed / amount).ceil();
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.edit == null ? 'Rencana baru' : 'Ubah rencana'),
        actions: [
          if (widget.edit != null)
            IconButton(
              tooltip: 'Hapus rencana',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                if (await confirm(context, 'Hapus rencana?',
                    '"${widget.edit!.name}" dihapus dari proyeksi.')) {
                  await s.deletePlan(widget.edit!.id);
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in PlanKind.values)
              ChoiceChip(
                avatar: Icon(planKindIcon(k), size: 16,
                    color: _kind == k ? null : planKindColor(k, context)),
                label: Text(planKindLabel(k)),
                selected: _kind == k,
                onSelected: (_) => setState(() {
                  _kind = k;
                  if (k == PlanKind.sell) _every = 0;
                }),
              ),
          ]),
          const SizedBox(height: 12),
          if (_kind == PlanKind.sell && stock.isNotEmpty) ...[
            DropdownButtonFormField<String?>(
              initialValue: _itemId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Barang yang dijual'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Tidak dari stok (isi modal sendiri)')),
                for (final i in stock)
                  DropdownMenuItem(
                      value: i.id,
                      child: Text('${i.name} • modal ${moneyShort(i.totalCost)}',
                          overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() {
                _itemId = v;
                final it = s.item(v);
                if (it != null) {
                  if (_name.text.trim().isEmpty || _name.text == 'Jual barang') {
                    _name.text = 'Jual ${it.name}';
                  }
                  if (parseAmount(_amount.text) == 0) {
                    _amount.text = formatAmountInput(
                        it.targetPrice > 0 ? it.targetPrice : it.totalCost);
                  }
                }
              }),
            ),
            const SizedBox(height: 10),
          ],
          if (_kind == PlanKind.debt) ...[
            DropdownButtonFormField<String?>(
              initialValue: debts.any((d) => d.id == _debtId) ? _debtId : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Catatan utang/piutang'),
              items: [
                const DropdownMenuItem(
                    value: null, child: Text('Tanpa catatan (anggap pengeluaran)')),
                for (final d in debts)
                  DropdownMenuItem(
                      value: d.id,
                      child: Text(
                          '${d.isReceivable ? 'Piutang' : 'Utang'} ${d.person} • sisa ${moneyShort(d.remaining)}',
                          overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() {
                _debtId = v;
                final d = s.debt(v);
                if (d != null && _name.text.trim().isEmpty ||
                    d != null && _name.text == 'Cicilan') {
                  _name.text = '${d.isReceivable ? 'Tagihan' : 'Cicilan'} ${d.person}';
                }
              }),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            key: const ValueKey('plan-name'),
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
                labelText: 'Nama', hintText: 'mis. Gaji, UKT adik, Menikah'),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('plan-amount'),
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: [ThousandsFormatter()],
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixText: 'Rp ',
              labelText: switch (_kind) {
                PlanKind.sell => 'Perkiraan harga jual',
                PlanKind.buy => 'Harga beli',
                PlanKind.debt => 'Bayar per kali',
                _ => 'Nominal',
              },
            ),
          ),
          if (_kind == PlanKind.debt && _debtId == null) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('plan-principal'),
              controller: _principal,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsFormatter()],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                  prefixText: 'Rp ',
                  labelText: 'Sisa utang saat ini (opsional)',
                  helperText: 'Diisi → kolom Sisa utang ikut turun tiap bayar & berhenti saat lunas',
                  helperMaxLines: 2),
            ),
          ],
          if (_kind == PlanKind.sell && _itemId == null) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _cost,
              keyboardType: TextInputType.number,
              inputFormatters: [ThousandsFormatter()],
              decoration: const InputDecoration(
                  prefixText: 'Rp ',
                  labelText: 'Modal barang (opsional)',
                  helperText: 'Nilai aset non-kas yang berkurang saat terjual'),
            ),
          ],
          const SizedBox(height: 14),
          if (_kind != PlanKind.sell) ...[
            const Text('Berulang', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final e in const [0, 1, 3, 6, 12])
                ChoiceChip(
                  label: Text(planEveryLabel(e)),
                  selected: _every == e,
                  onSelected: (_) => setState(() => _every = e),
                ),
            ]),
            const SizedBox(height: 8),
          ],
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.calendar_month_rounded),
            title: Text(_every == 0 ? 'Bulan' : 'Mulai bulan'),
            trailing: Text(dfMonth.format(_start),
                style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary)),
            onTap: () async {
              final m = await _pickMonth(_start);
              if (m != null) setState(() => _start = m);
            },
          ),
          if (_every > 0)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_available_rounded),
              title: const Text('Sampai bulan'),
              subtitle: monthsToPay != null && _end == null
                  ? Text('Berhenti otomatis saat lunas (±$monthsToPay kali)')
                  : null,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(_end == null ? 'Terus' : dfMonth.format(_end!),
                    style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary)),
                if (_end != null)
                  IconButton(
                    tooltip: 'Tanpa batas',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(() => _end = null),
                  ),
              ]),
              onTap: () async {
                final m = await _pickMonth(_end ?? _start);
                if (m != null) setState(() => _end = m);
              },
            ),
          if (widget.edit != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ikut dihitung'),
              subtitle: const Text('Matikan untuk mencoba skenario tanpa rencana ini'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('plan-save'),
            onPressed: _save,
            icon: const Icon(Icons.check_rounded),
            label: const Text('Simpan rencana'),
          ),
          const SizedBox(height: 8),
          Text(
            'Rencana hanya untuk proyeksi, tidak mencatat transaksi. '
            'Saat benar-benar terjadi, catat seperti biasa di Catat.',
            style: TextStyle(fontSize: 11.5, color: cs.outline),
          ),
        ],
      ),
    );
  }
}

