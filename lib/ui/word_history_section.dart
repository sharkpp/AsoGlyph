import 'package:flutter/material.dart';

import '../model/word.dart';
import '../store/session.dart';
import 'admin_screen.dart' show formatDate;

/// 書いたことばの記録（SPEC 4.2）。おうちの人の画面に置く。
///
/// 消せるのは「この語を書き終えた」という記録だけ。**書いた字は消えない**
/// （SPEC 4.1）。
///
/// 消し方は 2 つある。**星だけ下ろす**のと、**記録ごと消す**の。星が
/// 付いたままだと、もう一度書かせたい語を子供が選ばなくなる。かといって
/// 記録ごと消すと、いつ何語書けたのかが親の側からも消える。書けた記録は
/// 残したまま星だけ下ろせるようにしてある。もう一度書けば星は戻る。
///
/// 記録は書くたびに増えていくので、**高さを止めて中を送らせる**。伸びるままに
/// すると、この 1 節だけで画面が埋まり、下にある版やフォントの出口まで
/// たどり着けなくなる。
class WordHistorySection extends StatelessWidget {
  const WordHistorySection({super.key, required this.session});

  final Session session;

  /// ここまでの高さで止める。行の高さ（約 72）の 5 行ぶん。
  /// 何語か書いた子ならすぐ超えるので、送れることが見えたままになる。
  static const _maxHeight = 360.0;

  @override
  Widget build(BuildContext context) {
    final history = session.attempts.byWord;

    if (history.isEmpty) {
      return const Text(
        'まだ、ことばを最後まで書いた記録はありません。',
        style: TextStyle(color: Color(0xff9c948a)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '書いた字は消えません。星を下ろすと記録は残したまま、'
          '子供の一覧では「まだ書いていない語」になります。'
          '記録ごと消すと、その語でひらいた ことばも閉じ直します。'
          '（${history.length} 語）',
          style: const TextStyle(color: Color(0xff9c948a)),
        ),
        const SizedBox(height: 8),
        // 書けた語は増え続ける。ここが伸びるままだと、下にある「フォントの版」
        // まで画面を送りきれなくなる。高さを止めて、中だけを送らせる。
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _maxHeight),
          child: DecoratedBox(
            decoration: BoxDecoration(
              // 送れる場所だと分かるようにする。枠が無いと、途中で切れた行が
              // 「はみ出している」ように見える。
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xffe4dfd4), width: 2),
            ),
            child: ListView(
              // 記録が少ないうちは、枠のほうを縮める。
              shrinkWrap: true,
              // おうちの人の画面そのものが ListView。こちらが画面の
              // 送り手になると、外側が送れなくなる。
              primary: false,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final entry in history)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      // かっこは外して見せる。書かせない字は入っていない。
                      Word(text: entry.word, reading: '').display,
                      style: const TextStyle(fontSize: 18),
                    ),
                    subtitle: Text(
                      '${entry.count} 回 ・ ${formatDate(entry.lastAt)}'
                      '${entry.marked ? '' : ' ・ 星なし'}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // 星だけを下ろす。記録は残る（SPEC 4.2）。
                        // 押し間違いは、同じ印で戻せる。
                        IconButton(
                          icon: Icon(
                            entry.marked ? Icons.star : Icons.star_border,
                            color: entry.marked
                                ? const Color(0xffe0b400)
                                : const Color(0xff9c948a),
                          ),
                          tooltip: entry.marked
                              ? '「書けた」の星だけ下ろす（記録は残る）'
                              : '「書けた」の星を戻す',
                          onPressed: () => session.attempts.mark(
                            entry.word,
                            marked: !entry.marked,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'この ことばの記録を消す',
                          onPressed: () =>
                              session.attempts.removeWord(entry.word),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        // 星だけ下ろすほうを先に置く。取り返しの付く側から並べる。
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: history.any((entry) => entry.marked)
                  ? () => _clearMarks(context)
                  : null,
              icon: const Icon(Icons.star_border),
              label: const Text('星をぜんぶ下ろす'),
            ),
            OutlinedButton.icon(
              onPressed: () => _clear(context),
              icon: const Icon(Icons.delete_sweep_outlined),
              label: const Text('ぜんぶ消す'),
            ),
          ],
        ),
      ],
    );
  }

  /// 星だけをまとめて下ろす（SPEC 4.2）。記録は 1 つも減らない。
  Future<void> _clearMarks(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${session.current.displayName} の星を下ろしますか？'),
        content: const Text(
          '子供の一覧から「書けた」の星だけを下ろします。'
          '書けた記録は残るので、いつ何語書けたかはここで見られます。'
          'もう一度書けば星は戻ります。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('やめる'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('下ろす'),
          ),
        ],
      ),
    );
    if (ok ?? false) await session.attempts.clearMarks();
  }

  Future<void> _clear(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${session.current.displayName} の記録を消しますか？'),
        content: const Text(
          '「このことばを書けた」という記録を消します。'
          '集めた字も版も消えません。'
          '書いたぶんだけ ひらいた ことばは、また閉じます。'
          'もう一度書かせたいだけなら、星を下ろしてください。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('やめる'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('消す'),
          ),
        ],
      ),
    );
    if (ok ?? false) await session.attempts.clear();
  }
}
