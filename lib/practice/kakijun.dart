import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../kanjivg/stroke_order.dart';

/// かきじゅんモードの進み具合（SPEC 7.1）。
///
/// 画の書き始めに印を置き、子供はそれを指で書き順どおりに動かす。印は
/// **画の上しか進まない**。指がどこにあっても、画の上でいちばん近い点まで
/// 印が付いてくる。書き順を体で覚えるためのもので、字形は KanjiVG のまま
/// なので記録（Sample）には残さない（SPEC 6.3）。
///
/// 座標はすべて KanjiVG の座標系（[StrokeOrder.viewBox] 四方）。
class KakijunController extends ChangeNotifier {
  KakijunController(this._order) : _paths = _sample(_order);

  StrokeOrder _order;
  List<List<Offset>> _paths;

  StrokeOrder get order => _order;

  /// 字を据え直して、はじめからやり直す。
  ///
  /// 同じ字でもやり直す（語に同じ字が続くとき・もういちど のとき）。
  set order(StrokeOrder value) {
    if (!identical(value, _order)) {
      _order = value;
      _paths = _sample(value);
    }
    reset();
  }

  /// いま動かしている画。全部引き終えたら [StrokeOrder.strokeCount]。
  int get stroke => _stroke;
  var _stroke = 0;

  /// いまの画の上で、印がいる点の番号（[_paths] の添え字）。
  var _at = 0;

  /// 指で印をつかんでいるか。
  bool get isDragging => _pointer != null;

  /// 印をつかんでいる指。つかんでいなければ null。
  ///
  /// **ほかの指は見ない。** 子供は画面に手を置いたまま書く。置いた手の
  /// 動きや離れたことで、つかんでいる指の印が止まったり飛んだりしないようにする。
  int? _pointer;

  /// つかんでから、印を 1 点でも進めたか。
  var _advanced = false;

  /// 全部の画を引き終えたか。
  bool get isDone => _stroke >= _order.strokeCount;

  /// いまの画をどこまで進めたか（0..1）。
  double get progress {
    if (isDone) return 1;
    final last = _paths[_stroke].length - 1;
    return last <= 0 ? 1 : _at / last;
  }

  /// 引き終えたぶん全体の割合（0..1）。[StrokeOrderView] の進み具合にそのまま渡せる。
  double get overall =>
      isDone ? 1 : (_stroke + progress) / _order.strokeCount;

  /// 印のいる点。引き終えたら null。
  Offset? get marker => isDone ? null : _paths[_stroke][_at];

  /// 印から先へ進む向き。長さ 1。引き終えたら null。
  Offset? get heading {
    if (isDone) return null;
    final path = _paths[_stroke];
    final ahead = path[min(_at + _lookAhead, path.length - 1)];
    final from = path[_at];
    final along = ahead - from;
    if (along.distance < 0.01) return _order.startDirection(_stroke);
    return along / along.distance;
  }

  /// 指を置いた。印の近くなら、つかむ。
  ///
  /// 印から離れたところに置いた指では動かさない。字のどこを触っても進む
  /// ようにすると、書き始めの場所を覚えないまま終わる。
  ///
  /// ほかの指がつかんでいるあいだは、つかませない。ただし、つかんだまま
  /// 印を進めていない指は、あとから置いた指に譲る（印の上に手を置いたまま
  /// 書き始める子がいる。譲らないと、印が二度と動かない）。
  bool begin(int pointer, Offset at) {
    final marker = this.marker;
    if (marker == null) return false;
    if (_pointer != null && _advanced) return false;
    if ((at - marker).distance > grabRadius) return false;
    _pointer = pointer;
    _advanced = false;
    notifyListeners();
    return true;
  }

  /// 指が動いた。つかんでいれば、画の上で指にいちばん近い点まで進める。
  ///
  /// **先へしか進まない。** 探すのは印の少し先までで、戻る向きは見ない。
  /// 逆向きに引いても印は動かないので、書き始める向きもここで身に付く。
  /// 画から大きく外れた指には付いていかない。
  ///
  /// 画の終わりまで来たら、次の画へ移る。次の画はたいてい別の場所から
  /// 始まるので、一度指を離して印をつかみ直させる。
  void move(int pointer, Offset at) {
    if (pointer != _pointer || isDone) return;
    final path = _paths[_stroke];
    final end = min(_at + window, path.length - 1);

    var best = _at;
    var nearest = double.infinity;
    for (var i = _at; i <= end; i++) {
      final d = (path[i] - at).distance;
      if (d < nearest) {
        nearest = d;
        best = i;
      }
    }
    if (nearest > tolerance || best == _at) return;

    _at = best;
    _advanced = true;
    if (_at >= path.length - 1 - _finishSlack) {
      _stroke++;
      _at = 0;
      _pointer = null;
    }
    notifyListeners();
  }

  /// 指を離した。印はそこで止まる。
  void end(int pointer) {
    if (pointer != _pointer) return;
    _pointer = null;
    notifyListeners();
  }

  /// はじめの画の書き始めに戻す。
  void reset() {
    _stroke = 0;
    _at = 0;
    _pointer = null;
    notifyListeners();
  }

  /// 印をつかめる距離。幼児の指先は太く、狙ったところに正確には置けない。
  static const grabRadius = 16.0;

  /// 画からどれだけ離れた指まで付いていくか。
  static const tolerance = 16.0;

  /// 1 回の動きで探す先の長さ。これより先へ一気に飛ばない。
  ///
  /// 画が折り返して自分に近づく字（の・ぬ）で、先のほうへ飛び移らないようにする。
  static const window = 14;

  /// 画の終わりの手前、どこまで来たら引き終えたことにするか。
  ///
  /// 端ちょうどまで指を運ばせると、はねの先でいつまでも終わらない。
  static const _finishSlack = 3;

  /// [heading] を見るときに先を読む点の数。
  static const _lookAhead = 4;

  /// 画を点に開く間隔。
  static const _spacing = 1.0;

  static List<List<Offset>> _sample(StrokeOrder order) => [
    for (var i = 0; i < order.strokeCount; i++)
      order.samplePoints(
        i,
        max(2, (order.strokeLength(i) / _spacing).ceil() + 1),
      ),
  ];
}
