import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The server refuses to delete a staff account from the app.
class StaffAccountDeletionException implements Exception {
  const StaffAccountDeletionException();
}

abstract class AccountDeletionDataSource {
  Future<void> deleteCurrentAccount();
}

class SupabaseAccountDeletionDataSource implements AccountDeletionDataSource {
  static const _avatarBucket = 'avatars';

  final SupabaseClient _client;

  SupabaseAccountDeletionDataSource(this._client);

  /// The picture goes first: storage only accepts the owner's own session, and
  /// the database function removes the session with the account.
  @override
  Future<void> deleteCurrentAccount() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null || userId.isEmpty) {
      throw Exception('User is not authenticated');
    }

    await _removeAvatar(userId);
    try {
      await _client.rpc<dynamic>(
        'delete_my_account',
        params: {'p_confirmation': 'DELETE'},
      );
    } on PostgrestException catch (error) {
      if (error.message.contains('staff_account')) {
        throw const StaffAccountDeletionException();
      }
      rethrow;
    }

    try {
      await _client.auth.signOut(scope: SignOutScope.local);
    } catch (error) {
      // The account is already gone, so this is not a failed deletion.
      debugPrint('Sign out after deletion failed: ${error.runtimeType}');
    }
  }

  Future<void> _removeAvatar(String userId) async {
    try {
      await _client
          .from('profiles')
          .update({'profile_image': null})
          .eq('id', userId);
      await _client.storage.from(_avatarBucket).remove(['$userId/avatar.jpg']);
    } on StorageException catch (error) {
      // No bucket means no picture to remove.
      if (!error.message.toLowerCase().contains('not found')) rethrow;
    }
  }
}
