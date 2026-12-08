import 'package:achievia/domain/entities/api/billing/billing_entities.dart';
import 'package:achievia/domain/entities/api/reviewer/paginated_modules_entity.dart';
import 'package:achievia/domain/use_cases/reviewer/module_use_case.dart';
import 'package:achievia/presentation/provider/billing/billing_provider.dart';
import 'package:achievia/presentation/provider/reviewer/module_provider.dart';
import 'package:achievia/presentation/screens/screen_contents/contents/mother_notes_content.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('free account sees the paywall before modules load', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accessStatusProvider.overrideWith((ref) async => AccessStatus.none),
        ],
        child: const MaterialApp(home: MotherNotesContent()),
      ),
    );

    await tester.pumpAndSettle();
    expect(find.text('Mother Notes requires a subscription'), findsOneWidget);
    expect(find.text('View plans'), findsOneWidget);
    expect(find.text('No modules found'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('revoked access replaces Mother Notes with the paywall', (
    tester,
  ) async {
    var accessChecks = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accessStatusProvider.overrideWith((ref) async {
            accessChecks++;
            if (accessChecks > 1) return AccessStatus.none;
            return AccessStatus(
              subscriptionActive: true,
              subscriptionExpiresAt: DateTime.now().add(
                const Duration(days: 1),
              ),
              motherNotesOwned: false,
              motherNotesAccess: true,
            );
          }),
          getModules.overrideWithValue(_EmptyModuleUseCase()),
        ],
        child: const MaterialApp(home: MotherNotesContent()),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(accessChecks, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pump();
    expect(accessChecks, greaterThan(1));
    expect(find.text('Mother Notes requires a subscription'), findsOneWidget);
    expect(find.text('No modules found'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

class _EmptyModuleUseCase extends Fake implements ModuleUseCase {
  @override
  Future<PaginatedModulesEntity> getModules({
    int page = 1,
    int limit = 20,
  }) async {
    return PaginatedModulesEntity(
      items: const [],
      page: page,
      limit: limit,
      total: 0,
      hasMore: false,
    );
  }
}
