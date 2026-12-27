import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/portal_repository.dart';
import '../../services/upload_policy.dart';
import '../../services/user_facing_error.dart';
import '../../widgets/website_blurred_background.dart';
import 'chat_timeline.dart';

/// One conversation as a full page, shared by customers and staff.
class ConversationPage extends StatefulWidget {
  const ConversationPage({
    super.key,
    required this.repository,
    required this.ticketId,
    required this.title,
    this.subtitle,
    this.staffView = false,
    this.readOnlyNote,
    this.actionLabel,
    this.onAction,
    this.readerId,
    this.onSendText,
  });

  final PortalRepository repository;
  final String ticketId;
  final String title;
  final String? subtitle;

  /// Colleagues answer for the company, so staff see them on their own side.
  final bool staffView;

  /// Shown instead of the message box when the chat is closed.
  final String? readOnlyNote;

  final String? actionLabel;

  /// Returns true when the conversation ended and the page should close.
  final Future<bool> Function(BuildContext context)? onAction;

  /// Defaults to the signed-in account.
  final String? readerId;

  /// Replaces the normal send; attachments are not offered then.
  final Future<void> Function(String text)? onSendText;

  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage> {
  final _controller = TextEditingController();
  StreamSubscription<List<Map<String, dynamic>>>? _subscription;
  List<Map<String, dynamic>> _messages = const [];
  PlatformFile? _attachment;
  Uint8List? _attachmentBytes;
  bool _loading = true;
  bool _sending = false;

  String? get _readerId => widget.readerId ?? widget.repository.currentUserId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final messages = await widget.repository.loadTicketMessages(
        widget.ticketId,
      );
      if (!mounted) return;
      setState(() => _messages = messages);
      _subscription = widget.repository
          .watchTicketMessages(widget.ticketId)
          .listen(
            (rows) {
              if (mounted) setState(() => _messages = rows);
            },
            onError: (Object error) => _showError(
              error,
              'Yeni mesajlar alınamıyor. Bağlantınızı kontrol edin.',
            ),
          );
    } catch (error) {
      _showError(error, 'Mesajlar yüklenemedi. Tekrar deneyin.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showError(Object error, String fallback) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(userFacingError(error, fallback: fallback))),
    );
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    final file = _attachment;
    final bytes = _attachmentBytes;
    if (_sending || (text.isEmpty && file == null)) return;
    setState(() => _sending = true);
    String? uploadedPath;
    try {
      if (widget.onSendText case final send?) {
        await send(text);
      } else {
        if (file != null && bytes != null) {
          uploadedPath = await widget.repository.uploadTicketAttachment(
            ticketId: widget.ticketId,
            fileName: file.name,
            bytes: bytes,
            contentType: _contentType(file.name),
          );
        }
        await widget.repository.sendTicketMessage(
          ticketId: widget.ticketId,
          body: text,
          attachmentObjectPath: uploadedPath,
        );
      }
      _controller.clear();
      _attachment = null;
      _attachmentBytes = null;
    } catch (error) {
      if (uploadedPath != null) {
        try {
          await widget.repository.removeUnlinkedTicketAttachment(uploadedPath);
        } catch (_) {}
      }
      _showError(error, 'Mesaj gönderilemedi. Tekrar deneyin.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickAttachment() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.any);
      if (file == null) return;
      final bytes = await UploadPolicy.readFile(
        file,
        UploadPolicy.attachmentBytes,
      );
      if (!mounted) return;
      setState(() {
        _attachment = file;
        _attachmentBytes = bytes;
      });
    } catch (error) {
      _showError(error, 'Dosya seçilemedi. Tekrar deneyin.');
    }
  }

  Future<void> _openAttachment(String path) async {
    try {
      final url = await widget.repository.getTicketAttachmentUrl(path);
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (error) {
      _showError(error, 'Dosya açılamadı. Tekrar deneyin.');
    }
  }

  Future<void> _runAction() async {
    final navigator = Navigator.of(context);
    try {
      if (await widget.onAction!(context) && mounted) navigator.pop();
    } catch (error) {
      _showError(error, 'İşlem tamamlanamadı. Tekrar deneyin.');
    }
  }

  static String _contentType(String fileName) =>
      switch (fileName.split('.').last.toLowerCase()) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        'pdf' => 'application/pdf',
        'doc' => 'application/msword',
        'docx' =>
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'mp4' => 'video/mp4',
        'mov' => 'video/quicktime',
        'mp3' => 'audio/mpeg',
        'm4a' => 'audio/mp4',
        'txt' => 'text/plain',
        _ => 'application/octet-stream',
      };

  @override
  Widget build(BuildContext context) {
    final background = AppGlass.isDark(context)
        ? const Color(0xFF141312)
        : const Color(0xFFEEF2F6);
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleSpacing: 0,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: Icon(
            CupertinoIcons.chevron_back,
            color: AppGlass.textPrimary(context),
            semanticLabel: 'Geri',
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppGlass.textPrimary(context),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (widget.subtitle != null)
              Text(
                widget.subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppGlass.textMuted(context),
                  fontSize: 11,
                ),
              ),
          ],
        ),
        actions: [
          if (widget.actionLabel != null)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              onPressed: _runAction,
              child: Text(
                widget.actionLabel!,
                style: const TextStyle(color: Color(0xFFE11D48), fontSize: 13),
              ),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: AppGlass.dividerColor(context)),
        ),
      ),
      // The page shrinks with the keyboard, so the message box stays above it.
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _timeline(context)),
            if (widget.readOnlyNote != null)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  widget.readOnlyNote!,
                  style: TextStyle(
                    color: AppGlass.textMuted(context),
                    fontSize: 11,
                  ),
                ),
              )
            else
              _composer(context),
          ],
        ),
      ),
    );
  }

  Widget _timeline(BuildContext context) {
    if (_messages.isEmpty) {
      return Center(
        child: _loading
            ? const CircularProgressIndicator(strokeWidth: 2)
            : Text(
                'Mesajlaşmayı başlatın.',
                style: TextStyle(color: AppGlass.textMuted(context)),
              ),
      );
    }
    final now = DateTime.now();
    // Reversed so the newest message is at the bottom and always in view.
    return ListView.builder(
      reverse: true,
      padding: const EdgeInsets.all(16),
      itemCount: _messages.length,
      itemBuilder: (context, reversedIndex) =>
          _entry(context, _messages.length - 1 - reversedIndex, now),
    );
  }

  Widget _entry(BuildContext context, int index, DateTime now) {
    final message = _messages[index];
    final own = message['sender_id'] == _readerId;
    final ourSide =
        own || (widget.staffView && message['sender_is_staff'] == true);
    final day = messageDayLabel(_messages, index, now);
    final sender = messageSenderLabel(_messages, index, _readerId);
    final time = messageTimeLabel(_messages, index);
    final isDark = AppGlass.isDark(context);

    final Color bubble;
    final Color foreground;
    if (own && widget.staffView) {
      bubble = const Color(0xFFE11D48);
      foreground = Colors.white;
    } else if (own) {
      bubble = isDark ? const Color(0xFFF5F3F0) : const Color(0xFF1E293B);
      foreground = isDark ? const Color(0xFF141312) : Colors.white;
    } else if (ourSide) {
      bubble = isDark ? const Color(0xFF5B2333) : const Color(0xFFFBD5DE);
      foreground = AppGlass.textPrimary(context);
    } else {
      bubble = isDark ? const Color(0xFF292725) : Colors.white;
      foreground = AppGlass.textPrimary(context);
    }
    final body = message['body']?.toString().trim() ?? '';
    final attachment = message['attachment_object_path']?.toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (day != null)
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 6, bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: AppGlass.subtleSurface(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                day,
                style: TextStyle(
                  color: AppGlass.textSecondary(context),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        Align(
          alignment: ourSide ? Alignment.centerRight : Alignment.centerLeft,
          child: Padding(
            padding: EdgeInsets.only(bottom: time == null ? 4 : 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .76,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: bubble,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (sender != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(
                            sender,
                            style: TextStyle(
                              color: AppGlass.textSecondary(context),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (body.isNotEmpty)
                        Text(
                          body,
                          style: TextStyle(
                            color: foreground,
                            fontSize: 13.5,
                            height: 1.35,
                          ),
                        ),
                      if (attachment != null)
                        CupertinoButton(
                          padding: const EdgeInsets.only(top: 7),
                          minimumSize: Size.zero,
                          onPressed: () => _openAttachment(attachment),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.paperclip,
                                size: 14,
                                color: foreground,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                'Eki aç',
                                style: TextStyle(
                                  color: foreground,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                if (time != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6, top: 3),
                    child: Text(
                      time,
                      style: TextStyle(
                        color: AppGlass.textMuted(context),
                        fontSize: 10.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _composer(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_attachment != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  const Icon(
                    CupertinoIcons.paperclip,
                    color: Color(0xFFE11D48),
                    size: 15,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _attachment!.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppGlass.textSecondary(context),
                        fontSize: 11,
                      ),
                    ),
                  ),
                  CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    onPressed: _sending
                        ? null
                        : () => setState(() {
                            _attachment = null;
                            _attachmentBytes = null;
                          }),
                    child: Icon(
                      CupertinoIcons.xmark_circle_fill,
                      color: AppGlass.textMuted(context),
                      size: 17,
                      semanticLabel: 'Dosyayı kaldır',
                    ),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.onSendText == null) ...[
                CupertinoButton(
                  padding: const EdgeInsets.only(bottom: 9),
                  minimumSize: Size.zero,
                  onPressed: _sending ? null : _pickAttachment,
                  child: Icon(
                    CupertinoIcons.paperclip,
                    color: AppGlass.textSecondary(context),
                    size: 21,
                    semanticLabel: 'Dosya ekle',
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: CupertinoTextField(
                  controller: _controller,
                  placeholder: 'Mesajınızı yazın...',
                  minLines: 1,
                  maxLines: 5,
                  maxLength: UploadPolicy.messageCharacters,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.send,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(
                    color: AppGlass.textPrimary(context),
                    fontSize: 14.5,
                  ),
                  placeholderStyle: TextStyle(
                    color: AppGlass.textMuted(context),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: AppGlass.isDark(context)
                        ? const Color(0xFF292725)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  // Keeps the keyboard open for the next message.
                  onEditingComplete: () {},
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              CupertinoButton(
                padding: const EdgeInsets.only(bottom: 3),
                minimumSize: Size.zero,
                onPressed: _sending ? null : _send,
                child: const Icon(
                  CupertinoIcons.arrow_up_circle_fill,
                  color: Color(0xFFE11D48),
                  size: 36,
                  semanticLabel: 'Gönder',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
