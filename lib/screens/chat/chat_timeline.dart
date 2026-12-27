import '../../models/app_models.dart';

/// Labels around chat bubbles. Messages are ordered oldest first.

DateTime? _sentAt(Map<String, dynamic> message) =>
    DateTime.tryParse(message['created_at']?.toString() ?? '')?.toLocal();

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Name above a bubble. Null for the reader's own messages and when the
/// previous message came from the same person.
String? messageSenderLabel(
  List<Map<String, dynamic>> messages,
  int index,
  String? readerId,
) {
  final message = messages[index];
  final sender = message['sender_id'];
  if (sender == readerId) return null;
  if (index > 0 && messages[index - 1]['sender_id'] == sender) return null;
  final name = message['sender_name']?.toString().trim() ?? '';
  return name.isEmpty ? null : name;
}

/// "20:21" under the last message of each minute, otherwise null.
String? messageTimeLabel(List<Map<String, dynamic>> messages, int index) {
  final sent = _sentAt(messages[index]);
  if (sent == null) return null;
  final next = index + 1 < messages.length ? _sentAt(messages[index + 1]) : null;
  if (next != null &&
      _sameDay(sent, next) &&
      sent.hour == next.hour &&
      sent.minute == next.minute) {
    return null;
  }
  return '${sent.hour.toString().padLeft(2, '0')}:${sent.minute.toString().padLeft(2, '0')}';
}

/// Day above the first message of each day; the year only when it is not the
/// current one.
String? messageDayLabel(
  List<Map<String, dynamic>> messages,
  int index,
  DateTime now,
) {
  final sent = _sentAt(messages[index]);
  if (sent == null) return null;
  final previous = index > 0 ? _sentAt(messages[index - 1]) : null;
  if (previous != null && _sameDay(sent, previous)) return null;
  if (_sameDay(sent, now)) return 'Bugün';
  if (_sameDay(sent, DateTime(now.year, now.month, now.day - 1))) return 'Dün';
  final date = formatDate(sent);
  return sent.year == now.year ? date.replaceFirst(' ${sent.year}', '') : date;
}
