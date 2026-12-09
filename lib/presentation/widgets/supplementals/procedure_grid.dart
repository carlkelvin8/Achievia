import 'package:achievia/core/constants/subject_icons.dart';
import 'package:achievia/core/utils/inline_html.dart';
import 'package:achievia/core/utils/personalized_pdf_download.dart';
import 'package:achievia/domain/entities/widgets/pdf_entity.dart';
import 'package:achievia/presentation/provider/profile/profile_provider.dart';
import 'package:achievia/presentation/screens/screen_contents/contents/module_pdf_preview_screen.dart';
import 'package:achievia/presentation/widgets/supplementals/supplemental_tile_decoration.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ProcedureGrid extends StatelessWidget {
  final List<PdfEntity> items;

  const ProcedureGrid({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const EmptySupplementalSection();

    return Column(
      children: [
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 18),
                SizedBox(width: 8),
                Expanded(child: Text('PDF password: RMT-YYYYMMDD')),
              ],
            ),
          ),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: items.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 8,
            mainAxisSpacing: 10,
            childAspectRatio: 0.8,
          ),
          itemBuilder: (context, index) => _ProcedureTile(item: items[index]),
        ),
      ],
    );
  }
}

class _ProcedureTile extends ConsumerWidget {
  final PdfEntity item;

  const _ProcedureTile({required this.item});

  Future<void> _openPdf(BuildContext context, WidgetRef ref) async {
    final uri = Uri.tryParse(item.fileUrl?.trim() ?? '');
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This computation PDF is unavailable.')),
      );
      return;
    }
    final title = item.subjectTitle ?? item.text;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ModulePdfPreviewScreen(
          uri: uri,
          title: title,
          refreshUri: () async => uri,
          downloadPdf: () async {
            final profile = await ref.read(profileProvider.future);
            return downloadPersonalizedPdf(
              sourceUri: uri,
              title: title,
              fullName: profile.fullName,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final label = item.subjectTitle?.trim().isNotEmpty == true
        ? item.subjectTitle!.trim()
        : item.text;
    final iconAsset = subjectIconAsset(label);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openPdf(context, ref),
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(10),
        child: Column(
          children: [
            Expanded(
              child: Ink(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.18),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Ink(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: iconAsset == null
                        ? Icon(
                            Icons.picture_as_pdf,
                            color: theme.colorScheme.primary,
                            size: 38,
                          )
                        : Padding(
                            padding: const EdgeInsets.all(8),
                            child: Image.asset(iconAsset, fit: BoxFit.contain),
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            InlineHtmlText(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.w800,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
