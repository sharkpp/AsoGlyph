import 'dart:convert';
import 'dart:typed_data';

import 'package:asoglyph/model/word.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:asoglyph/store/session.dart';
import 'package:asoglyph/store/word_book_store.dart';
import 'package:asoglyph/ui/word_book_editor.dart';
import 'package:asoglyph/ui/word_image_view.dart';
import 'package:asoglyph/word/word_book_export.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_store.dart';

/// 1 画素の PNG。中身は問わないが、`Image.memory` が読める必要がある。
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmM'
  'IQAAAABJRU5ErkJggg==',
);

void main() {
  late Session session;
  late WordBookStore books;

  setUpAll(TestWidgetsFlutterBinding.ensureInitialized);

  setUp(() async {
    session = await openMemorySession();
    books = session.books;
  });

  Future<WordBook> makeBook({String? image}) => books.add(
    WordBook(
      id: '',
      name: 'どうぶつ',
      words: [Word(text: 'ねこ', reading: 'ねこ', image: image)],
    ),
  );

  Future<void> pumpEditor(WidgetTester tester, WordBook book) async {
    tester.view
      ..physicalSize = const Size(1200, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: WordBookEditor(book: book, books: books)),
    );
  }

  testWidgets('作った人と概要を出して、その場で直せる', (tester) async {
    final book = await tester.runAsync(makeBook) as WordBook;
    await pumpEditor(tester, book);

    // 何も書かれていなければ、何を書くところなのかを言う。
    expect(find.text('概要'), findsOneWidget);
    expect(find.text('作成者'), findsOneWidget);

    await tester.tap(find.text('名前・作成者・概要を直す'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '作成者'), 'おかあさん');
    await tester.enterText(
      find.widgetWithText(TextField, '概要'),
      '3 歳の下の子向け',
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('決める'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    // 「保存」は置かない。直したその場で残る（SPEC 7.4）。
    final saved = books[book.id]!;
    expect(saved.author, 'おかあさん');
    expect(saved.description, '3 歳の下の子向け');
    // 直したものが、そのまま単語帳の画面に出る。
    expect(find.text('おかあさん'), findsOneWidget);
    expect(find.text('3 歳の下の子向け'), findsOneWidget);
  });

  testWidgets('内蔵の単語帳では、作った人を見るだけになる', (tester) async {
    final book = await tester.runAsync(
      () => books.add(
        const WordBook(
          id: '',
          name: 'ひらがな',
          words: [Word(text: 'ねこ', reading: 'ねこ')],
          author: 'sharkpp',
          description: 'ひらがなだけで書ける語',
        ),
        source: 'assets/words/hiragana.yaml',
      ),
    ) as WordBook;
    await pumpEditor(tester, book);

    // 渡された側もここを見る。直せない単語帳でも同じ場所に出す。
    expect(find.text('sharkpp'), findsOneWidget);
    expect(find.text('ひらがなだけで書ける語'), findsOneWidget);
    expect(find.text('名前・作成者・概要を直す'), findsNothing);
  });

  testWidgets('ことばを直すと、その場で保存する', (tester) async {
    final book = await tester.runAsync(makeBook) as WordBook;
    await pumpEditor(tester, book);

    // 見出しと読みの両方に「ねこ」が出る。行そのものを押す。
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'ことば'), 'いぬ');
    await tester.runAsync(() async {
      await tester.tap(find.text('決める'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    // 「保存」ボタンは置かない。押し忘れで語が消える導線を作らない。
    expect(books.all.last.words.single.text, 'いぬ');
    expect(books.all.last.words.single.reading, 'ねこ', reason: '読みは残る');
  });

  testWidgets('絵のある語は、絵つきで並ぶ', (tester) async {
    final image = await tester.runAsync(
      () => books.addImage(_png, fileName: 'cat.png'),
    );
    final book = await tester.runAsync(() => makeBook(image: image)) as WordBook;
    await pumpEditor(tester, book);
    await tester.pumpAndSettle();

    expect(find.byType(WordImageView), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('絵を外すと、語から名前が消える', (tester) async {
    final image = await tester.runAsync(
      () => books.addImage(_png, fileName: 'cat.png'),
    );
    final book = await tester.runAsync(() => makeBook(image: image)) as WordBook;
    await pumpEditor(tester, book);

    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('絵を外す'));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('決める'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    expect(books.all.last.words.single.image, isNull);
    // 指されなくなった絵は片づく。
    expect(await tester.runAsync(() => books.readImage(image!)), isNull);
  });

  testWidgets('表紙を外すと、単語帳から外れて絵も片づく', (tester) async {
    final book = await tester.runAsync(() async {
      final cover = await books.addImage(_png, fileName: 'zoo.png');
      return books.add((await makeBook()).withCover(cover));
    }) as WordBook;
    await pumpEditor(tester, book);
    await tester.pumpAndSettle();

    expect(find.text('表紙'), findsOneWidget);
    expect(find.byType(WordImageView), findsOneWidget, reason: '表紙の絵');

    await tester.runAsync(() async {
      await tester.tap(find.text('絵を外す'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    expect(books[book.id]!.cover, isNull);
    expect(await tester.runAsync(() => books.readImage(book.cover!)), isNull);
  });

  testWidgets('内蔵の単語帳では表紙を選ばせない', (tester) async {
    final book = books.all.firstWhere((book) => book.isBundled);
    await pumpEditor(tester, book);

    expect(find.text('表紙'), findsNothing);
  });

  testWidgets('書き出す形を選ばせる', (tester) async {
    final book = await tester.runAsync(makeBook) as WordBook;
    await pumpEditor(tester, book);

    await tester.tap(find.byIcon(Icons.ios_share));
    await tester.pumpAndSettle();

    // 使い道で変わる。人に渡すなら絵ごと、自分で直すなら YAML。
    expect(find.text('単語帳ファイル（.asodict）'), findsOneWidget);
    expect(find.text('YAML'), findsOneWidget);
  });

  testWidgets('絵は落として入れることもできる', (tester) async {
    final book = await tester.runAsync(makeBook) as WordBook;
    await pumpEditor(tester, book);

    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();

    // 選ぶ画面を開いて探し直すより、そのまま落とせるほうが早い。
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.byType(DropTarget)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('ここに絵を落としても入ります'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('かっこの中は薄く出す', (tester) async {
    final book = await tester.runAsync(
      () => books.add(
        const WordBook(
          id: '',
          name: 'ヒーロー',
          words: [Word(text: '[ウルトラマン]オメガ', reading: 'うるとらまんおめが')],
        ),
      ),
    ) as WordBook;
    await pumpEditor(tester, book);

    // どこを書かせるのかが、親にもひと目で分かるようにする。
    // 行の見出しは 1 つめの Text（2 つめは読み）。
    final title = tester.widget<Text>(
      find
          .descendant(
            of: find.byType(ListTile).first,
            matching: find.byType(Text),
          )
          .first,
    );
    final spans = (title.textSpan! as TextSpan).children!.cast<TextSpan>();
    expect(spans.map((span) => span.text), ['ウルトラマン', 'オメガ']);
    expect(spans.first.style!.color, const Color(0xff9c948a));
    expect(spans.last.style!.color, isNull, reason: '書かせるところは地の色');
  });

  testWidgets('ぜんぶ かっこの中の語は決められない', (tester) async {
    final book = await tester.runAsync(makeBook) as WordBook;
    await pumpEditor(tester, book);

    await tester.tap(find.text('ことばを足す'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'ことば'), '[ぜんぶ]');
    await tester.pump();

    expect(find.textContaining('書かせる字がありません'), findsOneWidget);
    await tester.tap(find.text('決める'));
    await tester.pumpAndSettle();

    // 書かせる字が 1 つも無い語は、練習に出しようがない。
    expect(
      find.widgetWithText(AlertDialog, 'ことばを足す'),
      findsOneWidget,
      reason: '閉じない',
    );
    expect(books.all.last.words, hasLength(1));
  });

  testWidgets('読みはカタカナで打ってもひらがなになる', (tester) async {
    final book = await tester.runAsync(makeBook) as WordBook;
    await pumpEditor(tester, book);

    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'よみ'), 'ウルトラマンアーク');
    await tester.pump();

    // 長音符は残す。落とすと「あーく」が「あく」になる。
    expect(
      tester.widget<TextField>(find.widgetWithText(TextField, 'よみ')).controller!.text,
      'うるとらまんあーく',
    );
  });

  testWidgets('読みに使えない字は入らない', (tester) async {
    final book = await tester.runAsync(makeBook) as WordBook;
    await pumpEditor(tester, book);

    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'よみ'), 'はな血 100');
    await tester.runAsync(() async {
      await tester.tap(find.text('決める'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    // 読み上げられない字を残しても、読まれ方が揺れるだけ。
    expect(books.all.last.words.single.reading, 'はな');
  });

  testWidgets('読みを書かなければ、ことばをひらがなにして読む', (tester) async {
    final book = await tester.runAsync(makeBook) as WordBook;
    await pumpEditor(tester, book);

    await tester.tap(find.text('ことばを足す'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'ことば'),
      '[ウルトラマン]オメガ',
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('決める'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    // かっこは外し、カタカナはひらがなに直したものを読みにする。
    expect(books.all.last.words.last.reading, 'うるとらまんおめが');
  });

  test('書き出した単語帳ファイルを、絵ごと戻せる', () async {
    final image = await books.addImage(_png, fileName: 'cat.png');
    final book = await makeBook(image: image);

    final bytes = await encodeWordBookBundle(book, books.readImage);
    final bundle = parseWordBookBundle(
      Uint8List.fromList(bytes),
      name: 'どうぶつ',
    );

    expect(bundle.book.name, 'どうぶつ');
    expect(bundle.images[image], _png, reason: '絵の中身がそのまま入っている');
    expect(bundle.book.words.single.image, image);
  });
}
