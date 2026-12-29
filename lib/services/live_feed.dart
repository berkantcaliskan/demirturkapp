import 'dart:async';

import 'package:flutter/widgets.dart';

/// Keeps a list on screen in step with the server.
///
/// A realtime stream ends for good when its own reload fails, for example while
/// the phone is still reconnecting after a notification was tapped. This class
/// opens it again, and also reloads when the app returns to the foreground or a
/// push notification arrives.
class LiveFeed<T> {
  LiveFeed({
    required this.load,
    required this.watch,
    required this.onData,
    this.onError,
  });

  final Future<T> Function() load;

  /// Only tells that something changed; the data itself comes from [load].
  final Stream<Object?> Function() watch;
  final void Function(T data) onData;
  final void Function(Object error)? onError;

  static final _refreshRequests = StreamController<void>.broadcast();

  /// Reloads every open feed.
  static void refreshAll() => _refreshRequests.add(null);

  static Duration retryDelay(int failures) =>
      Duration(seconds: failures >= 5 ? 60 : 2 << failures);

  AppLifecycleListener? _lifecycle;
  StreamSubscription<void>? _requests;
  StreamSubscription<Object?>? _subscription;
  Timer? _resubscribe;
  Timer? _reload;
  Future<void>? _running;
  DateTime _subscribedAt = DateTime.now();
  int _streamFailures = 0;
  int _loadFailures = 0;
  bool _again = false;
  bool _closed = false;

  void start() {
    _lifecycle = AppLifecycleListener(onResume: _wake);
    _requests = _refreshRequests.stream.listen((_) => unawaited(refresh()));
    unawaited(refresh());
    _subscribe();
  }

  void dispose() {
    _closed = true;
    _lifecycle?.dispose();
    unawaited(_requests?.cancel());
    unawaited(_subscription?.cancel());
    _resubscribe?.cancel();
    _reload?.cancel();
  }

  /// Loads run one at a time, so an older answer never replaces a newer one. A
  /// request during a load repeats it, because that load may have missed the
  /// change.
  Future<void> refresh() {
    if (_closed) return Future.value();
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _run();
  }

  Future<void> _run() async {
    // Lets [refresh] store this future before anything can finish it.
    await Future<void>.value();
    do {
      _again = false;
      _reload?.cancel();
      try {
        final data = await load().timeout(const Duration(seconds: 20));
        if (_closed) break;
        _loadFailures = 0;
        onData(data);
      } catch (error) {
        if (_closed) break;
        _reload = Timer(
          retryDelay(_loadFailures++),
          () => unawaited(refresh()),
        );
        onError?.call(error);
      }
    } while (_again && !_closed);
    _running = null;
  }

  void _subscribe() {
    if (_closed) return;
    _subscribedAt = DateTime.now();
    _subscription = watch().listen(
      (_) => unawaited(refresh()),
      onError: (Object _) => _lostStream(),
      onDone: _lostStream,
    );
  }

  void _lostStream() {
    if (_closed || (_resubscribe?.isActive ?? false)) return;
    unawaited(_subscription?.cancel());
    _subscription = null;
    if (DateTime.now().difference(_subscribedAt) > const Duration(minutes: 1)) {
      _streamFailures = 0;
    }
    _resubscribe = Timer(retryDelay(_streamFailures++), _subscribe);
  }

  void _wake() {
    _loadFailures = 0;
    _streamFailures = 0;
    unawaited(refresh());
    if (_resubscribe?.isActive ?? false) {
      _resubscribe!.cancel();
      _subscribe();
    }
  }
}
