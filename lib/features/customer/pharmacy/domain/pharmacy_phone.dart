/// Turns a stored pharmacy phone number into something the dialler can open.
///
/// The number is whatever the pharmacy typed when it registered: a mobile as
/// "0100 123 4567", a landline as "02 2345 6789", or the same digits in
/// international form. [dialablePharmacyNumber] answers the international
/// form, or null when the stored value cannot be a phone number at all.
///
/// Null is what turns the call action off. A card that offers to call a
/// number that cannot dial is worse than a card that says there is no number,
/// so anything unrecognisable is refused here instead of being handed to the
/// dialler.
String? dialablePharmacyNumber(String? stored) {
  if (stored == null) return null;
  final trimmed = stored.trim();
  if (trimmed.isEmpty) return null;
  // A phone number is digits plus the separators people type in one. A note
  // ("غير متوفر"), a name, or a number with letters in it is not a number.
  if (!RegExp(r'^[+0-9\s\-()./]+$').hasMatch(trimmed)) return null;

  final digits = trimmed.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;

  // Written with its country code already: +20 100 123 4567.
  if (trimmed.startsWith('+')) {
    return _international(digits);
  }
  // 00 is the international prefix: 0020 100 123 4567.
  if (digits.startsWith('00')) {
    return _international(digits.substring(2));
  }
  // Egypt with the country code but no plus: 20 100 123 4567.
  if (digits.startsWith('20') && digits.length >= 11 && digits.length <= 13) {
    return '+$digits';
  }
  // Egyptian mobile in national form: 01x xxxx xxxx (11 digits).
  if (digits.startsWith('01')) {
    return digits.length == 11 ? '+20${digits.substring(1)}' : null;
  }
  // Egyptian landline in national form: 0 + area code + number (9-10 digits).
  if (digits.startsWith('0')) {
    final rest = digits.substring(1);
    return (rest.length >= 8 && rest.length <= 9) ? '+20$rest' : null;
  }
  // Egyptian mobile typed without its leading zero: 10 1234 5678.
  if (digits.startsWith('1') && digits.length == 10) {
    return '+20$digits';
  }
  // Anything else (a short code, a truncated number) is not dialable as a
  // pharmacy number and is reported as missing rather than guessed at.
  return null;
}

String? _international(String digits) {
  if (digits.length < 8 || digits.length > 15) return null;
  return '+$digits';
}
