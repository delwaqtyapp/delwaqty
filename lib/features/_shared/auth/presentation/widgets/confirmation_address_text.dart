import 'package:flutter/material.dart';

import 'package:delwaqty/core/utils/bidi_text.dart';

/// The "we sent a link to ..." sentence, with the address set apart from it.
///
/// Wrap the result in `Text.rich(span, semanticsLabel: sentence)` at the call
/// site, in the same two lines: the announced text has to be the sentence as it
/// reads, without the break hints and the line breaks this span carries, and a
/// span on its own would be announced with them.
///
/// The address is a Latin run inside an Arabic sentence, so it is isolated from
/// the sentence's direction with [isolateLtr], with `always: true` because an
/// address is left to right whatever it starts with - the forms accept a local
/// part beginning with "_", "+" or "-", and those are not the runes the default
/// first-character test looks for. That forced direction rests on one
/// assumption: every address passed here is left-to-right text, which holds
/// because `AppValidators.email` is ASCII in the local part and in the domain.
/// If that validator is ever widened to a non-ASCII or right-to-left local part,
/// this is the wrong direction, and the validator is where to notice it.
///
/// The address also gets a zero-width space after each of its separators, which
/// gives the line breaker somewhere to break that is not inside a word. That is
/// a hint, not a promise: a part of the address that is wider than the line
/// still breaks inside itself, because it has to. The local part of a long
/// address is 378dp wide against the 224dp the confirmation dialog offers at
/// text scale 2 on a 320dp phone, so on that phone the separators are the whole
/// of what keeps "elsayed.moha / med.abdulrahman" from being what a customer
/// reads.
///
/// Use this for an address the person reading it typed. The zero-width spaces
/// are real characters in the string this builds; they are display only, they
/// never reach anything sent, stored or validated, and they must not be put in
/// front of a third party's address - an admin's email in a list, say - because
/// a later copy of what is on screen would no longer be that address.
TextSpan confirmationAddressSpan({
  required String sentence,
  required String address,
}) {
  assert(
    !address.contains('\u200B') &&
        !address.contains('\u2066') &&
        !address.contains('\u2069'),
    'confirmationAddressSpan decorates the address it is given, so it takes it '
    'as it was typed: no zero-width spaces and no isolate. This address already '
    'carries one, which means it was decorated somewhere else first.',
  );
  final at = sentence.indexOf(address);
  if (at < 0) return TextSpan(text: sentence);
  return TextSpan(
    children: [
      TextSpan(text: '${sentence.substring(0, at)}\n'),
      TextSpan(text: isolateLtr(_breakable(address), always: true)),
      TextSpan(text: '\n${sentence.substring(at + address.length)}'),
    ],
  );
}

/// A zero-width space after each separator, so a line can break between the
/// address's parts instead of through one of them.
String _breakable(String address) => address
    .replaceAll('@', '@\u200B')
    .replaceAll('.', '.\u200B')
    .replaceAll('-', '-\u200B');
