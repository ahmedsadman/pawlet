import 'package:another_telephony/telephony.dart';

/// One message read from the device SMS inbox, reduced to the three fields the
/// import needs — which are also exactly the three that form the `sms_records`
/// dedup key.
class InboxMessage {
  const InboxMessage({
    required this.sender,
    required this.content,
    required this.timestamp,
  });

  final String sender;
  final String content;

  /// Epoch milliseconds the message was received.
  final int timestamp;
}

/// Reads the device SMS inbox. An interface so the import can be tested against
/// a canned list, with no platform channel in play.
abstract class InboxReader {
  /// Inbox messages received at or after [since] (epoch ms), or the whole inbox
  /// when it is null. Inclusive, so a message landing in the very millisecond
  /// the previous scan started is read again rather than skipped; the import's
  /// duplicate check absorbs the repeat.
  Future<List<InboxMessage>> read({int? since});
}

/// [InboxReader] backed by the telephony plugin's content-provider query.
///
/// Requires READ_SMS. A query failure throws rather than reading as an empty
/// inbox: an empty result would pass for a finished scan of zero messages and
/// move the last scan time forward over messages that were never read. The
/// import flow catches it and shows its generic "couldn't finish" sheet, so no
/// platform message reaches the user.
class TelephonyInboxReader implements InboxReader {
  TelephonyInboxReader({Telephony? telephony})
    : _telephony = telephony ?? Telephony.instance;

  final Telephony _telephony;

  @override
  Future<List<InboxMessage>> read({int? since}) async {
    final raw = await _telephony.getInboxSms(
      // Only the dedup-key columns: the query can return the whole inbox, so
      // every extra projection is paid per row.
      columns: const [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
      // Filtered by the content provider, so a "new messages only" pass never
      // carries the rest of the inbox across the platform channel.
      filter: since == null
          ? null
          : SmsFilter.where(SmsColumn.DATE).greaterThanOrEqualTo('$since'),
      sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.ASC)],
    );
    return [
      for (final m in raw)
        InboxMessage(
          sender: m.address ?? '',
          content: m.body ?? '',
          timestamp: m.date ?? 0,
        ),
    ];
  }
}
