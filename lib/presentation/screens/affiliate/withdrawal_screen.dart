import 'package:achievia/core/utils/billing_helpers.dart';
import 'package:achievia/core/utils/snack_bar_utils.dart';
import 'package:achievia/domain/entities/api/affiliate/affiliate_entities.dart';
import 'package:achievia/presentation/provider/affiliate/affiliate_provider.dart';
import 'package:achievia/presentation/widgets/appbar/custom_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class WithdrawalScreen extends ConsumerStatefulWidget {
  const WithdrawalScreen({super.key});

  @override
  ConsumerState<WithdrawalScreen> createState() => _WithdrawalScreenState();
}

class _WithdrawalScreenState extends ConsumerState<WithdrawalScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _accountNameController = TextEditingController();
  final _accountNumberController = TextEditingController();
  PayoutMethod _method = PayoutMethod.gcash;
  bool _submitting = false;

  @override
  void dispose() {
    _amountController.dispose();
    _accountNameController.dispose();
    _accountNumberController.dispose();
    super.dispose();
  }

  Future<void> _submit(WalletSummary wallet) async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    final pesos = double.tryParse(_amountController.text.trim()) ?? 0;
    final centavos = (pesos * 100).round();

    setState(() => _submitting = true);
    try {
      final key =
          'wd_${DateTime.now().microsecondsSinceEpoch}_${centavos}_${_method.dbValue}';
      await ref.read(affiliateRepositoryProvider).requestWithdrawal(
            amountCentavos: centavos,
            payoutMethod: _method,
            accountName: _accountNameController.text.trim(),
            accountNumber: _accountNumberController.text.trim(),
            idempotencyKey: key,
          );
      _amountController.clear();
      ref.invalidate(myWalletSummaryProvider);
      ref.invalidate(myWithdrawalsProvider);
      ref.invalidate(myLedgerEntriesProvider);
      if (mounted) {
        AppToast.showSuccess(context, 'Withdrawal request submitted.');
      }
    } catch (e) {
      if (mounted) {
        final text = e.toString();
        final msg = text.contains('below_minimum_withdrawal')
            ? 'Minimum withdrawal is ${formatPesoFromCentavos(wallet.minWithdrawalCentavos)}.'
            : text.contains('insufficient_balance')
            ? 'Insufficient available affiliate balance.'
            : text.contains('too_many_pending_withdrawals')
            ? 'You already have 3 pending withdrawal requests.'
            : 'Could not submit withdrawal request.';
        AppToast.showError(context, msg);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final walletAsync = ref.watch(myWalletSummaryProvider);
    final withdrawalsAsync = ref.watch(myWithdrawalsProvider);
    final theme = Theme.of(context);
    final wallet = walletAsync.value ?? WalletSummary.empty;

    return Scaffold(
      appBar: const CustomAppBar(title: 'Withdrawals', centerTitle: true),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myWalletSummaryProvider);
          ref.invalidate(myWithdrawalsProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Withdrawable Affiliate Balance',
                      style: theme.textTheme.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatPesoFromCentavos(wallet.availableAffiliateCentavos),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Minimum withdrawal: ${formatPesoFromCentavos(wallet.minWithdrawalCentavos)}. '
                      '${wallet.payoutProviderEnabled ? 'Automated payouts active.' : 'Payouts are reviewed and disbursed manually by an administrator.'}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Request Payout', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<PayoutMethod>(
                        initialValue: _method,
                        decoration: const InputDecoration(labelText: 'Payout Method'),
                        items: const [
                          DropdownMenuItem(value: PayoutMethod.gcash, child: Text('GCash')),
                          DropdownMenuItem(value: PayoutMethod.maya, child: Text('Maya')),
                          DropdownMenuItem(
                            value: PayoutMethod.bankTransfer,
                            child: Text('Bank Transfer'),
                          ),
                        ],
                        onChanged: _submitting
                            ? null
                            : (val) {
                                if (val != null) setState(() => _method = val);
                              },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _amountController,
                        enabled: !_submitting,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Amount (PHP)',
                          prefixText: '₱ ',
                        ),
                        validator: (val) {
                          final parsed = double.tryParse((val ?? '').trim());
                          if (parsed == null || parsed <= 0) {
                            return 'Enter a valid amount';
                          }
                          final centavos = (parsed * 100).round();
                          if (centavos < wallet.minWithdrawalCentavos) {
                            return 'Minimum is ${formatPesoFromCentavos(wallet.minWithdrawalCentavos)}';
                          }
                          if (centavos > wallet.availableAffiliateCentavos) {
                            return 'Exceeds available balance';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _accountNameController,
                        enabled: !_submitting,
                        decoration: const InputDecoration(labelText: 'Account Name'),
                        validator: (val) => (val ?? '').trim().length < 2
                            ? 'Enter account name'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _accountNumberController,
                        enabled: !_submitting,
                        decoration: const InputDecoration(
                          labelText: 'Account / Mobile Number',
                        ),
                        validator: (val) => (val ?? '').trim().length < 4
                            ? 'Enter valid account number'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _submitting ? null : () => _submit(wallet),
                          child: _submitting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Submit Withdrawal Request'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text('Withdrawal History', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            withdrawalsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => const Text('Could not load withdrawal history.'),
              data: (list) {
                if (list.isEmpty) {
                  return const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No withdrawal requests yet.'),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final w in list)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            '${formatPesoFromCentavos(w.amountCentavos)} · ${w.payoutMethod.label}',
                          ),
                          subtitle: Text(
                            '${w.payoutAccountName} (${w.payoutAccountNumber})'
                            '${w.payoutReference != null ? '\nRef: ${w.payoutReference}' : ''}'
                            '${w.adminNotes != null ? '\nNote: ${w.adminNotes}' : ''}'
                            '${w.createdAt != null ? '\n${DateFormat('MMM d, yyyy HH:mm').format(w.createdAt!.toLocal())}' : ''}',
                          ),
                          isThreeLine: true,
                          trailing: Chip(
                            label: Text(w.status.name.toUpperCase()),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
