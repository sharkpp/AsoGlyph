import 'package:flutter/material.dart';

import '../audio/speaker.dart';
import '../kanjivg/stroke_order.dart';
import '../model/word.dart';
import '../practice/question_picker.dart';
import '../store/session.dart';
import '../store/word_book_store.dart';
import 'practice_session.dart';
import 'word_image_view.dart';

/// 単語で練習する画面（SPEC 7.4）。
///
/// 単語帳は「練習用の文字列の供給源」であって、意味を教えるためのものでは
/// ない。ここで選んだ語を 1 字ずつ書いていく。
class WordScreen extends StatelessWidget {
  const WordScreen({
    super.key,
    required this.session,
    required this.speaker,
    required this.strokeOrders,
  });

  final Session session;
  final Speaker speaker;
  final StrokeOrderLibrary strokeOrders;

  WordBookStore get books => session.books;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xfffaf7f0),
        leading: IconButton(
          iconSize: 32,
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('ことば'),
      ),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge([books, session.attempts, session]),
          builder: (context, _) => _buildBody(context),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    // 出すのはその人に割り振られた単語帳だけ（SPEC 7.4）。
    final chars = collectableChars(session.current);
    final shown = [
      for (final book in books.all)
        if (session.current.uses(book.id))
          (
            book,
            book.words.where((word) => word.isWritable(chars)).toList(),
            {
              for (final word in openIn(
                book,
                chars,
                unlocked: session.settings.wordUnlock,
                written: session.attempts.hasWritten,
              ))
                word.text,
            },
          ),
    ].where((entry) => entry.$2.isNotEmpty).toList();

    if (shown.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'いま書ける語がありません。\n'
            'おうちの人の画面で、使う単語帳か集める文字種を足してください。',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xff9c948a)),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final (book, words, open) in shown) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              book.name,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final word in words)
                _WordTile(
                  word: word,
                  books: books,
                  // 印を伏せた語は、まだ書いていない語と同じ顔で並ぶ
                  // （SPEC 4.2）。記録そのものは残っている。
                  done: session.attempts.isMarked(word.text),
                  locked: !open.contains(word.text),
                  onTap: open.contains(word.text)
                      ? () => practiceWord(
                          context,
                          word: word,
                          session: session,
                          speaker: speaker,
                          strokeOrders: strokeOrders,
                        )
                      // 字が読めない子には、鍵の印だけでは何のことか
                      // 分からない。押したら声で言う（SPEC 2）。
                      : () => speaker.speak(
                          'まだ ひらいていないよ。ほかの ことばを かくと ひらくよ',
                        ),
                ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ],
    );
  }
}

/// 一覧に並ぶ 1 語。押すとその語の書き取りに入る。
class _WordTile extends StatelessWidget {
  const _WordTile({
    required this.word,
    required this.books,
    required this.done,
    required this.locked,
    required this.onTap,
  });

  final Word word;
  final WordBookStore books;

  /// 最後まで書けたことがあるか。
  final bool done;

  /// まだひらいていないか（SPEC 7.4）。並べておくが、書けない。
  ///
  /// 隠さずに見せる。先に何があるかが見えていると、ひらくのが楽しみになる。
  final bool locked;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final tile = Material(
      color: locked
          ? const Color(0xfff2efe8)
          : done
          ? scheme.primaryContainer
          : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: done ? scheme.primary : const Color(0xffe4dfd4),
          width: 2,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          // タップターゲットは 64dp 以上（SPEC 9）。
          constraints: const BoxConstraints(minWidth: 96, minHeight: 68),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            // タップターゲットのために空けた高さは、上下に分ける。上寄せに
            // すると、絵の無い語で字の下だけに空きができる。
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 字が読めない子は、絵でしか語を選べない（SPEC 7.4）。
              // 字の上に大きく置く。並びは崩れない（横に伸びず縦に伸びる）。
              if (word.image != null) ...[
                WordImageView(image: word.image!, books: books, size: 120),
                const SizedBox(height: 4),
              ],
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // かっこの中は、書かない字なので薄く出す（SPEC 7.4）。
                  // どこを書くのかが、選ぶ前に分かるようにする。
                  Text.rich(
                    TextSpan(
                      children: [
                        for (final part in word.segments)
                          TextSpan(
                            text: part.text,
                            style: TextStyle(
                              color: part.given
                                  ? const Color(0xff9c948a)
                                  : done
                                  ? scheme.onPrimaryContainer
                                  : const Color(0xff6f665c),
                            ),
                          ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 28, height: 1.2),
                  ),
                  if (done) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.star, size: 16, color: scheme.primary),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!locked) return tile;

    return Stack(
      children: [
        Opacity(opacity: 0.45, child: tile),
        const Positioned(
          right: 6,
          top: 6,
          child: Icon(Icons.lock, size: 20, color: Color(0xff9c948a)),
        ),
      ],
    );
  }
}
