import 'package:senet_takip/utils/identity_number.dart';
import 'package:senet_takip/utils/phone_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _formatter = PhoneNumberInputFormatter();

TextEditingValue _at(String text, [int? offset]) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: offset ?? text.length),
);

/// Types [keys] one by one at the cursor; `<` is the backspace key.
TextEditingValue _type(TextEditingValue value, String keys) {
  for (final key in keys.split('')) {
    final cursor = value.selection.baseOffset;
    final text = value.text;
    if (key == '<' && cursor == 0) continue;
    final next = key == '<'
        ? _at(text.replaceRange(cursor - 1, cursor, ''), cursor - 1)
        : _at(text.replaceRange(cursor, cursor, key), cursor + 1);
    value = _formatter.formatEditUpdate(value, next);
  }
  return value;
}

void main() {
  test('Turkish numbers are accepted in every common form', () {
    for (final input in [
      '0530 552 44 54',
      '5305524454',
      '+90 530 552 44 54',
      '+90 0530 552 44 54',
      '905305524454',
      '00905305524454',
    ]) {
      expect(normalizePhoneNumber(input), '+905305524454', reason: input);
    }
    for (final input in ['1234', '+902125524454', '+90530552445', '+90', '']) {
      expect(normalizePhoneNumber(input), isNull, reason: input);
    }
  });

  test('Foreign numbers need their country code', () {
    expect(normalizePhoneNumber('+49 1512 3456789'), '+4915123456789');
    expect(normalizePhoneNumber('+49 01512 3456789'), '+4915123456789');
    expect(normalizePhoneNumber('0049 1512 3456789'), '+4915123456789');
    expect(normalizePhoneNumber('4915123456789'), '+4915123456789');
    expect(normalizePhoneNumber('+44 7400 123456'), '+447400123456');
    expect(normalizePhoneNumber('+7 912 345-67-89'), '+79123456789');
    expect(normalizePhoneNumber('+994 40 123 45 67'), '+994401234567');
    // Cuba: ten digits that start with 5 must not turn into a Turkish number.
    expect(normalizePhoneNumber('+53 51234567'), '+5351234567');
    for (final input in ['+49', '+49 15', '+999 123456789', 'a@b.co']) {
      expect(normalizePhoneNumber(input), isNull, reason: input);
    }
  });

  test('+90 is replaced by another country code while typing', () {
    var value = _type(_at(defaultPhonePrefix), '5305524454');
    expect(value.text, '+90 530 552 44 54');
    expect(_type(value, '9').text, '+90 530 552 44 54');

    value = _type(_at(defaultPhonePrefix), '<<');
    expect(value.text, '+');
    expect(_type(value, '<').text, '+');
    value = _type(value, '49');
    expect(value.text, '+49');
    value = _type(value, '15123456789');
    expect(value.text, startsWith('+49 '));
    expect(normalizePhoneNumber(value.text), '+4915123456789');
  });

  test('The country code can be changed in front of a typed number', () {
    var value = _type(_at('+90 530 552 44 54', 3), '<<');
    expect(value.text.replaceAll(' ', ''), '+5305524454');
    expect(value.selection.baseOffset, 1);
    value = _type(value, '90');
    expect(value.text, '+90 530 552 44 54');
  });

  test('Every digit can be deleted and the cursor stays in place', () {
    for (final start in ['+90 530 552 44 54', '+44 7400 123456']) {
      expect(_type(_at(start), '<' * 30).text, '+', reason: start);
    }
    final value = _type(_at('+90 530 552 44 54', 7), '<');
    expect(value.text, '+90 535 524 45 4');
    expect(value.selection.baseOffset, 6);
  });

  test('Pasted and autofilled numbers replace the prefix', () {
    for (final pasted in [
      '05305524454',
      '5305524454',
      '+905305524454',
      '+90 +905305524454',
      '+90 05305524454',
      '+90 905305524454',
    ]) {
      expect(
        _formatter.formatEditUpdate(_at('+90'), _at(pasted)).text,
        '+90 530 552 44 54',
        reason: pasted,
      );
    }
    for (final pasted in ['+4915123456789', '004915123456789']) {
      final text = _formatter.formatEditUpdate(_at('+90'), _at(pasted)).text;
      expect(normalizePhoneNumber(text), '+4915123456789', reason: pasted);
    }
  });

  test('Identity, passport and tax numbers', () {
    expect(normalizeIdentityNumber('12345678901'), '12345678901');
    expect(normalizeIdentityNumber('99 123 456 789'), '99123456789');
    expect(normalizeIdentityNumber('c01x-00t47'), 'C01X00T47');
    expect(normalizeIdentityNumber('ıi123456'), 'II123456');
    for (final input in ['', '1234', 'PASAPORT', '1' * 21]) {
      expect(normalizeIdentityNumber(input), isNull, reason: input);
    }
    const formatter = IdentityNumberInputFormatter();
    expect(
      formatter.formatEditUpdate(_at(''), _at('u 12.345-678')).text,
      'U12345678',
    );
  });
}
