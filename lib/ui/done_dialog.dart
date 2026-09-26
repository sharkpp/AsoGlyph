import 'package:flutter/material.dart';

import 'captioned_button.dart';

/// 書き終えたあとに選べること（SPEC 7.1）。
enum DoneChoice {
  /// 同じ字（語）を、はじめからもう一度。
  again,

  /// かきじゅんを覚えたので、こんどはなぞって書く。
  trace,

  /// 終わる。おまかせでは次の語へ行く。
  next,
}

/// 書き終えたことを知らせるポップアップ（SPEC 7.1）。
///
/// 次に何をするかをここで選ばせる。書き終えたまま画面が黙っていると、
/// 何を押せば先へ行けるのかが分からない。
///
/// 外を押しても閉じない。閉じたら何が選ばれたのかが分からなくなる。
Future<DoneChoice> showDoneDialog(
  BuildContext context, {
  required Widget preview,
  required bool offerTrace,
  required bool continues,
}) async {
  final choice = await showDialog<DoneChoice>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _DoneDialog(
      preview: preview,
      offerTrace: offerTrace,
      continues: continues,
    ),
  );
  // 端末の戻るで閉じたときは、終わるのと同じにする。
  return choice ?? DoneChoice.next;
}

class _DoneDialog extends StatelessWidget {
  const _DoneDialog({
    required this.preview,
    required this.offerTrace,
    required this.continues,
  });

  final Widget preview;
  final bool offerTrace;
  final bool continues;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Dialog(
      backgroundColor: const Color(0xfffffdf8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.star_rounded, size: 72, color: Color(0xffe0b400)),
            Text(
              'できたね！',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            preview,
            const SizedBox(height: 24),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                CaptionedButton(
                  icon: Icons.refresh,
                  label: 'もういちど',
                  onPressed: () =>
                      Navigator.of(context).pop(DoneChoice.again),
                ),
                if (offerTrace)
                  CaptionedButton(
                    icon: Icons.gesture,
                    label: 'なぞって かく',
                    onPressed: () =>
                        Navigator.of(context).pop(DoneChoice.trace),
                  ),
                CaptionedButton(
                  icon: continues ? Icons.arrow_forward : Icons.check,
                  label: continues ? 'つぎへ' : 'おわり',
                  filled: true,
                  onPressed: () => Navigator.of(context).pop(DoneChoice.next),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
