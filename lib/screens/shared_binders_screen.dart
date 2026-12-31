import 'dart:async';

import 'package:raritio/l10n/localized_material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:raritio/data/countries.dart';
import 'package:raritio/screens/card_interests_screen.dart';
import 'package:raritio/screens/notifications_screen.dart';
import 'package:raritio/screens/qr_scan_screen.dart';
import 'package:raritio/screens/shared_binder_detail_screen.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';

class SharedBindersScreen extends StatefulWidget {
  const SharedBindersScreen({
    super.key,
    required this.service,
    this.onAccountDeleted,
    this.theme = 'classic',
    this.initialTab = tabShared,
  });

  static const int tabShared = 0;
  static const int tabMine = 1;
  static const int tabFriends = 2;
  static const int tabPlayers = 3;

  final SharedBinderService service;
  final VoidCallback? onAccountDeleted;
  final String theme;

  /// Tab shown on open. Used when a notification jumps straight to friend
  /// requests (tabPlayers) or to the friends list (tabFriends).
  final int initialTab;

  @override
  State<SharedBindersScreen> createState() => _SharedBindersScreenState();
}

class _SharedBindersScreenState extends State<SharedBindersScreen>
    with SingleTickerProviderStateMixin {
  late final AppThemePalette _palette = AppThemePalette.forName(widget.theme);
  AppThemePalette get palette => _palette;
  RaritioProfile? _profile;
  List<FriendProfile> _friends = const [];
  List<FriendRequest> _requests = const [];
  List<PlayerSuggestion> _suggestions = const [];
  List<PlayerSuggestion> _searchResults = const [];
  List<SharedBinderSummary> _shared = const [];
  List<SharedBinderSummary> _mine = const [];
  final TextEditingController _searchController = TextEditingController();
  bool _searching = false;
  bool _searchPerformed = false;
  String? _searchError;
  bool _loading = true;
  String? _error;
  bool _profilePromptShown = false;
  bool _themeTracked = false;
  bool _touchedProfile = false;
  int _unreadNotifications = 0;
  int _openInterests = 0;
  late final TabController _tabController = TabController(
    length: 4,
    vsync: this,
    initialIndex: widget.initialTab < 0
        ? 0
        : (widget.initialTab > 3 ? 3 : widget.initialTab),
  );
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _load();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      final resumed =
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (mounted && !_loading && resumed) _load(quiet: true);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final profile =
          await widget.service.getProfile() ??
          await widget.service.ensureProfile();
      if (!_themeTracked) {
        _themeTracked = true;
        await widget.service.updateTheme(widget.theme);
      }
      if (!_touchedProfile) {
        _touchedProfile = true;
        unawaited(widget.service.touchProfile());
      }
      final friends = await widget.service.getFriends();
      final shared = await widget.service.getSharedWithMe();
      final mine = await widget.service.getMySharedBinders();
      var requests = const <FriendRequest>[];
      var suggestions = const <PlayerSuggestion>[];
      try {
        requests = await widget.service.getFriendRequests();
      } catch (_) {
        // Friend requests need the 0.6.0 migration; the rest still works.
      }
      try {
        suggestions = await widget.service.getPlayerSuggestions();
      } catch (_) {
        // Suggestions are optional, just like requests.
      }
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _friends = friends;
        _shared = shared;
        _mine = mine;
        _requests = requests;
        _suggestions = suggestions;
        _loading = false;
        _error = null;
      });
      unawaited(_refreshBadges());

      if (!_profilePromptShown && profile.nickname == 'Raritio hráč') {
        _profilePromptShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _editProfile();
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _refreshBadges() async {
    final unreadFuture = widget.service.getUnreadNotificationCount();
    var interests = 0;
    try {
      final list = await widget.service.getMyCardInterests();
      interests = list
          .where(
            (interest) =>
                interest.isOwner &&
                (interest.unreadCount > 0 || interest.isOpen),
          )
          .length;
    } catch (_) {
      // Interests need the newest migration; the badge simply stays hidden.
    }
    final unread = await unreadFuture;
    if (!mounted) return;
    setState(() {
      _unreadNotifications = unread;
      _openInterests = interests;
    });
  }

  Future<void> _openNotifications() async {
    final action = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (context) => NotificationsScreen(
          service: widget.service,
          theme: widget.theme,
          onChanged: () => unawaited(_refreshBadges()),
        ),
      ),
    );
    if (!mounted) return;
    await _refreshBadges();
    if (action == 'friend_requests' && mounted) {
      // Pending requests sit at the top of the Hráči tab.
      _tabController.animateTo(SharedBindersScreen.tabPlayers);
      unawaited(_load(quiet: true));
    } else if (action == 'friends' && mounted) {
      _tabController.animateTo(SharedBindersScreen.tabFriends);
      unawaited(_load(quiet: true));
    }
  }

  Future<void> _openInterestsScreen() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CardInterestsScreen(
          service: widget.service,
          theme: widget.theme,
          onChanged: () => unawaited(_refreshBadges()),
        ),
      ),
    );
    if (!mounted) return;
    await _refreshBadges();
  }

  Future<void> _copyCode() async {
    final code = _profile?.friendCode ?? '';
    if (code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Friend kód je skopírovaný.')));
  }

  Future<void> _showFriendQr() async {
    final profile = _profile;
    if (profile == null || profile.friendCode.isEmpty) return;
    final link = widget.service.friendLink(profile.friendCode);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          20 + MediaQuery.of(context).padding.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Môj QR kód',
                style: TextStyle(
                  color: palette.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Kamoš naskenuje kód a pridá si ťa ako kamoša.',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.muted, fontSize: 12),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: QrImageView(
                  data: link,
                  version: QrVersions.auto,
                  size: 220,
                  padding: EdgeInsets.zero,
                  backgroundColor: Colors.white,
                  eyeStyle: QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: Colors.black,
                  ),
                  dataModuleStyle: QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: Colors.black,
                  ),
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                profile.nickname,
                style: TextStyle(
                  color: palette.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(
                'Friend kód: ${profile.friendCode}',
                style: TextStyle(
                  color: palette.accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.border),
                ),
                child: Text(
                  'Ak appku ešte nemá, po naskenovaní sa mu otvorí stránka s tlačidlom na stiahnutie. Potom zadá kód v Zdieľané → Pridať kód.',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () async {
                    await SharePlus.instance.share(
                      ShareParams(
                        text:
                            'Pridaj si ma v Raritio. Friend kód: ${profile.friendCode}\n$link',
                        subject: 'Raritio – pozvánka',
                      ),
                    );
                  },
                  icon: Icon(Icons.ios_share_rounded),
                  label: Text('Zdieľať pozvánku'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text('Zavrieť'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editProfile() async {
    final profile = _profile;
    final nicknameController = TextEditingController(
      text: profile?.nickname == 'Raritio hráč' ? '' : profile?.nickname,
    );
    String? localError;
    var saving = false;
    var countryCode = (profile?.countryCode ?? '').isEmpty
        ? 'SK'
        : profile!.countryCode;
    var discoverable = profile?.discoverable ?? false;

    final result = await showDialog<RaritioProfile>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: palette.surface,
          title: Text('Môj profil'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nicknameController,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelStyle: TextStyle(color: palette.muted),
                    hintStyle: TextStyle(color: palette.muted),
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: palette.border),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: palette.accent),
                    ),
                    labelText: tr('Prezývka'),
                    hintText: tr('Ako ťa majú vidieť kamoši'),
                  ),
                ),
                const SizedBox(height: 10),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: countryCode,
                  dropdownColor: palette.surface,
                  decoration: InputDecoration(
                    labelText: tr('Krajina'),
                    labelStyle: TextStyle(color: palette.muted),
                    enabledBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: palette.border),
                    ),
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(color: palette.accent),
                    ),
                  ),
                  items: countryOptions
                      .map(
                        (country) => DropdownMenuItem<String>(
                          value: country.code,
                          child: Text(
                            '${countryFlag(country.code)} ${country.name}',
                            style: TextStyle(color: palette.text),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: saving
                      ? null
                      : (value) {
                          if (value != null) countryCode = value;
                        },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Nechaj ma nájsť',
                            style: TextStyle(
                              color: palette.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Iba prezývka a krajina. Friend kód sa nezobrazuje.',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 11,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: discoverable,
                      activeThumbColor: palette.accent,
                      onChanged: saving
                          ? null
                          : (value) {
                              setDialogState(() => discoverable = value);
                            },
                    ),
                  ],
                ),
                Text(
                  'Friend kód: ${profile?.friendCode ?? '-'}',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
                if (localError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    localError!,
                    style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () {
                      Navigator.pop(context);
                      _deleteAccount();
                    },
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFFCA5A5),
              ),
              child: Text('Zmazať účet'),
            ),
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context),
              style: TextButton.styleFrom(foregroundColor: palette.accent),
              child: Text('Zrušiť'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.onAccent,
              ),
              onPressed: saving
                  ? null
                  : () async {
                      final nickname = nicknameController.text.trim();
                      if (nickname.isEmpty) {
                        setDialogState(() {
                          localError = 'Zadaj prezývku.';
                        });
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        localError = null;
                      });
                      try {
                        final saved = await widget.service.saveProfile(
                          nickname: nickname,
                          countryCode: countryCode,
                          discoverable: discoverable,
                        );
                        if (!context.mounted) return;
                        Navigator.pop(context, saved);
                      } catch (e) {
                        if (!context.mounted) return;
                        setDialogState(() {
                          saving = false;
                          localError = e.toString().replaceFirst(
                            'Exception: ',
                            '',
                          );
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text('Uložiť'),
            ),
          ],
        ),
      ),
    );

    nicknameController.dispose();
    if (result != null) {
      setState(() => _profile = result);
      await _load(quiet: true);
    }
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text('Zmazať účet?'),
        content: Text(
          'Vymažú sa tvoje zdieľané balíky, lajky, kamarátske vzťahy a účet. '
          'Lokálne balíky v tomto zariadení zostanú. Táto akcia sa nedá vrátiť.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Zrušiť'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
            ),
            child: Text('Zmazať účet'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await widget.service.deleteAccount();
      if (!mounted) return;
      setState(() {
        _profile = null;
        _friends = const [];
        _shared = const [];
        _mine = const [];
      });
      widget.onAccountDeleted?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Účet a zdieľané dáta boli vymazané.')),
      );
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  Future<void> _addFriendByCode() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Pridať kamoša'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: tr('Friend kód'),
            hintText: tr('napr. AB3K9Q'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Zrušiť'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, controller.text.trim().toUpperCase()),
            child: Text('Pridať'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null || code.isEmpty) return;

    try {
      final friend = await widget.service.addFriendByCode(code);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kamoš ${friend.nickname} je pridaný.')),
      );
      await _load(quiet: true);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  Future<void> _acceptShareCode() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Pridať zdieľaný balík'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr('Kód zdieľania'),
            hintText: tr('Vlož kód z QR alebo správy'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Zrušiť'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text('Pridať'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null || code.isEmpty) return;

    try {
      final data = await widget.service.acceptShareToken(code);
      if (!mounted) return;
      await _load(quiet: true);
      if (!mounted) return;
      await _openSharedBinder(data.summary);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  Future<void> _openQr() async {
    final value = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (context) => const QrScanScreen()),
    );
    if (value == null || value.trim().isEmpty || !mounted) return;
    final cleaned = value.trim();

    try {
      final shareToken = _extractShareToken(cleaned);
      if (shareToken != null) {
        final data = await widget.service.acceptShareToken(shareToken);
        if (!mounted) return;
        await _load(quiet: true);
        if (!mounted) return;
        await _openSharedBinder(data.summary);
        return;
      }

      final friendCode = _extractFriendCode(cleaned);
      if (friendCode != null) {
        final friend = await widget.service.addFriendByCode(friendCode);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kamoš ${friend.nickname} je pridaný.')),
        );
        await _load(quiet: true);
        return;
      }

      _showError(Exception('QR kód nie je pre Raritio.'));
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  String? _extractShareToken(String value) {
    final uri = Uri.tryParse(value);
    if (uri != null) {
      final queryToken = uri.queryParameters['share']?.trim() ?? '';
      if (queryToken.isNotEmpty) return queryToken;
      if (uri.scheme == 'raritio' && uri.host == 'share') {
        final token = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
        return token.isEmpty ? null : token;
      }
      if (value.contains('/share/')) {
        final token = value.split('/share/').last.split(RegExp(r'[?#]')).first;
        return token.isEmpty ? null : token;
      }
    }
    if (value.length >= 16 && !value.contains('://')) return value;
    return null;
  }

  String? _extractFriendCode(String value) {
    final uri = Uri.tryParse(value);
    if (uri != null) {
      final queryCode = uri.queryParameters['friend']?.trim() ?? '';
      if (queryCode.isNotEmpty) return queryCode.toUpperCase();
      if (uri.scheme == 'raritio' && uri.host == 'friend') {
        final code = uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
        return code.isEmpty ? null : code.toUpperCase();
      }
    }
    final compact = value.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
    if (compact.length == 6) return compact;
    return null;
  }

  Future<void> _openSharedBinder(SharedBinderSummary summary) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SharedBinderDetailScreen(
          service: widget.service,
          summary: summary,
          theme: widget.theme,
        ),
      ),
    );
    if (mounted) await _load(quiet: true);
  }

  Future<void> _removeFriend(FriendProfile friend) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Odobrať ${friend.nickname}?'),
        content: Text('Kamoš nebude mať prístup k tvojim novým zdieľaniam.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Zrušiť'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
            ),
            child: Text('Odobrať'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.service.removeFriend(friend.id);
      await _load(quiet: true);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  Future<void> _stopSharing(SharedBinderSummary summary) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Zrušiť zdieľanie?'),
        content: Text(
          'Balík „${summary.name}“ prestane byť dostupný kamošom. Karty v tvojom balíku zostanú.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Nechať'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
            ),
            child: Text('Zrušiť zdieľanie'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.service.stopSharing(summary.id);
      await _load(quiet: true);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  void _showError(Object error) {
    final message = error.toString().replaceFirst('Exception: ', '');
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _searchPlayers([String? submitted]) async {
    final query = (submitted ?? _searchController.text).trim();
    if (query.length < 2) {
      setState(() {
        _searchResults = const [];
        _searchError = null;
        _searchPerformed = false;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchPerformed = true;
      _searchError = null;
    });
    try {
      final results = await widget.service.searchPlayers(query);
      if (!mounted) return;
      setState(() {
        _searchResults = results;
        _searching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _searchResults = const [];
      _searchError = null;
      _searchPerformed = false;
    });
  }

  Future<void> _sendFriendRequest(PlayerSuggestion player) async {
    try {
      final status = await widget.service.sendFriendRequest(player.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'accepted'
                ? 'Kamoš ${player.nickname} je pridaný.'
                : 'Žiadosť pre ${player.nickname} je odoslaná.',
          ),
        ),
      );
      await _load(quiet: true);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  Future<void> _respondRequest(FriendRequest request, bool accept) async {
    try {
      await widget.service.respondFriendRequest(request.id, accept);
      await _load(quiet: true);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  Future<void> _blockPlayer(PlayerSuggestion player) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: palette.surface,
        title: Text('Zablokovať ${player.nickname}?'),
        content: Text(
          'Zmizne z vyhľadávania a odporúčaní. Zruší sa aj existujúce priateľstvo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Zrušiť'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
            ),
            child: const Text('Zablokovať'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.service.blockPlayer(player.id);
      await _load(quiet: true);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  List<_OwnerGroup> _ownerGroups() {
    final groups = <String, _OwnerGroup>{};
    for (final binder in _shared) {
      final key = '${binder.ownerId}\u0000${binder.ownerNickname}';
      groups
          .putIfAbsent(
            key,
            () => _OwnerGroup(
              ownerId: binder.ownerId,
              nickname: binder.ownerNickname,
              binders: [],
            ),
          )
          .binders
          .add(binder);
    }
    final list = groups.values.toList();
    list.sort(
      (a, b) => a.nickname.toLowerCase().compareTo(b.nickname.toLowerCase()),
    );
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme:
            ColorScheme.fromSeed(
              seedColor: palette.accent,
              brightness: Brightness.dark,
            ).copyWith(
              primary: palette.accent,
              onPrimary: palette.onAccent,
              secondary: palette.accentAlt,
              surface: palette.surface,
              onSurface: palette.text,
            ),
        scaffoldBackgroundColor: palette.background,
        appBarTheme: AppBarTheme(
          backgroundColor: palette.background,
          foregroundColor: palette.text,
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: palette.accent),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: palette.onAccent,
          ),
        ),
      ),
      child: Scaffold(
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.background,
            foregroundColor: palette.text,
            title: Text('Zdieľané'),
            actions: [
              IconButton(
                onPressed: _openNotifications,
                tooltip: tr('Upozornenia'),
                icon: Badge(
                  isLabelVisible: _unreadNotifications > 0,
                  backgroundColor: const Color(0xFFEF4444),
                  label: Text('$_unreadNotifications'),
                  child: Icon(Icons.notifications_none_rounded),
                ),
              ),
              IconButton(
                onPressed: _openInterestsScreen,
                tooltip: tr('Zájmy o karty'),
                icon: Badge(
                  isLabelVisible: _openInterests > 0,
                  backgroundColor: palette.accent,
                  label: Text('$_openInterests'),
                  child: Icon(Icons.handshake_outlined),
                ),
              ),
              IconButton(
                onPressed: () => _load(),
                tooltip: tr('Obnoviť'),
                icon: Icon(Icons.refresh_rounded),
              ),
            ],
            bottom: TabBar(
              controller: _tabController,
              indicatorColor: palette.accent,
              labelColor: palette.text,
              unselectedLabelColor: palette.muted,
              labelStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
              tabs: [
                Tab(text: tr('Balíky')),
                Tab(text: tr('Moje')),
                Tab(text: tr('Kamoši')),
                Tab(text: tr('Hráči')),
              ],
            ),
          ),
          body: _loading && _profile == null
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _profile == null
              ? _ErrorView(
                  message: _error!,
                  palette: _palette,
                  onRetry: () => _load(),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildSharedTab(),
                    _buildMineTab(),
                    _buildFriendsTab(),
                    _buildDiscoverTab(),
                  ],
                ),
      ),
    );
  }

  Widget _buildSharedTab() {
    final groups = _ownerGroups();
    return RefreshIndicator(
      onRefresh: () => _load(quiet: true),
      color: palette.accent,
      backgroundColor: palette.surface,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          _ProfileCard(
            palette: _palette,
            profile: _profile,
            onEdit: _editProfile,
            onCopy: _copyCode,
            onQr: _showFriendQr,
          ),
          if ((_profile?.countryCode ?? '').isEmpty) ...[
            const SizedBox(height: 12),
            _IncompleteProfileCard(
              palette: _palette,
              onFix: _editProfile,
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Balíky od kamošov',
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: _openQr,
                tooltip: tr('Skenovať QR'),
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.qr_code_scanner_rounded,
                  size: 19,
                  color: palette.accent,
                ),
              ),
              TextButton.icon(
                onPressed: _acceptShareCode,
                icon: Icon(Icons.add_rounded, size: 18),
                label: Text('Pridať kód'),
              ),
            ],
          ),
          if (_shared.isEmpty)
            _EmptyState(
              palette: _palette,
              icon: Icons.people_outline_rounded,
              title: 'Zatiaľ ti nikto nezdieľal balík',
              text: 'Keď ti kamoš pošle kód alebo QR, pridáš si balík sem.',
            )
          else
            ...groups.map(
              (group) => _OwnerTile(
                group: group,
                palette: _palette,
                onOpen: _openSharedBinder,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMineTab() {
    return RefreshIndicator(
      onRefresh: () => _load(quiet: true),
      color: palette.accent,
      backgroundColor: palette.surface,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Text(
            'Balíky, ktoré zdieľaš',
            style: TextStyle(
              color: palette.text,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Zmeny sa kamošom prejavia pri ďalšom obnovení.',
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
          const SizedBox(height: 14),
          if (_mine.isEmpty)
            _EmptyState(
              palette: _palette,
              icon: Icons.ios_share_rounded,
              title: 'Zatiaľ nezdieľaš žiadny balík',
              text:
                  'Otvor balík v appke, zvoľ Spravovať balík → Zdieľať balík.',
            )
          else
            ..._mine.map(
              (summary) => _BinderTile(
                palette: _palette,
                summary: summary,
                onTap: () => _openSharedBinder(summary),
                trailing: IconButton(
                  tooltip: tr('Zrušiť zdieľanie'),
                  onPressed: () => _stopSharing(summary),
                  icon: Icon(Icons.link_off_rounded, color: Color(0xFFFCA5A5)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFriendsTab() {
    return RefreshIndicator(
      onRefresh: () => _load(quiet: true),
      color: palette.accent,
      backgroundColor: palette.surface,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          _ProfileCard(
            palette: _palette,
            profile: _profile,
            onEdit: _editProfile,
            onCopy: _copyCode,
            onQr: _showFriendQr,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Kamoši',
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: _openQr,
                tooltip: tr('Skenovať QR'),
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.qr_code_scanner_rounded,
                  size: 19,
                  color: palette.accent,
                ),
              ),
              TextButton.icon(
                onPressed: _addFriendByCode,
                icon: Icon(Icons.person_add_alt_1_rounded, size: 18),
                label: Text('Pridať'),
              ),
            ],
          ),
          if (_friends.isEmpty)
            _EmptyState(
              palette: _palette,
              icon: Icons.person_outline_rounded,
              title: 'Zatiaľ nemáš kamošov',
              text: 'Pridaj kamoša podľa friend kódu alebo QR.',
            )
          else
            ..._friends.map(
              (friend) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.border),
                ),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: palette.accent,
                    foregroundColor: palette.onAccent,
                    child: Text(
                      friend.nickname.isEmpty
                          ? '?'
                          : friend.nickname.characters.first.toUpperCase(),
                    ),
                  ),
                  title: Text(
                    friend.nickname,
                    style: TextStyle(
                      color: palette.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    'Friend kód: ${friend.friendCode}',
                    style: TextStyle(color: palette.muted),
                  ),
                  trailing: IconButton(
                    tooltip: tr('Odobrať kamoša'),
                    onPressed: () => _removeFriend(friend),
                    icon: Icon(
                      Icons.person_remove_outlined,
                      color: Color(0xFFFCA5A5),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDiscoverTab() {
    final country = _profile?.countryCode ?? '';
    final local = _suggestions
        .where((player) => player.source == 'country')
        .toList();
    final global = _suggestions
        .where((player) => player.source != 'country')
        .toList();
    final query = _searchController.text.trim();

    return RefreshIndicator(
      onRefresh: () => _load(quiet: true),
      color: palette.accent,
      backgroundColor: palette.surface,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // Pending friend requests come first so a notification tap lands
          // right on the accept / decline buttons.
          if (_requests.isNotEmpty) ...[
            _sectionTitle('Žiadosti o kamarátstvo'),
            ..._requests.map(
              (request) => _RequestTile(
                palette: _palette,
                request: request,
                onAccept: () => _respondRequest(request, true),
                onDecline: () => _respondRequest(request, false),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Text(
            'Nájsť hráčov',
            style: TextStyle(
              color: palette.text,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Prezývka alebo presný friend kód. Friend kód sa v zozname neukazuje.',
            style: TextStyle(color: palette.muted, fontSize: 12, height: 1.35),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onSubmitted: (value) => _searchPlayers(value),
            onChanged: (_) {
              if (_searchController.text.trim().length < 2) {
                _clearSearch();
              } else {
                setState(() => _searchPerformed = false);
              }
            },
            decoration: InputDecoration(
              hintText: tr('Prezývka alebo friend kód'),
              hintStyle: TextStyle(color: palette.muted),
              prefixIcon: Icon(Icons.search_rounded, color: palette.muted),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      onPressed: _clearSearch,
                      icon: Icon(Icons.close_rounded, color: palette.muted),
                    ),
              filled: true,
              fillColor: palette.surface,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: palette.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: palette.accent),
              ),
            ),
            style: TextStyle(color: palette.text),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              avatar: Text(countryFlag(country)),
              label: Text(countryName(country)),
              backgroundColor: palette.surface,
              side: BorderSide(color: palette.border),
              labelStyle: TextStyle(color: palette.text, fontSize: 11),
              onPressed: _editProfile,
            ),
          ),
          if (_searching)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: CircularProgressIndicator(color: palette.accent),
              ),
            )
          else if (_searchError != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _searchError!,
                style: TextStyle(color: Color(0xFFFCA5A5), fontSize: 12),
              ),
            )
          else if (query.length >= 2 && _searchPerformed) ...[
            const SizedBox(height: 16),
            _sectionTitle('Výsledky hľadania'),
            if (_searchResults.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Nikto sa nenašiel. Skontroluj prezývku alebo friend kód.',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
              )
            else
              ..._searchResults.map(
                (player) => _PlayerSuggestionTile(
                  palette: _palette,
                  player: player,
                  onAdd: () => _sendFriendRequest(player),
                  onBlock: () => _blockPlayer(player),
                ),
              ),
          ] else ...[
            if (local.isNotEmpty) ...[
              const SizedBox(height: 16),
              _sectionTitle('Hráči z tvojej krajiny'),
              ...local.map(
                (player) => _PlayerSuggestionTile(
                  palette: _palette,
                  player: player,
                  onAdd: () => _sendFriendRequest(player),
                  onBlock: () => _blockPlayer(player),
                ),
              ),
            ],
            if (global.isNotEmpty) ...[
              const SizedBox(height: 16),
              _sectionTitle('Ďalší hráči'),
              ...global.map(
                (player) => _PlayerSuggestionTile(
                  palette: _palette,
                  player: player,
                  onAdd: () => _sendFriendRequest(player),
                  onBlock: () => _blockPlayer(player),
                ),
              ),
            ],
            if (local.isEmpty && global.isEmpty)
              _EmptyState(
                palette: _palette,
                icon: Icons.travel_explore_rounded,
                title: 'Zatiaľ tu nikto nie je',
                text: 'Pozvi kamoša friend kódom alebo QR kódom.',
              ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          color: palette.text,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _PlayerSuggestionTile extends StatelessWidget {
  const _PlayerSuggestionTile({
    required this.palette,
    required this.player,
    required this.onAdd,
    required this.onBlock,
  });

  final AppThemePalette palette;
  final PlayerSuggestion player;
  final VoidCallback onAdd;
  final VoidCallback onBlock;

  @override
  Widget build(BuildContext context) {
    final label = player.isFriend
        ? 'Kamoš'
        : player.requestPending
        ? 'Čaká'
        : 'Pridať';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: palette.accent,
          foregroundColor: palette.onAccent,
          child: Text(
            player.nickname.isEmpty
                ? '?'
                : player.nickname.characters.first.toUpperCase(),
          ),
        ),
        title: Text(
          player.nickname,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: palette.text, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${countryFlag(player.countryCode)} ${countryName(player.countryCode)}  ·  ${player.sharedBinderCount} ${player.sharedBinderCount == 1 ? 'balík' : 'balíky'}',
          style: TextStyle(color: palette.muted, fontSize: 11),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!player.isFriend && !player.requestPending)
              FilledButton(
                onPressed: onAdd,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  minimumSize: Size.zero,
                  textStyle: const TextStyle(fontSize: 11),
                ),
                child: Text(label),
              )
            else
              Text(label, style: TextStyle(color: palette.muted, fontSize: 11)),
            PopupMenuButton<String>(
              color: palette.surface,
              icon: Icon(
                Icons.more_vert_rounded,
                color: palette.muted,
                size: 19,
              ),
              onSelected: (value) {
                if (value == 'block') onBlock();
              },
              itemBuilder: (context) => [
                PopupMenuItem<String>(
                  value: 'block',
                  child: Text(
                    'Zablokovať',
                    style: TextStyle(color: Color(0xFFFCA5A5)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestTile extends StatelessWidget {
  const _RequestTile({
    required this.palette,
    required this.request,
    required this.onAccept,
    required this.onDecline,
  });

  final AppThemePalette palette;
  final FriendRequest request;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: palette.accentAlt,
          foregroundColor: Colors.white,
          child: Text(
            request.nickname.isEmpty
                ? '?'
                : request.nickname.characters.first.toUpperCase(),
          ),
        ),
        title: Text(
          request.nickname,
          style: TextStyle(color: palette.text, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${countryFlag(request.countryCode)} ${countryName(request.countryCode)}  ·  chce si ťa pridať',
          style: TextStyle(color: palette.muted, fontSize: 11),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              onPressed: onAccept,
              tooltip: tr('Prijať'),
              icon: Icon(Icons.check_circle_rounded, color: palette.success),
            ),
            IconButton(
              onPressed: onDecline,
              tooltip: tr('Odmietnuť'),
              icon: Icon(Icons.cancel_outlined, color: Color(0xFFFCA5A5)),
            ),
          ],
        ),
      ),
    );
  }
}

class _OwnerGroup {
  _OwnerGroup({
    required this.ownerId,
    required this.nickname,
    required this.binders,
  });

  final String ownerId;
  final String nickname;
  final List<SharedBinderSummary> binders;
}

class _OwnerTile extends StatelessWidget {
  const _OwnerTile({
    required this.group,
    required this.palette,
    required this.onOpen,
  });

  final _OwnerGroup group;
  final AppThemePalette palette;
  final Future<void> Function(SharedBinderSummary) onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(
          dividerColor: Colors.transparent,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
        ),
        child: ExpansionTile(
          initiallyExpanded: true,
          iconColor: palette.muted,
          collapsedIconColor: palette.muted,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.only(bottom: 6),
          leading: CircleAvatar(
            backgroundColor: palette.accent,
            foregroundColor: palette.onAccent,
            child: Text(
              group.nickname.isEmpty
                  ? '?'
                  : group.nickname.characters.first.toUpperCase(),
            ),
          ),
          title: Text(
            group.nickname,
            style: TextStyle(color: palette.text, fontWeight: FontWeight.w800),
          ),
          subtitle: Text(
            '${group.binders.length} ${group.binders.length == 1 ? 'balík' : 'balíky'}',
            style: TextStyle(color: palette.muted, fontSize: 12),
          ),
          children: group.binders
              .map(
                (summary) => _BinderTile(
                  palette: palette,
                  summary: summary,
                  onTap: () => onOpen(summary),
                  padding: const EdgeInsets.fromLTRB(14, 0, 8, 6),
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _BinderTile extends StatelessWidget {
  const _BinderTile({
    required this.palette,
    required this.summary,
    required this.onTap,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(0, 0, 0, 8),
  });

  final AppThemePalette palette;
  final SharedBinderSummary summary;
  final VoidCallback onTap;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final updated = summary.updatedAt;
    final updatedText = updated == null
        ? ''
        : ' · ${DateFormat('d. M.').format(updated.toLocal())}';
    return Padding(
      padding: padding,
      child: Material(
        color: palette.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [palette.accent, palette.accentAlt],
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.style_outlined,
                    color: palette.onAccent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        summary.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${summary.cardCount} kariet  ·  ${summary.totalValue.toStringAsFixed(2).replaceAll('.', ',')} \u20ac$updatedText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                trailing ??
                    Icon(Icons.chevron_right_rounded, color: palette.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.palette,
    required this.profile,
    required this.onEdit,
    required this.onCopy,
    required this.onQr,
  });

  final AppThemePalette palette;
  final RaritioProfile? profile;
  final VoidCallback onEdit;
  final VoidCallback onCopy;
  final VoidCallback onQr;

  @override
  Widget build(BuildContext context) {
    final nickname = profile?.nickname ?? 'Raritio hráč';
    final code = profile?.friendCode ?? '—';
    final country = profile?.countryCode ?? '';
    final discoverable = profile?.discoverable == true;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.surfaceAlt, palette.surface],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.accent.withValues(alpha: 0.33)),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [palette.accent, palette.accentAlt],
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: Text(
              nickname.isEmpty ? 'R' : nickname.characters.first.toUpperCase(),
              style: TextStyle(
                color: palette.onAccent,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  nickname,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                InkWell(
                  onTap: onCopy,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Friend kód: $code',
                          style: TextStyle(
                            color: palette.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.copy_rounded,
                          size: 13,
                          color: palette.accent,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${countryFlag(country)} ${countryName(country)}  ·  ${discoverable ? 'Viditeľný pre hráčov' : 'Skrytý pre hráčov'}',
                  style: TextStyle(color: palette.muted, fontSize: 10),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onQr,
            tooltip: tr('Môj QR kód'),
            icon: Icon(Icons.qr_code_2_rounded, color: palette.accent),
          ),
          IconButton(
            onPressed: onEdit,
            tooltip: tr('Upraviť profil'),
            icon: Icon(Icons.edit_outlined, color: palette.accent),
          ),
        ],
      ),
    );
  }
}

class _IncompleteProfileCard extends StatelessWidget {
  const _IncompleteProfileCard({required this.palette, required this.onFix});

  final AppThemePalette palette;
  final VoidCallback onFix;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 12, 10, 12),
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.accent.withValues(alpha: 0.42)),
      ),
      child: Row(
        children: [
          Icon(Icons.public_rounded, color: palette.accent, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Chýba ti krajina',
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Doplň krajinu, aby ťa kamoši našli medzi hráčmi. '
                  'Viditeľnosť pre hráčov môžeš vypnúť v profile.',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 10.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          FilledButton(
            onPressed: onFix,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              minimumSize: Size.zero,
              textStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Doplniť'),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.palette,
    required this.icon,
    required this.title,
    required this.text,
  });

  final AppThemePalette palette;
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 18),
      child: Column(
        children: [
          Icon(icon, size: 44, color: palette.muted),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.text, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.muted, fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.palette,
    required this.onRetry,
  });

  final String message;
  final AppThemePalette palette;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 46, color: palette.muted),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.text),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: Icon(Icons.refresh_rounded),
              label: Text('Skúsiť znova'),
            ),
          ],
        ),
      ),
    );
  }
}
