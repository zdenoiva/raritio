import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/utils/notification_text.dart';

RaritioNotification item(
  String type, {
  String binderId = '',
  String interestId = '',
  String transferToken = '',
}) {
  return RaritioNotification(
    id: 'n1',
    type: type,
    actorId: 'u1',
    actorNickname: 'Kamoš',
    binderId: binderId,
    binderName: 'Balík',
    cardId: 'c1',
    cardName: 'Gengar',
    interestId: interestId,
    body: '',
    transferToken: transferToken,
    createdAt: DateTime(2026, 12, 31),
    readAt: null,
  );
}

void main() {
  test('friend request opens the confirmation screen', () {
    expect(
      notificationTargetFor(item('friend_request')),
      NotificationTarget.friendRequests,
    );
  });

  test('accepted friend opens the friends list', () {
    expect(
      notificationTargetFor(item('friend_accepted')),
      NotificationTarget.friends,
    );
  });

  test('binder transfer with token opens the receive screen', () {
    expect(
      notificationTargetFor(item('binder_transfer', transferToken: 'tok')),
      NotificationTarget.transfer,
    );
    expect(
      notificationTargetFor(item('binder_transfer')),
      NotificationTarget.none,
    );
  });

  test('interests, answers and messages open the conversation', () {
    for (final type in ['interest', 'interest_answer', 'message']) {
      expect(
        notificationTargetFor(
          item(type, interestId: 'i1', binderId: 'b1'),
        ),
        NotificationTarget.interestThread,
        reason: type,
      );
    }
    expect(
      notificationTargetFor(item('message', binderId: 'b1')),
      NotificationTarget.binder,
      reason: 'without an interest id the binder is the best fallback',
    );
  });

  test('like opens the shared binder', () {
    expect(
      notificationTargetFor(
        item('like', binderId: 'b1', interestId: 'i1'),
      ),
      NotificationTarget.binder,
    );
    expect(notificationTargetFor(item('like')), NotificationTarget.none);
  });
}
