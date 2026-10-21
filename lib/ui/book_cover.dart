import 'dart:math';

import 'package:flutter/material.dart';

import '../model/word.dart';
import '../store/word_book_store.dart';
import 'word_image_view.dart';

/// 単語帳のフォルダの表紙（SPEC 9.2）。
///
/// 字が読めない子は、色と表紙の絵でフォルダを覚える。
///
/// - 親が表紙を選んでいれば、その絵
/// - 選んでいなければ、中の語の絵を扇のように重ねる（並びの前から [_fanSize] 枚）。
///   1 枚だけでは、その単語帳ではなく 1 つの語の絵に見える
/// - 絵が 1 枚も無ければ、中の最初の語を字で出す
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.book,
    required this.words,
    required this.books,
  });

  final WordBook book;

  /// 表紙に使う語。書ける語だけを渡す（書けない語の絵を出しても開いた先に無い）。
  final List<Word> words;

  final WordBookStore books;

  /// 重ねる枚数。増やすほど 1 枚ずつが隠れて、何の絵か分からなくなる。
  static const _fanSize = 3;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final cover = book.cover;
        if (cover != null) {
          return Center(
            child: WordImageView(image: cover, books: books, size: height),
          );
        }

        final images = [
          for (final word in words) ?word.image,
        ].take(_fanSize).toList();
        if (images.isEmpty) {
          // 長い語は、切らずに縮めて収める。
          return Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                words.first.display,
                maxLines: 1,
                style: TextStyle(
                  fontSize: height * 0.45,
                  color: const Color(0xff6f665c),
                ),
              ),
            ),
          );
        }
        if (images.length == 1) {
          return Center(
            child: WordImageView(
              image: images.single,
              books: books,
              size: height,
            ),
          );
        }
        return _Fan(images: images, books: books, height: height);
      },
    );
  }
}

/// 絵を扇のように重ねる。並びの前の絵ほど上に来る。
class _Fan extends StatelessWidget {
  const _Fan({required this.images, required this.books, required this.height});

  final List<String> images;
  final WordBookStore books;
  final double height;

  /// 中央からのずれ（枚数ごと）。前の絵を真ん中に、次を左右に振る。
  static const _slots = {
    2: [0.5, -0.5],
    3: [0.0, -1.0, 1.0],
  };

  @override
  Widget build(BuildContext context) {
    final card = height * 0.74;
    final slots = _slots[images.length]!;
    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        // 後ろの絵から描く。前の絵が上に重なる。
        for (final (index, image) in images.indexed.toList().reversed)
          Transform.translate(
            // 傾けた外側の角が下へはみ出さないよう、少し持ち上げる。
            offset: Offset(slots[index] * card * 0.42, -card * 0.1),
            child: Transform.rotate(
              angle: slots[index] * 14 * pi / 180,
              alignment: Alignment.bottomCenter,
              child: Container(
                key: ValueKey('fan-$image'),
                width: card,
                height: card,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xffe4dfd4),
                    width: 1.5,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                child: WordImageView(
                  image: image,
                  books: books,
                  size: card - 11,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
