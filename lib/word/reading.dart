/// 語の読み（SPEC 7.4）。
///
/// 読みは**声で読み上げるためだけ**にある。子供が読めない語を出さないよう、
/// どの語にも必ず付ける。表記ではないので、ひらがな 1 本に揃える。
///
/// 揃えないと、同じ「バス」に「ばす」「バス」「BUS」が混ざる。読み上げの
/// エンジンは字面をそのまま読むので、混ざったぶんだけ読まれ方も揺れる。
library;

import 'package:unorm_dart/unorm_dart.dart';

/// 読みに使える字だけを残し、カタカナはひらがなに直す。
///
/// - カタカナ … ひらがなに直す（バス → ばす）
/// - ひらがな … そのまま
/// - **長音符「ー」… 残す。** ひらがなではないが、これを落とすと
///   「あーく」が「あく」になり、読み上げが別の語になる
/// - 空白 … 残す。「いち に さん」のように区切りたいことがある
/// - それ以外（漢字・英数字・記号）… 落とす。読み上げられないか、
///   読み上げても子供に通じない
///
/// 先に NFC に揃える。濁点が分かれた形（ふ＋゛）のままだと、濁点だけが
/// 落ちて「ぶ」が「ふ」になる。
String toReading(String input) {
  final out = StringBuffer();
  for (final rune in nfc(input).runes) {
    // カタカナ（ァ..ヶ）はひらがな（ぁ..ゖ）へ。並びが 0x60 ずれているだけ。
    if (rune >= 0x30a1 && rune <= 0x30f6) {
      out.writeCharCode(rune - 0x60);
    } else if (rune >= 0x3041 && rune <= 0x3096) {
      out.writeCharCode(rune);
    } else if (rune == 0x30fc || rune == 0x20 || rune == 0x3000) {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}
