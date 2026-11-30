import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Sign-up "Birthday" field. Looks like the other fields and opens a calendar
/// ("Select your birthday") with Cancel / Confirm. The chosen date is written
/// to [controller] as readable text and reported through [onPicked].
class BirthdayField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<DateTime> onPicked;
  final FormFieldValidator<String>? validator;

  /// Overridable for tests.
  final DateTime? today;

  const BirthdayField({
    super.key,
    required this.controller,
    required this.onPicked,
    this.validator,
    this.today,
  });

  /// Achievia is for adults: younger birthdays cannot be picked.
  static const minimumAge = 18;

  /// MM/DD/YYYY, also accepted from numeric-only input.
  static String format(DateTime d) =>
      '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}/${d.year.toString().padLeft(4, '0')}';

  static DateTime? parse(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 8) return null;
    final month = int.parse(digits.substring(0, 2));
    final day = int.parse(digits.substring(2, 4));
    final year = int.parse(digits.substring(4));
    if (month < 1 || month > 12 || year < 1900) return null;
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day)
      return null;
    return date;
  }

  static String formatDigits(String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    final limited = digits.length > 8 ? digits.substring(0, 8) : digits;
    if (limited.length <= 2) return limited;
    if (limited.length <= 4)
      return '${limited.substring(0, 2)}/${limited.substring(2)}';
    return '${limited.substring(0, 2)}/${limited.substring(2, 4)}/${limited.substring(4)}';
  }

  Future<void> _open(BuildContext context) async {
    final now = today ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      helpText: 'Select your birthday',
      cancelText: 'Cancel',
      confirmText: 'Confirm',
      initialDate: DateTime(now.year - 20, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year - minimumAge, now.month, now.day),
      initialEntryMode: DatePickerEntryMode.calendar,
    );
    if (picked == null) return;
    controller.value = TextEditingValue(
      text: format(picked),
      selection: TextSelection.collapsed(offset: format(picked).length),
    );
    onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: const ValueKey('birthday-field'),
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        _BirthdayFormatter(),
      ],
      validator: validator,
      onChanged: (value) {
        final date = parse(value);
        if (date != null) onPicked(date);
      },
      decoration: InputDecoration(
        fillColor: Colors.white,
        filled: true,
        hintText: 'MM/DD/YYYY',
        hintStyle: TextStyle(color: Color(0xFF667085)),
        suffixIcon: IconButton(
          tooltip: 'Choose birthday from calendar',
          icon: const Icon(Icons.calendar_today_outlined, size: 20),
          onPressed: () => _open(context),
        ),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Color(0xFFDBDEE4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(0)),
          borderSide: BorderSide(color: Colors.black),
        ),
        errorBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Colors.redAccent),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Color.fromARGB(255, 248, 17, 0)),
        ),
      ),
    );
  }
}

class _BirthdayFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = BirthdayField.formatDigits(newValue.text);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
