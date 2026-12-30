import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'website_blurred_background.dart';

/// Shown instead of content that could not be loaded. [message] is read by
/// customers: never pass a raw error, it can contain the server address.
class LoadErrorView extends StatefulWidget {
  const LoadErrorView({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
    this.onSignOut,
  });

  final String title;
  final String message;
  final Future<void> Function() onRetry;
  final Future<void> Function()? onSignOut;

  @override
  State<LoadErrorView> createState() => _LoadErrorViewState();
}

class _LoadErrorViewState extends State<LoadErrorView> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            CupertinoIcons.exclamationmark_circle,
            color: Color(0xFFE11D48),
            size: 28,
          ),
          const SizedBox(height: 12),
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppGlass.textPrimary(context),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppGlass.textSecondary(context),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 18),
          CupertinoButton.filled(
            onPressed: _busy ? null : () => _run(widget.onRetry),
            child: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text(
                    'Yeniden dene',
                    style: TextStyle(color: Colors.white),
                  ),
          ),
          if (widget.onSignOut case final signOut?) ...[
            const SizedBox(height: 4),
            CupertinoButton(
              onPressed: _busy ? null : () => _run(signOut),
              child: Text(
                'Çıkış yap',
                style: TextStyle(
                  color: AppGlass.textSecondary(context),
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
