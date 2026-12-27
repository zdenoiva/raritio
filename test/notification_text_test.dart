import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/utils/notification_text.dart';

RaritioNotification _notification({
  String id = 'n1',
  String type = 'interest',
  String actor = 'Marek',
  String card = 'Charizard',
  String body = '',
  String binder = 'Moje karty',
  String interestId = 'i1',
  DateTime? createdAt,
  DateTime? readAt,
}) {
  return RaritioNotification(
    id: id,
    type: type,
    actorId: 'actor-1',
    actorNickname: actor,
    binderId: 'binder-1',
    binderName: binder,
    cardId: 'card-1',
    cardName: card,
    interestId: interestId,
    body: body,
    createdAt: createdAt ?? DateTime(2026, 12, 13, 10),
    readAt: readAt,
  );
}

void main() {
  test('describes interest events in Slovak', () {
    expect(
      notificationText(_notification()),
      'Marek má záujem o kartu „Charizard“',
    );
    expect(
      notificationText(_notification(type: 'message')),
      'Marek odpísal k záujmu o kartu „Charizard“',
    );
    expect(
      notificationText(_notification(type: 'interest_answer', body: 'accepted')),
      'Marek prijal tvoj záujem o kartu „Charizard“',
    );
    expect(
      notificationText(_notification(type: 'interest_answer', body: 'declined')),
      'Marek odmietol tvoj záujem o kartu „Charizard“',
    );
  });

  test('describes friend requests', () {
    expect(
      notificationText(_notification(type: 'friend_request')),
      'Marek si ťa chce pridať medzi kamošov',
    );
    expect(
      notificationText(_notification(type: 'friend_accepted')),
      'Marek prijal tvoje pozvanie medzi kamošov',
    );
  });

  test('aggregates likes for the same card', () {
    expect(likeText('Marek', 'Charizard', 1), contains('lajkol'));
    expect(
      likeText('Marek', 'Charizard', 3),
      'Marek a 2 ďalší lajkli tvoju kartu „Charizard“',
    );
    expect(
      likeText('Marek', 'Charizard', 7),
      'Marek a 6 ďalších lajkli tvoju kartu „Charizard“',
    );

    final entries = buildNotificationEntries([
      _notification(id: 'like-1', type: 'like'),
      _notification(id: 'like-2', type: 'like', actor: 'Jana'),
      _notification(id: 'interest-1', type: 'interest'),
      _notification(id: 'like-3', type: 'like', actor: 'Peter'),
    ]);

    expect(entries, hasLength(2));
    expect(entries.first.isLikeGroup, isTrue);
    expect(entries.first.ids, ['like-1', 'like-2', 'like-3']);
    expect(entries.first.title, contains('2 ďalší'));
    expect(entries.last.primary.isInterest, isTrue);
  });

  test('groups likes per card', () {
    final entries = buildNotificationEntries([
      RaritioNotification(
        id: 'a',
        type: 'like',
        actorId: '1',
        actorNickname: 'Marek',
        binderId: 'b1',
        binderName: 'Balík',
        cardId: 'card-1',
        cardName: 'Pikachu',
        interestId: '',
        body: '',
        createdAt: DateTime(2026, 12, 13, 10),
        readAt: null,
      ),
      RaritioNotification(
        id: 'b',
        type: 'like',
        actorId: '2',
        actorNickname: 'Jana',
        binderId: 'b1',
        binderName: 'Balík',
        cardId: 'card-2',
        cardName: 'Mew',
        interestId: '',
        body: '',
        createdAt: DateTime(2026, 12, 13, 9),
        readAt: null,
      ),
    ]);
    expect(entries, hasLength(2));
    expect(entries.every((entry) => !entry.isLikeGroup), isTrue);
  });

  test('binder transfer notification opens as received binder', () {
    final item = _notification(
      type: 'binder_transfer',
      actor: '',
      binder: 'Pikachu balík',
    );
    expect(item.isBinderTransfer, isTrue);
    expect(
      notificationText(item),
      'Máš prijatý balík „Pikachu balík“ — klikni a pridaj si ho medzi svoje balíky',
    );
    final entry = NotificationEntry(item);
    expect(entry.subtitle, '');
    expect(entry.title, contains('Pikachu balík'));
    final parsed = RaritioNotification.fromRow(<String, dynamic>{
      'notification_id': 'n9',
      'type': 'binder_transfer',
      'actor_id': null,
      'actor_nickname': '',
      'binder_name': 'Pikachu balík',
      'transfer_token': 'ABC123DEF456',
      'created_at': '2026-12-27T09:00:00Z',
    });
    expect(parsed.isBinderTransfer, isTrue);
    expect(parsed.transferToken, 'ABC123DEF456');
    expect(parsed.actorId, '');
  });

  test('formats notification age', () {
    final now = DateTime(2026, 12, 13, 12);
    expect(notificationAge(now.subtract(const Duration(seconds: 20)), now: now), 'teraz');
    expect(notificationAge(now.subtract(const Duration(minutes: 12)), now: now), 'pred 12 min');
    expect(notificationAge(now.subtract(const Duration(hours: 3)), now: now), 'pred 3 h');
    expect(notificationAge(now.subtract(const Duration(days: 1)), now: now), 'včera');
    expect(notificationAge(now.subtract(const Duration(days: 3)), now: now), 'pred 3 dňami');
  });
}
