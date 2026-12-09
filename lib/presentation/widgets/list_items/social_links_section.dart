import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Social profiles for the Achievia About tab.
class SocialLinksSection extends StatelessWidget {
  const SocialLinksSection({super.key});

  static final _profiles = [
    _SocialProfile(
      keyName: 'instagram',
      title: 'Instagram',
      subtitle: '@achieviareview',
      semanticsLabel: 'Open Achievia on Instagram',
      icon: FontAwesomeIcons.instagram,
      uri: Uri.parse('https://www.instagram.com/achieviareview/'),
    ),
    _SocialProfile(
      keyName: 'facebook',
      title: 'Facebook',
      subtitle: 'Achievia Review',
      semanticsLabel: 'Open Achievia on Facebook',
      icon: FontAwesomeIcons.facebookF,
      uri: Uri.parse('https://www.facebook.com/profile.php?id=61584529926847'),
    ),
  ];

  Future<void> _openProfile(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Keep the About page available if no app can handle the profile link.
    }

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Unable to open this social profile.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Follow Achievia',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 16),
        for (var index = 0; index < _profiles.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          _SocialProfileCard(
            profile: _profiles[index],
            onTap: () => _openProfile(context, _profiles[index].uri),
          ),
        ],
      ],
    );
  }
}

class _SocialProfile {
  final String keyName;
  final String title;
  final String subtitle;
  final String semanticsLabel;
  final FaIconData icon;
  final Uri uri;

  const _SocialProfile({
    required this.keyName,
    required this.title,
    required this.subtitle,
    required this.semanticsLabel,
    required this.icon,
    required this.uri,
  });
}

class _SocialProfileCard extends StatelessWidget {
  final _SocialProfile profile;
  final VoidCallback onTap;

  const _SocialProfileCard({required this.profile, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      button: true,
      label: profile.semanticsLabel,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            key: ValueKey('social-link-${profile.keyName}'),
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.center,
                    child: FaIcon(
                      profile.icon,
                      color: theme.colorScheme.onPrimary,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.title,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          profile.subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
