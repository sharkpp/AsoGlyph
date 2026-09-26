import 'package:flutter/material.dart';

import '../audio/speaker.dart';
import '../kanjivg/stroke_order.dart';
import '../model/char_set.dart';
import '../model/word.dart';
import '../practice/question_picker.dart';
import '../store/passcode.dart';
import '../store/recipe_store.dart';
import '../store/sample_store.dart';
import '../store/session.dart';
import '../store/word_book_store.dart';
import 'about.dart';
import 'admin_screen.dart';
import 'char_set_screen.dart';
import 'passcode_gate.dart';
import 'practice_session.dart';
import 'user_picker.dart';
import 'word_image_view.dart';
import 'word_screen.dart';

/// アプリの入口（SPEC 9.2）。
///
/// 上から おまかせ・単語帳ごとのフォルダ・「〇〇を かこう」（文字種）。
/// どれも「書く」入口で、書き方（モード）は書く画面で選ぶ（SPEC 7.1）。
class CollectionScreen extends StatefulWidget {
  const CollectionScreen({
    super.key,
    required this.session,
    required this.locks,
    required this.speaker,
    required this.strokeOrders,
  });

  final Session session;
  final Locks locks;
  final Speaker speaker;
  final StrokeOrderLibrary strokeOrders;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  Session get session => widget.session;

  SampleStore get store => session.samples;
  RecipeStore get recipes => session.recipes;
  Locks get locks => widget.locks;
  WordBookStore get books => session.books;
  Speaker get speaker => widget.speaker;
  StrokeOrderLibrary get strokeOrders => widget.strokeOrders;

  @override
  Widget build(BuildContext context) {
    // 画面ぜんぶを包む。人が増えたときに出る切り替えボタンは AppBar にあり、
    // 本文だけを包むと、人を足しても現れないままになる。
    return AnimatedBuilder(
      animation: Listenable.merge([store, session, books, session.attempts]),
      builder: (context, _) => _buildScreen(context),
    );
  }

  Widget _buildScreen(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xfffaf7f0),
        title: const Text('あそんでフォント'),
        actions: [
          CurrentUserButton(session: session, lock: locks.switching),
          IconButton(
            iconSize: 28,
            icon: const Icon(Icons.tune),
            tooltip: 'おうちの人へ',
            onPressed: () => _openAdmin(context),
          ),
          IconButton(
            iconSize: 28,
            icon: const Icon(Icons.info_outline),
            tooltip: 'このアプリについて',
            onPressed: () =>
                showAboutAsoGlyph(context, onClear: () => _clearAll(context)),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 語が 1 つも無ければ、おまかせも出しようがない（SPEC 7.3）。
            if (_folders.isNotEmpty) ...[
              _PracticeCard(onTap: () => _practice(context)),
              const SizedBox(height: 8),
              const _SectionLabel(icon: Icons.folder_open, text: 'ことば'),
              _Tiles(
                minWidth: 168,
                children: [
                  for (final (index, folder) in _folders.indexed)
                    _BookFolder(
                      folder: folder,
                      books: books,
                      color: _folderColors[index % _folderColors.length],
                      onTap: () => _openBook(context, folder.book),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            const _SectionLabel(icon: Icons.edit, text: 'もじ'),
            _Tiles(
              minWidth: 200,
              children: [
                for (final charSet in session.current.visibleCharSets)
                  _CharSetCard(
                    charSet: charSet,
                    store: store,
                    onTap: () => _openCharSet(context, charSet),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openAdmin(BuildContext context) async {
    // パスコードが掛かっていなければ、そのまま通る（既定は無効）。
    if (!await unlock(context, locks.admin)) return;
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => AdminScreen(session: session, locks: locks),
      ),
    );
  }

  /// おまかせで書く。まだ集めていない字と苦手な字が出やすい（SPEC 7.3）。
  Future<void> _practice(BuildContext context) => practiceSession(
    context,
    session: session,
    speaker: speaker,
    strokeOrders: strokeOrders,
  );

  /// フォルダに並べる単語帳。その人に割り振られていて、書ける語があるもの。
  ///
  /// 集める文字種に無い字を含む語は数えない（SPEC 7.4）。
  List<_Folder> get _folders {
    final chars = collectableChars(session.current);
    return [
      for (final book in books.all)
        if (session.current.uses(book.id))
          if (book.words.where((word) => word.isWritable(chars)).toList()
              case final words when words.isNotEmpty)
            _Folder(
              book: book,
              total: words.length,
              // 印を伏せた語は数えない（SPEC 4.2）。子供の一覧で星が
              // 消えているのに数だけ残ると、どちらが本当なのか分からない。
              done: words
                  .where((word) => session.attempts.isMarked(word.text))
                  .length,
              cover: words.where((word) => word.image != null).firstOrNull,
            ),
    ];
  }

  /// 単語帳のフォルダを開く。名前を声でも言う（字が読めない子のため、SPEC 2）。
  void _openBook(BuildContext context, WordBook book) {
    speaker.speak(book.name);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => WordScreen(
          session: session,
          speaker: speaker,
          strokeOrders: strokeOrders,
          bookId: book.id,
        ),
      ),
    );
  }

  void _openCharSet(BuildContext context, CharSet charSet) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => CharSetScreen(
          charSet: charSet,
          session: session,
          speaker: speaker,
          strokeOrders: strokeOrders,
        ),
      ),
    );
  }

  Future<void> _clearAll(BuildContext context) async {
    if (!await confirmClearAll(context)) return;
    await store.clear();
    // 字が無いのに「書けた」印だけ残ると、一覧が食い違う。
    await session.attempts.clear();
    if (context.mounted) Navigator.of(context).pop();
  }
}

/// おまかせで書く入口（SPEC 7.3）。
///
/// いちばん上に大きく置く。何を書くか決められない子が、迷わず始められる
/// ところがこの画面には要る。
class _PracticeCard extends StatelessWidget {
  const _PracticeCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: scheme.primaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.primary, width: 2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(Icons.shuffle_rounded, size: 40, color: scheme.primary),
                const SizedBox(width: 16),
                // 説明は置かない。読める子だけに向けた文になるし、
                // 何が出るかは押せば分かる（SPEC 2）。
                Expanded(
                  child: Text(
                    'おまかせで かく',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right, size: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// フォルダ 1 つぶんの中身。
class _Folder {
  const _Folder({
    required this.book,
    required this.total,
    required this.done,
    required this.cover,
  });

  final WordBook book;

  /// 書ける語の数。
  final int total;

  /// そのうち「書けた」の星が出ている語の数。
  final int done;

  /// 表紙にする語。絵のある語のうち、並びのいちばん前。
  final Word? cover;
}

/// フォルダの色。隣り合うフォルダが見分けられればよい。
///
/// 字が読めない子は、色と表紙の絵でフォルダを覚える。
const _folderColors = [
  Color(0xfff6c667),
  Color(0xff8fc7e8),
  Color(0xfff2a07b),
  Color(0xffa8d58b),
  Color(0xffc9a8e8),
  Color(0xfff5a3b8),
];

/// 節の見出し。印を添える（字が読めない子にも、何の並びかが分かるように）。
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 22, color: const Color(0xff9c948a)),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xff6f665c),
            ),
          ),
        ],
      ),
    );
  }
}

/// 幅に合わせて列の数を決めて並べる。横に持つと列が増える（SPEC 9）。
class _Tiles extends StatelessWidget {
  const _Tiles({required this.minWidth, required this.children});

  /// 1 つの幅の下限。これを割らない数だけ並べる。
  final double minWidth;
  final List<Widget> children;

  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = ((width + _gap) / (minWidth + _gap)).floor().clamp(
          1,
          children.length,
        );
        final tile = (width - _gap * (columns - 1)) / columns;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final child in children) SizedBox(width: tile, child: child),
          ],
        );
      },
    );
  }
}

/// 単語帳 1 冊ぶんのフォルダ（SPEC 7.4）。
///
/// 語を 1 枚に全部並べると、単語帳が増えるほど目の前の語を探せなくなる。
/// 単語帳ごとに束ねて、表紙の絵・色・名前で見分けさせる。
class _BookFolder extends StatelessWidget {
  const _BookFolder({
    required this.folder,
    required this.books,
    required this.color,
    required this.onTap,
  });

  final _Folder folder;
  final WordBookStore books;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cover = folder.cover;

    return Semantics(
      button: true,
      label: folder.book.name,
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // フォルダのつまみ。これがあると、開けば中に何かがある物に見える。
            Container(
              width: 64,
              height: 14,
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(10),
                ),
              ),
            ),
            Material(
              color: color,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.only(
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
              ),
              child: InkWell(
                onTap: onTap,
                borderRadius: const BorderRadius.only(
                  topRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AspectRatio(
                        aspectRatio: 1.5,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: LayoutBuilder(
                              builder: (context, constraints) => Center(
                                child: cover == null
                                    // 絵が無ければ、中の最初の語を出す。
                                    // 長い語は、切らずに縮めて収める。
                                    ? FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          folder.book.words.first.display,
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize:
                                                constraints.maxHeight * 0.45,
                                            color: const Color(0xff6f665c),
                                          ),
                                        ),
                                      )
                                    : WordImageView(
                                        image: cover.image!,
                                        books: books,
                                        size: constraints.maxHeight,
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      // 名前は 2 行ぶんの高さを取っておく。1 行の名前と
                      // 2 行の名前でフォルダの高さが揃わないと、並びが崩れる。
                      SizedBox(
                        height: 40,
                        child: Text(
                          folder.book.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff4a433b),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.star,
                            size: 18,
                            color: folder.done == 0
                                ? const Color(0x806f665c)
                                : scheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${folder.done} / ${folder.total}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: Color(0xff6f665c),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 文字種の入口。「ひらがなを かこう」と小さく並べる。
///
/// 輪で充足率を、中の字でどの束かを見せる。単語帳のフォルダより小さくする。
/// 字を 1 つずつ選んで書くのは、語を書くより手が掛かる入口だから。
class _CharSetCard extends StatelessWidget {
  const _CharSetCard({
    required this.charSet,
    required this.store,
    required this.onTap,
  });

  final CharSet charSet;
  final SampleStore store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xffe4dfd4), width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          // タップターゲットは 64dp 以上（SPEC 9）。
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: CharSetRing(
                  charSet: charSet,
                  store: store,
                  title: charSetTitle(charSet),
                  compact: true,
                ),
              ),
              const Icon(Icons.chevron_right, size: 28),
            ],
          ),
        ),
      ),
    );
  }
}

/// トップ画面に出す文字種の名前。「ひらがなを かこう」。
String charSetTitle(CharSet charSet) => '${charSet.label}を かこう';
