import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../services/stored_file.dart';
import '../services/user_facing_error.dart';
import 'website_blurred_background.dart';

typedef StoredFileLoader = Future<StoredFile> Function();

/// Opens a private file inside the app. The bytes are fetched with the account
/// session, so no server address is ever handed to a browser.
Future<void> openStoredFile(
  BuildContext context, {
  required String title,
  required StoredFileLoader load,
}) => Navigator.of(context).push(
  CupertinoPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => FileViewerPage(title: title, load: load),
  ),
);

/// PNG images of the pages of a PDF, in order.
Stream<Uint8List> pdfPageImages(
  Uint8List bytes, {
  List<int>? pages,
  double dpi = 144,
}) => Printing.raster(bytes, pages: pages, dpi: dpi)
    .asyncMap((page) => page.toPng());

class FileViewerPage extends StatefulWidget {
  const FileViewerPage({
    super.key,
    required this.title,
    required this.load,
    this.pdfPages = pdfPageImages,
  });

  final String title;
  final StoredFileLoader load;
  final Stream<Uint8List> Function(Uint8List bytes) pdfPages;

  @override
  State<FileViewerPage> createState() => _FileViewerPageState();
}

class _FileViewerPageState extends State<FileViewerPage> {
  final _pages = <Uint8List>[];
  StreamSubscription<Uint8List>? _pageSubscription;
  StoredFile? _file;
  String? _error;
  bool _pagesDone = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_pageSubscription?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final file = await widget.load();
      if (!mounted) return;
      setState(() => _file = file);
      if (file.kind == StoredFileKind.pdf) _readPages(file.bytes);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = userFacingError(
          error,
          fallback: 'Dosya açılamadı. Bağlantınızı kontrol edip tekrar deneyin.',
        ),
      );
    }
  }

  void _readPages(Uint8List bytes) {
    _pageSubscription = widget.pdfPages(bytes).listen(
      (page) {
        if (mounted) setState(() => _pages.add(page));
      },
      onError: (Object _) {
        if (!mounted) return;
        setState(() {
          _pagesDone = true;
          if (_pages.isEmpty) _error = 'Bu PDF gösterilemedi.';
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() {
          _pagesDone = true;
          if (_pages.isEmpty) _error = 'Bu PDF gösterilemedi.';
        });
      },
      cancelOnError: true,
    );
  }

  Future<void> _save() async {
    final file = _file;
    if (file == null || _saving) return;
    setState(() => _saving = true);
    try {
      await FilePicker.saveFile(
        fileName: file.name,
        bytes: file.bytes,
        mimeType: file.contentType,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Dosya kaydedilemedi.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      titleSpacing: 0,
      leading: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.of(context).pop(),
        child: const Icon(
          CupertinoIcons.xmark,
          color: Colors.white,
          size: 20,
          semanticLabel: 'Kapat',
        ),
      ),
      title: Text(
        widget.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
      actions: [
        if (_file != null)
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            onPressed: _saving ? null : _save,
            child: const Icon(
              CupertinoIcons.arrow_down_to_line,
              color: Colors.white,
              size: 21,
              semanticLabel: 'Kaydet',
            ),
          ),
      ],
    ),
    body: SafeArea(top: false, child: _content(context)),
  );

  Widget _content(BuildContext context) {
    final file = _file;
    if (_error != null) {
      return _Notice(
        icon: CupertinoIcons.exclamationmark_circle,
        text: _error!,
        action: file == null ? 'Tekrar dene' : null,
        onAction: _load,
      );
    }
    if (file == null) {
      return const Center(child: CupertinoActivityIndicator(color: Colors.white));
    }
    switch (file.kind) {
      case StoredFileKind.image:
        return InteractiveViewer(
          maxScale: 6,
          child: SizedBox.expand(
            child: Image.memory(
              file.bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const _Notice(
                icon: CupertinoIcons.photo,
                text: 'Bu fotoğraf bu telefonda gösterilemiyor. '
                    'Sağ üstten kaydedebilirsiniz.',
              ),
            ),
          ),
        );
      case StoredFileKind.pdf:
        if (_pages.isEmpty) {
          return const Center(
            child: CupertinoActivityIndicator(color: Colors.white),
          );
        }
        return InteractiveViewer(
          maxScale: 5,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
            itemCount: _pages.length + (_pagesDone ? 0 : 1),
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, index) => index == _pages.length
                ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: CupertinoActivityIndicator(color: Colors.white),
                  )
                : Image.memory(
                    _pages[index],
                    fit: BoxFit.fitWidth,
                    gaplessPlayback: true,
                    // An A4 sheet holds the place until the page is decoded, so
                    // the list does not jump.
                    frameBuilder: (_, child, frame, _) => frame == null
                        ? const AspectRatio(
                            aspectRatio: 1 / 1.414,
                            child: ColoredBox(color: Colors.white),
                          )
                        : child,
                    semanticLabel: 'Sayfa ${index + 1}',
                  ),
          ),
        );
      case StoredFileKind.other:
        return _Notice(
          icon: CupertinoIcons.doc,
          text: '${file.name}\n\nBu dosya türünün önizlemesi yok.',
          action: 'Telefona kaydet',
          onAction: _save,
        );
    }
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: Colors.white70),
          const SizedBox(height: 14),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 14),
          ),
          if (action != null) ...[
            const SizedBox(height: 18),
            CupertinoButton(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
              borderRadius: BorderRadius.circular(20),
              onPressed: onAction,
              child: Text(
                action!,
                style: const TextStyle(color: Colors.black, fontSize: 14),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// A file inside a chat bubble: photos and the first PDF page are shown small,
/// every other type as a card with its name. Tapping opens the viewer.
class FileAttachmentPreview extends StatefulWidget {
  const FileAttachmentPreview({
    super.key,
    required this.path,
    required this.load,
    required this.foreground,
    this.pdfPages = pdfPageImages,
  });

  final String path;
  final StoredFileLoader load;
  final Color foreground;
  final Stream<Uint8List> Function(Uint8List bytes, {List<int>? pages, double dpi})
  pdfPages;

  static const double width = 220;

  @override
  State<FileAttachmentPreview> createState() => _FileAttachmentPreviewState();
}

class _FileAttachmentPreviewState extends State<FileAttachmentPreview> {
  Uint8List? _thumbnail;
  bool _failed = false;

  StoredFileKind get _kind => StoredFile.kindOf(widget.path);
  String get _name => StoredFile.displayName(widget.path);

  @override
  void initState() {
    super.initState();
    if (_kind != StoredFileKind.other) unawaited(_loadThumbnail());
  }

  Future<void> _loadThumbnail() async {
    try {
      final file = await widget.load();
      final image = _kind == StoredFileKind.pdf
          ? await widget.pdfPages(file.bytes, pages: const [0], dpi: 72).first
          : file.bytes;
      if (mounted) setState(() => _thumbnail = image);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _open() => unawaited(
    openStoredFile(context, title: _name, load: widget.load),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$_name dosyasını aç',
    child: GestureDetector(
      onTap: _open,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: FileAttachmentPreview.width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Fixed height: the chat must not jump when the picture arrives.
              if (_kind == StoredFileKind.image)
                SizedBox(height: 220, child: _picture(context)),
              if (_kind == StoredFileKind.pdf && !_failed)
                SizedBox(height: 130, child: _picture(context)),
              if (_kind != StoredFileKind.image) _card(context),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _picture(BuildContext context) {
    final placeholder = ColoredBox(
      color: widget.foreground.withValues(alpha: .10),
      child: Center(
        child: _failed
            ? Icon(
                CupertinoIcons.photo,
                color: widget.foreground.withValues(alpha: .7),
                size: 30,
              )
            : const CupertinoActivityIndicator(),
      ),
    );
    if (_thumbnail == null) return placeholder;
    return Image.memory(
      _thumbnail!,
      width: FileAttachmentPreview.width,
      fit: BoxFit.cover,
      alignment: _kind == StoredFileKind.pdf
          ? Alignment.topCenter
          : Alignment.center,
      cacheWidth:
          (FileAttachmentPreview.width *
                  1.4 *
                  MediaQuery.devicePixelRatioOf(context))
              .round(),
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => ColoredBox(
        color: widget.foreground.withValues(alpha: .10),
        child: Icon(CupertinoIcons.photo, color: widget.foreground, size: 30),
      ),
    );
  }

  Widget _card(BuildContext context) => Container(
    color: widget.foreground.withValues(alpha: .12),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    child: Row(
      children: [
        Icon(
          _kind == StoredFileKind.pdf
              ? CupertinoIcons.doc_text_fill
              : CupertinoIcons.doc_fill,
          size: 22,
          color: widget.foreground,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.foreground,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                StoredFile.extensionOf(widget.path).toUpperCase(),
                style: TextStyle(
                  color: widget.foreground.withValues(alpha: .7),
                  fontSize: 10.5,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The picked file above the message box, before it is sent.
class PickedFilePreview extends StatelessWidget {
  const PickedFilePreview({super.key, required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: SizedBox.square(
          dimension: 48,
          child: StoredFile.kindOf(name) == StoredFileKind.image
              ? Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  cacheWidth: 200,
                  errorBuilder: (_, _, _) => _icon(context),
                )
              : _icon(context),
        ),
      ),
      const SizedBox(width: 9),
      Expanded(
        child: Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppGlass.textSecondary(context),
            fontSize: 12,
          ),
        ),
      ),
    ],
  );

  Widget _icon(BuildContext context) => ColoredBox(
    color: AppGlass.subtleSurface(context),
    child: const Icon(
      CupertinoIcons.doc_fill,
      color: Color(0xFFE11D48),
      size: 22,
    ),
  );
}
