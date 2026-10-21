import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../store/word_book_store.dart';
import '../word/word_image.dart';
import 'file_types.dart';
import 'word_image_view.dart';

/// 絵を選ぶ欄（SPEC 7.4.2）。語の絵と、単語帳の表紙で使う。
///
/// 選んだ絵はその場で端末に入れ、id を [onChanged] で返す。外したときは null。
class ImagePickField extends StatefulWidget {
  const ImagePickField({
    super.key,
    required this.image,
    required this.books,
    required this.onChanged,
    required this.note,
  });

  /// いまの絵の id。無ければ null。
  final String? image;

  final WordBookStore books;
  final ValueChanged<String?> onChanged;

  /// 欄の下に添える説明。
  final String note;

  @override
  State<ImagePickField> createState() => _ImagePickFieldState();
}

class _ImagePickFieldState extends State<ImagePickField> {
  /// 絵を落とそうとしているか。落とし先がどこかを目で分かるようにする。
  var _dropping = false;

  Future<void> _pickImage() async {
    final file = await openFile(acceptedTypeGroups: [imageTypeGroup]);
    if (file == null || !mounted) return;
    await _accept(await file.readAsBytes(), file.name);
  }

  /// 落とされた絵を受ける。
  ///
  /// 親は絵をファイルとして持っている。選ぶ画面を開いて探し直すより、
  /// そのまま落とせるほうが早い。
  ///
  /// 落とせるのは web とデスクトップだけ。iOS・Android では [DropTarget] が
  /// 何もしないので、「絵を選ぶ」がそのまま唯一の道になる。
  Future<void> _acceptDrop(DropDoneDetails details) async {
    // まとめて落とされても、付く絵は 1 つ。最初のものだけ受ける。
    final file = details.files.firstOrNull;
    if (file == null) return;
    await _accept(await file.readAsBytes(), file.name);
  }

  /// 大きすぎる絵は断る。縮めない。勝手に縮めると、親が選んだ絵と出てくる絵が
  /// 違うものになる。何 KB あったかを見せて、選び直してもらう。
  Future<void> _accept(Uint8List bytes, String fileName) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);

    if (!isSupportedImage(fileName)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('入れられるのは PNG・JPEG・WebP・SVG です')),
      );
      return;
    }
    if (bytes.length > maxImageBytes) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'この絵は ${describeSize(bytes.length)} あります。'
            '${describeSize(maxImageBytes)} までの絵を選んでください',
          ),
        ),
      );
      return;
    }

    final id = await widget.books.addImage(bytes, fileName: fileName);
    if (mounted) widget.onChanged(id);
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.image;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropTarget(
          onDragEntered: (_) => setState(() => _dropping = true),
          onDragExited: (_) => setState(() => _dropping = false),
          onDragDone: (details) async {
            setState(() => _dropping = false);
            await _acceptDrop(details);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _dropping ? scheme.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _dropping ? scheme.primary : const Color(0xffe4dfd4),
                width: 2,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: image == null
                      ? const Icon(
                          Icons.image_outlined,
                          size: 40,
                          color: Color(0xffbdb4a6),
                        )
                      : WordImageView(
                          image: image,
                          books: widget.books,
                          size: 64,
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _pickImage,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                        label: Text(image == null ? '絵を選ぶ' : '絵を変える'),
                      ),
                      if (image != null)
                        TextButton(
                          onPressed: () => widget.onChanged(null),
                          child: const Text('絵を外す'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${widget.note}'
          'ここに絵を落としても入ります。${describeSize(maxImageBytes)} まで。',
          style: const TextStyle(fontSize: 12, color: Color(0xff9c948a)),
        ),
      ],
    );
  }
}
