import 'package:achievia/core/utils/billing_helpers.dart';
import 'package:achievia/core/utils/snack_bar_utils.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/provider/home/daily_motivation_provider.dart';
import 'package:achievia/presentation/widgets/appbar/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class AffiliateAdminScreen extends ConsumerWidget {
  const AffiliateAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAdmin = ref.watch(isAdminProvider);
    return isAdmin.when(
      loading: () => const Scaffold(
        appBar: CustomAppBar(title: 'Affiliate & Cashback Admin'),
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => const Scaffold(
        appBar: CustomAppBar(title: 'Affiliate & Cashback Admin'),
        body: Center(child: Text('Unable to verify your access.')),
      ),
      data: (allowed) {
        if (!allowed) {
          return const Scaffold(
            appBar: CustomAppBar(title: 'Affiliate & Cashback Admin'),
            body: Center(child: Text('Admins only.')),
          );
        }
        return DefaultTabController(
          length: 5,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Affiliate & Cashback Admin'),
              bottom: const TabBar(
                isScrollable: true,
                tabs: [
                  Tab(text: 'Settings & Recon'),
                  Tab(text: 'Affiliates'),
                  Tab(text: 'Campaigns'),
                  Tab(text: 'Withdrawals'),
                  Tab(text: 'Fraud & Audit'),
                ],
              ),
            ),
            body: const TabBarView(
              children: [
                _SettingsAndReconTab(),
                _AffiliatesTab(),
                _CampaignsTab(),
                _WithdrawalsTab(),
                _FraudAndAuditTab(),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SettingsAndReconTab extends ConsumerStatefulWidget {
  const _SettingsAndReconTab();

  @override
  ConsumerState<_SettingsAndReconTab> createState() =>
      _SettingsAndReconTabState();
}

class _SettingsAndReconTabState extends ConsumerState<_SettingsAndReconTab> {
  bool _saving = false;

  Future<void> _patch(Map<String, dynamic> patch) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(affiliateRepositoryProvider)
          .adminUpdateProgramSettings(patch);
      ref.invalidate(programSettingsProvider);
      ref.invalidate(adminAuditLogsProvider);
      if (mounted) AppToast.showSuccess(context, 'Settings updated.');
    } catch (_) {
      if (mounted) AppToast.showError(context, 'Failed to update settings.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editRates(ProgramSettings s) async {
    final bpsCtrl = TextEditingController(
      text: (s.defaultCommissionBps / 100).toStringAsFixed(2),
    );
    final fixedCtrl = TextEditingController(
      text: (s.defaultCommissionCentavos / 100).toStringAsFixed(2),
    );
    final holdCtrl = TextEditingController(
      text: s.commissionHoldingDays.toString(),
    );
    final minWdCtrl = TextEditingController(
      text: (s.minWithdrawalCentavos / 100).toStringAsFixed(2),
    );
    var type = s.defaultCommissionType;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Commission & Payout Rules'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<CommissionType>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Commission Type'),
                  items: const [
                    DropdownMenuItem(
                      value: CommissionType.percentage,
                      child: Text('Percentage (%)'),
                    ),
                    DropdownMenuItem(
                      value: CommissionType.fixed,
                      child: Text('Fixed (PHP)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => type = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: bpsCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Commission % (e.g. 10.00)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: fixedCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Fixed Commission (PHP)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: holdCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Holding Period (Days)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: minWdCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Min Withdrawal (PHP)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final pct = double.tryParse(bpsCtrl.text.trim()) ?? 10.0;
      final fixed = double.tryParse(fixedCtrl.text.trim()) ?? 0.0;
      final hold = int.tryParse(holdCtrl.text.trim()) ?? 0;
      final minWd = double.tryParse(minWdCtrl.text.trim()) ?? 100.0;
      await _patch({
        'default_commission_type': type.name,
        'default_commission_bps': (pct * 100).round().clamp(0, 10000),
        'default_commission_centavos': (fixed * 100).round().clamp(0, 10000000),
        'commission_holding_days': hold.clamp(0, 90),
        'min_withdrawal_centavos': (minWd * 100).round().clamp(100, 10000000),
      });
    }

    bpsCtrl.dispose();
    fixedCtrl.dispose();
    holdCtrl.dispose();
    minWdCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(programSettingsProvider);
    final reconAsync = ref.watch(adminReconciliationProvider);
    final theme = Theme.of(context);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(programSettingsProvider);
        ref.invalidate(adminReconciliationProvider);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Financial Reconciliation', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          reconAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => const Text('Could not load reconciliation summary.'),
            data: (r) => Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    _ReconRow('Paid Orders (PayMongo)', formatPesoFromCentavos(r.totalPaidOrdersCentavos)),
                    _ReconRow('Net Commissions', formatPesoFromCentavos(r.totalCommissionsCentavos)),
                    _ReconRow('Net Cashback', formatPesoFromCentavos(r.totalCashbackCentavos)),
                    _ReconRow('Pending Withdrawals', formatPesoFromCentavos(r.totalPendingWithdrawalsCentavos)),
                    _ReconRow('Paid Withdrawals', formatPesoFromCentavos(r.totalPaidWithdrawalsCentavos)),
                    _ReconRow('Wallet Available (Affiliate)', formatPesoFromCentavos(r.walletAvailableAffiliateCentavos)),
                    _ReconRow('Wallet Available (Cashback)', formatPesoFromCentavos(r.walletAvailableCashbackCentavos)),
                    _ReconRow('Outstanding Liability', formatPesoFromCentavos(r.walletOutstandingLiabilityCentavos)),
                    _ReconRow('Open Fraud Flags', '${r.openFraudFlagsCount}'),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text('Program Controls', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          settingsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => const Text('Could not load settings.'),
            data: (s) => Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Affiliate Program Enabled'),
                    value: s.affiliateEnabled,
                    onChanged: _saving ? null : (v) => _patch({'affiliate_enabled': v}),
                  ),
                  SwitchListTile(
                    title: const Text('Cashback Program Enabled'),
                    value: s.cashbackEnabled,
                    onChanged: _saving ? null : (v) => _patch({'cashback_enabled': v}),
                  ),
                  SwitchListTile(
                    title: const Text('Allow Cashback + Affiliate on Same Order'),
                    value: s.allowCashbackWithAffiliate,
                    onChanged: _saving
                        ? null
                        : (v) => _patch({'allow_cashback_with_affiliate': v}),
                  ),
                  SwitchListTile(
                    title: const Text('Commission Applies to Renewals'),
                    value: s.commissionAppliesToRenewals,
                    onChanged: _saving
                        ? null
                        : (v) => _patch({'commission_applies_to_renewals': v}),
                  ),
                  SwitchListTile(
                    title: const Text('Auto-Approve New Affiliates'),
                    value: s.autoApproveAffiliates,
                    onChanged: _saving
                        ? null
                        : (v) => _patch({'auto_approve_affiliates': v}),
                  ),
                  SwitchListTile(
                    title: const Text('Cashback Withdrawable'),
                    value: s.cashbackWithdrawable,
                    onChanged: _saving
                        ? null
                        : (v) => _patch({'cashback_withdrawable': v}),
                  ),
                  ListTile(
                    title: const Text('Commission Rates & Limits'),
                    subtitle: Text(
                      s.defaultCommissionType == CommissionType.percentage
                          ? '${(s.defaultCommissionBps / 100).toStringAsFixed(2)}% · '
                              'Hold ${s.commissionHoldingDays}d · '
                              'Min WD ${formatPesoFromCentavos(s.minWithdrawalCentavos)}'
                          : '${formatPesoFromCentavos(s.defaultCommissionCentavos)} fixed · '
                              'Hold ${s.commissionHoldingDays}d · '
                              'Min WD ${formatPesoFromCentavos(s.minWithdrawalCentavos)}',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: _saving ? null : () => _editRates(s),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReconRow extends StatelessWidget {
  const _ReconRow(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _AffiliatesTab extends ConsumerStatefulWidget {
  const _AffiliatesTab();

  @override
  ConsumerState<_AffiliatesTab> createState() => _AffiliatesTabState();
}

class _AffiliatesTabState extends ConsumerState<_AffiliatesTab> {
  String _search = '';
  String _statusFilter = '';

  @override
  Widget build(BuildContext context) {
    final affiliatesAsync = ref.watch(adminAffiliatesProvider);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Search referral code...',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _search = v.trim().toUpperCase()),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: _statusFilter,
                items: const [
                  DropdownMenuItem(value: '', child: Text('All')),
                  DropdownMenuItem(value: 'active', child: Text('Active')),
                  DropdownMenuItem(value: 'pending', child: Text('Pending')),
                  DropdownMenuItem(value: 'suspended', child: Text('Suspended')),
                ],
                onChanged: (v) => setState(() => _statusFilter = v ?? ''),
              ),
            ],
          ),
        ),
        Expanded(
          child: affiliatesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => const Center(child: Text('Could not load affiliates.')),
            data: (list) {
              final filtered = list.where((a) {
                final matchSearch =
                    _search.isEmpty || a.referralCode.contains(_search);
                final matchStatus =
                    _statusFilter.isEmpty || a.status.name == _statusFilter;
                return matchSearch && matchStatus;
              }).toList();
              if (filtered.isEmpty) {
                return const Center(child: Text('No affiliates found.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final a = filtered[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(a.referralCode),
                      subtitle: Text(
                        'Status: ${a.status.name.toUpperCase()} · '
                        'Flags: ${a.fraudFlagCount}',
                      ),
                      trailing: PopupMenuButton<AffiliateStatus>(
                        onSelected: (next) async {
                          await ref
                              .read(affiliateRepositoryProvider)
                              .adminUpdateAffiliate(
                                affiliateUserId: a.userId,
                                status: next,
                              );
                          ref.invalidate(adminAffiliatesProvider);
                          if (context.mounted) {
                            AppToast.showSuccess(
                              context,
                              'Affiliate updated to ${next.name}.',
                            );
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: AffiliateStatus.active,
                            child: Text('Approve / Activate'),
                          ),
                          PopupMenuItem(
                            value: AffiliateStatus.suspended,
                            child: Text('Suspend'),
                          ),
                          PopupMenuItem(
                            value: AffiliateStatus.rejected,
                            child: Text('Reject'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CampaignsTab extends ConsumerWidget {
  const _CampaignsTab();

  Future<void> _showEditor(BuildContext context, WidgetRef ref, {CashbackCampaign? existing}) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final rateCtrl = TextEditingController(
      text: existing == null
          ? '5.00'
          : existing.rewardType == CommissionType.percentage
          ? (existing.rewardBps / 100).toStringAsFixed(2)
          : (existing.rewardCentavos / 100).toStringAsFixed(2),
    );
    final maxCtrl = TextEditingController(
      text: existing?.maxCashbackCentavos != null
          ? (existing!.maxCashbackCentavos! / 100).toStringAsFixed(2)
          : '',
    );
    final minCtrl = TextEditingController(
      text: existing != null
          ? (existing.minAmountCentavos / 100).toStringAsFixed(2)
          : '0',
    );
    var type = existing?.rewardType ?? CommissionType.percentage;
    var active = existing?.isActive ?? true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'New Cashback Campaign' : 'Edit Campaign'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Campaign Title'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<CommissionType>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Reward Type'),
                  items: const [
                    DropdownMenuItem(value: CommissionType.percentage, child: Text('Percentage (%)')),
                    DropdownMenuItem(value: CommissionType.fixed, child: Text('Fixed (PHP)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => type = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: type == CommissionType.percentage ? 'Cashback %' : 'Amount (PHP)',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: maxCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Max Cashback Cap (PHP, optional)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: minCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Min Spend (PHP)'),
                ),
                SwitchListTile(
                  title: const Text('Active'),
                  value: active,
                  onChanged: (v) => setDialogState(() => active = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      final rateVal = double.tryParse(rateCtrl.text.trim()) ?? 0;
      final maxVal = double.tryParse(maxCtrl.text.trim());
      final minVal = double.tryParse(minCtrl.text.trim()) ?? 0;
      await ref.read(affiliateRepositoryProvider).adminUpsertCashbackCampaign({
        if (existing != null) 'id': existing.id,
        'title': titleCtrl.text.trim(),
        'reward_type': type.name,
        'reward_bps': type == CommissionType.percentage ? (rateVal * 100).round() : 0,
        'reward_centavos': type == CommissionType.fixed ? (rateVal * 100).round() : 0,
        'max_cashback_centavos': maxVal != null && maxVal > 0 ? (maxVal * 100).round() : null,
        'min_amount_centavos': (minVal * 100).round(),
        'is_active': active,
      });
      ref.invalidate(adminCashbackCampaignsProvider);
      ref.invalidate(activeCashbackCampaignsProvider);
      if (context.mounted) AppToast.showSuccess(context, 'Campaign saved.');
    }

    titleCtrl.dispose();
    rateCtrl.dispose();
    maxCtrl.dispose();
    minCtrl.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final campaignsAsync = ref.watch(adminCashbackCampaignsProvider);
    return Scaffold(
      body: campaignsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('Could not load campaigns.')),
        data: (list) => list.isEmpty
            ? const Center(child: Text('No cashback campaigns yet.'))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final c = list[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(c.title),
                      subtitle: Text(
                        c.rewardType == CommissionType.percentage
                            ? '${(c.rewardBps / 100).toStringAsFixed(2)}% · ${c.isActive ? 'Active' : 'Inactive'}'
                            : '${formatPesoFromCentavos(c.rewardCentavos)} · ${c.isActive ? 'Active' : 'Inactive'}',
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _showEditor(context, ref, existing: c),
                      ),
                    ),
                  );
                },
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showEditor(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New Campaign'),
      ),
    );
  }
}

class _WithdrawalsTab extends ConsumerStatefulWidget {
  const _WithdrawalsTab();

  @override
  ConsumerState<_WithdrawalsTab> createState() => _WithdrawalsTabState();
}

class _WithdrawalsTabState extends ConsumerState<_WithdrawalsTab> {
  String _statusFilter = '';

  Future<void> _process(
    WithdrawalRequest w,
    String action, {
    bool requireRef = false,
  }) async {
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${action.toUpperCase()} Withdrawal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${formatPesoFromCentavos(w.amountCentavos)} via ${w.payoutMethod.label} '
              'to ${w.payoutAccountName} (${w.payoutAccountNumber})',
            ),
            if (requireRef) ...[
              const SizedBox(height: 12),
              TextField(
                controller: refCtrl,
                decoration: const InputDecoration(labelText: 'Payout Reference ID *'),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(labelText: 'Admin Notes (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await ref.read(affiliateRepositoryProvider).adminProcessWithdrawal(
              withdrawalId: w.id,
              action: action,
              payoutReference: refCtrl.text.trim().isEmpty ? null : refCtrl.text.trim(),
              adminNotes: notesCtrl.text.trim().isEmpty ? null : notesCtrl.text.trim(),
            );
        ref.invalidate(adminWithdrawalsProvider);
        ref.invalidate(adminReconciliationProvider);
        if (mounted) AppToast.showSuccess(context, 'Withdrawal updated.');
      } catch (_) {
        if (mounted) AppToast.showError(context, 'Failed to process withdrawal.');
      }
    }
    refCtrl.dispose();
    notesCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final withdrawalsAsync = ref.watch(adminWithdrawalsProvider);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final s in const ['', 'pending', 'approved', 'paid', 'rejected'])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(s.isEmpty ? 'All' : s.toUpperCase()),
                      selected: _statusFilter == s,
                      onSelected: (_) => setState(() => _statusFilter = s),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: withdrawalsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => const Center(child: Text('Could not load withdrawals.')),
            data: (list) {
              final filtered = _statusFilter.isEmpty
                  ? list
                  : list.where((w) => w.status.name == _statusFilter).toList();
              if (filtered.isEmpty) {
                return const Center(child: Text('No withdrawal requests.'));
              }
              return ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: filtered.length,
                itemBuilder: (_, i) {
                  final w = filtered[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${formatPesoFromCentavos(w.amountCentavos)} · ${w.payoutMethod.label}',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Chip(
                                label: Text(w.status.name.toUpperCase()),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                          Text('${w.payoutAccountName} (${w.payoutAccountNumber})'),
                          if (w.payoutReference != null)
                            Text('Ref: ${w.payoutReference}'),
                          if (w.status == WithdrawalStatus.pending ||
                              w.status == WithdrawalStatus.approved)
                            Wrap(
                              spacing: 8,
                              children: [
                                if (w.status == WithdrawalStatus.pending)
                                  TextButton(
                                    onPressed: () => _process(w, 'approve'),
                                    child: const Text('Approve'),
                                  ),
                                TextButton(
                                  onPressed: () =>
                                      _process(w, 'mark_paid', requireRef: true),
                                  child: const Text('Mark Paid'),
                                ),
                                TextButton(
                                  onPressed: () => _process(w, 'reject'),
                                  child: const Text('Reject'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FraudAndAuditTab extends ConsumerWidget {
  const _FraudAndAuditTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flagsAsync = ref.watch(adminFraudFlagsProvider);
    final logsAsync = ref.watch(adminAuditLogsProvider);
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Fraud Flags', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        flagsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => const Text('Could not load fraud flags.'),
          data: (flags) {
            if (flags.isEmpty) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No fraud flags recorded.'),
                ),
              );
            }
            return Column(
              children: [
                for (final f in flags)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text('${f.flagType} (${f.severity.toUpperCase()})'),
                      subtitle: Text('Status: ${f.status.name.toUpperCase()}'),
                      trailing: f.status == FraudFlagStatus.open
                          ? PopupMenuButton<FraudFlagStatus>(
                              onSelected: (next) async {
                                await ref
                                    .read(affiliateRepositoryProvider)
                                    .adminResolveFraudFlag(
                                      flagId: f.id,
                                      status: next,
                                    );
                                ref.invalidate(adminFraudFlagsProvider);
                                ref.invalidate(adminReconciliationProvider);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: FraudFlagStatus.dismissed,
                                  child: Text('Dismiss'),
                                ),
                                PopupMenuItem(
                                  value: FraudFlagStatus.confirmed,
                                  child: Text('Confirm Fraud'),
                                ),
                              ],
                            )
                          : null,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        Text('Financial Audit Logs', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        logsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => const Text('Could not load audit logs.'),
          data: (logs) {
            if (logs.isEmpty) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No audit log entries yet.'),
                ),
              );
            }
            return Column(
              children: [
                for (final l in logs)
                  Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      title: Text(l.action),
                      subtitle: Text(
                        '${l.targetType}${l.targetId != null ? ' · ${l.targetId}' : ''}'
                        '${l.createdAt != null ? ' · ${DateFormat('MMM d HH:mm').format(l.createdAt!.toLocal())}' : ''}',
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
