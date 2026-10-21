import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:sembast/sembast.dart';
import 'package:uuid/uuid.dart';

import '../model/word.dart';

/// 単語トライアルの置き場（SPEC 4.2）。
///
/// 「単語単位で履歴を持つ」という要求の実体。書いた記録そのものは
/// [SampleStore] にあり、こちらは並びだけを持つ。記録と同じく人ごとに
/// 分かれる（SPEC 7.5）。
class WordAttemptStore extends ChangeNotifier {
  WordAttemptStore(this._db, {required this.userId});

  static Future<WordAttemptStore> open(
    Database db, {
    required String userId,
  }) async {
    final store = WordAttemptStore(db, userId: userId);
    await store.load();
    return store;
  }

  /// いま読み書きしている人。
  String userId;

  Future<void> useUser(String id) async {
    if (userId == id) return;
    userId = id;
    await load();
  }

  static final _attempts = stringMapStoreFactory.store('wordAttempts');

  final Database _db;

  final List<WordAttempt> _all = [];

  /// いちばん最後に書き終えた時刻。次のものを必ずそのうしろに置く。
  /// 同じミリ秒に 2 つ入ると、時刻だけでは並びが決まらない。
  int _lastFinishedAt = 0;

  /// 書き終えた順に並ぶ。
  List<WordAttempt> get all => List.unmodifiable(_all);

  Future<void> load() async {
    _all
      ..clear()
      ..addAll(
        (await _attempts.find(
          _db,
          finder: Finder(
            filter: Filter.equals('userId', userId),
            sortOrders: [SortOrder('finishedAt')],
          ),
        )).map(
          (record) => WordAttempt(
            id: record.key,
            word: record.value['word']! as String,
            sampleIds: (record.value['sampleIds']! as List).cast<String>(),
            finishedAt: DateTime.fromMillisecondsSinceEpoch(
              record.value['finishedAt']! as int,
            ),
            marked: record.value['marked'] as bool? ?? true,
          ),
        ),
      );
    _lastFinishedAt = _all.fold(
      0,
      (last, attempt) => max(last, attempt.finishedAt.millisecondsSinceEpoch),
    );
    notifyListeners();
  }

  /// 語を最後まで書けたことを残す。
  Future<WordAttempt> finish({
    required String word,
    required List<String> sampleIds,
  }) async {
    _lastFinishedAt = max(
      DateTime.now().millisecondsSinceEpoch,
      _lastFinishedAt + 1,
    );
    final attempt = WordAttempt(
      id: const Uuid().v7(),
      word: word,
      sampleIds: sampleIds,
      finishedAt: DateTime.fromMillisecondsSinceEpoch(_lastFinishedAt),
    );
    await _attempts.record(attempt.id).put(_db, _encode(attempt));
    _all.add(attempt);
    notifyListeners();
    return attempt;
  }

  /// その語を最後まで書けた回数。印を伏せた記録も数える。
  int countOf(String word) =>
      _all.where((attempt) => attempt.word == word).length;

  /// 最後まで書いたことのある語。
  ///
  /// 単語帳の語をひらく手がかり（SPEC 7.4）。印を伏せても記録は残るので、
  /// 一度ひらいた語は閉じない。一覧では語ごとに引くので、記録をなめるのは
  /// ここで 1 回だけにする。
  Set<String> get writtenWords => {for (final attempt in _all) attempt.word};

  /// その語に「書けた」の印（星）を出すか（SPEC 4.2）。
  ///
  /// 書けた回数ではなくこちらで決める。印だけを伏せた語は、記録を持ったまま
  /// まだ書いていない語と同じ顔で並ぶ。もう一度書けば印は戻る。
  bool isMarked(String word) =>
      _all.any((attempt) => attempt.word == word && attempt.marked);

  /// 語ごとのまとめ。最後に書いたのが新しい順。
  ///
  /// 管理画面で、どの語を書いたかを見せて消せるようにするのに使う。
  List<WordHistory> get byWord {
    final counts = <String, int>{};
    final last = <String, DateTime>{};
    final marked = <String, bool>{};
    for (final attempt in _all) {
      counts[attempt.word] = (counts[attempt.word] ?? 0) + 1;
      marked[attempt.word] = (marked[attempt.word] ?? false) || attempt.marked;
      final at = last[attempt.word];
      if (at == null || attempt.finishedAt.isAfter(at)) {
        last[attempt.word] = attempt.finishedAt;
      }
    }
    return [
      for (final word in counts.keys)
        WordHistory(
          word: word,
          count: counts[word]!,
          lastAt: last[word]!,
          marked: marked[word]!,
        ),
    ]..sort((a, b) => b.lastAt.compareTo(a.lastAt));
  }

  /// その語の「書けた」の印だけを消す・戻す（SPEC 4.2）。
  ///
  /// **記録は残る。** いつ何語書けたのかは親の側に残したまま、子供の一覧から
  /// 星だけを下ろせる。星が付いたままだと、もう一度書かせたい語を子供が
  /// 選ばなくなる。書いた字も、書き終えた記録も、1 つも減らない。
  Future<void> mark(String word, {required bool marked}) async {
    final changed = [
      for (final attempt in _all)
        if (attempt.word == word && attempt.marked != marked)
          attempt.withMarked(marked),
    ];
    await _saveMarks(changed);
  }

  /// いまの人の「書けた」の印をぜんぶ消す。記録は残る。
  Future<void> clearMarks() async {
    final changed = [
      for (final attempt in _all)
        if (attempt.marked) attempt.withMarked(false),
    ];
    await _saveMarks(changed);
  }

  Future<void> _saveMarks(List<WordAttempt> changed) async {
    if (changed.isEmpty) return;
    await _db.transaction((txn) async {
      for (final attempt in changed) {
        await _attempts.record(attempt.id).put(txn, _encode(attempt));
      }
    });
    for (final attempt in changed) {
      _all[_all.indexWhere((a) => a.id == attempt.id)] = attempt;
    }
    notifyListeners();
  }

  Map<String, Object?> _encode(WordAttempt attempt) => {
    'userId': userId,
    'word': attempt.word,
    'sampleIds': attempt.sampleIds,
    'finishedAt': attempt.finishedAt.millisecondsSinceEpoch,
    'marked': attempt.marked,
  };

  /// その語の履歴を消す（SPEC 4.2）。
  ///
  /// **書いた字は消えない。** 消えるのは「この語を書き終えた」という記録だけで、
  /// 1 字ずつの記録は [SampleStore] にそのまま残る（SPEC 4.1）。
  ///
  /// 星を下ろしたいだけなら [mark] を使う。記録を残したまま印だけ消える。
  Future<void> removeWord(String word) async {
    final ids = [
      for (final attempt in _all)
        if (attempt.word == word) attempt.id,
    ];
    if (ids.isEmpty) return;
    await _attempts.records(ids).delete(_db);
    _all.removeWhere((attempt) => attempt.word == word);
    notifyListeners();
  }

  /// いまの人の履歴を全部消す。書いた字は消えない。
  Future<void> clear() async {
    if (_all.isEmpty) return;
    // ほかの人の履歴は消さない。
    await _attempts.records([for (final a in _all) a.id]).delete(_db);
    _all.clear();
    notifyListeners();
  }
}

/// 語ごとの書いた履歴のまとめ。
class WordHistory {
  const WordHistory({
    required this.word,
    required this.count,
    required this.lastAt,
    required this.marked,
  });

  final String word;
  final int count;
  final DateTime lastAt;

  /// 子供の一覧に「書けた」の印（星）が出ているか（SPEC 4.2）。
  final bool marked;
}
