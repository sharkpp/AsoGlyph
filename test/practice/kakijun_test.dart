import 'package:asoglyph/kanjivg/stroke_order.dart';
import 'package:asoglyph/practice/kakijun.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late StrokeOrderLibrary library;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    library = await StrokeOrderLibrary.load();
  });

  /// [stroke] 画目を、書き始めから終わりまで指でなぞる。
  void traceStroke(KakijunController controller, int stroke) {
    final points = controller.order.samplePoints(stroke, 40);
    controller.begin(points.first);
    for (final point in points.skip(1)) {
      controller.move(point);
    }
    controller.end();
  }

  test('印は 1 画目の書き始めにある', () {
    final order = library['い']!;
    final controller = KakijunController(order);

    expect(controller.stroke, 0);
    expect(controller.marker, order.samplePoints(0, 2).first);
    expect(controller.isDone, isFalse);
  });

  test('画に沿って動かすと、書き順どおりに進んで終わる', () {
    final controller = KakijunController(library['い']!);

    traceStroke(controller, 0);
    expect(controller.stroke, 1, reason: '1 画目を引き終えた');
    expect(controller.isDragging, isFalse, reason: '次の画はつかみ直す');

    traceStroke(controller, 1);
    expect(controller.isDone, isTrue);
    expect(controller.overall, 1);
    expect(controller.marker, isNull);
  });

  test('印から離れたところを触っても進まない', () {
    final order = library['い']!;
    final controller = KakijunController(order);

    // 2 画目の書き始め。書き順を飛ばしては進めない。
    final elsewhere = order.samplePoints(1, 2).first;
    expect(controller.begin(elsewhere), isFalse);
    for (final point in order.samplePoints(1, 40)) {
      controller.move(point);
    }
    expect(controller.stroke, 0);
    expect(controller.progress, 0);
  });

  test('逆向きには進まない', () {
    final order = library['ー']!;
    final controller = KakijunController(order);
    final points = order.samplePoints(0, 40);

    controller.begin(points.first);
    // 書き始めの手前（画の外）へ引いても動かない。
    controller.move(points.first - const Offset(10, 0));
    expect(controller.progress, 0);
  });

  test('画から大きく外れた指には付いていかない', () {
    final order = library['ー']!;
    final controller = KakijunController(order);
    final points = order.samplePoints(0, 40);

    controller.begin(points.first);
    controller.move(points[3] + const Offset(0, 40));
    expect(controller.progress, 0);

    // 戻ってくれば、また付いてくる。
    controller.move(points[3]);
    expect(controller.progress, greaterThan(0));
  });

  test('一気に遠くへは飛ばない', () {
    final order = library['ー']!;
    final controller = KakijunController(order);
    final points = order.samplePoints(0, 40);

    controller.begin(points.first);
    controller.move(points.last);
    expect(controller.isDone, isFalse);
  });

  test('はじめからやり直せる', () {
    final controller = KakijunController(library['い']!);
    traceStroke(controller, 0);

    controller.reset();
    expect(controller.stroke, 0);
    expect(controller.progress, 0);
  });

  test('字を替えると、はじめからになる', () {
    final controller = KakijunController(library['い']!);
    traceStroke(controller, 0);

    controller.order = library['う']!;
    expect(controller.stroke, 0);
    expect(controller.order.strokeCount, 2);
  });
}
