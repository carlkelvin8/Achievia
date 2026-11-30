import 'package:achievia/domain/entities/widgets/medical_abbreviation_entity.dart';
import 'package:achievia/presentation/widgets/supplementals/abbreviation_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('large abbreviation list jumps and preserves detail return', (
    tester,
  ) async {
    final items = [
      MedicalAbbreviation(
        abbreviation: '123',
        expansion: '1,25-dihydroxyvitamin D',
      ),
      for (final letter in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''))
        for (var index = 0; index < 26; index++)
          MedicalAbbreviation(
            abbreviation: '$letter$index',
            expansion: '$letter entry ${index.toString().padLeft(2, '0')}',
          ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AbbreviationList(items: items, enableFastNavigation: true),
        ),
      ),
    );

    expect(find.text('A entry 00'), findsOneWidget);
    expect(find.text('Z entry 00'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Letter Z'));
    await tester.pumpAndSettle();
    expect(find.text('Z entry 00'), findsOneWidget);

    final rowTop = tester.getTopLeft(find.text('Z entry 00')).dy;
    await tester.tap(find.text('Z entry 00'));
    await tester.pumpAndSettle();
    expect(find.text('Supplemental'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Z entry 00'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Z entry 00')).dy,
      moreOrLessEquals(rowTop, epsilon: 1),
    );
    expect(tester.takeException(), isNull);
  });
}
