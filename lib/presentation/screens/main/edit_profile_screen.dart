import 'dart:typed_data';

import 'package:achievia/core/utils/snack_bar_utils.dart';
import 'package:achievia/data/data_source/profile/profile_remote_datasource.dart';
import 'package:achievia/domain/entities/api/profile/profile_entity.dart';
import 'package:achievia/presentation/provider/chat/chat_provider.dart';
import 'package:achievia/presentation/provider/home/home_provider.dart';
import 'package:achievia/presentation/provider/profile/profile_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// Registration details are administrator-managed. Students may update only
/// their profile picture here; the Board Exam date has its own profile action.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  static const _maxImageBytes = 2 * 1024 * 1024;
  bool _photoBusy = false;
  bool _photoRemoved = false;
  Uint8List? _imagePreview;
  String? _imageUrl;

  void _refreshSharedProfileViews() {
    ref.invalidate(profileProvider);
    ref.invalidate(chatConversationsProvider);
    ref.invalidate(topMockboardAchieviansProvider);
    ref.invalidate(topStudyTimeAchieviansProvider);
  }

  Future<void> _changePhoto(ProfileEntity profile) async {
    if (_photoBusy) return;
    final hasPhoto =
        _imagePreview != null ||
        (!_photoRemoved &&
            (_imageUrl ?? profile.profileImage ?? '').isNotEmpty);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.of(context).pop('camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.of(context).pop('gallery'),
            ),
            if (hasPhoto)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Remove photo'),
                onTap: () => Navigator.of(context).pop('remove'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    setState(() => _photoBusy = true);
    try {
      if (choice == 'remove') {
        await ref.read(profileUseCaseProvider).removeProfileImage();
        if (!mounted) return;
        setState(() {
          _imageUrl = null;
          _imagePreview = null;
          _photoRemoved = true;
        });
      } else {
        final picked = await ImagePicker().pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 512,
          maxHeight: 512,
          imageQuality: 80,
        );
        if (picked == null) return;
        final bytes = await picked.readAsBytes();
        if (bytes.length > _maxImageBytes) {
          if (mounted) {
            AppToast.showError(
              context,
              'That picture is too large (max 2 MB).',
            );
          }
          return;
        }
        final url = await ref
            .read(profileUseCaseProvider)
            .uploadProfileImage(bytes);
        if (!mounted) return;
        setState(() {
          _imageUrl = url;
          _imagePreview = bytes;
          _photoRemoved = false;
        });
      }
      _refreshSharedProfileViews();
      if (mounted) AppToast.showSuccess(context, 'Profile picture updated');
    } catch (error) {
      if (mounted) {
        AppToast.showError(context, profileImageErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Widget _avatar(BuildContext context, ProfileEntity profile) {
    final theme = Theme.of(context);
    final url = _imageUrl ?? (_photoRemoved ? null : profile.profileImage);
    final ImageProvider? image = _imagePreview != null
        ? MemoryImage(_imagePreview!)
        : (url != null && url.isNotEmpty ? NetworkImage(url) : null);

    return Padding(
      padding: const EdgeInsets.only(bottom: 24, top: 8),
      child: Center(
        child: Semantics(
          button: true,
          label: 'Change profile picture',
          child: GestureDetector(
            key: const ValueKey('edit-profile-photo'),
            onTap: _photoBusy ? null : () => _changePhoto(profile),
            child: Stack(
              children: [
                CircleAvatar(
                  radius: 52,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  backgroundImage: image,
                  onBackgroundImageError: image == null ? null : (_, _) {},
                  child: image == null
                      ? Icon(
                          Icons.person,
                          size: 52,
                          color: theme.colorScheme.onSurfaceVariant,
                        )
                      : null,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: theme.colorScheme.primary,
                    child: _photoBusy
                        ? SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: theme.colorScheme.onPrimary,
                            ),
                          )
                        : Icon(
                            Icons.camera_alt,
                            size: 16,
                            color: theme.colorScheme.onPrimary,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detail(BuildContext context, String label, String? value) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label, style: theme.textTheme.labelMedium),
      subtitle: Text(value, style: theme.textTheme.bodyLarge),
      trailing: Icon(
        Icons.lock_outline,
        size: 18,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(profileProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Profile details')),
      body: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('We could not load your profile.'),
              TextButton(
                onPressed: () => ref.invalidate(profileProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (profile) => SafeArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            children: [
              _avatar(context, profile),
              Text(
                'Registration details',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              _detail(context, 'First name', profile.firstName),
              _detail(context, 'Middle name', profile.middleName),
              _detail(context, 'Last name', profile.lastName),
              _detail(context, 'Username', profile.username),
              _detail(context, 'Email', profile.email),
              _detail(context, 'University', profile.university),
              _detail(context, 'Age at registration', profile.age?.toString()),
              _detail(context, 'Bio', profile.bio),
              const SizedBox(height: 12),
              Text(
                'To correct registration details, contact an Achievia '
                'administrator.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
