import 'package:achievia/presentation/widgets/supplementals/supplemental_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _html = '<em>Italic</em> superscript<sup>2</sup> subscript<sub>3</sub>';

Future<void> _pump(WidgetTester tester, {bool isMnemonic = false}) {
  return tester.pumpWidget(
    MaterialApp(
      home: SupplementalDetailScreen(
        title: _html,
        content: _html,
        description: isMnemonic ? '' : _html,
        isMnemonic: isMnemonic,
      ),
    ),
  );
}

void main() {
  testWidgets('short form, full form and description raise and lower text', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('2'), findsNWidgets(3));
    expect(find.text('3'), findsNWidgets(3));
    expect(
      find.textContaining('superscript2', findRichText: true),
      findsNothing,
    );
    expect(find.textContaining('subscript3', findRichText: true), findsNothing);
    expect(find.textContaining('<su', findRichText: true), findsNothing);

    Offset translation(Finder text) {
      final transform = tester.widget<Transform>(
        find.ancestor(of: text, matching: find.byType(Transform)).first,
      );
      final value = transform.transform.getTranslation();
      return Offset(value.x, value.y);
    }

    for (var row = 0; row < 3; row++) {
      expect(translation(find.text('2').at(row)).dy, lessThan(0));
      expect(translation(find.text('3').at(row)).dy, greaterThan(0));
    }
  });

  testWidgets('the admin format keeps its lines and its marks', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SupplementalDetailScreen(
          title: '<p>Short form </p> <p>1,25-(OH)<sub>2</sub>D</p>',
          content: 'Full form',
        ),
      ),
    );

    expect(find.text('2'), findsOneWidget);
    expect(find.textContaining('<p>', findRichText: true), findsNothing);
    expect(
      find.textContaining('Short form\n', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a mnemonic title and content render them too', (tester) async {
    await _pump(tester, isMnemonic: true);

    expect(find.text('2'), findsNWidgets(2));
    expect(find.text('3'), findsNWidgets(2));
  });

  testWidgets('the text can still be selected and copied, with the marks', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(tester);
    // The texts register with the selection area after the first frame.
    await tester.pump();

    final region = tester.state<SelectableRegionState>(
      find.byType(SelectableRegion),
    );
    region.selectAll(SelectionChangedCause.keyboard);
    await tester.pump();
    region.contextMenuButtonItems
        .firstWhere((item) => item.type == ContextMenuButtonType.copy)
        .onPressed!();
    await tester.pump();

    expect(copied, contains('Italic'));
    expect(copied, contains('superscript'));
    expect(copied, contains('2'));
    expect(copied, contains('3'));
  });
}
