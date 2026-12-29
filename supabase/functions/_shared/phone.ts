/**
 * Mobile number as stored and used for signing in: "+" and digits only.
 * Turkish numbers may come without the country code (older app versions send
 * them that way); every other country needs "+" or "00".
 * Kept in step with normalizePhoneNumber in lib/utils/phone_input.dart.
 */
export function normalizePhone(value: string): string | null {
  const typed = value.trim();
  let digits = typed.replace(/\D/g, '');
  let international = typed.startsWith('+');
  if (!international && digits.startsWith('00')) {
    digits = digits.slice(2);
    international = true;
  }
  if (!international) {
    const national = digits.replace(/^(90|0)(?=5\d{9}$)/, '');
    return /^5\d{9}$/.test(national) ? `+90${national}` : null;
  }
  if (digits.startsWith('90')) {
    const national = digits.slice(2).replace(/^0/, '');
    return /^5\d{9}$/.test(national) ? `+90${national}` : null;
  }
  return /^[1-9]\d{7,14}$/.test(digits) ? `+${digits}` : null;
}
