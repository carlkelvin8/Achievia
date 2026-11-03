import 'package:achievia/core/di/injection.dart';
import 'package:achievia/core/di/local_storage_service.dart';
import 'package:achievia/core/utils/auth_error_utils.dart';
import 'package:achievia/core/utils/snack_bar_utils.dart';
import 'package:achievia/data/data_source/auth/account_deletion_datasource.dart';
import 'package:achievia/presentation/widgets/settings/settings_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final accountDeletionProvider = Provider<AccountDeletionDataSource>(
  (ref) => SupabaseAccountDeletionDataSource(Supabase.instance.client),
);

/// Runs after the account is gone (overridden in tests).
final clearLocalSessionProvider = Provider<Future<void> Function()>(
  (ref) =>
      () => sl<LocalStorageService>().clearToken(),
);

const _confirmationWord = 'DELETE';

/// Permanently deletes the signed-in account, after the user types [_confirmationWord].
class DeleteAccountSettingsSection extends ConsumerWidget {
  const DeleteAccountSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsCard(
      onTap: () => _start(context, ref),
      child: SettingsItem(
        icon: Icons.delete_forever_outlined,
        title: 'Delete account',
        iconColor: Colors.red[600],
        trailing: Icon(
          Icons.arrow_forward_ios,
          color: Colors.red[600],
          size: 16,
        ),
      ),
    );
  }

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (confirmed != true || !context.mounted) return;

    final dataSource = ref.read(accountDeletionProvider);
    final clearLocalSession = ref.read(clearLocalSessionProvider);
    // Signing out replaces this screen, so the message goes out first.
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await dataSource.deleteCurrentAccount();
      await clearLocalSession();
      messenger?.showSnackBar(
        const SnackBar(content: Text('Your account has been deleted.')),
      );
    } on StaffAccountDeletionException {
      if (context.mounted) {
        AppToast.showError(
          context,
          'Staff accounts cannot be deleted from the app.',
        );
      }
    } catch (error) {
      debugPrint('Account deletion failed: ${error.runtimeType}');
      if (context.mounted) {
        AppToast.showError(
          context,
          'Your account was not deleted. ${userFacingError(error)}',
        );
      }
    }
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matches = _controller.text.trim() == _confirmationWord;

    return AlertDialog(
      title: const Text('Delete your account?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This permanently deletes your profile, study records, scores '
              'and direct chats. It cannot be undone.\n\n'
              'Any subscription or Mother Notes access ends and is not '
              'refunded automatically. Payment records are kept without your '
              'name for accounting, and reports about chats are kept for '
              'safety.',
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('delete-account-confirmation'),
              controller: _controller,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Type $_confirmationWord to confirm',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey('delete-account-confirm'),
          onPressed: matches ? () => Navigator.of(context).pop(true) : null,
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: const Text('Delete account'),
        ),
      ],
    );
  }
}
