import 'package:raritio/services/shared_binder_service.dart';

/// One row of the in-app inbox. Likes for the same card are merged into one
/// row so ten hearts do not push everything else away.
class NotificationEntry {
  NotificationEntry(this.primary, [List<RaritioNotification>? likes])
    : likes = likes ?? const [];

  final RaritioNotification primary;
  final List<RaritioNotification> likes;

  bool get isLikeGroup => likes.length > 1;
  bool get isUnread =>
      isLikeGroup ? likes.any((item) => item.isUnread) : primary.isUnread;

  List<String> get ids =>
      isLikeGroup ? likes.map((item) => item.id).toList() : [primary.id];

  DateTime? get createdAt => primary.createdAt;

  String get title => isLikeGroup
      ? likeText(primary.actorNickname, primary.cardName, likes.length)
      : notificationText(primary);

  String get subtitle {
    if (primary.isFriendRequest ||
        primary.isFriendAccepted ||
        primary.isBinderTransfer) {
      return '';
    }
    return primary.binderName;
  }
}

List<NotificationEntry> buildNotificationEntries(
  List<RaritioNotification> items,
) {
  final buckets = <String, List<RaritioNotification>>{};
  for (final item in items) {
    if (!item.isLike) continue;
    buckets
        .putIfAbsent('${item.binderId}|${item.cardId}', () => [])
        .add(item);
  }

  final entries = <NotificationEntry>[];
  final seen = <String>{};
  for (final item in items) {
    if (!item.isLike) {
      entries.add(NotificationEntry(item));
      continue;
    }
    final key = '${item.binderId}|${item.cardId}';
    if (!seen.add(key)) continue;
    entries.add(NotificationEntry(item, buckets[key]));
  }
  return entries;
}

/// Where a tap on an inbox row should take the user.
enum NotificationTarget {
  friendRequests,
  friends,
  transfer,
  interestThread,
  binder,
  none,
}

/// Resolves the destination for every notification type. Friend requests go
/// straight to the screen where they can be accepted or declined.
NotificationTarget notificationTargetFor(RaritioNotification item) {
  if (item.isBinderTransfer) {
    return item.transferToken.isEmpty
        ? (item.binderId.isNotEmpty ? NotificationTarget.binder : NotificationTarget.none)
        : NotificationTarget.transfer;
  }
  if (item.isFriendRequest) return NotificationTarget.friendRequests;
  if (item.isFriendAccepted) return NotificationTarget.friends;
  if (item.isLike) {
    return item.binderId.isNotEmpty
        ? NotificationTarget.binder
        : NotificationTarget.none;
  }
  if (item.interestId.isNotEmpty) return NotificationTarget.interestThread;
  if (item.binderId.isNotEmpty) return NotificationTarget.binder;
  return NotificationTarget.none;
}

String notificationText(RaritioNotification item) {
  final actor = item.actorNickname.isEmpty ? 'Hráč' : item.actorNickname;
  final card = _cardLabel(item.cardName);
  return switch (item.type) {
    'like' => likeText(actor, item.cardName, 1),
    'interest' => '$actor má záujem o kartu $card',
    'message' => '$actor odpísal k záujmu o kartu $card',
    'interest_answer' => item.body == 'accepted'
        ? '$actor prijal tvoj záujem o kartu $card'
        : '$actor odmietol tvoj záujem o kartu $card',
    'friend_request' => '$actor si ťa chce pridať medzi kamošov',
    'friend_accepted' => '$actor prijal tvoje pozvanie medzi kamošov',
    'binder_transfer' => item.binderName.trim().isEmpty
        ? 'Máš prijatý balík — klikni a pridaj si ho medzi svoje balíky'
        : 'Máš prijatý balík „${item.binderName.trim()}“ — klikni a pridaj si ho medzi svoje balíky',
    _ => '$actor · nová udalosť',
  };
}

String likeText(String actor, String cardName, int count) {
  final card = _cardLabel(cardName);
  final name = actor.isEmpty ? 'Hráč' : actor;
  if (count <= 1) return '$name lajkol tvoju kartu $card';
  final others = count - 1;
  final word = others <= 4 ? 'ďalší' : 'ďalších';
  return '$name a $others $word lajkli tvoju kartu $card';
}

String _cardLabel(String cardName) {
  final name = cardName.trim();
  return name.isEmpty ? 'bez názvu' : '„$name“';
}

/// Short, human age of an event. Written for a compact inbox row.
String notificationAge(DateTime? created, {DateTime? now}) {
  if (created == null) return '';
  final moment = now ?? DateTime.now();
  final diff = moment.difference(created);
  if (diff.inSeconds < 60) return 'teraz';
  if (diff.inMinutes < 60) return 'pred ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'pred ${diff.inHours} h';
  if (diff.inDays == 1) return 'včera';
  if (diff.inDays < 7) return 'pred ${diff.inDays} dňami';
  final local = created.toLocal();
  return '${local.day}. ${local.month}.';
}
