import 'package:flutter/services.dart';

/// Uppercases a newly typed first character and characters after name
/// separators, without rewriting the rest of the name while it is edited.
class NameCapitalizationFormatter extends TextInputFormatter {
  const NameCapitalizationFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    final chars = text.split('');
    var changed = false;
    for (var index = 0; index < chars.length; index++) {
      final isWordStart =
          index == 0 || const {' ', '-', "'", '’'}.contains(chars[index - 1]);
      if (isWordStart && chars[index].toUpperCase() != chars[index]) {
        final capitalized = chars[index].toUpperCase();
        changed |= capitalized != chars[index];
        chars[index] = capitalized;
      }
    }
    return changed ? newValue.copyWith(text: chars.join()) : newValue;
  }
}

String capitalizeName(String value) => value.replaceAllMapped(
  RegExp(r"(^|[ '\u2019-])([a-z])", caseSensitive: false),
  (match) => '${match[1]}${match[2]!.toUpperCase()}',
);
