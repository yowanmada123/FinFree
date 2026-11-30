import 'package:flutter/material.dart';

import '../format.dart';
import '../icons.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';
import 'asset_screens.dart';
import 'categories_screen.dart';
import 'debt_screens.dart';
import 'home_screen.dart';

class WalletsScreen extends StatelessWidget {
  const WalletsScreen({super.key});

  void _open(BuildContext context, Wallet w) => Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => w.isAsset
              ? AssetWalletScreen(walletId: w.id)
              : WalletDetailScreen(walletId: w.id)));

  @override
  Widget build(BuildContext context) {
    final s = AppStore.I;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Dompet & Aset')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
        children: [
          GradientCard(
            color: cs.primary,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Text('Kekayaan bersih',
                      style: TextStyle(color: Colors.white70)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                          money(s.totalBalance +
                              s.totalAssets +
                              s.totalReceivable -
                              s.totalPayable),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w800)),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: _pill(Icons.payments_rounded, 'Uang',
                        money(s.totalBalance)),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _pill(Icons.inventory_2_rounded, 'Aset/stok',
                        money(s.totalAssets)),
                  ),
                  if (s.debts.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Expanded(
                      child: _pill(Icons.call_received_rounded, 'Piutang',
                          money(s.totalReceivable)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _pill(Icons.call_made_rounded, 'Utang',
                          '-${money(s.totalPayable)}'),
                    ),
                  ],
                ]),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _sectionTitle(context, 'Uang', Icons.payments_rounded),
          _group([
            for (final w in s.cashWallets)
              _WalletTile(
                wallet: w,
                value: money(s.walletBalance(w.id)),
                onTap: () => _open(context, w),
              ),
          ]),
          const SizedBox(height: 12),
          _sectionTitle(context, 'Aset & Dagangan', Icons.inventory_2_rounded),
          if (s.assetWallets.isEmpty)
            Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => editWallet(context, kind: 'asset'),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    CircleIcon(
                        icon: 'smartphone_box', color: cs.tertiary.toARGB32(),
                        size: 34),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Punya barang dagangan?',
                              style: tt.titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(
                              'Buat dompet aset (mis. "Dagangan iPhone") untuk mencatat modal, harga jual, dan untung-rugi tiap barang.',
                              style: tt.bodySmall),
                        ],
                      ),
                    ),
                    const Icon(Icons.add_circle_rounded),
                  ]),
                ),
              ),
            ),
          if (s.assetWallets.isNotEmpty)
            _group([
              for (final w in s.assetWallets)
                () {
                  final sum = s.assetSummary(w.id);
                  return _WalletTile(
                    wallet: w,
                    subtitle: '${sum.stockCount} stok • ${sum.soldCount} terjual'
                        '${sum.soldCount > 0 ? ' • ${sum.profit >= 0 ? 'untung' : 'rugi'} ${money(sum.profit.abs())}' : ''}',
                    subtitleColor: sum.soldCount == 0
                        ? null
                        : (sum.profit >= 0 ? kIncomeColor : kExpenseColor),
                    value: money(sum.stockValue),
                    onTap: () => _open(context, w),
                  );
                }(),
            ]),
          const SizedBox(height: 12),
          _sectionTitle(context, 'Utang & Piutang', Icons.handshake_rounded),
          _group([
            _debtCard(context, receivable: true),
            _debtCard(context, receivable: false),
          ]),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-dompet',
        onPressed: () => _chooseKind(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Dompet'),
      ),
    );
  }

  Future<void> _chooseKind(BuildContext context) async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Jenis dompet', style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 12),
              _KindOption(
                icon: 'cash',
                color: 0xFF43A047,
                title: 'Dompet uang',
                desc: 'Tunai, rekening bank, e-wallet. Untuk catat pemasukan & pengeluaran.',
                onTap: () => Navigator.pop(c, 'cash'),
              ),
              const SizedBox(height: 10),
              _KindOption(
                icon: 'smartphone_box',
                color: 0xFF5E35B1,
                title: 'Dompet aset / dagangan',
                desc: 'Berisi barang (mis. iPhone) lengkap dengan modal, harga jual & untung-rugi.',
                onTap: () => Navigator.pop(c, 'asset'),
              ),
            ],
          ),
        ),
      ),
    );
    if (kind != null && context.mounted) editWallet(context, kind: kind);
  }

  Widget _debtCard(BuildContext context, {required bool receivable}) {
    final s = AppStore.I;
    final open =
        s.debts.where((d) => d.isReceivable == receivable && !d.settled);
    final overdue = open.where((d) => d.overdue).length;
    final total = receivable ? s.totalReceivable : s.totalPayable;
    return ListTile(
        leading: CircleIcon(
            icon: 'handshake',
            size: 30,
            color: receivable ? 0xFF1E88E5 : 0xFFE53935),
        title: Text(receivable ? 'Piutang (orang ke saya)' : 'Utang saya'),
        subtitle: Text(
            open.isEmpty
                ? 'Tidak ada yang belum lunas'
                : '${open.length} belum lunas'
                    '${overdue > 0 ? ' • $overdue lewat jatuh tempo' : ''}',
            style: overdue > 0 ? const TextStyle(color: kExpenseColor) : null),
        trailing: Text(money(total),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => DebtsScreen(receivable: receivable))),
    );
  }

  /// Beberapa baris dalam satu kartu (ala m-banking), tanpa garis pemisah.
  Widget _group(List<Widget> rows) => Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: rows),
      );

  Widget _pill(IconData icon, String label, String value) => Container(
        padding: const EdgeInsets.fromLTRB(8, 5, 6, 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          Icon(icon, size: 14),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(color: Colors.white70, fontSize: 11)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ]),
      );

  Widget _sectionTitle(BuildContext context, String t, IconData icon) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 6, left: 4),
        child: Row(children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Text(t,
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ]),
      );
}

/// Satu baris dompet (rapat). Dipakai di dalam kartu grup.
class _WalletTile extends StatelessWidget {
  final Wallet wallet;
  final String? subtitle;
  final Color? subtitleColor;
  final String value;
  final VoidCallback onTap;
  const _WalletTile({
    required this.wallet,
    required this.value,
    required this.onTap,
    this.subtitle,
    this.subtitleColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
        child: Row(children: [
          CircleIcon(icon: wallet.icon, color: wallet.color, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(wallet.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 15)),
                if (subtitle != null)
                  Text(subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: subtitleColor)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(value,
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          Icon(Icons.chevron_right_rounded, size: 20, color: cs.outline),
        ]),
      ),
    );
  }
}

class _KindOption extends StatelessWidget {
  final String icon;
  final int color;
  final String title;
  final String desc;
  final VoidCallback onTap;
  const _KindOption({
    required this.icon,
    required this.color,
    required this.title,
    required this.desc,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: Color(color).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              CircleIcon(icon: icon, color: color, size: 36),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(desc, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ]),
          ),
        ),
      );
}

class WalletDetailScreen extends StatelessWidget {
  final String walletId;
  const WalletDetailScreen({super.key, required this.walletId});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppStore.I,
      builder: (context, _) {
        final s = AppStore.I;
        final w = s.wallet(walletId);
        if (w == null) return const Scaffold();
        final list = s.txns
            .where((t) => t.walletId == w.id || t.toWalletId == w.id)
            .toList();
        return Scaffold(
          appBar: AppBar(
            title: Text(w.name),
            actions: [
              IconButton(
                  onPressed: () => editWallet(context, edit: w),
                  icon: const Icon(Icons.edit_rounded)),
              IconButton(
                onPressed: () async {
                  if (s.cashWallets.length <= 1) {
                    toast(context, 'Minimal harus ada satu dompet uang');
                    return;
                  }
                  final n = list.length;
                  if (await confirm(
                      context,
                      'Hapus dompet?',
                      n > 0
                          ? 'Dompet "${w.name}" beserta $n transaksinya akan dihapus permanen.'
                          : 'Hapus dompet "${w.name}"?')) {
                    await s.deleteWallet(w.id);
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: GradientCard(
                  color: Color(w.color),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(iconOf(w.icon)),
                        const SizedBox(width: 8),
                        const Text('Saldo saat ini',
                            style: TextStyle(color: Colors.white70)),
                      ]),
                      Text(money(s.walletBalance(w.id)),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800)),
                      Text('Saldo awal ${money(w.initialBalance)}',
                          style: const TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
              ),
              if (list.isEmpty)
                const EmptyState(
                    icon: Icons.inventory_2_outlined,
                    text: 'Belum ada transaksi'),
              ...list.map((t) => TxTile(
                    t: t,
                    showDate: true,
                    onTap: () => openTxForm(context, edit: t),
                    onLongPress: () => showTxActions(context, t),
                  )),
            ],
          ),
        );
      },
    );
  }
}

Future<void> editWallet(BuildContext context,
    {Wallet? edit, String kind = 'cash'}) async {
  final k = edit?.kind ?? kind;
  final isAsset = k == 'asset';
  final name = TextEditingController(text: edit?.name ?? '');
  final initial =
      TextEditingController(text: formatAmountInput(edit?.initialBalance ?? 0));
  var icon = edit?.icon ?? (isAsset ? 'smartphone_box' : 'wallet');
  var color = edit?.color ?? (isAsset ? 0xFF5E35B1 : kColors.first);
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
        child: IconColorForm(
          title: edit == null
              ? (isAsset ? 'Dompet aset baru' : 'Dompet baru')
              : 'Ubah dompet',
          nameController: name,
          icon: icon,
          color: color,
          onIcon: (v) => setState(() => icon = v),
          onColor: (v) => setState(() => color = v),
          extra: isAsset
              ? Text(
                  'Nilai dompet aset dihitung otomatis dari total modal barang yang belum terjual.',
                  style: Theme.of(ctx).textTheme.bodySmall)
              : TextField(
                  controller: initial,
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsFormatter()],
                  decoration: const InputDecoration(
                      labelText: 'Saldo awal', prefixText: 'Rp '),
                ),
          onSave: () async {
            final n = name.text.trim();
            if (n.isEmpty) return;
            await AppStore.I.upsertWallet(Wallet(
              id: edit?.id ?? newId(),
              name: n,
              icon: icon,
              color: color,
              kind: k,
              initialBalance: isAsset ? 0 : parseAmount(initial.text),
            ));
            if (ctx.mounted) Navigator.pop(ctx);
          },
        ),
      ),
    ),
  );
}
