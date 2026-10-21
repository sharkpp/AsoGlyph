import 'dart:convert';

import 'package:asoglyph/audio/speaker.dart';
import 'package:asoglyph/ink/stroke.dart';
import 'package:asoglyph/kanjivg/stroke_order.dart';
import 'package:asoglyph/model/char_set.dart';
import 'package:asoglyph/model/sample.dart';
import 'package:asoglyph/model/word.dart';
import 'package:asoglyph/store/passcode.dart';
import 'package:asoglyph/store/sample_store.dart';
import 'package:asoglyph/store/session.dart';
import 'package:asoglyph/ui/book_cover.dart';
import 'package:asoglyph/ui/char_set_screen.dart';
import 'package:asoglyph/model/user.dart';
import 'package:asoglyph/ui/captioned_button.dart';
import 'package:asoglyph/ui/collection_screen.dart';
import 'package:asoglyph/ui/mode_bar.dart';
import 'package:asoglyph/ui/user_picker.dart';
import 'package:asoglyph/ui/word_image_view.dart';
import 'package:asoglyph/ui/word_screen.dart';
import 'package:asoglyph/ui/writing_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_store.dart';
import '../support/recording_speaker.dart';
import '../support/writing_actions.dart';

Sample _written(String char, {PracticeMode mode = PracticeMode.copy}) =>
    Sample.now(
      char: char,
      mode: mode,
      strokes: [
        Stroke(const [
          InkPoint(x: 300, y: 500, t: 0, pressure: 0),
          InkPoint(x: 700, y: 500, t: 20, pressure: 0),
        ]),
      ],
    );

/// 1 画素の PNG。`Image.memory` が読める必要がある。
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmM'
  'IQAAAABJRU5ErkJggg==',
);

/// 束ごとの字数。小書きを足してひらがなとカタカナで違う（カタカナは「ー」がある）。
final hiragana = CharSet.hiragana.chars.length;
final katakana = CharSet.katakana.chars.length;

void main() {
  late Session session;
  late SampleStore store;
  late Locks locks;
  late StrokeOrderLibrary strokeOrders;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    strokeOrders = await StrokeOrderLibrary.load();
  });

  setUp(() async {
    session = await openMemorySession();
    store = session.samples;
    locks = await openMemoryLocks();
  });

  /// sembast はタイマを使う。テストの疑似非同期環境では完了しないため、
  /// 記録の読み書きは必ず [WidgetTester.runAsync] の中で行う。
  Future<void> collect(WidgetTester tester, String char) =>
      tester.runAsync(() => store.add(_written(char)));

  Future<void> pumpScreen(WidgetTester tester, {Speaker? speaker}) async {
    tester.view
      ..physicalSize = const Size(1200, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: CollectionScreen(
          session: session,
          locks: locks,
          speaker: speaker ?? RecordingSpeaker(),
          strokeOrders: strokeOrders,
        ),
      ),
    );
  }

  /// 練習モードを選ぶ。人ごとに覚えるので、書き換えが終わるまで待つ。
  ///
  /// モードは書き取り画面で切り替える（SPEC 7.1）。字を 1 つ開いて選び、
  /// トップへ戻ってくる。
  Future<void> chooseMode(
    WidgetTester tester,
    String label,
    PracticeMode mode,
  ) async {
    await tester.tap(find.text('ひらがなを かこう'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CharTile, 'か'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => tester.tap(
        find.descendant(of: find.byType(ModeBar), matching: find.text(label)),
      ),
    );
    await waitFor(tester, () => session.current.practiceMode == mode);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byType(BackCaptionButton));
      await tester.pumpAndSettle();
    }
  }

  /// 文字種の充足率。同じ字数の文字種があるので、必ず束ごとに読む。
  String countOf(WidgetTester tester, String label) => tester
      .widget<Text>(
        find.descendant(
          of: find.widgetWithText(CharSetRing, '$labelを かこう'),
          matching: find.textContaining('/'),
        ),
      )
      .data!;

  /// 文字種を開き、字をタップして入った書き取り画面。
  Future<WritingScreen> openWriting(
    WidgetTester tester,
    String label,
    String char,
  ) async {
    await tester.tap(find.text('$labelを かこう'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CharTile, char));
    await tester.pumpAndSettle();
    return tester.widget<WritingScreen>(find.byType(WritingScreen));
  }

  testWidgets('文字種ごとに充足率を出す', (tester) async {
    await pumpScreen(tester);

    // 束の名前が全部見えていること。一覧はここから枝分かれする。
    for (final charSet in CharSet.values) {
      expect(find.text(charSetTitle(charSet)), findsOneWidget);
      expect(countOf(tester, charSet.label), '0 / ${charSet.chars.length}');
    }
  });

  testWidgets('字を集めると充足率が上がる', (tester) async {
    await collect(tester, 'あ');
    await pumpScreen(tester);

    expect(countOf(tester, 'ひらがな'), '1 / $hiragana');
    expect(countOf(tester, 'カタカナ'), '0 / $katakana', reason: '別の束は動かない');
  });

  testWidgets('なぞっただけでは充足率は動かない', (tester) async {
    await tester.runAsync(
      () => store.add(_written('あ', mode: PracticeMode.trace)),
    );
    await pumpScreen(tester);

    // なぞった字はその子の字とは言いにくい。混ぜるかは出力時に選ぶ（SPEC 7.1）。
    expect(countOf(tester, 'ひらがな'), '0 / $hiragana');
  });

  testWidgets('文字種を開くとその束の字が並ぶ', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('カタカナを かこう'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(CharTile, 'ア'), findsOneWidget);
    expect(
      find.widgetWithText(CharTile, 'あ'),
      findsNothing,
      reason: '別の束は混ざらない',
    );
  });

  testWidgets('字をタップするとその字の書き取りに入る', (tester) async {
    await pumpScreen(tester);

    expect((await openWriting(tester, 'ひらがな', 'か')).chars, ['か']);
  });

  testWidgets('既定はお手本を見て書く', (tester) async {
    await pumpScreen(tester);

    expect((await openWriting(tester, 'ひらがな', 'か')).mode, PracticeMode.copy);
  });

  testWidgets('じぶんでを選ぶと、その字は何も見ずに書く', (tester) async {
    await pumpScreen(tester);

    await chooseMode(tester, 'じぶんで', PracticeMode.free);

    expect((await openWriting(tester, 'ひらがな', 'か')).mode, PracticeMode.free);
  });

  testWidgets('なぞり書きも選べる', (tester) async {
    await pumpScreen(tester);

    await chooseMode(tester, 'なぞる', PracticeMode.trace);

    expect((await openWriting(tester, 'ひらがな', 'か')).mode, PracticeMode.trace);
  });

  testWidgets('モードを選ぶと声でも伝える', (tester) async {
    final speaker = RecordingSpeaker();
    await pumpScreen(tester, speaker: speaker);

    await chooseMode(tester, 'じぶんで', PracticeMode.free);

    expect(speaker.spoken, contains('じぶんで かいてみよう。か を かいてね'));
  });

  testWidgets('選んだモードは、その人のぶんとして覚えている', (tester) async {
    await pumpScreen(tester);
    await chooseMode(tester, 'なぞる', PracticeMode.trace);

    // 開くたびに選び直させると、字を書くまでの手数が増える（SPEC 7.1）。
    expect(session.current.practiceMode, PracticeMode.trace);

    // 開き直しても残る。
    final reopened = await tester.runAsync(() => openMemorySession(session.db));
    expect(reopened!.current.practiceMode, PracticeMode.trace);
  });

  testWidgets('人を切り替えると、その人のモードに戻る', (tester) async {
    await pumpScreen(tester);
    await chooseMode(tester, 'なぞる', PracticeMode.trace);

    // なぞりから始めた子と、もう何も見ずに書ける子とでは始める場所が違う。
    await tester.runAsync(
      () => session.addUser(name: 'あに', avatar: Avatar.bird),
    );
    await tester.pumpAndSettle();
    expect(session.current.practiceMode, PracticeMode.copy, reason: '別の人は既定');

    await chooseMode(tester, 'じぶんで', PracticeMode.free);
    await tester.runAsync(() => session.switchTo(session.users.all.first.id));
    await tester.pumpAndSettle();

    expect(session.current.practiceMode, PracticeMode.trace);
    expect((await openWriting(tester, 'ひらがな', 'か')).mode, PracticeMode.trace);
  });

  testWidgets('下敷きを消さない設定は、書き取り画面まで届く', (tester) async {
    await tester.runAsync(
      () => session.users.save(session.current.copyWith(traceErases: false)),
    );
    await pumpScreen(tester);

    expect((await openWriting(tester, 'ひらがな', 'か')).traceErases, isFalse);
  });

  testWidgets('下敷きを細くする設定は、書き取り画面まで届く', (tester) async {
    await tester.runAsync(
      () => session.users.save(session.current.copyWith(traceThin: true)),
    );
    await pumpScreen(tester);

    expect((await openWriting(tester, 'ひらがな', 'か')).traceThin, isTrue);
  });

  testWidgets('集めない文字種は、子供の画面に出さない', (tester) async {
    await tester.runAsync(
      () => session.users.save(
        session.current.copyWith(collecting: {CharSet.hiragana}),
      ),
    );
    await pumpScreen(tester);

    expect(find.text('ひらがなを かこう'), findsOneWidget);
    expect(find.text('カタカナを かこう'), findsNothing);
    expect(find.text('すうじを かこう'), findsNothing);
  });

  testWidgets('1 人しかいないうちは、人の切り替えを出さない', (tester) async {
    await pumpScreen(tester);

    // 使いようのないボタンを子供向け画面に置かない（SPEC 9）。
    expect(find.byType(AvatarMark), findsNothing);
  });

  testWidgets('2 人いれば切り替えられ、字は混ざらない', (tester) async {
    await collect(tester, 'あ');
    await tester.runAsync(
      () => session.addUser(name: 'いもうと', avatar: Avatar.rabbit),
    );
    await pumpScreen(tester);

    // いま書いている人の印が出る。
    expect(find.byType(AvatarMark), findsOneWidget);
    expect(countOf(tester, 'ひらがな'), '0 / $hiragana', reason: 'いもうとの字はまだ無い');

    await tester.tap(find.byType(AvatarMark));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('じぶん'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    expect(countOf(tester, 'ひらがな'), '1 / $hiragana', reason: 'じぶんの字は残っている');
  });

  testWidgets('切り替えにロックが掛かっていれば、選ばせる前に聞く', (tester) async {
    locks = await openMemoryLocks(switching: '1234');
    await tester.runAsync(
      () => session.addUser(name: 'いもうと', avatar: Avatar.rabbit),
    );
    await pumpScreen(tester);

    await tester.tap(find.byType(AvatarMark));
    await tester.pumpAndSettle();

    // 選ばせる前に聞く。選んでから断ると、押した印が使えないものだったのか
    // 間違えたのかが子供に分からない。
    expect(find.text('パスコード'), findsOneWidget);
    expect(find.text('だれが かく？'), findsNothing);

    await tester.enterText(find.byType(TextField), '1234');
    await tester.tap(find.widgetWithText(FilledButton, 'あける'));
    await tester.pumpAndSettle();

    expect(find.text('だれが かく？'), findsOneWidget);
  });

  testWidgets('切り替えのロックを掛けていなければ、そのまま選べる', (tester) async {
    await tester.runAsync(
      () => session.addUser(name: 'いもうと', avatar: Avatar.rabbit),
    );
    await pumpScreen(tester);

    await tester.tap(find.byType(AvatarMark));
    await tester.pumpAndSettle();

    // 既定は無効（SPEC 7.5）。
    expect(find.text('パスコード'), findsNothing);
    expect(find.text('だれが かく？'), findsOneWidget);
  });

  testWidgets('おまかせは、ことばの中から出す', (tester) async {
    // すうじのことばには 1 字の語（「1」〜「9」）がある。抽選でそれが当たると
    // 1 字の練習になり、語で出したかどうかを確かめられない。2 字以上の語だけの
    // 単語帳 1 冊に絞ってから確かめる。
    final book = session.books.all.firstWhere(
      (book) => book.name == 'ひらがなのことば',
    );
    await tester.runAsync(
      () => session.users.save(session.current.copyWith(wordBooks: {book.id})),
    );
    await pumpScreen(tester);

    await tester.tap(find.text('おまかせで かく'));
    await tester.pumpAndSettle();

    // 1 字ずつ出すより、書いた字がことばになるほうが手応えがある（SPEC 7.3）。
    final screen = tester.widget<WritingScreen>(find.byType(WritingScreen));
    // 画面に出るのはかっこを外した並び（SPEC 7.4）。同じ見た目の語が
    // 別の単語帳にあることもあるので、読みまで合うものを探す。
    final shown = [
      for (final book in session.books.all)
        for (final word in book.words)
          if (word.display == screen.chars.join() &&
              word.reading == screen.reading)
            word,
    ];
    expect(screen.reading, isNotNull, reason: '語として読み上げる');
    expect(shown, isNotEmpty, reason: '単語帳にある語がそのまま出る');
    expect(screen.isSingle, isFalse, reason: '語をまるごと受け取る');
  });

  testWidgets('おまかせでは、出された語をやめて次へ行ける', (tester) async {
    // 2 語ちょうどのまとまりになるようにする。長い語が 1 つ選ばれると
    // それだけでひとまとまりになり、やめた先が無くなる。
    await tester.runAsync(() async {
      final book = await session.books.add(
        const WordBook(
          id: '',
          name: 'ふたつ',
          words: [
            Word(text: 'ねこ', reading: 'ねこ'),
            Word(text: 'いぬ', reading: 'いぬ'),
          ],
        ),
      );
      await session.users.save(session.current.copyWith(wordBooks: {book.id}));
    });

    final speaker = RecordingSpeaker();
    await pumpScreen(tester, speaker: speaker);
    await tester.tap(find.text('おまかせで かく'));
    await tester.pumpAndSettle();

    final first = tester.widget<WritingScreen>(find.byType(WritingScreen));
    expect(first.canSkip, isTrue, reason: '書けない語で手が止まらないように');
    // 印だけでは「次に進む」と読めてしまう。読める子には字でも言う。
    expect(find.text('つぎの ことば'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byIcon(Icons.skip_next));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();

    // 別の語の 1 字めから始まる。おまかせは終わらない。
    final next = tester.widget<WritingScreen>(find.byType(WritingScreen));
    expect(next.reading, isNot(first.reading));
    expect(speaker.spoken, contains('つぎの ことばに するね'));
  });

  testWidgets('おまかせは、ひとまとまり終わっても続く', (tester) async {
    // 2 語だけの単語帳にして、ひとまとまり（5 字ぶん）を必ず使い切らせる。
    await tester.runAsync(() async {
      final book = await session.books.add(
        const WordBook(
          id: '',
          name: 'ふたつ',
          words: [
            Word(text: 'ねこ', reading: 'ねこ'),
            Word(text: 'いぬ', reading: 'いぬ'),
          ],
        ),
      );
      await session.users.save(session.current.copyWith(wordBooks: {book.id}));
    });
    await pumpScreen(tester);
    await tester.tap(find.text('おまかせで かく'));
    await tester.pumpAndSettle();

    // 2 語やめると、前のまとまりは尽きている。
    for (var i = 0; i < 2; i++) {
      await tester.runAsync(() async {
        await tester.tap(find.byIcon(Icons.skip_next));
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
    }

    // それでも次の語が出る。何字かで打ち切ると、まだ書きたい子が
    // そのたびに入口を押し直すことになる（SPEC 7.3）。
    expect(find.byType(WritingScreen), findsOneWidget);

    // やめるのは書く人の側。戻ると一覧へ帰る。
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(WritingScreen), findsNothing);
    expect(find.text('おまかせで かく'), findsOneWidget);
  });

  testWidgets('KanjiVG のクレジットをアプリの中で読める', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();

    // SPEC 6.3 の要求。KanjiVG・作者・ライセンスの 3 つが要る。
    final notice = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(notice.data, contains('KanjiVG'));
    expect(notice.data, contains('Ulrich Apel'));
    expect(notice.data, contains('creativecommons.org/licenses/by-sa/3.0/'));
  });

  testWidgets('テスト用に集めた字をぜんぶ消せる', (tester) async {
    await collect(tester, 'あ');
    await pumpScreen(tester);
    expect(countOf(tester, 'ひらがな'), '1 / $hiragana');

    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('集めた字をぜんぶ消す（テスト用）'));
    await tester.pumpAndSettle();

    // 取り消せないので、必ず一度たしかめる。
    expect(find.text('集めた字をぜんぶ消しますか？'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, '消す'));
    });
    await tester.pumpAndSettle();

    expect(store.collectedChars(includeTraced: false), isEmpty);
    expect(countOf(tester, 'ひらがな'), '0 / $hiragana');
  });

  testWidgets('やめるを押したら消さない', (tester) async {
    await collect(tester, 'あ');
    await pumpScreen(tester);

    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('集めた字をぜんぶ消す（テスト用）'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'やめる'));
    await tester.pumpAndSettle();

    expect(store.collectedChars(includeTraced: false), ['あ']);
  });

  testWidgets('子供向け画面にフォントの出口は置かない', (tester) async {
    await collect(tester, 'あ');
    await pumpScreen(tester);

    // 出すのは親の仕事（SPEC 7.6・7.7）。子供の画面は書くところに絞る。
    expect(find.byIcon(Icons.ios_share), findsNothing);
    expect(find.text('TTF'), findsNothing);
  });

  testWidgets('スマホ幅でもヘッダが溢れない', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: CollectionScreen(
          session: session,
          locks: locks,
          speaker: RecordingSpeaker(),
          strokeOrders: strokeOrders,
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  group('単語帳のフォルダ', () {
    /// 割り振る単語帳を名前で絞る。
    Future<void> useOnly(WidgetTester tester, Set<String> names) =>
        tester.runAsync(
          () => session.users.save(
            session.current.copyWith(
              wordBooks: {
                for (final book in session.books.all)
                  if (names.contains(book.name)) book.id,
              },
            ),
          ),
        );

    testWidgets('単語帳ごとにフォルダが並ぶ', (tester) async {
      await useOnly(tester, {'ひらがなのことば', 'カタカナのことば'});
      await pumpScreen(tester);

      // 語を 1 枚に全部並べると、単語帳が増えるほど目の前の語を探せなくなる。
      expect(find.text('ひらがなのことば'), findsOneWidget);
      expect(find.text('カタカナのことば'), findsOneWidget);
      expect(find.text('すうじのことば'), findsNothing, reason: '割り振っていない');
    });

    testWidgets('おまかせ・単語帳・文字種の順に並ぶ', (tester) async {
      await useOnly(tester, {'ひらがなのことば'});
      await pumpScreen(tester);

      final practice = tester.getRect(find.text('おまかせで かく'));
      final folder = tester.getRect(find.text('ひらがなのことば'));
      final chars = tester.getRect(find.text('ひらがなを かこう'));
      expect(practice.top, lessThan(folder.top));
      expect(folder.top, lessThan(chars.top));
    });

    testWidgets('フォルダには星の付いた語の数を出す', (tester) async {
      await useOnly(tester, {'ひらがなのことば'});
      await tester.runAsync(
        () => session.attempts.finish(word: 'ねこ', sampleIds: ['a', 'b']),
      );
      await pumpScreen(tester);

      final total = session.books.all
          .firstWhere((book) => book.name == 'ひらがなのことば')
          .words
          .length;
      expect(find.text('1 / $total'), findsOneWidget);
    });

    testWidgets('フォルダを開くと、その単語帳の語が並び、名前を声で言う', (tester) async {
      final speaker = RecordingSpeaker();
      await useOnly(tester, {'ひらがなのことば', 'カタカナのことば'});
      await pumpScreen(tester, speaker: speaker);

      await tester.tap(find.text('ひらがなのことば'));
      await tester.pumpAndSettle();

      expect(find.byType(WordScreen), findsOneWidget);
      expect(find.text('ねこ'), findsOneWidget);
      expect(find.text('バス'), findsNothing);
      // 字が読めない子にも、どのフォルダを開いたかが分かる（SPEC 2）。
      expect(speaker.spoken.last, 'ひらがなのことば');
    });

    group('表紙', () {
      /// 絵つきの語を [withImages] 語ぶん入れた単語帳を作り、その人に割り振る。
      Future<WordBook> addBook(
        WidgetTester tester, {
        required int withImages,
        bool cover = false,
      }) async {
        final book = await tester.runAsync(() async {
          Future<String> image(String name) => session.books.addImage(
            _png,
            fileName: '$name.png',
          );
          const texts = ['ねこ', 'いぬ', 'とり', 'うし'];
          return session.books.add(
            WordBook(
              id: '',
              name: 'どうぶつ',
              words: [
                for (final (index, text) in texts.indexed)
                  Word(
                    text: text,
                    reading: text,
                    image: index < withImages ? await image(text) : null,
                  ),
              ],
              cover: cover ? await image('zoo') : null,
            ),
          );
        });
        await useOnly(tester, {'どうぶつ'});
        return book!;
      }

      Finder inFolder(Finder matching) =>
          find.descendant(of: find.byType(BookCover), matching: matching);

      testWidgets('選んだ表紙があれば、その絵だけを出す', (tester) async {
        final book = await addBook(tester, withImages: 4, cover: true);
        await pumpScreen(tester);

        final views = tester.widgetList<WordImageView>(
          inFolder(find.byType(WordImageView)),
        );
        expect(views.map((view) => view.image), [book.cover]);
      });

      testWidgets('選んでいなければ、語の絵を前から 3 枚まで重ねる', (tester) async {
        final book = await addBook(tester, withImages: 4);
        await pumpScreen(tester);

        final views = tester.widgetList<WordImageView>(
          inFolder(find.byType(WordImageView)),
        );
        // 前の語の絵ほど上に重なる（あとに描かれる）。
        expect(views.map((view) => view.image), [
          book.words[2].image,
          book.words[1].image,
          book.words[0].image,
        ]);
      });

      testWidgets('絵が 1 枚も無ければ、最初の語を字で出す', (tester) async {
        await addBook(tester, withImages: 0);
        await pumpScreen(tester);

        expect(inFolder(find.byType(WordImageView)), findsNothing);
        expect(inFolder(find.text('ねこ')), findsOneWidget);
      });
    });

    testWidgets('書ける語が無ければ、おまかせもフォルダも出さない', (tester) async {
      await tester.runAsync(
        () => session.users.save(
          session.current.copyWith(
            collecting: {CharSet.digits},
            wordBooks: {'none'},
          ),
        ),
      );
      await pumpScreen(tester);

      expect(find.text('おまかせで かく'), findsNothing);
      expect(find.text('すうじを かこう'), findsOneWidget);
    });
  });

  testWidgets('トップ画面にはモードの切り替えを置かない', (tester) async {
    await pumpScreen(tester);

    // 切り替えは書き取り画面にある（SPEC 7.1）。書いてみてから替えるほうが
    // 自然に進む。
    expect(find.byType(ModeBar), findsNothing);
    expect(find.byType(PopupMenuButton<PracticeMode>), findsNothing);
  });
}
