import 'package:flutter/foundation.dart';
import 'package:sembast/sembast.dart';

/// 人を問わず、アプリ全体で 1 つだけ持つ設定（SPEC 7.6）。
///
/// 置き場はいま書いている人と同じ `settings`。控え（SPEC 7.5）には
/// この置き場が丸ごと入るので、ここに足したものは控えにも残る。
class AppSettings extends ChangeNotifier {
  AppSettings(this._db);

  static Future<AppSettings> open(Database db) async {
    final settings = AppSettings(db);
    await settings.load();
    return settings;
  }

  static final _settings = stringMapStoreFactory.store('settings');
  static const _wordUnlockKey = 'word-unlock';

  /// 単語帳ごとに、まだ書いていない語をいくつ出しておくか。null は全部。
  ///
  /// 既定は 3。全部を最初から並べると、4 歳には選びきれない。1 つだと
  /// 書きたくない語しか無いときに手が止まる。
  static const defaultWordUnlock = 3;

  /// 管理画面で選べる数。null は「はじめから全部」。
  static const wordUnlockChoices = <int?>[1, 3, 5, 10, null];

  final Database _db;

  /// 単語帳ごとに、まだ書いていない語をいくつ出しておくか（SPEC 7.4）。
  /// null なら全部の語をはじめから出す。
  int? get wordUnlock => _wordUnlock;
  int? _wordUnlock = defaultWordUnlock;

  Future<void> load() async {
    final record = await _settings.record(_wordUnlockKey).get(_db);
    _wordUnlock = record == null
        ? defaultWordUnlock
        : record['count'] as int?;
    notifyListeners();
  }

  Future<void> setWordUnlock(int? count) async {
    await _settings.record(_wordUnlockKey).put(_db, {'count': count});
    _wordUnlock = count;
    notifyListeners();
  }
}
