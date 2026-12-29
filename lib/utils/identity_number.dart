import 'package:flutter/services.dart';

/// T.C. or foreign identity number, passport number or tax number as it is
/// compared on the server: capital letters and digits only. Returns null when
/// it cannot be one. Kept in step with the claim_crm_contract function.
String? normalizeIdentityNumber(String value) {
  final number = _clean(value);
  return RegExp(r'^(?=.*\d)[0-9A-Z]{5,20}$').hasMatch(number) ? number : null;
}

String _clean(String value) => value
    .replaceAll(RegExp('[ıİ]'), 'I')
    .toUpperCase()
    .replaceAll(RegExp('[^0-9A-Z]'), '');

class IdentityNumberInputFormatter extends TextInputFormatter {
  const IdentityNumberInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = _clean(newValue.text);
    if (text.length > 20) text = text.substring(0, 20);
    final cursor = newValue.selection.extentOffset.clamp(
      0,
      newValue.text.length,
    );
    final offset = _clean(newValue.text.substring(0, cursor)).length;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset.clamp(0, text.length)),
    );
  }
}
