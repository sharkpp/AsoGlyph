/// 練習に出す語（SPEC 7.4）。
///
/// 単語帳は「練習用の文字列の供給源」であり、意味の学習が目的ではない。
class Word {
  const Word({
    required this.text,
    required this.reading,
    this.tags = const [],
    this.image,
  });

  /// 書かせる文字列。
  final String text;

  /// 読み。子供が読めない語を出さないために必須とする（SPEC 7.4）。
  final String reading;

  final List<String> tags;

  /// 絵（SPEC 7.4）。任意。
  ///
  /// 端末に入っている単語帳では画像の id、単語帳ファイルの中ではファイル名。
  /// どちらも `<名前>.png` の形で、拡張子がそのまま形式になる。
  ///
  /// 字が読めない子は、絵でしか語を選べない。読みを声で聞かせるだけでは、
  /// 一覧から選ぶという操作が成り立たない。
  final String? image;

  Word copyWith({String? text, String? reading, String? image}) => Word(
    text: text ?? this.text,
    reading: reading ?? this.reading,
    tags: tags,
    image: image ?? this.image,
  );

  /// 絵を外した語。[copyWith] では null を渡せない。
  Word withoutImage() => Word(text: text, reading: reading, tags: tags);

  /// かっこで囲んだところは書かせない（SPEC 7.4）。
  ///
  /// 「[ウルトラマン]オメガ」は、ウルトラマン を出しておいて オメガ だけ
  /// 書かせる。長い名前ぜんぶを書かせると、1 セッションで終わらないし、
  /// 4 歳には長すぎて何を書いているのか分からなくなる。
  ///
  /// かっこが閉じていなければ、そこから先ぜんぶを書かせない扱いにする。
  /// 取り込んだ単語帳で 1 か所書き損じただけで、読み込みそのものを
  /// 断るほどのことではない。
  List<WordSegment> get segments {
    final out = <WordSegment>[];
    final buffer = StringBuffer();
    var given = false;

    void flush() {
      if (buffer.isEmpty) return;
      out.add(WordSegment(buffer.toString(), given: given));
      buffer.clear();
    }

    for (final char in text.characters) {
      if (char == '[' && !given) {
        flush();
        given = true;
      } else if (char == ']' && given) {
        flush();
        given = false;
      } else {
        buffer.write(char);
      }
    }
    flush();
    return out;
  }

  /// 人に見せる形。かっこは外す。
  String get display => [for (final part in segments) part.text].join();

  /// 出す並び。書かせない字も入る。
  List<String> get displayChars => display.characters;

  /// [displayChars] のうち、書かせない字の位置。
  Set<int> get givenIndices {
    final out = <int>{};
    var at = 0;
    for (final part in segments) {
      final length = part.text.characters.length;
      if (part.given) {
        for (var i = 0; i < length; i++) {
          out.add(at + i);
        }
      }
      at += length;
    }
    return out;
  }

  /// 書かせる字だけ。書く順はこの並び。
  ///
  /// 充足率も出題の重みも、この字だけで決まる。出しておく字は書かないので、
  /// 集まった字にも数えない。
  List<String> get chars => [
    for (final part in segments)
      if (!part.given) ...part.text.characters,
  ];

  /// この語を書くのに要る字が、どれも [collectable] に含まれるか。
  ///
  /// 集める文字種に無い字を含む語は出題候補から外す（SPEC 7.4）。
  /// 書けない字が 1 つでも混じると、その語は最後まで書けない。
  ///
  /// かっこの中は見ない。「[ウルトラマン]オメガ」はカタカナを集めていれば
  /// 書けるし、「[東京]スカイツリー」は漢字を集めていなくても書ける。
  bool isWritable(Set<String> collectable) =>
      chars.isNotEmpty && chars.every(collectable.contains);
}

/// 語の一部分。書かせるところと、出しておくところに分かれる。
class WordSegment {
  const WordSegment(this.text, {required this.given});

  final String text;

  /// 出しておくだけで、書かせないところ。
  final bool given;
}

/// 語のまとまり（SPEC 7.4）。
///
/// 「どうぶつ」「たべもの」のように、親がいくつでも作れる。誰にどれを出すかは
/// [User.wordBooks] が持つ。
class WordBook {
  const WordBook({
    required this.id,
    required this.name,
    required this.words,
    this.author,
    this.description,
    this.cover,
    this.source,
  });

  final String id;
  final String name;
  final List<Word> words;

  /// 作った人（＝著作権者）。任意。
  ///
  /// 単語帳は人に渡せる（SPEC 7.4.1）。渡った先で誰が作ったものか分からなく
  /// なると、直して配り直したときに出どころが消える。書かれていなければ
  /// 出さない（空文字は持たない）。
  final String? author;

  /// この単語帳がどういうものか。任意。
  ///
  /// 「4 歳向け・ひらがなだけ」のような、名前だけでは伝わらないこと。
  /// 単語帳はいくつでも作れるので、一覧で見分けるのに要る。
  final String? description;

  /// 表紙の絵（SPEC 9.2）。任意。持ち方は [Word.image] と同じ。
  ///
  /// 字が読めない子は、色と表紙の絵でフォルダを覚える。中の語の絵では
  /// その単語帳を言い表せないことがあるので、親が選べるようにする。
  /// 選ばなければ、中の語の絵を重ねて出す。
  final String? cover;

  /// どこから来たか。内蔵の単語帳だけが持つ（資産のパス）。
  final String? source;

  /// アプリに入っている単語帳か。直せないし消せない（SPEC 7.4）。
  bool get isBundled => source != null;

  /// 動作確認用の辞書か。ファイル名が `_` で始まるもの。
  ///
  /// デバッグでだけ読み、リポジトリにも入れない。配るものには入らないが、
  /// 手元では内蔵と同じ場所に並ぶので、見分けが付くようにする。
  bool get isDebugBook =>
      isBundled && source!.split('/').last.startsWith('_');

  WordBook copyWith({
    String? id,
    String? name,
    List<Word>? words,
    String? author,
    String? description,
    String? cover,
  }) => WordBook(
    id: id ?? this.id,
    name: name ?? this.name,
    words: words ?? this.words,
    author: author ?? this.author,
    description: description ?? this.description,
    cover: cover ?? this.cover,
    source: source,
  );

  /// 資産から読んだものを、内蔵の辞書として据える。
  ///
  /// 読み取り（`parseWordBookYaml` など）は、どこから来たかを知らない。
  /// **付け忘れると内蔵でなくなる**。次に開いたときには、その資産のぶんが
  /// もう 1 冊入り（割り振りの無い内蔵）、いま割り振られているほうは
  /// 「自分の単語帳」として残る。開くたびに 1 冊ずつ増えていく。
  WordBook withSource(String source) => WordBook(
    id: id,
    name: name,
    words: words,
    author: author,
    description: description,
    cover: cover,
    source: source,
  );

  /// 作った人と概要を書き替えた単語帳。[copyWith] では null を渡せない。
  ///
  /// 一度書いた作成者を消せるようにするために要る。
  WordBook withCredits({String? author, String? description}) => WordBook(
    id: id,
    name: name,
    words: words,
    author: author,
    description: description,
    cover: cover,
    source: source,
  );

  /// 表紙を替えた単語帳。[copyWith] では null を渡せない（表紙を外すのに要る）。
  WordBook withCover(String? cover) => WordBook(
    id: id,
    name: name,
    words: words,
    author: author,
    description: description,
    cover: cover,
    source: source,
  );

  /// 単語帳が持つ絵。語の絵と表紙。
  Set<String> get images => {
    ?cover,
    for (final word in words) ?word.image,
  };

  /// この単語帳に出てくる字。
  Set<String> get chars => {
    for (final word in words) ...word.chars,
  };
}

/// 1 回の単語トライアル（SPEC 4.2）。
///
/// 「単語単位で履歴を持つ」という要求の実体。書いた記録そのものは [Sample] に
/// 残るので、ここは「どの語を、どの記録の並びで書き終えたか」だけを持つ。
class WordAttempt {
  const WordAttempt({
    required this.id,
    required this.word,
    required this.sampleIds,
    required this.finishedAt,
    this.marked = true,
  });

  final String id;

  /// 書いた語。単語帳は入れ替わるので、id ではなく文字列で持つ。
  /// 取り込んだ単語帳を親が消しても、書いた履歴は残る（SPEC 4.1）。
  final String word;

  /// 書いた順の記録 id。
  final List<String> sampleIds;

  final DateTime finishedAt;

  /// 子供の一覧に「書けた」の印（星）を出すか（SPEC 4.2）。
  ///
  /// 印だけを伏せられるようにしてある。星が付いたままだと、もう一度
  /// 書かせたい語を子供が選ばなくなる。かといって記録ごと消すと、
  /// いつ何語書けたのかが親の側から消える。**記録は残して印だけ消す。**
  ///
  /// もう一度その語を書けば、新しい記録の印が立って星は戻る。
  final bool marked;

  WordAttempt withMarked(bool marked) => WordAttempt(
    id: id,
    word: word,
    sampleIds: sampleIds,
    finishedAt: finishedAt,
    marked: marked,
  );
}

extension on String {
  /// 書記素ではなく符号位置で割る。対象は かな・数字・漢字で、
  /// 結合文字は出てこない（SPEC 5）。
  List<String> get characters => runes.map(String.fromCharCode).toList();
}
