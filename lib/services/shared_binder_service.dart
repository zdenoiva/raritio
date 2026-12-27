import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

class RaritioProfile {
  const RaritioProfile({
    required this.id,
    required this.nickname,
    required this.friendCode,
    this.countryCode = '',
    this.discoverable = false,
    this.lastActiveAt,
  });

  final String id;
  final String nickname;
  final String friendCode;
  final String countryCode;
  final bool discoverable;
  final DateTime? lastActiveAt;

  factory RaritioProfile.fromRow(Map<String, dynamic> row) {
    return RaritioProfile(
      id: row['id']?.toString() ?? '',
      nickname: row['nickname']?.toString() ?? 'Raritio hráč',
      friendCode: row['friend_code']?.toString() ?? '',
      countryCode: (row['country_code']?.toString() ?? '').toUpperCase(),
      discoverable: row['discoverable'] == true,
      lastActiveAt: DateTime.tryParse(row['last_active_at']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'nickname': nickname,
      'friendCode': friendCode,
      'countryCode': countryCode,
      'discoverable': discoverable,
      'lastActiveAt': lastActiveAt?.toUtc().toIso8601String() ?? '',
    };
  }
}

class FriendProfile {
  const FriendProfile({
    required this.id,
    required this.nickname,
    required this.friendCode,
    this.countryCode = '',
  });

  final String id;
  final String nickname;
  final String friendCode;
  final String countryCode;

  factory FriendProfile.fromRow(Map<String, dynamic> row) {
    return FriendProfile(
      id: row['friend_id']?.toString() ?? row['id']?.toString() ?? '',
      nickname: row['nickname']?.toString() ?? 'Kamoš',
      friendCode: row['friend_code']?.toString() ?? '',
      countryCode: (row['country_code']?.toString() ?? '').toUpperCase(),
    );
  }
}

class PlayerSuggestion {
  const PlayerSuggestion({
    required this.id,
    required this.nickname,
    required this.countryCode,
    required this.sharedBinderCount,
    required this.source,
    this.isFriend = false,
    this.requestPending = false,
  });

  final String id;
  final String nickname;
  final String countryCode;
  final int sharedBinderCount;
  final String source;
  final bool isFriend;
  final bool requestPending;

  factory PlayerSuggestion.fromRow(Map<String, dynamic> row) {
    return PlayerSuggestion(
      id: row['id']?.toString() ?? '',
      nickname: row['nickname']?.toString() ?? 'Hráč',
      countryCode: (row['country_code']?.toString() ?? '').toUpperCase(),
      sharedBinderCount:
          int.tryParse(row['shared_binder_count']?.toString() ?? '') ?? 0,
      source: row['source']?.toString() ?? '',
      isFriend: row['is_friend'] == true,
      requestPending: row['request_pending'] == true,
    );
  }
}

class FriendRequest {
  const FriendRequest({
    required this.id,
    required this.fromId,
    required this.nickname,
    required this.countryCode,
    required this.createdAt,
  });

  final String id;
  final String fromId;
  final String nickname;
  final String countryCode;
  final DateTime? createdAt;

  factory FriendRequest.fromRow(Map<String, dynamic> row) {
    return FriendRequest(
      id: row['id']?.toString() ?? '',
      fromId: row['from_id']?.toString() ?? '',
      nickname: row['nickname']?.toString() ?? 'Hráč',
      countryCode: (row['country_code']?.toString() ?? '').toUpperCase(),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? ''),
    );
  }
}

class SharedBinderSummary {
  const SharedBinderSummary({
    required this.id,
    required this.ownerId,
    required this.ownerNickname,
    required this.name,
    required this.cardCount,
    required this.totalValue,
    required this.updatedAt,
    required this.shareToken,
    required this.isActive,
    required this.isOwner,
    this.coverImages = const [],
  });

  final String id;
  final String ownerId;
  final String ownerNickname;
  final String name;
  final int cardCount;
  final double totalValue;
  final DateTime? updatedAt;
  final String shareToken;
  final bool isActive;
  final bool isOwner;
  final List<String> coverImages;

  factory SharedBinderSummary.fromRow(
    Map<String, dynamic> row, {
    required String currentUserId,
  }) {
    final ownerId = row['owner_id']?.toString() ?? '';
    final coverImages = <String>[];
    final snapshot = row['snapshot'];
    if (snapshot is Map) {
      final cards = snapshot['cards'];
      if (cards is List) {
        for (final rawCard in cards) {
          if (rawCard is! Map) continue;
          final uri = rawCard['imageUri']?.toString() ?? '';
          if (uri.startsWith('http') && !coverImages.contains(uri)) {
            coverImages.add(uri);
            if (coverImages.length >= 3) break;
          }
        }
      }
    }
    return SharedBinderSummary(
      id: row['id']?.toString() ?? '',
      ownerId: ownerId,
      ownerNickname: row['owner_nickname']?.toString() ?? 'Raritio hráč',
      name: row['name']?.toString() ?? 'Balík',
      cardCount: int.tryParse(row['card_count']?.toString() ?? '') ?? 0,
      totalValue: double.tryParse(row['total_value']?.toString() ?? '') ?? 0.0,
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? ''),
      shareToken: row['share_token']?.toString() ?? '',
      isActive: row['is_active'] != false,
      isOwner: ownerId == currentUserId,
      coverImages: coverImages,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'ownerId': ownerId,
      'ownerNickname': ownerNickname,
      'name': name,
      'cardCount': cardCount,
      'totalValue': totalValue,
      'updatedAt': updatedAt?.toUtc().toIso8601String() ?? '',
      'shareToken': shareToken,
      'isActive': isActive,
      'isOwner': isOwner,
      'coverImages': coverImages,
    };
  }
}

class SharedBinderData {
  const SharedBinderData({required this.summary, required this.snapshot});

  final SharedBinderSummary summary;
  final Map<String, dynamic> snapshot;
}

/// Preview of a private binder transfer ("Poslať balík"). It has no sender
/// information on purpose.
class BinderTransferPreview {
  const BinderTransferPreview({
    required this.token,
    required this.name,
    required this.snapshot,
    required this.cardCount,
    required this.totalValue,
    this.expiresAt,
  });

  final String token;
  final String name;
  final Map<String, dynamic> snapshot;
  final int cardCount;
  final double totalValue;
  final DateTime? expiresAt;
}

class CardLike {
  const CardLike({required this.count, required this.likedByMe});

  final int count;
  final bool likedByMe;
}

/// How many people want a card and whether the current user already asked.
class InterestMarker {
  const InterestMarker({
    required this.cardId,
    required this.seekerCount,
    required this.pendingCount,
    this.myStatus = '',
    this.myInterestId = '',
  });

  final String cardId;
  final int seekerCount;
  final int pendingCount;
  final String myStatus;
  final String myInterestId;

  bool get hasMyInterest => myStatus.isNotEmpty;
  bool get isAccepted => myStatus == 'accepted';

  factory InterestMarker.fromRow(Map<String, dynamic> row) {
    return InterestMarker(
      cardId: row['card_id']?.toString() ?? '',
      seekerCount: int.tryParse(row['seeker_count']?.toString() ?? '') ?? 0,
      pendingCount: int.tryParse(row['pending_count']?.toString() ?? '') ?? 0,
      myStatus: row['my_status']?.toString() ?? '',
      myInterestId: row['my_interest_id']?.toString() ?? '',
    );
  }
}

/// One "Mám záujem" conversation about a single card.
class CardInterest {
  const CardInterest({
    required this.id,
    required this.binderId,
    required this.binderName,
    required this.cardId,
    required this.cardName,
    required this.status,
    required this.isOwner,
    required this.counterpartId,
    required this.counterpartNickname,
    required this.lastMessage,
    required this.lastMessageAt,
    required this.createdAt,
    required this.unreadCount,
  });

  final String id;
  final String binderId;
  final String binderName;
  final String cardId;
  final String cardName;
  final String status;
  final bool isOwner;
  final String counterpartId;
  final String counterpartNickname;
  final String lastMessage;
  final DateTime? lastMessageAt;
  final DateTime? createdAt;
  final int unreadCount;

  bool get isOpen => status == 'open';
  bool get isAccepted => status == 'accepted';
  bool get isDeclined => status == 'declined';

  String get statusLabel {
    if (isAccepted) return 'Prijaté';
    if (isDeclined) return 'Odmietnuté';
    return isOwner ? 'Čaká na odpoveď' : 'Čaká na odpoveď';
  }

  factory CardInterest.fromRow(
    Map<String, dynamic> row, {
    String binderId = '',
    String binderName = '',
    bool? isOwner,
  }) {
    final owner = isOwner ?? row['is_owner'] == true;
    final ownerId = row['owner_id']?.toString() ?? '';
    final seekerId = row['seeker_id']?.toString() ?? '';
    final ownerNickname = row['owner_nickname']?.toString() ?? '';
    final seekerNickname = row['seeker_nickname']?.toString() ?? '';
    return CardInterest(
      id: row['interest_id']?.toString() ?? '',
      binderId: row['binder_id']?.toString() ?? binderId,
      binderName: row['binder_name']?.toString() ?? binderName,
      cardId: row['card_id']?.toString() ?? '',
      cardName: row['card_name']?.toString() ?? 'Karta',
      status: row['status']?.toString() ?? 'open',
      isOwner: owner,
      counterpartId:
          row['counterpart_id']?.toString() ??
          (owner ? seekerId : ownerId),
      counterpartNickname:
          row['counterpart_nickname']?.toString() ??
          (owner ? seekerNickname : ownerNickname).trim(),
      lastMessage: row['last_message']?.toString() ?? '',
      lastMessageAt: DateTime.tryParse(
        row['last_message_at']?.toString() ?? '',
      ),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? ''),
      unreadCount: int.tryParse(row['unread_count']?.toString() ?? '') ?? 0,
    );
  }
}

class InterestMessage {
  const InterestMessage({
    required this.id,
    required this.senderId,
    required this.senderNickname,
    required this.body,
    required this.createdAt,
    required this.isMine,
  });

  final String id;
  final String senderId;
  final String senderNickname;
  final String body;
  final DateTime? createdAt;
  final bool isMine;

  factory InterestMessage.fromRow(Map<String, dynamic> row) {
    return InterestMessage(
      id: row['message_id']?.toString() ?? '',
      senderId: row['sender_id']?.toString() ?? '',
      senderNickname: row['sender_nickname']?.toString() ?? 'Hráč',
      body: row['body']?.toString() ?? '',
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? ''),
      isMine: row['is_mine'] == true,
    );
  }
}

/// One in-app event: like, interest, message, answer or friend request.
class RaritioNotification {
  const RaritioNotification({
    required this.id,
    required this.type,
    this.transferToken = '',
    required this.actorId,
    required this.actorNickname,
    required this.binderId,
    required this.binderName,
    required this.cardId,
    required this.cardName,
    required this.interestId,
    required this.body,
    required this.createdAt,
    required this.readAt,
  });

  final String id;
  final String type;
  final String actorId;
  final String actorNickname;
  final String binderId;
  final String binderName;
  final String cardId;
  final String cardName;
  final String interestId;
  final String body;
  final String transferToken;
  final DateTime? createdAt;
  final DateTime? readAt;

  bool get isUnread => readAt == null;
  bool get isLike => type == 'like';
  bool get isInterest => type == 'interest';
  bool get isMessage => type == 'message';
  bool get isAnswer => type == 'interest_answer';
  bool get isFriendRequest => type == 'friend_request';
  bool get isFriendAccepted => type == 'friend_accepted';
  bool get isBinderTransfer => type == 'binder_transfer';

  factory RaritioNotification.fromRow(Map<String, dynamic> row) {
    return RaritioNotification(
      id: row['notification_id']?.toString() ?? '',
      type: row['type']?.toString() ?? '',
      actorId: row['actor_id']?.toString() ?? '',
      actorNickname: row['actor_nickname']?.toString() ?? 'Hráč',
      binderId: row['binder_id']?.toString() ?? '',
      binderName: row['binder_name']?.toString() ?? '',
      cardId: row['card_id']?.toString() ?? '',
      cardName: row['card_name']?.toString() ?? '',
      interestId: row['interest_id']?.toString() ?? '',
      body: row['body']?.toString() ?? '',
      transferToken: row['transfer_token']?.toString() ?? '',
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? ''),
      readAt: DateTime.tryParse(row['read_at']?.toString() ?? ''),
    );
  }
}

class SharedBinderService {
  final SupabaseClient _client = Supabase.instance.client;
  final Random _random = Random.secure();

  Future<void> _ensureAuth() async {
    if (_client.auth.currentUser != null) return;
    try {
      await _client.auth.signInAnonymously();
    } catch (e) {
      throw Exception(
        'Nepodarilo sa prihlásiť. V Supabase zapni Anonymous sign-ins v Authentication → Providers.',
      );
    }
  }

  String get _currentUserId {
    final id = _client.auth.currentUser?.id ?? '';
    if (id.isEmpty) {
      throw Exception('Chýba prihlásenie do Raritio účtu.');
    }
    return id;
  }

  /// Anonymous, non-blocking theme telemetry for the hidden statistics.
  /// It never creates a profile; it only updates an existing one.
  Future<void> updateTheme(String theme) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    final allowed = {'classic', 'poke', 'magic', 'stone', 'glass'};
    final value = allowed.contains(theme) ? theme : 'classic';
    try {
      await _client
          .from('profiles')
          .update({
            'theme': value,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', user.id);
    } catch (_) {
      // Theme stats are best-effort and must never affect the UI.
    }
  }

  Future<RaritioProfile?> getProfile() async {
    await _ensureAuth();
    final row = await _client
        .from('profiles')
        .select()
        .eq('id', _currentUserId)
        .maybeSingle();
    if (row == null) return null;
    return RaritioProfile.fromRow(Map<String, dynamic>.from(row));
  }

  Future<RaritioProfile> ensureProfile({
    String? nickname,
    String? countryCode,
    bool? discoverable,
  }) async {
    await _ensureAuth();
    final existing = await getProfile();
    final normalizedCountry = _normalizeCountry(countryCode);
    if (existing != null) {
      if ((nickname != null && nickname.trim().isNotEmpty) ||
          countryCode != null ||
          discoverable != null) {
        return saveProfile(
          nickname: (nickname?.trim().isNotEmpty == true)
              ? nickname!.trim()
              : existing.nickname,
          countryCode: countryCode ?? existing.countryCode,
          discoverable: discoverable ?? existing.discoverable,
        );
      }
      return existing;
    }

    final finalNickname = (nickname?.trim().isNotEmpty == true)
        ? nickname!.trim()
        : 'Raritio hráč';

    for (var attempt = 0; attempt < 8; attempt++) {
      final code = _newFriendCode();
      try {
        final row = await _client
            .from('profiles')
            .insert({
              'id': _currentUserId,
              'nickname': finalNickname,
              'friend_code': code,
              'country_code': normalizedCountry.isEmpty
                  ? null
                  : normalizedCountry,
              'discoverable': discoverable ?? false,
              'last_active_at': DateTime.now().toUtc().toIso8601String(),
            })
            .select()
            .single();
        return RaritioProfile.fromRow(Map<String, dynamic>.from(row));
      } on PostgrestException catch (e) {
        if (e.code == '23505') continue;
        rethrow;
      }
    }
    throw Exception('Nepodarilo sa vytvoriť unikátny friend kód.');
  }

  Future<RaritioProfile> saveProfile({
    required String nickname,
    String? countryCode,
    bool? discoverable,
  }) async {
    await _ensureAuth();
    final trimmedNickname = nickname.trim();
    if (trimmedNickname.isEmpty) {
      throw Exception('Prezývka nemôže byť prázdna.');
    }
    final normalizedCountry = _normalizeCountry(countryCode);
    final update = <String, dynamic>{
      'nickname': trimmedNickname,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
      if (normalizedCountry.isNotEmpty) 'country_code': normalizedCountry,
      if (discoverable != null) 'discoverable': discoverable,
    };
    final row = await _client
        .from('profiles')
        .update(update)
        .eq('id', _currentUserId)
        .select()
        .single();
    await _client
        .from('shared_binders')
        .update({'owner_nickname': trimmedNickname})
        .eq('owner_id', _currentUserId);
    return RaritioProfile.fromRow(Map<String, dynamic>.from(row));
  }

  String _normalizeCountry(String? value) {
    final code = (value ?? '').trim().toUpperCase();
    return RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : '';
  }

  Future<void> touchProfile() async {
    await _ensureAuth();
    try {
      await _client.rpc('touch_profile');
    } catch (_) {
      // Presence is optional and must not block the shared screen.
    }
  }

  Future<List<PlayerSuggestion>> searchPlayers(String query) async {
    await _ensureAuth();
    final cleaned = query.trim();
    if (cleaned.length < 2) return const [];
    final data = await _client.rpc(
      'search_players',
      params: {'p_query': cleaned, 'p_limit': 20},
    );
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => PlayerSuggestion.fromRow(Map<String, dynamic>.from(row)))
        .where((player) => player.id.isNotEmpty)
        .toList();
  }

  Future<List<PlayerSuggestion>> getPlayerSuggestions({int limit = 10}) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'get_player_suggestions',
      params: {'p_limit': limit},
    );
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => PlayerSuggestion.fromRow(Map<String, dynamic>.from(row)))
        .where((player) => player.id.isNotEmpty)
        .toList();
  }

  Future<List<FriendRequest>> getFriendRequests() async {
    await _ensureAuth();
    final data = await _client.rpc('get_friend_requests');
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => FriendRequest.fromRow(Map<String, dynamic>.from(row)))
        .where((request) => request.id.isNotEmpty)
        .toList();
  }

  Future<String> sendFriendRequest(String userId) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'send_friend_request',
      params: {'p_user_id': userId},
    );
    return (data ?? 'pending').toString();
  }

  Future<void> respondFriendRequest(String requestId, bool accept) async {
    await _ensureAuth();
    await _client.rpc(
      'respond_friend_request',
      params: {'p_request_id': requestId, 'p_accept': accept},
    );
  }

  Future<void> blockPlayer(String userId) async {
    await _ensureAuth();
    await _client.rpc('block_player', params: {'p_user_id': userId});
  }

  Future<void> unblockPlayer(String userId) async {
    await _ensureAuth();
    await _client.rpc('unblock_player', params: {'p_user_id': userId});
  }

  Future<void> deleteAccount() async {
    await _ensureAuth();
    await _client.rpc('delete_my_account');
    await _client.auth.signOut();
  }

  Future<List<FriendProfile>> getFriends() async {
    await _ensureAuth();
    final data = await _client.rpc('get_friends');
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => FriendProfile.fromRow(Map<String, dynamic>.from(row)))
        .where((friend) => friend.id.isNotEmpty)
        .toList();
  }

  Future<FriendProfile> addFriendByCode(String code) async {
    await _ensureAuth();
    final cleaned = code.trim();
    if (cleaned.isEmpty) throw Exception('Zadaj friend kód.');
    final data = await _client.rpc(
      'add_friend_by_code',
      params: {'p_code': cleaned},
    );
    if (data is List && data.isNotEmpty && data.first is Map) {
      return FriendProfile.fromRow(
        Map<String, dynamic>.from(data.first as Map),
      );
    }
    throw Exception('Kamoša sa nepodarilo pridať.');
  }

  Future<void> removeFriend(String friendId) async {
    await _ensureAuth();
    await _client
        .from('friendships')
        .delete()
        .eq('user_id', _currentUserId)
        .eq('friend_id', friendId);
  }

  Future<List<SharedBinderSummary>> getSharedWithMe() async {
    await _ensureAuth();
    final rows = await _client
        .from('shared_binders')
        .select(
          'id, owner_id, owner_nickname, name, snapshot, card_count, '
          'total_value, is_active, updated_at',
        )
        .eq('is_active', true)
        .neq('owner_id', _currentUserId)
        .order('updated_at', ascending: false);
    return rows
        .map(
          (row) => SharedBinderSummary.fromRow(
            Map<String, dynamic>.from(row),
            currentUserId: _currentUserId,
          ),
        )
        .where((item) => item.id.isNotEmpty)
        .toList();
  }

  Future<List<SharedBinderSummary>> getMySharedBinders() async {
    await _ensureAuth();
    dynamic rows;
    try {
      rows = await _client.rpc('get_my_shared_binders');
    } catch (_) {
      // Older deployments do not have the owner-only token RPC yet.
      rows = await _client
          .from('shared_binders')
          .select()
          .eq('owner_id', _currentUserId)
          .eq('is_active', true)
          .order('updated_at', ascending: false);
    }
    final list = rows is List ? rows : const [];
    return list
        .map(
          (row) => SharedBinderSummary.fromRow(
            Map<String, dynamic>.from(row),
            currentUserId: _currentUserId,
          ),
        )
        .where((item) => item.id.isNotEmpty)
        .toList();
  }

  Future<String> _loadMyBinderToken(String sharedId) async {
    try {
      final token = await _client.rpc(
        'get_my_shared_binder_token',
        params: {'p_binder_id': sharedId},
      );
      return token?.toString() ?? '';
    } catch (_) {
      try {
        final row = await _client
            .from('shared_binders')
            .select('share_token')
            .eq('id', sharedId)
            .eq('owner_id', _currentUserId)
            .maybeSingle();
        return row?['share_token']?.toString() ?? '';
      } catch (_) {
        return '';
      }
    }
  }

  Future<SharedBinderData> getSharedBinder(String id) async {
    await _ensureAuth();
    final row = await _client
        .from('shared_binders')
        .select(
          'id, owner_id, owner_nickname, name, snapshot, card_count, '
          'total_value, is_active, updated_at',
        )
        .eq('id', id)
        .maybeSingle();
    if (row == null) {
      throw Exception('Balík už nie je dostupný.');
    }
    final map = Map<String, dynamic>.from(row);
    if (map['owner_id']?.toString() == _currentUserId) {
      map['share_token'] = await _loadMyBinderToken(id);
    }
    final snapshot = map['snapshot'];
    return SharedBinderData(
      summary: SharedBinderSummary.fromRow(map, currentUserId: _currentUserId),
      snapshot: snapshot is Map
          ? Map<String, dynamic>.from(snapshot)
          : <String, dynamic>{},
    );
  }

  Future<SharedBinderSummary> shareBinder({
    String? sharedId,
    required String name,
    required Map<String, dynamic> snapshot,
    required int cardCount,
    required double totalValue,
    String? existingToken,
  }) async {
    await _ensureAuth();
    final profile = await ensureProfile();
    final token = (existingToken?.trim().isNotEmpty == true)
        ? existingToken!.trim()
        : _newShareToken();

    if (sharedId != null && sharedId.isNotEmpty) {
      final updated = await _client
          .from('shared_binders')
          .update({
            'owner_nickname': profile.nickname,
            'name': name,
            'snapshot': snapshot,
            'card_count': cardCount,
            'total_value': totalValue,
            'is_active': true,
          })
          .eq('id', sharedId)
          .eq('owner_id', _currentUserId)
          .select(
            'id, owner_id, owner_nickname, name, card_count, total_value, '
            'is_active, updated_at',
          )
          .maybeSingle();
      if (updated != null) {
        final map = Map<String, dynamic>.from(updated);
        var savedToken = existingToken?.trim() ?? '';
        if (savedToken.isEmpty) {
          savedToken = await _loadMyBinderToken(sharedId);
          if (savedToken.isEmpty) savedToken = token;
        }
        map['share_token'] = savedToken;
        return SharedBinderSummary.fromRow(map, currentUserId: _currentUserId);
      }
    }

    for (var attempt = 0; attempt < 8; attempt++) {
      final actualToken = attempt == 0 ? token : _newShareToken();
      try {
        final row = await _client
            .from('shared_binders')
            .insert({
              'owner_id': _currentUserId,
              'owner_nickname': profile.nickname,
              'name': name,
              'snapshot': snapshot,
              'card_count': cardCount,
              'total_value': totalValue,
              'share_token': actualToken,
              'is_active': true,
            })
            .select(
              'id, owner_id, owner_nickname, name, card_count, total_value, '
              'is_active, updated_at',
            )
            .single();
        final map = Map<String, dynamic>.from(row);
        map['share_token'] = actualToken;
        return SharedBinderSummary.fromRow(map, currentUserId: _currentUserId);
      } on PostgrestException catch (e) {
        if (e.code == '23505') continue;
        rethrow;
      }
    }
    throw Exception('Nepodarilo sa vytvoriť zdieľanie.');
  }

  Future<void> syncSharedBinder({
    required String sharedId,
    required String name,
    required Map<String, dynamic> snapshot,
    required int cardCount,
    required double totalValue,
  }) async {
    await _ensureAuth();
    await _client
        .from('shared_binders')
        .update({
          'name': name,
          'snapshot': snapshot,
          'card_count': cardCount,
          'total_value': totalValue,
          'is_active': true,
        })
        .eq('id', sharedId)
        .eq('owner_id', _currentUserId)
        .select('id')
        .maybeSingle();

    // A card removed from the owner's binder must not keep orphaned likes.
    try {
      final rawCards = snapshot['cards'];
      final cardIds = rawCards is List
          ? rawCards
                .whereType<Map>()
                .map((card) => card['id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toList()
          : <String>[];
      await _client.rpc(
        'prune_shared_card_likes',
        params: {'p_binder_id': sharedId, 'p_card_ids': cardIds},
      );
    } catch (_) {
      // Likes cleanup is best-effort; snapshot sync itself must not fail.
    }
  }

  Future<Set<String>> getSharedBinderFriendIds(String sharedId) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'get_shared_binder_friend_ids',
      params: {'p_binder_id': sharedId},
    );
    if (data is! List) return <String>{};
    return data
        .whereType<Map>()
        .map((row) => row['friend_id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();
  }

  Future<void> setSharedBinderFriends(
    String sharedId,
    Iterable<String> friendIds,
  ) async {
    await _ensureAuth();
    await _client.rpc(
      'set_shared_binder_friends',
      params: {'p_binder_id': sharedId, 'p_friend_ids': friendIds.toList()},
    );
  }

  Future<Map<String, CardLike>> getCardLikes(String sharedId) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'get_shared_binder_likes',
      params: {'p_binder_id': sharedId},
    );
    if (data is! List) return <String, CardLike>{};
    final likes = <String, CardLike>{};
    for (final raw in data) {
      if (raw is! Map) continue;
      final cardId = raw['card_id']?.toString() ?? '';
      if (cardId.isEmpty) continue;
      likes[cardId] = CardLike(
        count: int.tryParse(raw['like_count']?.toString() ?? '') ?? 0,
        likedByMe: raw['liked_by_me'] == true,
      );
    }
    return likes;
  }

  Future<CardLike> toggleCardLike(String sharedId, String cardId) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'toggle_card_like',
      params: {'p_binder_id': sharedId, 'p_card_id': cardId},
    );
    if (data is List && data.isNotEmpty && data.first is Map) {
      final row = Map<String, dynamic>.from(data.first as Map);
      return CardLike(
        count: int.tryParse(row['like_count']?.toString() ?? '') ?? 0,
        likedByMe: row['liked_by_me'] == true,
      );
    }
    return const CardLike(count: 0, likedByMe: false);
  }

  /// Interest markers keyed by card id. Missing when the Supabase migration
  /// has not been applied yet, so callers must treat the result as optional.
  Future<Map<String, InterestMarker>> getInterestMarkers(String binderId) async {
    await _ensureAuth();
    try {
      final data = await _client.rpc(
        'get_shared_binder_interest_markers',
        params: {'p_binder_id': binderId},
      );
      if (data is! List) return <String, InterestMarker>{};
      final markers = <String, InterestMarker>{};
      for (final raw in data) {
        if (raw is! Map) continue;
        final marker = InterestMarker.fromRow(Map<String, dynamic>.from(raw));
        if (marker.cardId.isEmpty) continue;
        markers[marker.cardId] = marker;
      }
      return markers;
    } catch (_) {
      return <String, InterestMarker>{};
    }
  }

  Future<CardInterest?> sendCardInterest({
    required String binderId,
    required String cardId,
    required String cardName,
    String message = '',
  }) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'send_card_interest',
      params: {
        'p_binder_id': binderId,
        'p_card_id': cardId,
        'p_card_name': cardName,
        'p_message': message.trim(),
      },
    );
    if (data is List && data.isNotEmpty && data.first is Map) {
      final row = Map<String, dynamic>.from(data.first as Map);
      return CardInterest.fromRow({
        'interest_id': row['interest_id'],
        'status': row['interest_status'],
        'card_id': cardId,
        'card_name': cardName,
      }, binderId: binderId);
    }
    return null;
  }

  Future<List<CardInterest>> getMyCardInterests() async {
    await _ensureAuth();
    final data = await _client.rpc('get_my_card_interests');
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => CardInterest.fromRow(Map<String, dynamic>.from(row)))
        .where((interest) => interest.id.isNotEmpty)
        .toList();
  }

  Future<List<CardInterest>> getBinderCardInterests(
    String binderId, {
    String binderName = '',
  }) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'get_binder_card_interests',
      params: {'p_binder_id': binderId},
    );
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map(
          (row) => CardInterest.fromRow(
            Map<String, dynamic>.from(row),
            binderId: binderId,
            binderName: binderName,
            isOwner: true,
          ),
        )
        .where((interest) => interest.id.isNotEmpty)
        .toList();
  }

  Future<CardInterest?> getCardInterest(String interestId) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'get_card_interest',
      params: {'p_interest_id': interestId},
    );
    if (data is! List || data.isEmpty || data.first is! Map) return null;
    final interest = CardInterest.fromRow(
      Map<String, dynamic>.from(data.first as Map),
    );
    return interest.id.isEmpty ? null : interest;
  }

  Future<List<InterestMessage>> getInterestMessages(String interestId) async {
    await _ensureAuth();
    final data = await _client.rpc(
      'get_card_interest_messages',
      params: {'p_interest_id': interestId},
    );
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => InterestMessage.fromRow(Map<String, dynamic>.from(row)))
        .where((message) => message.id.isNotEmpty)
        .toList();
  }

  Future<void> sendInterestMessage(String interestId, String body) async {
    await _ensureAuth();
    final cleaned = body.trim();
    if (cleaned.isEmpty) throw Exception('Napíš krátku správu.');
    await _client.rpc(
      'send_interest_message',
      params: {'p_interest_id': interestId, 'p_body': cleaned},
    );
  }

  Future<void> respondCardInterest(String interestId, bool accept) async {
    await _ensureAuth();
    await _client.rpc(
      'respond_card_interest',
      params: {'p_interest_id': interestId, 'p_accept': accept},
    );
  }

  Future<void> markInterestRead(String interestId) async {
    await _ensureAuth();
    try {
      await _client.rpc(
        'mark_interest_read',
        params: {'p_interest_id': interestId},
      );
    } catch (_) {
      // Reading a thread must work even when the migration is missing.
    }
  }

  Future<List<RaritioNotification>> getNotifications({int limit = 60}) async {
    await _ensureAuth();
    try {
      final data = await _client.rpc(
        'get_notifications',
        params: {'p_limit': limit},
      );
      if (data is! List) return const [];
      return data
          .whereType<Map>()
          .map(
            (row) => RaritioNotification.fromRow(
              Map<String, dynamic>.from(row),
            ),
          )
          .where((notification) => notification.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<int> getUnreadNotificationCount() async {
    await _ensureAuth();
    try {
      final data = await _client.rpc('get_unread_notification_count');
      return int.tryParse(data?.toString() ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> markNotificationsRead([List<String>? ids]) async {
    await _ensureAuth();
    try {
      if (ids == null) {
        await _client.rpc('mark_notifications_read');
      } else if (ids.isNotEmpty) {
        await _client.rpc(
          'mark_notifications_read',
          params: {'p_ids': ids},
        );
      }
    } catch (_) {
      // Best effort: the badge simply stays until the next successful call.
    }
  }

  Future<void> stopSharing(String sharedId) async {

    await _ensureAuth();
    await _client
        .from('shared_binders')
        .update({'is_active': false})
        .eq('id', sharedId)
        .eq('owner_id', _currentUserId);
  }

  Future<SharedBinderData> acceptShareToken(String token) async {
    await _ensureAuth();
    final cleaned = token.trim();
    if (cleaned.isEmpty) throw Exception('Chýba kód zdieľania.');
    final result = await _client.rpc(
      'accept_shared_binder',
      params: {'p_token': cleaned},
    );
    final id = result?.toString() ?? '';
    if (id.isEmpty) throw Exception('Zdieľanie sa nenašlo.');
    return getSharedBinder(id);
  }

  static String normalizeTransferToken(String raw) {
    return raw.replaceAll(RegExp(r'[^0-9A-Za-z]'), '').toUpperCase();
  }

  /// Accepts raw code, raritio://receive/CODE or the web ?receive=CODE link.
  static String extractTransferToken(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '';
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) {
      final queryToken = uri.queryParameters['receive'] ?? '';
      if (queryToken.trim().isNotEmpty) {
        return normalizeTransferToken(queryToken);
      }
      if (uri.scheme == 'raritio' && uri.host == 'receive') {
        if (uri.pathSegments.isNotEmpty) {
          return normalizeTransferToken(uri.pathSegments.first);
        }
      }
      if (uri.scheme == 'raritio' &&
          uri.pathSegments.length >= 2 &&
          uri.pathSegments.first == 'receive') {
        return normalizeTransferToken(uri.pathSegments[1]);
      }
      if (uri.scheme == 'http' || uri.scheme == 'https') return '';
    }
    return normalizeTransferToken(value);
  }

  String _transferErrorMessage(Object error, String fallback) {
    final text = error.toString();
    if (text.contains('PGRST202') ||
        text.contains('Could not find the function') ||
        text.contains('does not exist')) {
      return 'Posielanie balíkov ešte nie je aktivované. Spusti SQL migráciu 2026-12-27_binder_transfer.sql.';
    }
    if (text.contains('SNAPSHOT_TOO_LARGE')) {
      return 'Balík je príliš veľký na poslanie (skús ho rozdeliť).';
    }
    if (text.contains('AUTH_REQUIRED')) {
      return 'Chýba prihlásenie. Skontroluj pripojenie k internetu.';
    }
    return fallback;
  }

  BinderTransferPreview _parseTransferRow(
    dynamic data, {
    required String token,
  }) {
    Map<String, dynamic>? row;
    if (data is List && data.isNotEmpty && data.first is Map) {
      row = Map<String, dynamic>.from(data.first as Map);
    } else if (data is Map) {
      row = Map<String, dynamic>.from(data);
    }
    if (row == null) {
      throw Exception('Balík sa nenašiel alebo už bol prevzatý.');
    }
    final snapshot = row['snapshot'] is Map
        ? Map<String, dynamic>.from(row['snapshot'] as Map)
        : <String, dynamic>{};
    return BinderTransferPreview(
      token: token,
      name: (row['name'] ?? 'Balík').toString(),
      snapshot: snapshot,
      cardCount: int.tryParse(row['card_count']?.toString() ?? '') ?? 0,
      totalValue: double.tryParse(row['total_value']?.toString() ?? '') ?? 0,
      expiresAt: DateTime.tryParse(row['expires_at']?.toString() ?? ''),
    );
  }

  Future<String> createBinderTransfer({
    required String name,
    required Map<String, dynamic> snapshot,
    required int cardCount,
    required double totalValue,
  }) async {
    await _ensureAuth();
    try {
      final data = await _client.rpc(
        'create_binder_transfer',
        params: {
          'p_name': name.trim().isEmpty ? 'Balík' : name.trim(),
          'p_snapshot': snapshot,
          'p_card_count': cardCount,
          'p_total_value': totalValue,
        },
      );
      final token = normalizeTransferToken(data?.toString() ?? '');
      if (token.isEmpty) {
        throw Exception('Nepodarilo sa vytvoriť kód balíka.');
      }
      return token;
    } catch (e) {
      throw Exception(
        _transferErrorMessage(e, 'Nepodarilo sa pripraviť balík na poslanie.'),
      );
    }
  }

  Future<BinderTransferPreview> getBinderTransfer(String token) async {
    await _ensureAuth();
    final clean = normalizeTransferToken(token);
    if (clean.isEmpty) throw Exception('Chýba kód balíka.');
    try {
      final data = await _client.rpc(
        'get_binder_transfer',
        params: {'p_token': clean},
      );
      return _parseTransferRow(data, token: clean);
    } catch (e) {
      if (e.toString().contains('nenašiel') ||
          e.toString().contains('prevzatý')) {
        rethrow;
      }
      throw Exception(_transferErrorMessage(e, 'Balík sa nepodarilo načítať.'));
    }
  }

  Future<BinderTransferPreview> claimBinderTransfer(String token) async {
    await _ensureAuth();
    final clean = normalizeTransferToken(token);
    if (clean.isEmpty) throw Exception('Chýba kód balíka.');
    try {
      final data = await _client.rpc(
        'claim_binder_transfer',
        params: {'p_token': clean},
      );
      return _parseTransferRow(data, token: clean);
    } catch (e) {
      if (e.toString().contains('nenašiel') ||
          e.toString().contains('prevzatý')) {
        rethrow;
      }
      throw Exception(_transferErrorMessage(e, 'Balík sa nepodarilo prevziať.'));
    }
  }

  Future<int> sendBinderTransferToFriends({
    required String name,
    required Map<String, dynamic> snapshot,
    required int cardCount,
    required double totalValue,
    required List<String> friendIds,
  }) async {
    await _ensureAuth();
    final ids = friendIds.where((id) => id.trim().isNotEmpty).toList();
    if (ids.isEmpty) return 0;
    try {
      final data = await _client.rpc(
        'send_binder_transfer_to_friends',
        params: {
          'p_name': name.trim().isEmpty ? 'Balík' : name.trim(),
          'p_snapshot': snapshot,
          'p_card_count': cardCount,
          'p_total_value': totalValue,
          'p_friend_ids': ids,
        },
      );
      return int.tryParse(data?.toString() ?? '') ?? 0;
    } catch (e) {
      throw Exception(
        _transferErrorMessage(e, 'Balík sa nepodarilo poslať kamošom.'),
      );
    }
  }

  static const String webBase = 'https://zdenoiva.github.io/raritio/';

  String shareLink(String token) =>
      '$webBase?share=${Uri.encodeQueryComponent(token)}';

  String friendLink(String code) =>
      '$webBase?friend=${Uri.encodeQueryComponent(code)}';

  String appShareLink(String token) => 'raritio://share/$token';

  String receiveLink(String token) =>
      '$webBase?receive=${Uri.encodeQueryComponent(token)}';

  String appReceiveLink(String token) => 'raritio://receive/$token';

  String appFriendLink(String code) => 'raritio://friend/$code';

  String _newFriendCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List.generate(
      6,
      (_) => alphabet[_random.nextInt(alphabet.length)],
    ).join();
  }

  String _newShareToken() {
    const alphabet =
        'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List.generate(
      24,
      (_) => alphabet[_random.nextInt(alphabet.length)],
    ).join();
  }
}
