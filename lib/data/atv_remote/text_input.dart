import '../../domain/services.dart';

/// Removes characters a TV text field cannot accept: control characters
/// (newline is sent as the Enter key instead) and unpaired UTF-16 surrogates.
/// Emoji and other non-Latin text are kept; whether the TV renders them
/// depends on its keyboard and font.
String sanitizeTvText(String input) {
  final out = StringBuffer();
  for (final rune in input.runes) {
    final isControl = rune < 0x20 || (rune >= 0x7f && rune < 0xa0);
    final isLoneSurrogate = rune >= 0xd800 && rune <= 0xdfff;
    if (isControl || isLoneSurrogate) continue;
    out.writeCharCode(rune);
  }
  final text = out.toString();
  if (text.length <= maxTvTextLength) return text;
  // Do not cut a surrogate pair (e.g. an emoji) in half.
  final cut = text.codeUnitAt(maxTvTextLength - 1) & 0xfc00 == 0xd800
      ? maxTvTextLength - 1
      : maxTvTextLength;
  return text.substring(0, cut);
}
