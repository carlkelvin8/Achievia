import 'package:achievia/presentation/provider/auth/event/auth_state_provider.dart';
import 'package:achievia/presentation/widgets/forms/birthday_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('age is the whole years completed on the given day', () {
    final birth = DateTime(2000, 1, 15);
    expect(LoginNotifier.ageOn(birth, DateTime(2026, 1, 14)), 25);
    expect(LoginNotifier.ageOn(birth, DateTime(2026, 1, 15)), 26);
    expect(LoginNotifier.ageOn(birth, DateTime(2026, 12, 31)), 26);
    expect(LoginNotifier.ageOn(DateTime(2026, 6, 1), DateTime(2026, 5, 1)), 0);
  });

  test('the date is stored as yyyy-MM-dd and formatted for entry', () {
    expect(LoginNotifier.isoDate(DateTime(2000, 1, 5)), '2000-01-05');
    expect(BirthdayField.format(DateTime(2000, 1, 15)), '01/15/2000');
    expect(BirthdayField.formatDigits('01052005'), '01/05/2005');
    expect(BirthdayField.parse('01052005'), DateTime(2005, 1, 5));
    expect(BirthdayField.parse('02/30/2000'), isNull);
    expect(BirthdayField.parse('13/15/2000'), isNull);
  });

  testWidgets('picking a date fills the field and reports it', (t) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    DateTime? picked;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            child: BirthdayField(
              controller: controller,
              today: DateTime(2026, 10, 14),
              onPicked: (d) => picked = d,
              validator: (v) => (v ?? '').isEmpty ? 'required' : null,
            ),
          ),
        ),
      ),
    );
    expect(find.text('MM/DD/YYYY'), findsOneWidget);

    await t.tap(find.byTooltip('Choose birthday from calendar'));
    await t.pumpAndSettle();
    expect(find.text('Select your birthday'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Confirm'), findsOneWidget);

    await t.tap(find.text('15'));
    await t.tap(find.text('Confirm'));
    await t.pumpAndSettle();
    expect(picked, DateTime(2006, 10, 15));
    expect(controller.text, '10/15/2006');
  });

  testWidgets('the calendar stops at the 18th birthday', (t) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BirthdayField(
            controller: controller,
            today: DateTime(2026, 10, 14),
            onPicked: (_) {},
          ),
        ),
      ),
    );

    await t.tap(find.byTooltip('Choose birthday from calendar'));
    await t.pumpAndSettle();

    final picker = t.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    expect(picker.lastDate, DateTime(2008, 10, 14));
    expect(LoginNotifier.ageOn(picker.lastDate, DateTime(2026, 10, 14)), 18);
  });

  testWidgets('cancel leaves the field empty', (t) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BirthdayField(
            controller: controller,
            today: DateTime(2026, 10, 14),
            onPicked: (_) => calls++,
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Choose birthday from calendar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(controller.text, isEmpty);
    expect(calls, 0);
  });
}
