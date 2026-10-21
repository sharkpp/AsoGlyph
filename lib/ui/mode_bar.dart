import 'package:flutter/material.dart';

import '../model/sample.dart';

/// 練習モードの切り替え（SPEC 7.1）。書き取り画面に置く。
///
/// かきじゅん → なぞる → お手本を見る → 何も見ない、と難しくなる並び。
/// 4 つとも並べて見せておく。いまどれで書いているかが開かなくても分かり、
/// 1 回押せば替わる（メニューを開いて選ぶ 2 手は、幼児には遠い）。
class ModeBar extends StatelessWidget {
  const ModeBar({
    super.key,
    required this.mode,
    required this.onChanged,
    this.columns,
  });

  final PracticeMode mode;

  /// 押したモード。null なら押せない（書き上げた字を見せているあいだなど）。
  final ValueChanged<PracticeMode>? onChanged;

  /// 1 行に並べる数。省くと入るだけ並べる。
  final int? columns;

  /// 印と名前。印は SPEC 7.1 の 4 段階にそのまま対応する。
  static const modes = {
    PracticeMode.strokeOrder: (Icons.touch_app, 'かきじゅん'),
    PracticeMode.trace: (Icons.gesture, 'なぞる'),
    PracticeMode.copy: (Icons.visibility, 'おてほん'),
    // 読み上げの印（お手本の枠）と同じにしない。押すと声が出るボタンと
    // 見分けが付かなくなる。こちらは「聞いて書く」なので耳にする。
    PracticeMode.free: (Icons.hearing, 'じぶんで'),
  };

  /// 選んだときに言うこと。字が読めなくても、どれを選んだか分かるようにする
  /// （SPEC 2）。
  static String spokenOf(PracticeMode mode) => switch (mode) {
    PracticeMode.strokeOrder => 'かきじゅんを おぼえよう',
    PracticeMode.trace => 'なぞって かこう',
    PracticeMode.copy => 'おてほんを みて かこう',
    PracticeMode.free => 'じぶんで かいてみよう',
  };

  /// タップターゲットの下限ちょうど（SPEC 9）。見出しの帯には「もどる」と
  /// 「つぎの ことば」も並ぶので、小さいスマホを横にしても 1 行に収める。
  static const _tileWidth = 64.0;
  static const _gap = 6.0;

  /// [columns] 個を 1 行に並べたときの幅。
  static double widthFor(int columns) =>
      columns * _tileWidth + (columns - 1) * _gap;

  /// 全部を 1 行に並べたときの幅。
  static double get rowWidth => widthFor(modes.length);

  @override
  Widget build(BuildContext context) {
    final columns = this.columns;
    final tiles = Wrap(
      spacing: _gap,
      runSpacing: _gap,
      alignment: WrapAlignment.center,
      children: [
        for (final MapEntry(key: value, value: (icon, label)) in modes.entries)
          _ModeTile(
            icon: icon,
            label: label,
            selected: value == mode,
            onTap: onChanged == null ? null : () => onChanged!(value),
          ),
      ],
    );
    if (columns == null) return tiles;
    return SizedBox(width: widthFor(columns), child: tiles);
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : const Color(0xff6f665c);

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.primary : const Color(0xffe4dfd4),
            width: 2,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            // タップターゲットは 64dp 以上（SPEC 9）。
            width: ModeBar._tileWidth,
            height: 64,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 26, color: color),
                const SizedBox(height: 2),
                // 「かきじゅん」は枠いっぱいになる。折り返すと 2 行になって
                // 枠からはみ出すので、入らなければ縮める。
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.1,
                        color: color,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
