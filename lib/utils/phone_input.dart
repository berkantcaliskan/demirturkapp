import 'package:flutter/services.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

/// What an empty phone field starts with. The country code stays editable.
const defaultPhonePrefix = '+90';

/// `+` and the country code stay editable text; the rest is grouped the way
/// the country of that code writes its numbers.
class PhoneNumberInputFormatter extends TextInputFormatter {
  const PhoneNumberInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final typed = newValue.text;
    final cursor = newValue.selection.extentOffset.clamp(0, typed.length);
    final after = _digits(typed.substring(cursor)).length;
    final digits = _editableDigits(typed);
    final text = _group(digits);

    // Keep the same number of digits to the right of the cursor.
    var offset = text.length;
    for (var right = 0; right < after && offset > 1; offset--) {
      if (_isDigit(text.codeUnitAt(offset - 1))) right++;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  static String _editableDigits(String typed) {
    final plus = typed.lastIndexOf('+');
    // A complete number pasted after the prefix replaces the prefix.
    var digits = _digits(plus > 0 ? typed.substring(plus) : typed);
    if (plus < 0) {
      // The whole field was replaced, usually by a paste or autofill.
      final complete = normalizePhoneNumber(typed);
      if (complete != null) return complete.substring(1);
      digits = digits.replaceFirst(RegExp('^00'), '');
    }
    // No country code starts with 0: a Turkish number written with its 0.
    if (digits.startsWith('0')) digits = '90${digits.substring(1)}';
    if (digits.startsWith('90')) {
      final national = digits
          .substring(2)
          .replaceFirst(RegExp(r'^(0090|90(?=5\d{9}$)|0)'), '');
      return '90${_limit(national, 10)}';
    }
    return _limit(digits, 15);
  }

  static String _group(String digits) {
    final country = _country(digits);
    if (country == null) return '+$digits';
    final code = country.countryCode;
    final national = digits.substring(code.length);
    if (national.isEmpty) return '+$code';
    final grouped = PhoneNumber(
      isoCode: country.isoCode,
      nsn: national,
    ).format();
    // Never let grouping add or drop a digit.
    return _digits(grouped) == digits ? grouped : '+$code $national';
  }
}

/// The number as it is stored and used for signing in: `+` and digits only.
/// Turkish mobile numbers may be written without the country code; every
/// other country needs it. Returns null when it is not a mobile number.
String? normalizePhoneNumber(String value) {
  final typed = value.trim();
  if (typed.contains('@')) return null;
  var digits = _digits(typed);
  var international = typed.startsWith('+');
  if (!international && digits.startsWith('00')) {
    digits = digits.substring(2);
    international = true;
  }
  if (!international) {
    if (RegExp(r'^5\d{9}$').hasMatch(digits)) return '+90$digits';
    if (RegExp(r'^05\d{9}$').hasMatch(digits)) return '+9$digits';
    if (digits.startsWith('0') || digits.length < 11) return null;
  }
  if (digits.startsWith('90')) {
    final national = digits.substring(2).replaceFirst(RegExp('^0'), '');
    return RegExp(r'^5\d{9}$').hasMatch(national) ? '+90$national' : null;
  }
  try {
    final number = PhoneNumber.parse('+$digits');
    return number.isValid(type: PhoneNumberType.mobile)
        ? number.international
        : null;
  } catch (_) {
    return null;
  }
}

/// [value] grouped for reading, or unchanged when it is not a full number.
String formatPhoneNumber(String value) {
  final number = normalizePhoneNumber(value);
  return number == null
      ? value
      : PhoneNumberInputFormatter._group(number.substring(1));
}

PhoneNumber? _country(String digits) {
  try {
    final number = PhoneNumber.parse('+$digits');
    return digits.startsWith(number.countryCode) ? number : null;
  } catch (_) {
    return null;
  }
}

String _digits(String value) => value.replaceAll(RegExp(r'\D'), '');
bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;
String _limit(String value, int length) =>
    value.length > length ? value.substring(0, length) : value;
