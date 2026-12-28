import 'dart:convert';

import 'package:asoglyph/kanjivg/stroke_order.dart';
import 'package:asoglyph/model/char_set.dart';
import 'package:asoglyph/model/sample.dart';
import 'package:asoglyph/model/word.dart';
import 'package:asoglyph/store/session.dart';
import 'package:asoglyph/ui/word_image_view.dart';
import 'package:asoglyph/ui/word_screen.dart';
import 'package:asoglyph/ui/writing_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_store.dart';
import '../support/recording_speaker.dart';
import '../support/writing_actions.dart';

void main() {
  late Session session;
  late RecordingSpeaker speaker;
  late StrokeOrderLibrary strokeOrders;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    strokeOrders = await StrokeOrderLibrary.load();
  });

  setUp(() async {
    session = await openMemorySession();
    speaker = RecordingSpeaker();
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    PracticeMode mode = PracticeMode.copy,
    String? book,
  }) async {
    // モードは人ごとに覚えている（SPEC 4.4）。
    await tester.runAsync(
      () => session.users.save(session.current.copyWith(practiceMode: mode)),
    );
    tester.view
      ..physicalSize = const Size(1200, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: WordScreen(
          session: session,
          speaker: speaker,
          strokeOrders: strokeOrders,
          // 1 冊だけ割り振っていればその単語帳、でなければ ひらがなのことば。
          bookId: book != null
              ? session.books.all.firstWhere((b) => b.name == book).id
              : session.current.wordBooks.length == 1
              ? session.current.wordBooks.single
              : session.books.all.firstWhere((b) => b.name == 'ひらがなのことば').id,
        ),
      ),
    );
  }

  /// 出す単語帳を 1 冊に絞る。
  ///
  /// 手元に置いた辞書（動作確認用）の数や中身で結果が変わらないようにする。
  Future<WordBook> useOnly(WidgetTester tester, String name) async {
    final book = session.books.all.firstWhere((book) => book.name == name);
    await tester.runAsync(
      () => session.users.save(session.current.copyWith(wordBooks: {book.id})),
    );
    return book;
  }

  /// 集める文字種を絞る。
  Future<void> collectOnly(WidgetTester tester, Set<CharSet> sets) =>
      tester.runAsync(
        () => session.users.save(session.current.copyWith(collecting: sets)),
      );

  testWidgets('開いた単語帳の名前を見出しに出し、その語を並べる', (tester) async {
    await pumpScreen(tester);

    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('ひらがなのことば')),
      findsOneWidget,
    );
    expect(find.text('ねこ'), findsOneWidget);
    expect(find.text('バス'), findsNothing, reason: 'ほかの単語帳の語は出さない');
  });

  testWidgets('絵の無い語は、字の下に空きができない', (tester) async {
    // 内蔵の単語帳には絵が付いたので、絵の無い語は自分で作る。
    await tester.runAsync(() async {
      final book = await session.books.add(
        const WordBook(
          id: '',
          name: 'えなし',
          words: [Word(text: 'ねこ', reading: 'ねこ')],
        ),
      );
      await session.users.save(session.current.copyWith(wordBooks: {book.id}));
    });
    await pumpScreen(tester);

    // タップターゲットのために空けた高さ（SPEC 9）は上下に分ける。
    final tile = tester.getRect(
      find.ancestor(of: find.text('ねこ'), matching: find.byType(InkWell)).first,
    );
    final text = tester.getRect(find.text('ねこ'));
    expect(text.center.dy, closeTo(tile.center.dy, 1));
  });

  testWidgets('集める文字種で書けない語は出さない', (tester) async {
    await collectOnly(tester, {CharSet.hiragana, CharSet.katakana});
    await tester.runAsync(() async {
      final mixed = await session.books.add(
        const WordBook(
          id: '',
          name: 'まぜた',
          words: [
            Word(text: 'ねこ', reading: 'ねこ'),
            Word(text: 'ねこ2', reading: 'ねこに'),
          ],
        ),
      );
      await session.users.save(session.current.copyWith(wordBooks: {mixed.id}));
    });
    await pumpScreen(tester);

    // 書けない字が 1 つでも混じると、その語は最後まで書けない（SPEC 7.4）。
    expect(find.text('ねこ'), findsOneWidget);
    expect(find.text('ねこ2'), findsNothing);
  });

  testWidgets('書ける語が 1 つも無ければ、そのことを言う', (tester) async {
    await collectOnly(tester, {CharSet.digits});
    await pumpScreen(tester);

    expect(find.textContaining('書ける語がありません'), findsOneWidget);
  });

  testWidgets('語を書くと、1 字ずつ書かせて履歴に残る', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('ねこ'));
    await tester.pumpAndSettle();

    // いま何字めかが見えている。3 字めまで書いたのに何の語か分からない、
    // という状態を作らない（SPEC 7.4）。
    final screen = tester.widget<WritingScreen>(find.byType(WritingScreen));
    expect(screen.chars, ['ね', 'こ']);
    expect(promptedChar(speaker), 'ね');
    // 語の名前は最初の 1 字でだけ言う。字ごとに繰り返すと、聞きたい 1 字が
    // 毎回うしろに回る。
    expect(speaker.spoken.last, 'ねこ を かこう。ね を かいてね');

    await drawLine(tester);
    await tester.pump();
    await tapDone(tester);

    // 押さずに次の字へ進む。字ごとに「つぎ」を押させると、書くより
    // 押す回数のほうが多くなる。
    expect(find.widgetWithText(FilledButton, 'つぎ'), findsNothing);
    await advance(tester);

    // 画面は積み替えない。字だけが入れ替わる（切り替わりがちらつかない）。
    expect(find.byType(WritingScreen), findsOneWidget);
    expect(promptedChar(speaker), 'こ');

    await drawLine(tester);
    await tester.pump();
    await tapDone(tester);
    await advance(tester);

    // 単語トライアルとして残る（SPEC 4.2）。書いた記録そのものは 1 字ずつ入る。
    expect(session.attempts.countOf('ねこ'), 1);
    expect(session.attempts.all.single.sampleIds, hasLength(2));
    expect(session.samples.collectedChars(includeTraced: false), {'ね', 'こ'});

    // 書き終えたら、ポップアップで知らせる。おわりを選ぶと一覧に戻る。
    await chooseDone(tester, 'おわり');
    expect(find.text('ねこ'), findsOneWidget, reason: '一覧に戻る');
  });

  testWidgets('次の字に入ってから、1 字もどって書き直せる', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('ねこ'));
    await tester.pumpAndSettle();
    await drawLine(tester);
    await tester.pump();
    await tapDone(tester);
    await advance(tester);
    expect(promptedChar(speaker), 'こ');

    // うまく書けなかったことに気づくのは、たいてい次の字に入ってから。
    await tester.tap(find.byIcon(Icons.arrow_circle_left_outlined));
    await tester.pumpAndSettle();
    expect(promptedChar(speaker), 'ね');

    await drawLine(tester);
    await tester.pump();
    await tapDone(tester);
    await advance(tester);
    await drawLine(tester);
    await tester.pump();
    await tapDone(tester);
    await advance(tester);

    // 書いた記録は消さない（SPEC 4.1）。ね は 2 回ぶん残る。
    expect(session.samples.attempts('ね'), hasLength(2));
    // 語の並びには書き直したぶんが入る（SPEC 4.2）。
    final sampleIds = session.attempts.all.single.sampleIds;
    expect(sampleIds, hasLength(2));
    expect(sampleIds.first, session.samples.attempts('ね').last.id);
  });

  testWidgets('1 字めには もどる先が無い', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('ねこ'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_circle_left_outlined), findsNothing);
  });

  testWidgets('途中でやめたら、単語トライアルは残らない', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('ねこ'));
    await tester.pumpAndSettle();
    await drawLine(tester);
    await tester.pump();
    await tapDone(tester);
    await advance(tester);

    // 2 字めを書かずに閉じる。
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(session.attempts.all, isEmpty);
    // 書いた字は残る。記録は追記のみで消さない（SPEC 4.1）。
    expect(session.samples.collectedChars(includeTraced: false), {'ね'});
  });

  testWidgets('何も見ずに書くモードでは、まだ書いていない字を伏せる', (tester) async {
    await pumpScreen(tester, mode: PracticeMode.free);

    await tester.tap(find.text('ねこ'));
    await tester.pumpAndSettle();

    // 字が出ていると、音を頼りに書くという前提が崩れる（SPEC 7.1）。
    expect(find.text('？'), findsNWidgets(2));
    expect(find.text('ね'), findsNothing);
  });

  testWidgets('書き終えた語には印が付く', (tester) async {
    await useOnly(tester, 'ひらがなのことば');
    await tester.runAsync(
      () => session.attempts.finish(word: 'ねこ', sampleIds: ['a', 'b']),
    );
    await pumpScreen(tester);

    expect(
      find.descendant(
        of: find.ancestor(of: find.text('ねこ'), matching: find.byType(InkWell)),
        matching: find.byIcon(Icons.star),
      ),
      findsOneWidget,
    );
  });

  testWidgets('星を下ろした語からは、印が消える', (tester) async {
    await useOnly(tester, 'ひらがなのことば');
    await tester.runAsync(() async {
      await session.attempts.finish(word: 'ねこ', sampleIds: ['a', 'b']);
      await session.attempts.mark('ねこ', marked: false);
    });
    await pumpScreen(tester);

    // 記録は残っているが、子供の一覧ではまだ書いていない語と同じ顔で並ぶ
    // （SPEC 4.2）。星が付いたままだと、もう一度書かせたい語を選ばなくなる。
    expect(session.attempts.countOf('ねこ'), 1);
    expect(
      find.descendant(
        of: find.ancestor(of: find.text('ねこ'), matching: find.byType(InkWell)),
        matching: find.byIcon(Icons.star),
      ),
      findsNothing,
    );
  });

  group('語をひらく', () {
    /// 並びの頭から 3 語。ひらがなのことば の並び順。
    const first = ['ねこ', 'いぬ', 'うさぎ'];

    Finder lockOn(String text) => find.descendant(
      of: find
          .ancestor(of: find.text(text), matching: find.byType(Stack))
          .first,
      matching: find.byIcon(Icons.lock),
    );

    testWidgets('はじめは決めた数だけひらき、あとは鍵つきで並ぶ', (tester) async {
      await useOnly(tester, 'ひらがなのことば');
      await tester.runAsync(() => session.settings.setWordUnlock(2));
      await pumpScreen(tester);

      // 隠さずに見せる。先に何があるかが見えていると、ひらくのが楽しみになる。
      expect(find.text(first[2]), findsOneWidget);
      expect(lockOn(first[2]), findsOneWidget);
      expect(find.byIcon(Icons.lock), findsWidgets);
      for (final text in first.take(2)) {
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text(text),
              matching: find.byType(InkWell),
            ),
            matching: find.byIcon(Icons.lock),
          ),
          findsNothing,
          reason: '$text はひらいている',
        );
      }
    });

    testWidgets('鍵つきの語を押しても書かせず、声でわけを言う', (tester) async {
      await useOnly(tester, 'ひらがなのことば');
      await tester.runAsync(() => session.settings.setWordUnlock(1));
      await pumpScreen(tester);

      await tester.tap(find.text(first[1]));
      await tester.pumpAndSettle();

      expect(find.byType(WritingScreen), findsNothing);
      expect(speaker.spoken.last, contains('まだ ひらいていないよ'));
    });

    testWidgets('1 語書くと、次の語がひらく', (tester) async {
      await useOnly(tester, 'ひらがなのことば');
      await tester.runAsync(() => session.settings.setWordUnlock(1));
      await pumpScreen(tester);
      expect(lockOn(first[1]), findsOneWidget);

      await tester.runAsync(
        () => session.attempts.finish(word: first[0], sampleIds: ['a', 'b']),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.lock), findsWidgets);
      await tester.tap(find.text(first[1]));
      await tester.pumpAndSettle();
      expect(find.byType(WritingScreen), findsOneWidget);
    });

    testWidgets('かきじゅんで書き終えても、次の語はひらかない', (tester) async {
      await useOnly(tester, 'ひらがなのことば');
      await tester.runAsync(() => session.settings.setWordUnlock(1));
      await pumpScreen(tester, mode: PracticeMode.strokeOrder);

      await tester.tap(find.text(first[0]));
      await tester.pumpAndSettle();
      for (final char in first[0].split('')) {
        await traceAll(tester, strokeOrders, char);
      }
      await chooseDone(tester, 'おわり');

      // かきじゅんは記録を作らない。書き終えた語としても残らない（SPEC 7.1）。
      expect(session.attempts.all, isEmpty);
      expect(lockOn(first[1]), findsOneWidget);
    });

    testWidgets('全部にすると、鍵は出ない', (tester) async {
      await useOnly(tester, 'ひらがなのことば');
      await tester.runAsync(() => session.settings.setWordUnlock(null));
      await pumpScreen(tester);

      expect(find.byIcon(Icons.lock), findsNothing);
    });
  });

  testWidgets('絵のある語は、絵つきで並ぶ', (tester) async {
    await tester.runAsync(() async {
      final image = await session.books.addImage(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGA'
          'hKmMIQAAAABJRU5ErkJggg==',
        ),
        fileName: 'cat.png',
      );
      final book = await session.books.add(
        WordBook(
          id: '',
          name: 'えのあることば',
          words: [Word(text: 'ねこ', reading: 'ねこ', image: image)],
        ),
      );
      // ほかの単語帳を出さないようにして、この語だけを並べる。
      await session.users.save(session.current.copyWith(wordBooks: {book.id}));
    });
    await pumpScreen(tester);
    await tester.pumpAndSettle();

    // 字が読めない子は、絵でしか語を選べない（SPEC 7.4）。
    expect(find.byType(WordImageView), findsOneWidget);
  });

  testWidgets('かっこの中は出しておくだけで、書かせない', (tester) async {
    await tester.runAsync(() async {
      final hero = await session.books.add(
        const WordBook(
          id: '',
          name: 'ヒーロー',
          words: [Word(text: '[ウルトラマン]オメガ', reading: 'うるとらまんおめが')],
        ),
      );
      // ほかの単語帳を出さないようにして、この語だけを並べる。
      await session.users.save(session.current.copyWith(wordBooks: {hero.id}));
    });
    await collectOnly(tester, {CharSet.katakana});
    await pumpScreen(tester);

    await tester.tap(find.text('ウルトラマンオメガ'));
    await tester.pumpAndSettle();

    // 長い名前ぜんぶを書かせると 1 セッションで終わらない（SPEC 7.4）。
    final screen = tester.widget<WritingScreen>(find.byType(WritingScreen));
    expect(screen.chars, hasLength(9), reason: '並びからは外さない');
    expect(screen.given, {0, 1, 2, 3, 4, 5});
    expect(promptedChar(speaker), 'カタカナの オ', reason: 'ウルトラマン は書かせない');

    // 出しておく字も画面に出る。何の語を書いているのかが分からなくなる。
    expect(find.text('ウ'), findsOneWidget);
    expect(find.text('マ'), findsOneWidget);
  });

  testWidgets('ほめ言葉を言い終わってから、次の字へ進む', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('ねこ'));
    await tester.pumpAndSettle();

    await drawLine(tester);
    await tester.pump();
    await tapDone(tester);

    // 言い終わる前に画面を替えると、次の画面の読み上げが追い越して
    // 声がぶつ切りになる。
    expect(speaker.spoken.last, 'できたね！');
    expect(speaker.stopped, 0, reason: 'ほめている途中で止めない');

    await advance(tester);
    expect(speaker.spoken.last, contains('こ を かいてね'));
  });

  testWidgets('自分で選んだ語には、やめる道を出さない', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('ねこ'));
    await tester.pumpAndSettle();

    // 戻ればいいので置かない。同じことをする道を 2 つ置くと迷いになる。
    expect(find.byIcon(Icons.skip_next), findsNothing);
    expect(
      tester.widget<WritingScreen>(find.byType(WritingScreen)).canSkip,
      isFalse,
    );
  });

  test('書けない字を含む語は出題候補から外れる', () {
    const word = Word(text: 'ねこ', reading: 'ねこ');

    expect(word.isWritable({'ね', 'こ'}), isTrue);
    expect(word.isWritable({'ね'}), isFalse);
    expect(word.chars, ['ね', 'こ']);
  });
}
