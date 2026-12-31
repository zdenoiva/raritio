import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/restore_account_policy.dart';

void main() {
  test('backup without a session leaves the account untouched', () {
    expect(
      decideRestoreAccount(
        backupRefreshToken: '',
        backupUserId: 'u1',
        currentUserId: 'u2',
        currentNickname: 'Peter',
      ),
      RestoreAccountDecision.notInBackup,
    );
  });

  test('restoring your own account does not touch the session', () {
    expect(
      decideRestoreAccount(
        backupRefreshToken: 'tok',
        backupUserId: 'u1',
        currentUserId: 'u1',
        currentNickname: 'Peter',
      ),
      RestoreAccountDecision.sameAccount,
    );
  });

  test('a phone without an established profile adopts the backup account', () {
    expect(
      decideRestoreAccount(
        backupRefreshToken: 'tok',
        backupUserId: 'u1',
        currentUserId: null,
      ),
      RestoreAccountDecision.adopt,
    );
    expect(
      decideRestoreAccount(
        backupRefreshToken: 'tok',
        backupUserId: 'u1',
        currentUserId: 'fresh',
        currentNickname: defaultProfileNickname,
      ),
      RestoreAccountDecision.adopt,
    );
  });

  test('a different named account is never replaced silently', () {
    expect(
      decideRestoreAccount(
        backupRefreshToken: 'tok',
        backupUserId: 'u1',
        currentUserId: 'u2',
        currentNickname: 'Peter',
      ),
      RestoreAccountDecision.askCurrent,
    );
  });
}
