import 'dart:async';

import 'package:achievia/core/constants/subject_icons.dart';
import 'package:achievia/core/constants/routers/route_constants.dart';
import 'package:achievia/core/utils/module_file_access.dart';
import 'package:achievia/core/utils/personalized_pdf_download.dart';
import 'package:achievia/presentation/provider/billing/billing_provider.dart';
import 'package:achievia/core/constants/app_paddings.dart';
import 'package:achievia/presentation/provider/profile/profile_provider.dart';
import 'package:achievia/presentation/provider/reviewer/module_provider.dart';
import 'package:achievia/presentation/widgets/badges/pdf_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'module_pdf_preview_screen.dart';

class MotherNotesContent extends ConsumerStatefulWidget {
  const MotherNotesContent({super.key});

  @override
  ConsumerState<MotherNotesContent> createState() => _MotherNotesContentState();
}

class _MotherNotesContentState extends ConsumerState<MotherNotesContent>
    with WidgetsBindingObserver {
  late final ScrollController _scrollController;
  bool _openingFile = false;
  Timer? _accessRefreshTimer;
  Timer? _periodicRefreshTimer;
  final Map<int, Future<String?>> _imageUrls = {};
  DateTime? _nextAccessRefresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scrollController = ScrollController()..addListener(_onScroll);
  }

  void _setPeriodicRefresh(bool enabled) {
    if (!enabled) {
      _periodicRefreshTimer?.cancel();
      _periodicRefreshTimer = null;
      return;
    }
    _periodicRefreshTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        _imageUrls.clear();
        ref.invalidate(accessStatusProvider);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(accessStatusProvider);
    }
  }

  void _scheduleAccessRefresh(DateTime? end) {
    if (_nextAccessRefresh == end) return;
    _accessRefreshTimer?.cancel();
    _nextAccessRefresh = end;
    if (end == null) return;
    final delay = end.difference(DateTime.now());
    _accessRefreshTimer = Timer(
      delay.isNegative ? Duration.zero : delay + const Duration(seconds: 1),
      () {
        if (!mounted) return;
        _nextAccessRefresh = null;
        ref.invalidate(accessStatusProvider);
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _accessRefreshTimer?.cancel();
    _periodicRefreshTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }

    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 250) {
      ref.read(paginatedModulesProvider.notifier).loadMore();
    }
  }

  Future<void> _openFile(int moduleId, String title) async {
    if (_openingFile) return;
    setState(() => _openingFile = true);
    final client = http.Client();
    String? failure;
    try {
      final uri = await _fileUri(moduleId);
      final isPdf = await checkModuleFileAccess(uri, client);
      if (!mounted) return;
      if (isPdf) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ModulePdfPreviewScreen(
              uri: uri,
              title: title,
              refreshUri: () => _fileUri(moduleId),
              downloadPdf: () => _downloadProtectedCopy(moduleId, title),
            ),
          ),
        );
        return;
      }
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        failure = 'Could not open the document viewer. Please try again.';
      }
    } on ModuleFileException catch (error) {
      failure = error.message;
    } catch (_) {
      failure =
          'Unable to load the document. Check your internet connection and try again.';
    } finally {
      client.close();
      if (mounted) setState(() => _openingFile = false);
    }
    if (mounted && failure != null) {
      await _showFileError(failure, moduleId, title);
    }
  }

  Future<String> _downloadProtectedCopy(int moduleId, String title) async {
    final profile = await ref.read(profileProvider.future);
    return downloadPersonalizedPdf(
      sourceUri: await _fileUri(moduleId),
      title: title,
      fullName: profile.fullName,
    );
  }

  Future<Uri> _fileUri(int moduleId) async {
    final response = await Supabase.instance.client.functions.invoke(
      'mother-notes-asset',
      body: {'module_id': moduleId, 'kind': 'file'},
    );
    if (response.status != 200 || response.data is! Map) {
      throw const ModuleFileException(
        'Document access is unavailable. Please try again.',
      );
    }
    final signedUrl = (response.data as Map)['url'];
    final uri = signedUrl is String ? Uri.tryParse(signedUrl) : null;
    if (uri == null || uri.scheme != 'https') {
      throw const ModuleFileException(
        'Document access is unavailable. Please try again.',
      );
    }
    return uri;
  }

  Future<String?> _signedImageUrl(int moduleId) async {
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'mother-notes-asset',
        body: {'module_id': moduleId, 'kind': 'image'},
      );
      if (response.status != 200 || response.data is! Map) return null;
      final url = (response.data as Map)['url'];
      final uri = url is String ? Uri.tryParse(url) : null;
      return uri?.scheme == 'https' ? uri.toString() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _showFileError(
    String message,
    int moduleId,
    String title,
  ) async {
    final retry = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Preview unavailable'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
    if (retry == true && mounted) await _openFile(moduleId, title);
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(accessStatusProvider);
    ref.listen(accessStatusProvider, (_, next) {
      final value = next.value;
      if (!next.isLoading && (value == null || !value.hasMotherNotesAccess)) {
        _imageUrls.clear();
        ref.invalidate(paginatedModulesProvider);
      }
    });
    if (access.isLoading && !access.hasValue) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (access.hasError) {
      _setPeriodicRefresh(false);
      return Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(accessStatusProvider),
            child: const Text('Could not check access. Try again'),
          ),
        ),
      );
    }
    final entitlement = access.value;
    if (entitlement == null || !entitlement.hasMotherNotesAccess) {
      _setPeriodicRefresh(false);
      _scheduleAccessRefresh(null);
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 48),
                const SizedBox(height: 16),
                const Text('Mother Notes requires a subscription'),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => context.push(RouteConstants.subscription),
                  child: const Text('View plans'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final now = DateTime.now();
    _setPeriodicRefresh(true);
    final expiryDates = [
      if (entitlement.subscriptionExpiresAt != null &&
          entitlement.subscriptionExpiresAt!.isAfter(now))
        entitlement.subscriptionExpiresAt!,
      if (entitlement.trialEndsAt != null &&
          entitlement.trialEndsAt!.isAfter(now))
        entitlement.trialEndsAt!,
    ]..sort();
    _scheduleAccessRefresh(
      entitlement.motherNotesOwned ||
              entitlement.staffAccess ||
              expiryDates.isEmpty
          ? null
          : expiryDates.first,
    );
    final modulesState = ref.watch(paginatedModulesProvider);
    final modulesNotifier = ref.read(paginatedModulesProvider.notifier);

    return Scaffold(
      body: Padding(
        padding: level1,
        child: Builder(
          builder: (context) {
            if (modulesState.isInitialLoading) {
              return const Center(child: CircularProgressIndicator());
            }

            if (modulesState.items.isEmpty &&
                modulesState.errorMessage != null) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.error, color: Colors.red, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      'Error loading modules',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      modulesState.errorMessage!,
                      style: Theme.of(context).textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: modulesNotifier.refresh,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              );
            }

            if (modulesState.items.isEmpty) {
              return const Center(child: Text('No modules found'));
            }

            final totalCount =
                modulesState.items.length +
                (modulesState.isLoadingMore ? 1 : 0);

            return Column(
              children: [
                if (_openingFile) const LinearProgressIndicator(),
                Card(
                  margin: const EdgeInsets.fromLTRB(4, 0, 4, 10),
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
                Expanded(
                  child: GridView.builder(
                    controller: _scrollController,
                    shrinkWrap: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    itemCount: totalCount,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 1,
                        ),
                    itemBuilder: (context, index) {
                      if (index >= modulesState.items.length) {
                        return const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          ),
                        );
                      }

                      final module = modulesState.items[index];
                      final icon = subjectIconAsset(module.title);
                      final moduleImage = module.image;
                      if (icon != null || moduleImage == null) {
                        return PdfBadge(
                          tabType: 'mother notes',
                          text: module.title,
                          imageAsset: icon,
                          callback: () => _openFile(module.id, module.title),
                        );
                      }
                      return FutureBuilder<String?>(
                        key: ValueKey(module.id),
                        future: _imageUrls.putIfAbsent(
                          module.id,
                          () => _signedImageUrl(module.id),
                        ),
                        builder: (context, snapshot) => PdfBadge(
                          tabType: 'mother notes',
                          text: module.title,
                          imageUrl: snapshot.data,
                          callback: () => _openFile(module.id, module.title),
                        ),
                      );
                    },
                  ),
                ),
                if (modulesState.errorMessage != null &&
                    modulesState.items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton.icon(
                      onPressed: modulesNotifier.loadMore,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry loading more'),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
