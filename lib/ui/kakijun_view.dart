import 'package:flutter/material.dart';

import '../kanjivg/stroke_order.dart';
import '../practice/kakijun.dart';
import 'stroke_order_view.dart';

/// かきじゅんモードの面（SPEC 7.1）。
///
/// 字の全体を薄く敷き、引けたぶんを画の色で濃く出す。いま動かす画の
/// 書き始めに印を置き、子供はそれを指で書き順どおりに動かす。
///
/// ドラッグを使うのはここだけになる（SPEC 9 は子供向け画面をタップで完結
/// させる）。ただしここでの動きは「書く」ことそのもので、書き取り面で
/// 線を引くのと同じ手つきになる。
class KakijunView extends StatelessWidget {
  const KakijunView({super.key, required this.controller});

  final KakijunController controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.biggest.shortestSide / StrokeOrder.viewBox;
        Offset toModel(Offset local) => local / scale;

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) =>
              controller.begin(event.pointer, toModel(event.localPosition)),
          onPointerMove: (event) =>
              controller.move(event.pointer, toModel(event.localPosition)),
          onPointerUp: (event) => controller.end(event.pointer),
          onPointerCancel: (event) => controller.end(event.pointer),
          child: AnimatedBuilder(
            animation: controller,
            builder: (context, _) => Stack(
              fit: StackFit.expand,
              children: [
                // 字の全体。どこへ向かうのかが、始める前から見えている。
                StrokeOrderView(
                  order: controller.order,
                  progress: kAlwaysCompleteAnimation,
                  faded: true,
                ),
                // 引けたぶん。書き順の再生と同じ描き方で、指が進めた長さだけ伸びる。
                StrokeOrderView(
                  order: controller.order,
                  progress: AlwaysStoppedAnimation(controller.overall),
                ),
                CustomPaint(
                  painter: _MarkerPainter(
                    at: controller.marker,
                    heading: controller.heading,
                    color: StrokeOrderView.strokeColors[controller.stroke %
                        StrokeOrderView.strokeColors.length],
                    grabbed: controller.isDragging,
                    scale: scale,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 動かす印。丸と、進む向きを指す三角。
///
/// 画と同じ色にする。どの画を動かすのかが、色で結び付く。
class _MarkerPainter extends CustomPainter {
  const _MarkerPainter({
    required this.at,
    required this.heading,
    required this.color,
    required this.grabbed,
    required this.scale,
  });

  final Offset? at;
  final Offset? heading;
  final Color color;
  final bool grabbed;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final at = this.at;
    if (at == null) return;
    final center = at * scale;
    // つかんでいるあいだは少し大きくする。指の下に隠れても、つかめたと分かる。
    final radius = scale * (grabbed ? 9.0 : 7.5);

    canvas
      ..drawCircle(center, radius + scale * 1.2, Paint()..color = Colors.white)
      ..drawCircle(center, radius, Paint()..color = color);

    final heading = this.heading;
    if (heading == null) return;
    final side = Offset(-heading.dy, heading.dx);
    final tip = center + heading * radius * 0.6;
    final back = center - heading * radius * 0.35;
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(
          back.dx + side.dx * radius * 0.45,
          back.dy + side.dy * radius * 0.45,
        )
        ..lineTo(
          back.dx - side.dx * radius * 0.45,
          back.dy - side.dy * radius * 0.45,
        )
        ..close(),
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_MarkerPainter old) =>
      old.at != at ||
      old.heading != heading ||
      old.color != color ||
      old.grabbed != grabbed ||
      old.scale != scale;
}
