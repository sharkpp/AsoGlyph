import 'package:flutter/material.dart';

/// 印の下に、ひらがなで意味を添えたボタン（SPEC 9）。
///
/// 印だけでは、何が起きるのかを押す前に知る手立てが無い（取り消しと
/// 1 字もどるは、どちらも左向きに見える）。読める子には字でも言っておく。
/// ひらがなにするのは、書く人がいちばん先に読めるようになる字だから。
class CaptionedButton extends StatelessWidget {
  const CaptionedButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// いちばん押してほしいボタンか。塗りつぶして目立たせる。
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final child = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 28),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            height: 1.1,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    // タップターゲットは 64dp 以上（SPEC 9）。
    const minimumSize = Size(72, 64);
    const padding = EdgeInsets.symmetric(horizontal: 10, vertical: 6);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );

    return filled
        ? FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: minimumSize,
              padding: padding,
              shape: shape,
            ),
            onPressed: onPressed,
            child: child,
          )
        : OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: minimumSize,
              padding: padding,
              shape: shape,
            ),
            onPressed: onPressed,
            child: child,
          );
  }
}

/// 画面を閉じて前へ戻る「もどる」。AppBar の左上に置く。
///
/// 置くときは AppBar の `leadingWidth` を [width] にする。
class BackCaptionButton extends StatelessWidget {
  const BackCaptionButton({super.key, this.onPressed});

  /// 省くと、いまの画面を閉じる。
  final VoidCallback? onPressed;

  static const width = 88.0;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(72, 64),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: const Color(0xff6f665c),
        ),
        onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.arrow_back, size: 30),
            Text(
              'もどる',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
