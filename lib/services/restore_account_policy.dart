/// The nickname every freshly created anonymous profile gets before the user
/// picks their own. A profile with this nickname is not treated as an
/// established account when a backup is restored.
const String defaultProfileNickname = 'Raritio hráč';

/// What a restore should do with the anonymous Supabase account stored in the
/// backup. Nickname, friend code, friends and shared binders live under that
/// account, not in the local state.
enum RestoreAccountDecision {
  /// The backup has no usable account session (very old backup).
  notInBackup,

  /// This phone is already signed in to the same account as the backup.
  sameAccount,

  /// This phone has no established account yet, so the backup's session can
  /// be adopted without asking.
  adopt,

  /// This phone already has a different named account. Never replace it
  /// silently: Supabase rotates refresh tokens, so adopting another account's
  /// session signs the original phone out later. The user decides.
  askCurrent,
}

RestoreAccountDecision decideRestoreAccount({
  required String backupRefreshToken,
  required String backupUserId,
  String? currentUserId,
  String? currentNickname,
}) {
  if (backupRefreshToken.trim().isEmpty) {
    return RestoreAccountDecision.notInBackup;
  }
  if (currentUserId != null &&
      currentUserId.isNotEmpty &&
      backupUserId.isNotEmpty &&
      currentUserId == backupUserId) {
    return RestoreAccountDecision.sameAccount;
  }
  final name = (currentNickname ?? '').trim();
  final hasOwnAccount =
      name.isNotEmpty && name != defaultProfileNickname;
  return hasOwnAccount
      ? RestoreAccountDecision.askCurrent
      : RestoreAccountDecision.adopt;
}
