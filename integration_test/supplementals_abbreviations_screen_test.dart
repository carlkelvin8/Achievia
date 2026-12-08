import 'package:achievia/core/constants/app_theme.dart';
import 'package:achievia/core/utils/mnemonic_filters.dart';
import 'package:achievia/domain/entities/widgets/medical_abbreviation_entity.dart';
import 'package:achievia/presentation/provider/reviewer/supplementals_provider.dart';
import 'package:achievia/presentation/screens/screen_contents/contents/reviewer_category_screen.dart';
import 'package:achievia/presentation/widgets/supplementals/supplemental_filter_chips.dart';
import 'package:achievia/presentation/widgets/supplementals/supplemental_search_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

class _PreviewSupplementalsNotifier extends SupplementalsNotifier {
  @override
  Future<SupplementalsViewState> build() async {
    searchController = TextEditingController();
    ref.onDispose(searchController.dispose);

    final abbreviations = sortAbbreviationsAlphabetically([
      MedicalAbbreviation(
        abbreviation: '1,25-(OH)₂D',
        expansion: '1,25-dihydroxyvitamin D',
      ),
      for (final letter in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''))
        for (var index = 0; index < 12; index++)
          MedicalAbbreviation(
            abbreviation: '$letter$index',
            expansion: '$letter entry ${index.toString().padLeft(2, '0')}',
          ),
    ]);
    return SupplementalsViewState(
      filter: SupplementalFilter.abbreviations,
      query: '',
      mnemonics: const [],
      abbreviations: abbreviations,
      procedures: const [],
      subjects: const [SupplementalSubject(id: 1, title: 'Sample subject')],
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Supplementals controls stay fixed while abbreviations jump', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supplementalsProvider.overrideWith(_PreviewSupplementalsNotifier.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SupplementalsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final search = find.byType(SupplementalSearchBar);
    final filters = find.byType(SupplementalFilterChips);
    expect(search, findsOneWidget);
    expect(filters, findsOneWidget);
    expect(find.text('Supplementals'), findsOneWidget);
    expect(find.text('Abbreviations'), findsNWidgets(2));
    expect(find.text('A entry 00'), findsOneWidget);
    final searchTop = tester.getTopLeft(search).dy;
    final filtersTop = tester.getTopLeft(filters).dy;
    final sectionTop = tester.getTopLeft(find.text('Abbreviations').last).dy;

    await tester.tap(find.bySemanticsLabel('Letter Z'));
    await tester.pumpAndSettle();

    expect(find.text('Z entry 00'), findsOneWidget);
    expect(tester.getTopLeft(search).dy, searchTop);
    expect(tester.getTopLeft(filters).dy, filtersTop);
    expect(tester.getTopLeft(find.text('Abbreviations').last).dy, sectionTop);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Mnemonics'), findsOneWidget);
    expect(find.text('Computations'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
