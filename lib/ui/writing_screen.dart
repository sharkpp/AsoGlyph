import 'dart:math';

import 'package:flutter/material.dart';

import '../audio/speaker.dart';
import '../font/glyph.dart';
import '../ink/ink_canvas.dart';
import '../ink/ink_controller.dart';
import '../ink/stroke.dart';
import '../kanjivg/stroke_order.dart';
import '../model/char_set.dart';
import '../model/sample.dart';
import '../practice/kakijun.dart';
import '../practice/scoring.dart';
import '../store/sample_store.dart';
import '../trace/glyph_builder.dart';
import 'captioned_button.dart';
import 'done_dialog.dart';
import 'glyph_preview.dart';
import 'kakijun_view.dart';
import 'mode_bar.dart';
import 'stroke_order_view.dart';
import 'writing_guide.dart';

/// 書き取り画面の閉じ方。
///
/// 終わった・この語はやめた、の 2 つ。何もせず閉じたときは null が返る。
/// 語を出す導線が、次の語へ行くか・やめるかを決める。
enum WritingExit {
  /// 書き終えて、ポップアップで「おわり（つぎへ）」を選んだ。
  finished,

  /// この語はやめて、次の語へ行きたい（SPEC 7.3）。
  skipped,
}

/// 字を書く画面。
///
/// **語をまるごと受け取り、1 字書けたらこの画面のまま次の字へ移る。**
/// 字ごとに画面を積み替えると、切り替わるたびに画面が滑って見え、
/// 読み上げも積み替えのたびに途切れる。1 字だけ練習するときは 1 字の並びを渡す。
///
/// 「できた！」を押した時点で必ず記録する。字の巧拙で採否を決めないのが
/// この製品の中核であり（SPEC 1）、子供に judge させる導線を作らない。
///
/// 書き終えたら、ポップアップで知らせて次を選ばせる（[showDoneDialog]）。
class WritingScreen extends StatefulWidget {
  const WritingScreen({
    super.key,
    required this.chars,
    required this.mode,
    required this.store,
    required this.speaker,
    required this.strokeOrders,
    this.given = const {},
    this.reading,
    this.picture,
    this.canSkip = false,
    this.traceErases = true,
    this.traceThin = false,
    this.onModeChanged,
    this.onCompleted,
  });

  /// 出す並び。書かせない字（[given]）も入る。
  final List<String> chars;

  /// 書かせない字の位置（SPEC 7.4）。
  ///
  /// 「[ウルトラマン]オメガ」の ウルトラマン のように、出しておくだけの字。
  /// 書く順から外すが、並びからは外さない。何の語を書いているのかは、
  /// そこが見えていないと分からない。
  final Set<int> given;

  /// つながった語としての読み。1 字だけの練習では null。
  final String? reading;

  /// 語に添えた絵（SPEC 7.4）。
  ///
  /// 何を書いているのかを、字に頼らず示せる唯一のもの。何も見ずに書く
  /// モードでも出す。絵は字を教えないので、音だけで書くという前提は崩れない。
  final Widget? picture;

  /// この語をやめて、次の語へ行けるか。
  ///
  /// おまかせ（SPEC 7.3）でだけ立てる。出された語が書けない・知らないときに、
  /// そこで手が止まる。自分で選んだ語なら戻ればいいので、置かない。
  /// 同じことをする道を 2 つ置くと、子供向け画面では迷いになる（SPEC 9）。
  ///
  /// 立てると、書き終えたポップアップの先も「つぎへ」になる。
  final bool canSkip;

  /// 開いたときのモード（SPEC 7.1）。この画面の中で切り替えられる。
  final PracticeMode mode;

  /// モードを切り替えた。人ごとに覚えるのは呼び出し側の仕事（SPEC 4.4）。
  final ValueChanged<PracticeMode>? onModeChanged;

  /// 書かせる字を全部、記録に残して書き終えた。書いた順の記録 id を渡す。
  ///
  /// 語を書き終えた印（SPEC 4.2）はここで残す。ポップアップで
  /// 「もういちど」を選んでも、書き終えたことは消えない。
  ///
  /// かきじゅんで進めた字は記録を作らないので、1 字でも混じると呼ばない。
  final Future<void> Function(List<String> sampleIds)? onCompleted;

  /// なぞり書きの下敷きを、ペン先が通ったところから消すか（SPEC 7.1）。
  ///
  /// 人ごとの設定（`User.traceErases`）。切ると、下敷きはその字を書き終える
  /// まで丸ごと残る。線を追うだけで手一杯の子は、消えると引く先を見失う。
  final bool traceErases;

  /// なぞり書きの下敷きを、いちばん細い線で出すか（SPEC 7.1）。
  ///
  /// 人ごとの設定（`User.traceThin`）。立てると、下敷きは字の骨だけになり、
  /// 上に引いた自分の線がそのまま見える。
  final bool traceThin;

  final SampleStore store;
  final Speaker speaker;
  final StrokeOrderLibrary strokeOrders;

  /// 1 字だけを書かせるか。
  bool get isSingle => chars.length - given.length <= 1;

  @override
  State<WritingScreen> createState() => _WritingScreenState();
}

class _WritingScreenState extends State<WritingScreen>
    with SingleTickerProviderStateMixin {
  final _ink = InkController();
  late final AnimationController _playback;
  KakijunController? _kakijun;

  late PracticeMode _mode = widget.mode;

  /// いまの字の、書き上げたフォントの字形。出ているあいだは書けない。
  Glyph? _glyph;

  /// 記録を書いている最中か。
  bool _busy = false;

  /// 書き終えた字を見せて、次へ移るのを待っているあいだか。
  bool _settling = false;

  /// いま書いている字の位置。書かせない字は飛ばす。
  late int _index = _firstWritable;

  /// この回で書き終えた字の位置。語の並びにチェックを付ける。
  final _done = <int>{};

  /// 書けた記録の id。字の位置ごと（SPEC 4.2）。
  final _saved = <int, String>{};

  /// 書けた字のフォントの字形。書き終えたポップアップに並べる。
  final _glyphs = <int, Glyph>{};

  /// 「もういちど」を押した回数。苦手さの手がかりになる（SPEC 7.3）。
  var _retries = 0;

  String get _char => widget.chars[_index];

  StrokeOrder? get _strokeOrder => widget.strokeOrders[_char];

  /// 小書きの字。枠を小さくして、その中に書かせる（SPEC 5.3）。
  bool get _small => isSmallKana(_char);

  /// お手本を出すモードで、書き順のデータもある。
  bool get _showsStrokeOrder =>
      _mode != PracticeMode.free && _strokeOrder != null;

  /// かきじゅんで動かす字か。書き順のデータが無い字は動かしようがない。
  bool get _kakijunActive =>
      _mode == PracticeMode.strokeOrder && _strokeOrder != null;

  /// 書く字の位置。書く順に並ぶ。
  List<int> get _writable => [
    for (var i = 0; i < widget.chars.length; i++)
      if (!widget.given.contains(i)) i,
  ];

  int get _firstWritable {
    final writable = _writable;
    return writable.isEmpty ? 0 : writable.first;
  }

  /// [_index] の前で、いちばん近い書く字。もう無ければ null。
  int? get _previousWritable {
    for (var i = _index - 1; i >= 0; i--) {
      if (!widget.given.contains(i)) return i;
    }
    return null;
  }

  /// [_index] のうしろで、次に書く字。もう無ければ null。
  int? get _nextWritable {
    for (var i = _index + 1; i < widget.chars.length; i++) {
      if (!widget.given.contains(i)) return i;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    // 書き直したら前の結果は無効になる。
    _ink.addListener(_onInkChanged);
    _playback = AnimationController(vsync: this);
    _prompt();
  }

  @override
  void dispose() {
    // 書き上げたあとは、ほめる声と次の案内が続く。ここで止めると、
    // 画面が切り替わるたびに声がぶつ切りになる。
    // 書かずに閉じたときだけ、言いかけを止める。
    if (_done.isEmpty) widget.speaker.stop();
    _playback.dispose();
    _kakijun
      ?..removeListener(_onKakijunChanged)
      ..dispose();
    _ink
      ..removeListener(_onInkChanged)
      ..dispose();
    super.dispose();
  }

  void _onInkChanged() {
    if (_glyph != null) setState(() => _glyph = null);
  }

  /// 何を書けばいいかを伝える。字が読めなくても始められるように、
  /// 声で読みを言い、同時に書き順を頭から見せる（SPEC 2 / 7.1）。
  ///
  /// **語の名前は最初の 1 字でだけ言う。** 字ごとに「ねこ の ね」「ねこ の こ」
  /// と繰り返すと、聞きたい 1 字が毎回うしろに回る。何の語かは 1 度言えば
  /// 足りるし、画面には出たままになっている。
  ///
  /// [lead] は頭に添えて言うこと（モードを切り替えたときの案内）。声を
  /// 2 つに分けて頼むと、あとのほうが先のほうを追い越して切ってしまう。
  void _prompt({String? lead}) {
    final reading = widget.reading;
    final intro = reading != null && _index == _firstWritable
        ? '$reading を かこう。'
        : '';
    final head = lead == null ? '' : '$lead。';
    widget.speaker.speak('$head$intro${readingOf(_char)} を かいてね');

    final order = _strokeOrder;
    _playback.duration = order == null
        ? Duration.zero
        : StrokeOrderView.playbackOf(order);
    if (_showsStrokeOrder) {
      _playback.forward(from: 0);
    } else {
      _playback.value = 0;
    }

    // かきじゅんの印は、いまの字の 1 画目に置き直す。
    if (order == null) return;
    final kakijun = _kakijun;
    if (kakijun == null) {
      _kakijun = KakijunController(order)..addListener(_onKakijunChanged);
    } else {
      kakijun
        ..order = order
        ..reset();
    }
  }

  /// 「できた！」を押した。
  Future<void> _finish() async {
    // 書き順のデータが無い字は、かきじゅんでは動かしようがない。
    // 見て確かめたことにして進める。記録は作らない（SPEC 6.3）。
    if (_mode == PracticeMode.strokeOrder) {
      await _completeChar(praise: widget.speaker.speak('できたね！'));
      return;
    }

    // 指を置いたままでも押せるボタンなので、書きかけの画をここで確定させる。
    // 「できた！」が押せる状態と、記録に残る画がずれてはいけない。
    _ink.end();
    final strokes = _ink.strokes;
    if (strokes.isEmpty) return;

    setState(() => _busy = true);

    final glyph = await buildGlyph(char: _char, strokes: strokes);
    // 測るのは出題の重み付けのため。フォントに載せるかは決めない（SPEC 1）。
    // 例外は鏡文字と明らかな書き損じだけ。
    final sample = Sample.now(
      char: _char,
      mode: _mode,
      strokes: strokes,
      score: scoreStrokes(
        strokes: strokes,
        model: _strokeOrder,
        retries: _retries,
      ),
      rejected: detectRejected(strokes: strokes, model: _strokeOrder),
    );
    await widget.store.add(sample);

    if (!mounted) return;
    setState(() {
      _glyph = glyph;
      _glyphs[_index] = glyph;
      _saved[_index] = sample.id;
      _busy = false;
    });

    // なぞりはフォントに入らない。ほめたうえで、次の段へ誘う（SPEC 7.1）。
    await _completeChar(
      praise: widget.speaker.speak(
        _mode == PracticeMode.trace ? 'なぞれたね！ こんどは じぶんで かいてみよう' : 'できたね！',
      ),
    );
  }

  /// かきじゅんの印が動いた。最後の画を引き終えたら、その字は終わり。
  void _onKakijunChanged() {
    final kakijun = _kakijun!;
    if (!_kakijunActive || !kakijun.isDone || _settling) return;
    if (_done.contains(_index)) return;
    _completeChar(praise: widget.speaker.speak('できたね！'));
  }

  /// いまの字を書き終えた。見せてから、次の字へ移るか、ポップアップを出す。
  ///
  /// **語を書いているときは、押さずに次の字へ進む。** 字ごとに「つぎ」を
  /// 押させると、書くより押す回数のほうが多くなる。
  ///
  /// ほめ言葉を言い終わるのを待つが、待ち続けはしない。読み上げの終わりを
  /// 知らせない端末があり、そこで待つと音も出ないまま固まって見える。
  Future<void> _completeChar({required Future<void> praise}) async {
    setState(() {
      _done.add(_index);
      _settling = true;
    });

    // 最後の字なら、待つ前に書き終えた語を残す。ほめ言葉を待つあいだに
    // 「もどる」で閉じられても、書き終えたことは消えない（SPEC 4.2）。
    final next = _nextWritable;
    if (next == null) await _recordCompleted();

    await Future.wait([
      Future.any([praise, Future<void>.delayed(_praiseCap)]),
      Future<void>.delayed(_glimpse),
    ]);
    if (!mounted) return;

    if (next == null) {
      await _completeAll();
      return;
    }

    // 画面はそのまま。字だけが入れ替わる。
    _ink.clear();
    setState(() {
      _index = next;
      _glyph = null;
      _retries = 0;
      _settling = false;
    });
    _prompt();
  }

  /// 書かせる字を全部書き終えたことを残す。
  Future<void> _recordCompleted() async {
    final ids = [for (final index in _writable) ?_saved[index]];
    // かきじゅんで進めた字が混じると、記録の並びが欠ける。
    // 欠けた並びを「書き終えた語」として残さない（SPEC 4.2）。
    if (ids.length == _writable.length) await widget.onCompleted?.call(ids);
  }

  /// 書かせる字を全部書き終えた。知らせて、次を選ばせる。
  Future<void> _completeAll() async {

    final reading = widget.reading;
    if (reading != null) widget.speaker.speak('$reading、かけたね！');

    final choice = await showDoneDialog(
      context,
      preview: _buildDonePreview(),
      offerTrace: _mode == PracticeMode.strokeOrder,
      continues: widget.canSkip,
    );
    if (!mounted) return;

    switch (choice) {
      case DoneChoice.again:
        _restart();
      case DoneChoice.trace:
        _setMode(PracticeMode.trace, restart: true);
      case DoneChoice.next:
        Navigator.of(context).pop(WritingExit.finished);
    }
  }

  /// はじめの字から書き直す。書いた記録はそのまま残る（SPEC 4.1）。
  ///
  /// 「もういちど」は書き直しとして数える（苦手さの手がかり、SPEC 7.3）。
  /// モードを替えて書き始めるのは書き直しではないので、[retry] を外して
  /// 数を 0 に戻す。数えると、その字が実際より苦手に見える。
  void _restart({String? lead, bool retry = true}) {
    _ink.clear();
    setState(() {
      _index = _firstWritable;
      _glyph = null;
      _done.clear();
      _saved.clear();
      _glyphs.clear();
      _settling = false;
      _retries = retry ? _retries + 1 : 0;
    });
    _prompt(lead: lead);
  }

  /// モードを切り替える（SPEC 7.1）。いまの字を、はじめから書き直す。
  ///
  /// 書く画面で切り替えられるようにしてある。書いてみてから「なぞろう」
  /// 「こんどは見ないで」と替えるほうが、書く前に選ばせるより自然に進む。
  void _setMode(PracticeMode mode, {bool restart = false}) {
    if (mode == _mode && !restart) return;
    widget.onModeChanged?.call(mode);
    setState(() => _mode = mode);
    if (restart) {
      _restart(lead: ModeBar.spokenOf(mode), retry: false);
      return;
    }
    _ink.clear();
    setState(() => _glyph = null);
    _prompt(lead: ModeBar.spokenOf(mode));
  }

  /// この語はやめて、次の語へ（SPEC 7.3）。
  ///
  /// 何が起きたかを声でも言う。黙って別の字に変わると、自分が何かを
  /// 間違えたのかと思う子がいる。
  Future<void> _skip() async {
    await widget.speaker.speak('つぎの ことばに するね');
    if (mounted) Navigator.of(context).pop(WritingExit.skipped);
  }

  /// いま引いている画の下敷きを、どこまで消すか（0..1）。
  ///
  /// 子供が引いた長さを、お手本のその画の長さと比べて決める。ペン先の
  /// いる場所を探して当てるのではなく、進んだ長さで測る。ずれて書いても
  /// 同じだけ進むので、下敷きは必ずペンについてくる。
  double get _erasedByPen {
    final order = _strokeOrder;
    final active = _ink.activeStroke;
    if (order == null || active == null) return 0;

    final index = _ink.strokes.length;
    if (index >= order.strokeCount) return 0;

    // お手本は viewBox 四方。書いた線は em 空間（0..1000）。
    final model = order.strokeLength(index) * 1000 / StrokeOrder.viewBox;
    if (model <= 0) return 1;
    return (_inkLength(active) / model).clamp(0.0, 1.0);
  }

  /// 引いた線の長さ（em 空間）。
  double _inkLength(Stroke stroke) {
    var total = 0.0;
    for (var i = 1; i < stroke.points.length; i++) {
      final a = stroke.points[i - 1];
      final b = stroke.points[i];
      total += sqrt(pow(b.x - a.x, 2) + pow(b.y - a.y, 2));
    }
    return total;
  }

  /// 書けた字を見せておく最短の時間。
  ///
  /// 読み上げが無い端末では、ほめ言葉を待っても一瞬で返る。自分の書いた線が
  /// フォントの字形に変わるところは、この製品でいちばん見せたいものなので
  /// （SPEC 8.1）、声が出ないときでもここは見える。
  static const _glimpse = Duration(milliseconds: 700);

  /// ほめ言葉を待つ上限。
  ///
  /// 読み上げの終わりを知らせない端末がある。そこを待ち続けると、音も出ない
  /// まま固まって見える。待つのはここまでにして、先へ進む。
  static const _praiseCap = Duration(milliseconds: 1600);

  /// 1 字もどる（SPEC 7.1）。
  ///
  /// 語を書いているあいだは、書けた字を見せたら押さずに次へ進む。うまく
  /// 書けなかったことに気づくのは、たいてい次の字に入ってからになる。
  /// そこから前の字へ戻れないと、語を閉じて出し直すしかない。
  ///
  /// 前に書いた記録はそのまま残す（SPEC 4.1 の追記のみ）。この語の並びからは
  /// 外し、書き直したぶんを入れ直す。
  void _back() {
    final previous = _previousWritable;
    if (previous == null) return;

    _ink.clear();
    setState(() {
      for (final index in [_index, previous]) {
        _done.remove(index);
        _saved.remove(index);
        _glyphs.remove(index);
      }
      _index = previous;
      _glyph = null;
      _retries = 0;
    });
    _prompt();
  }

  /// 書いているあいだ、モードを切り替えられるか。
  bool get _canSwitchMode => !_busy && !_settling;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // 横に持ったら、書き取り面を真ん中に、ほかを左右へ逃がす（SPEC 9）。
    final landscape = size.width > size.height;
    // タブレットでは、お手本と絵を大きくする。
    final wide = size.shortestSide >= 600;

    // 見出しの帯では 1 行に並べる。折り返すと帯の高さを越えて本文に重なる。
    final modeBar = ModeBar(
      mode: _mode,
      onChanged: _canSwitchMode ? _setMode : null,
      columns: landscape ? ModeBar.modes.length : 2,
    );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xfffaf7f0),
        toolbarHeight: 76,
        leadingWidth: BackCaptionButton.width,
        leading: const BackCaptionButton(),
        // 見出しの帯は「もどる」・モード・「つぎの ことば」で埋まる。
        // 間を詰めて、小さいスマホを横にしてもモードを縮めずに入れる。
        titleSpacing: 4,
        // 横長では幅が余るので、モードは見出しの帯に並べる。
        // それでも入らない幅では、折り返さずに縮める（はみ出すよりよい）。
        title: landscape
            ? FittedBox(fit: BoxFit.scaleDown, child: modeBar)
            : null,
        centerTitle: true,
        actions: [
          // 出された語が書けない・知らないときに、そこで手が止まる。
          //
          // 印だけでは「次に進む」と読めてしまう。この語をやめるという
          // ことなので、読める子には字でも言う（押せば声でも言う）。
          if (widget.canSkip)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(64, 64),
                  foregroundColor: const Color(0xff6f665c),
                ),
                onPressed: _busy || _settling ? null : _skip,
                icon: const Icon(Icons.skip_next, size: 32),
                label: const Text('つぎの ことば', style: TextStyle(fontSize: 15)),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: landscape
              ? _buildLandscape(wide: wide)
              : _buildPortrait(wide: wide, modeBar: modeBar),
        ),
      ),
    );
  }

  bool get _hasSteps => !widget.isSingle || widget.picture != null;

  /// 縦に持ったとき。上から 語の並び・お手本とモード・書き取り面・ボタン。
  Widget _buildPortrait({required bool wide, required Widget modeBar}) {
    // 幅の狭いスマホでは、モードの 2 列を残してお手本のほうを縮める。
    final room =
        MediaQuery.sizeOf(context).width - 32 - 16 - ModeBar.widthFor(2);
    final model = min(wide ? 180.0 : 140.0, room);
    return Column(
      children: [
        if (_hasSteps) ...[_buildSteps(wide: wide), const SizedBox(height: 12)],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildModel(size: model),
            const SizedBox(width: 16),
            modeBar,
          ],
        ),
        const SizedBox(height: 12),
        Expanded(child: _buildCanvas()),
        const SizedBox(height: 12),
        _buildActions(direction: Axis.horizontal),
      ],
    );
  }

  /// 横に持ったとき。左に 語の並びとお手本、真ん中に書き取り面、右にボタン。
  ///
  /// 書き取り面は高さいっぱいの正方形にする。縦に積むと、横長の画面では
  /// 書き取り面がいちばん小さくなってしまう。
  Widget _buildLandscape({required bool wide}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = min(wide ? 280.0 : 220.0, constraints.maxWidth * 0.3);
        return Row(
          children: [
            SizedBox(
              width: side,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    if (_hasSteps) ...[
                      _buildSteps(wide: wide),
                      const SizedBox(height: 12),
                    ],
                    _buildModel(size: min(side, wide ? 200.0 : 140.0)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(child: _buildCanvas()),
            const SizedBox(width: 16),
            _buildActions(direction: Axis.vertical),
          ],
        );
      },
    );
  }

  /// ひとまとまりのどこを書いているか。
  ///
  /// 語なら、3 字めまで書いたのに何の語か分からない、という状態を作らない
  /// （SPEC 7.4）。書き終えた字にはチェックを付ける。どこまで進んだかが、
  /// 字の読めない子にも見える。
  ///
  /// 何も見ずに書くモードでは、まだ書いていない字を伏せる。字が出ていると
  /// 音を頼りに書くという前提が崩れる（SPEC 7.1）。
  Widget _buildSteps({required bool wide}) {
    final scheme = Theme.of(context).colorScheme;
    final chars = widget.chars;
    final hides = _mode == PracticeMode.free;

    // 絵は大きいほど分かりやすいが、書き取り面を押しつぶしては本末転倒。
    // 広い画面でだけ大きくする。
    final picture = wide ? 132.0 : 76.0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.picture != null) ...[
          SizedBox(
            width: picture,
            height: picture,
            child: FittedBox(child: widget.picture),
          ),
          const SizedBox(width: 12),
        ],
        if (!widget.isSingle)
          Flexible(child: _buildStepBoxes(chars, hides, scheme)),
      ],
    );
  }

  Widget _buildStepBoxes(List<String> chars, bool hides, ColorScheme scheme) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        for (final (index, char) in chars.indexed)
          () {
            final here = index == _index;
            // 出しておく字は、書く字と同じ枠にしない。書くところが
            // どれなのかが、ひと目で分かるようにする。
            final given = widget.given.contains(index);
            // 何も見ずに書くモードでも、出しておく字は伏せない。
            // 書かせない字を隠しても、手がかりが減るだけ。
            final masked = hides && !given && index >= _index;

            return SizedBox(
              key: ValueKey('step-$index'),
              width: 50,
              height: 58,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: Container(
                      width: 44,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: here
                            ? scheme.primaryContainer
                            : given
                            ? const Color(0xfff2efe8)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: here
                              ? scheme.primary
                              : given
                              ? const Color(0xffece7dc)
                              : const Color(0xffe4dfd4),
                          width: 2,
                        ),
                      ),
                      child: Text(
                        masked ? '？' : char,
                        style: TextStyle(
                          fontSize: 28,
                          height: 1,
                          color: given
                              ? const Color(0xff9c948a)
                              : index <= _index
                              ? const Color(0xff6f665c)
                              : const Color(0xffbdb4a6),
                        ),
                      ),
                    ),
                  ),
                  if (_done.contains(index))
                    const Positioned(right: 0, top: 0, child: DoneMark()),
                ],
              ),
            );
          }(),
      ],
    );
  }

  /// お手本の枠。書けたあとは、そのままフォントの字形に入れ替わる。
  ///
  /// 書いているあいだは、押すと読みをもう一度言う。子供向け画面はタップだけで
  /// 完結させるため（SPEC 9）、読み上げボタンを別に置かず枠そのものを押させる。
  Widget _buildModel({required double size}) {
    final glyph = _glyph;
    final canReplay = !_busy && !_settling && glyph == null;

    return SizedBox(
      width: size,
      height: size,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xffe4dfd4), width: 2),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: canReplay ? () => _prompt() : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 書き取り枠と同じ十字を敷く。お手本と自分の字を、
                    // 同じ物差しで見比べられるようにする（SPEC 7.1）。
                    WritingGuide(border: false, small: _small),
                    if (_busy)
                      const Center(child: CircularProgressIndicator())
                    else if (glyph == null)
                      _buildPrompt()
                    else
                      GlyphPreview(contours: glyph.contours),
                  ],
                ),
              ),
              // 何も見ずに書くモードでは、枠そのものが読み上げボタンになっている。
              if (canReplay && _mode != PracticeMode.free)
                const Positioned(
                  right: 8,
                  bottom: 8,
                  child: Icon(
                    Icons.volume_up,
                    size: 28,
                    color: Color(0xffbdb4a6),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// まだ書き上げていないあいだ、枠に出すもの。
  ///
  /// 何も見ずに書くモードでは字を出さない。頼れるのは音だけになる（SPEC 7.1）。
  Widget _buildPrompt() {
    if (_mode == PracticeMode.free) {
      return const Center(
        child: Icon(Icons.volume_up, size: 96, color: Color(0xff9c948a)),
      );
    }
    final order = _strokeOrder;
    if (order == null) return SystemChar(_char);
    return StrokeOrderView(
      order: order,
      progress: _playback,
      showNumbers: true,
    );
  }

  Widget _buildCanvas() {
    // 書き取り面は必ず正方形に保つ。縦横比が変わると字形が歪む。
    return Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: DecoratedBox(
          decoration: const BoxDecoration(color: Colors.white),
          child: Stack(
            fit: StackFit.expand,
            children: [
              WritingGuide(small: _small),
              if (_mode == PracticeMode.strokeOrder)
                _buildKakijun()
              else ...[
                // なぞり書きは、字形を薄く敷いてその上をなぞらせる。
                //
                // 1 画引くごとに、その画の下敷きを消す。残しておくと、
                // 自分の線とずれたときに はみ出した下敷きを塗りつぶそう
                // とする。次に引く画だけが残るようにする。
                //
                // 消さない設定の人には、書き終えるまで丸ごと残す
                // （SPEC 7.1）。線を追うだけで手一杯の子は、消えると
                // 引く先を見失う。
                if (_mode == PracticeMode.trace && _strokeOrder != null)
                  AnimatedBuilder(
                    animation: _ink,
                    builder: (context, _) => StrokeOrderView(
                      order: _strokeOrder!,
                      progress: kAlwaysCompleteAnimation,
                      // 上から子供が書く。下敷きは自分の線より弱くする。
                      faded: true,
                      // 細くすると、自分の線が下敷きに隠れない。
                      thin: widget.traceThin,
                      from: widget.traceErases ? _ink.strokes.length : 0,
                      erased: widget.traceErases ? _erasedByPen : 0,
                    ),
                  ),
                // 「できた！」を押したあとは書けない。押したあとに
                // 足した線は、記録に入らないまま画面にだけ残ってしまう。
                IgnorePointer(
                  ignoring: _busy || _settling || _glyph != null,
                  child: InkCanvas(controller: _ink),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// かきじゅんの面。書き始めの印を、指で書き順どおりに動かす（SPEC 7.1）。
  Widget _buildKakijun() {
    final kakijun = _kakijun;
    // 書き順のデータが無い字は動かしようがない。字だけ見せる。
    if (!_kakijunActive || kakijun == null) {
      return SystemChar(_char, size: 0.7);
    }
    return IgnorePointer(
      ignoring: _settling,
      child: KakijunView(controller: kakijun),
    );
  }

  Widget _buildActions({required Axis direction}) {
    return AnimatedBuilder(
      animation: Listenable.merge([_ink, ?_kakijun]),
      builder: (context, _) {
        // 書けた字を見せているあいだは、自分で次へ進む（ポップアップが出る）。
        // 押すものが出ては消えると、押しに行った指が空振りする。
        final hidden = _settling || _glyph != null;
        final kakijun = _kakijun;

        final buttons = [
          // 語のとちゅうでだけ出す。1 字だけの練習には戻る先が無い。
          //
          // 印は左向きの矢印。**取り消し（↺）と同じ印にはしない。**
          // 隣に並ぶうえ、消すのは 1 画で、こちらは 1 字ぶん戻る。
          // 画面を閉じる矢印（左上）とも見分けが付くよう、丸で囲む。
          if (_previousWritable != null)
            CaptionedButton(
              icon: Icons.arrow_circle_left_outlined,
              label: 'まえの じ',
              onPressed: _busy ? null : _back,
            ),
          if (_kakijunActive && kakijun != null)
            CaptionedButton(
              icon: Icons.replay,
              label: 'はじめから',
              onPressed: kakijun.overall == 0 ? null : kakijun.reset,
            )
          else if (_mode != PracticeMode.strokeOrder) ...[
            CaptionedButton(
              icon: Icons.undo,
              label: 'ひとつ けす',
              onPressed: _ink.isEmpty ? null : _ink.undo,
            ),
            CaptionedButton(
              icon: Icons.delete_outline,
              label: 'ぜんぶ けす',
              onPressed: _ink.isEmpty ? null : _ink.clear,
            ),
          ],
          // かきじゅんは最後の画を引き終えたら自分で終わる。
          // それ以外は、書けたかどうかを書いた本人が決める。
          if (!_kakijunActive)
            CaptionedButton(
              icon: Icons.auto_awesome,
              label: 'できた！',
              filled: true,
              onPressed:
                  (_ink.isEmpty && _mode != PracticeMode.strokeOrder) || _busy
                  ? null
                  : _finish,
            ),
        ];

        return Visibility(
          visible: !hidden,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: Wrap(
            direction: direction,
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: buttons,
          ),
        );
      },
    );
  }

  /// 書き終えたポップアップに出す、書いた字。
  ///
  /// 書けた字はフォントの字形で並べる。自分の線が字になったところを、
  /// 最後にもう一度まとめて見せる（SPEC 8.1）。
  Widget _buildDonePreview() {
    final box = widget.isSingle ? 120.0 : 56.0;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (final (index, char) in widget.chars.indexed)
          SizedBox(
            width: box,
            height: box,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xffe4dfd4), width: 2),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: switch (_glyphs[index]) {
                  final glyph? => GlyphPreview(contours: glyph.contours),
                  null => SystemChar(
                    char,
                    color: widget.given.contains(index)
                        ? const Color(0xff9c948a)
                        : const Color(0xff6f665c),
                  ),
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// 書き終えた字に付けるチェック。
class DoneMark extends StatelessWidget {
  const DoneMark({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        color: const Color(0xff4f9e4f),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: const Icon(Icons.check, size: 14, color: Colors.white),
    );
  }
}

/// 書き順を持たない字は、システムのフォントで見せるほかない。
///
/// [size] は置く枠に対する字の大きさの割合。
class SystemChar extends StatelessWidget {
  const SystemChar(
    this.char, {
    super.key,
    this.size = 0.8,
    this.color = const Color(0xff6f665c),
  });

  final String char;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Center(
        child: Text(
          char,
          style: TextStyle(
            fontSize: constraints.biggest.shortestSide * size,
            height: 1,
            color: color,
          ),
        ),
      ),
    );
  }
}
