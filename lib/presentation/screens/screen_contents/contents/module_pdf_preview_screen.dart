import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

class ModulePdfPreviewScreen extends StatefulWidget {
  final Uri uri;
  final String title;
  final Future<Uri> Function() refreshUri;

  const ModulePdfPreviewScreen({
    super.key,
    required this.uri,
    required this.title,
    required this.refreshUri,
  });

  @override
  State<ModulePdfPreviewScreen> createState() => _ModulePdfPreviewScreenState();
}

class _ModulePdfPreviewScreenState extends State<ModulePdfPreviewScreen> {
  late Uri _uri = widget.uri;
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      final uri = await widget.refreshUri();
      if (!mounted) return;
      setState(() => _uri = uri);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Document access is unavailable. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: PdfViewer.uri(
          _uri,
          key: ValueKey(_uri),
          timeout: const Duration(seconds: 30),
          params: PdfViewerParams(
            backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
            loadingBannerBuilder: (context, downloaded, total) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    value: total != null && total > 0
                        ? (downloaded / total).clamp(0.0, 1.0)
                        : null,
                  ),
                  const SizedBox(height: 16),
                  const Text('Loading PDF…'),
                ],
              ),
            ),
            errorBannerBuilder: (context, error, stack, document) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 40),
                    const SizedBox(height: 12),
                    const Text(
                      'Unable to preview this PDF. Check your connection or ask the admin to verify the file.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _retrying ? null : _retry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
