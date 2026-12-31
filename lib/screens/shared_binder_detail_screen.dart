import 'dart:convert';

import 'package:raritio/l10n/localized_material.dart';
import 'package:intl/intl.dart';

import 'package:raritio/screens/interest_thread_screen.dart';
import 'package:raritio/screens/shared_card_detail_screen.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';
import 'package:raritio/utils/card_finish.dart';
import 'package:raritio/widgets/card_interest_sheet.dart';

class SharedBinderDetailScreen extends StatefulWidget {
  const SharedBinderDetailScreen({
    super.key,
    required this.service,
    required this.summary,
    this.theme = 'classic',
  });

  final SharedBinderService service;
  final SharedBinderSummary summary;
  final String theme;

  @override
  State<SharedBinderDetailScreen> createState() =>
      _SharedBinderDetailScreenState();
}

class _SharedBinderDetailScreenState extends State<SharedBinderDetailScreen> {
  late final AppThemePalette _palette = AppThemePalette.forName(widget.theme);
  AppThemePalette get palette => _palette;
  SharedBinderData? _data;
  String? _error;
  bool _loading = true;
  Map<String, CardLike> _likes = <String, CardLike>{};
  final Set<String> _likePending = <String>{};
  Map<String, InterestMarker> _interestMarkers = <String, InterestMarker>{};
  List<CardInterest> _binderInterests = const [];
  bool _interestPending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.service.getSharedBinder(widget.summary.id);
      Map<String, CardLike> likes = <String, CardLike>{};
      try {
        likes = await widget.service.getCardLikes(widget.summary.id);
      } catch (_) {
        // Likes are optional; the binder still opens without them.
      }
      final markers = await widget.service.getInterestMarkers(
        widget.summary.id,
      );
      var binderInterests = _binderInterests;
      if (data.summary.isOwner) {
        try {
          binderInterests = await widget.service.getBinderCardInterests(
            widget.summary.id,
            binderName: data.summary.name,
          );
        } catch (_) {
          binderInterests = const [];
        }
      }
      if (!mounted) return;
      setState(() {
        _data = data;
        _likes = likes;
        _interestMarkers = markers;
        _binderInterests = binderInterests;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _openCard(Map<String, dynamic> card, CardLike like) async {
    final summary = _data?.summary ?? widget.summary;
    final cardId = card['id']?.toString() ?? '';
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SharedCardDetailScreen(
          theme: widget.theme,
          service: widget.service,
          summary: summary,
          card: card,
          initialLike: like,
          initialInterest: _interestMarkers[cardId],
          onLikeChanged: (updated) {
            if (!mounted) return;
            setState(() => _likes[cardId] = updated);
          },
          onInterestChanged: _refreshInterests,
        ),
      ),
    );
  }

  Future<void> _refreshInterests() async {
    final summary = _data?.summary ?? widget.summary;
    try {
      final markers = await widget.service.getInterestMarkers(summary.id);
      var binderInterests = _binderInterests;
      if (summary.isOwner) {
        try {
          binderInterests = await widget.service.getBinderCardInterests(
            summary.id,
            binderName: summary.name,
          );
        } catch (_) {
          // Keep the previous list when the network hiccups.
        }
      }
      if (!mounted) return;
      setState(() {
        _interestMarkers = markers;
        _binderInterests = binderInterests;
      });
    } catch (_) {
      // Interest markers are optional extras.
    }
  }

  Future<void> _expressInterest(Map<String, dynamic> card) async {
    if (_interestPending) return;
    final summary = _data?.summary ?? widget.summary;
    final cardId = card['id']?.toString() ?? '';
    final marker = _interestMarkers[cardId];
    setState(() => _interestPending = true);
    final openId = await showCardInterestSheet(
      context: context,
      palette: _palette,
      service: widget.service,
      binderId: summary.id,
      binderName: summary.name,
      card: card,
      currentStatus: marker?.myStatus ?? '',
      currentInterestId: marker?.myInterestId ?? '',
    );
    if (!mounted) return;
    setState(() => _interestPending = false);
    await _refreshInterests();
    if (!mounted) return;
    if (openId != null && openId.isNotEmpty) {
      await _openInterest(openId);
    }
  }

  Future<void> _openInterest(String interestId) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => InterestThreadScreen(
          service: widget.service,
          interestId: interestId,
          theme: widget.theme,
          onChanged: _refreshInterests,
        ),
      ),
    );
    if (mounted) await _refreshInterests();
  }

  Future<void> _showCardInterests(Map<String, dynamic> card) async {
    final cardId = card['id']?.toString() ?? '';
    final items = _binderInterests
        .where((interest) => interest.cardId == cardId)
        .toList();
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Zatiaľ nikto neprejavil záujem o túto kartu.'),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          18 + MediaQuery.of(sheetContext).padding.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.border,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Záujem o kartu',
              style: TextStyle(
                color: palette.text,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              card['name']?.toString() ?? 'Karta',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final interest = items[index];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: palette.surfaceAlt,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: palette.border),
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: palette.accent,
                        foregroundColor: palette.onAccent,
                        radius: 17,
                        child: Text(
                          interest.counterpartNickname.isEmpty
                              ? '?'
                              : interest.counterpartNickname.characters.first
                                    .toUpperCase(),
                        ),
                      ),
                      title: Text(
                        interest.counterpartNickname,
                        style: TextStyle(
                          color: palette.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        interest.lastMessage.isEmpty
                            ? 'Bez správy'
                            : interest.lastMessage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 11,
                        ),
                      ),
                      trailing: interest.unreadCount > 0
                          ? Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${interest.unreadCount}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          : Icon(
                              Icons.chevron_right_rounded,
                              color: palette.muted,
                            ),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _openInterest(interest.id);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (mounted) await _refreshInterests();
  }

  Future<void> _toggleLike(String cardId) async {
    if (_likePending.contains(cardId)) return;
    setState(() => _likePending.add(cardId));
    try {
      final result = await widget.service.toggleCardLike(
        widget.summary.id,
        cardId,
      );
      if (!mounted) return;
      setState(() {
        _likes[cardId] = result;
        _likePending.remove(cardId);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _likePending.remove(cardId));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Like sa nepodarilo uložiť: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _data?.summary ?? widget.summary;
    final cards = _cardsFromSnapshot(_data?.snapshot);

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
          title: Text(summary.name, overflow: TextOverflow.ellipsis),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? _ErrorView(message: _error!, palette: _palette, onRetry: _load)
            : RefreshIndicator(
                onRefresh: _load,
                color: palette.accent,
                backgroundColor: palette.surface,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: _SharedBinderHeader(
                        palette: _palette,
                        summary: summary,
                        cardCount: cards.length,
                        interestCount: _interestMarkers.values.fold<int>(
                          0,
                          (sum, marker) => sum + marker.seekerCount,
                        ),
                        pendingInterests: _interestMarkers.values.fold<int>(
                          0,
                          (sum, marker) => sum + marker.pendingCount,
                        ),
                      ),
                    ),
                    if (cards.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _EmptyCards(palette: _palette),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 28),
                        sliver: SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 220,
                                mainAxisExtent: 318,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final card = cards[index];
                            final cardId = card['id']?.toString() ?? '';
                            final like =
                                _likes[cardId] ??
                                const CardLike(count: 0, likedByMe: false);
                            return _SharedCard(
                              palette: _palette,
                              card: card,
                              like: like,
                              canLike: !summary.isOwner,
                              pending: _likePending.contains(cardId),
                              onToggleLike: () => _toggleLike(cardId),
                              onOpen: () => _openCard(card, like),
                              interest: _interestMarkers[cardId],
                              isOwner: summary.isOwner,
                              interestBusy: _interestPending,
                              onInterest: () => summary.isOwner
                                  ? _showCardInterests(card)
                                  : _expressInterest(card),
                            );
                          }, childCount: cards.length),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }

  List<Map<String, dynamic>> _cardsFromSnapshot(
    Map<String, dynamic>? snapshot,
  ) {
    final raw = snapshot?['cards'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((card) => Map<String, dynamic>.from(card))
        .toList();
  }
}

class _SharedBinderHeader extends StatelessWidget {
  const _SharedBinderHeader({
    required this.palette,
    required this.summary,
    required this.cardCount,
    this.interestCount = 0,
    this.pendingInterests = 0,
  });

  final AppThemePalette palette;
  final SharedBinderSummary summary;
  final int cardCount;
  final int interestCount;
  final int pendingInterests;

  @override
  Widget build(BuildContext context) {
    final updated = summary.updatedAt;
    final updatedText = updated == null
        ? 'neznámy čas'
        : DateFormat('d. M. yyyy, HH:mm').format(updated.toLocal());

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: palette.muted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Zdieľa ${summary.ownerNickname}',
                    style: TextStyle(
                      color: palette.text,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _Pill(
                  palette: palette,
                  icon: Icons.style_outlined,
                  text: '$cardCount kariet',
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'Aktualizované $updatedText',
                  style: TextStyle(color: palette.muted, fontSize: 12),
                ),
                const Spacer(),
                if (summary.isOwner && interestCount > 0)
                  _Pill(
                    palette: palette,
                    icon: Icons.handshake_outlined,
                    text: pendingInterests > 0
                        ? '$pendingInterests nových záujmov'
                        : '$interestCount záujmov',
                    accent: pendingInterests > 0,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Read-only náhľad. Vlastné fotky sa v zdieľaní nezobrazujú.',
              style: TextStyle(
                color: palette.muted,
                fontSize: 11,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SharedCard extends StatelessWidget {
  const _SharedCard({
    required this.palette,
    required this.card,
    required this.like,
    required this.canLike,
    required this.pending,
    required this.onToggleLike,
    required this.onOpen,
    required this.interest,
    required this.isOwner,
    required this.interestBusy,
    required this.onInterest,
  });

  final AppThemePalette palette;
  final Map<String, dynamic> card;
  final CardLike like;
  final bool canLike;
  final bool pending;
  final VoidCallback onToggleLike;
  final VoidCallback onOpen;
  final InterestMarker? interest;
  final bool isOwner;
  final bool interestBusy;
  final VoidCallback onInterest;

  @override
  Widget build(BuildContext context) {
    final name = card['name']?.toString() ?? 'Karta';
    final set = card['set']?.toString() ?? '';
    final rarity = card['rarity']?.toString() ?? '';
    final price =
        double.tryParse(
          (card['priceEur'] ?? card['currentPrice'])?.toString() ?? '',
        ) ??
        0;
    final image = card['imageUri']?.toString() ?? '';
    final finish = primaryCardFinish(card);
    final color = _rarityColor(rarity);

    return GestureDetector(
      onTap: onOpen,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _cardImage(image),
                  Positioned(
                    top: 7,
                    left: 7,
                    right: 7,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (rarity.isNotEmpty)
                          _Pill(palette: palette, text: rarity, small: true),
                        const Spacer(),
                        if (finish.isNotEmpty && finish != 'normal')
                          _Pill(
                            palette: palette,
                            text: finishLabelFor(finish),
                            small: true,
                            accent: true,
                          ),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 7,
                    bottom: 7,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _LikeButton(
                          palette: palette,
                          like: like,
                          canLike: canLike,
                          pending: pending,
                          onTap: onToggleLike,
                        ),
                        const SizedBox(height: 6),
                        _InterestButton(
                          palette: palette,
                          marker: interest,
                          isOwner: isOwner,
                          busy: interestBusy,
                          onTap: onInterest,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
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
                    set,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.muted, fontSize: 11),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${price.toStringAsFixed(2).replaceAll('.', ',')} \u20ac',
                    style: TextStyle(
                      color: palette.success,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cardImage(String uri) {
    if (uri.startsWith('data:image') && uri.contains(',')) {
      try {
        final bytes = base64Decode(uri.split(',').last);
        return Image.memory(
          bytes,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _NoImage(palette: palette),
        );
      } catch (_) {
        return _NoImage(palette: palette);
      }
    }
    if (uri.startsWith('http://') || uri.startsWith('https://')) {
      return Image.network(
        uri,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _NoImage(palette: palette),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return _NoImage(palette: palette, loading: true);
        },
      );
    }
    return _NoImage(palette: palette);
  }
}

class _CardActionButton extends StatelessWidget {
  const _CardActionButton({
    required this.palette,
    required this.icon,
    required this.count,
    required this.color,
    required this.size,
    required this.onTap,
    this.busy = false,
    this.active = false,
    this.dot = false,
  });

  final AppThemePalette palette;
  final IconData icon;
  final int count;
  final Color color;
  final double size;
  final VoidCallback? onTap;
  final bool busy;
  final bool active;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkResponse(
        onTap: busy ? null : onTap,
        radius: size,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active
                    ? color.withValues(alpha: 0.24)
                    : Colors.black.withValues(alpha: 0.42),
                shape: BoxShape.circle,
                border: Border.all(
                  color: active
                      ? color.withValues(alpha: 0.92)
                      : Colors.white.withValues(alpha: 0.22),
                  width: active ? 1.6 : 1,
                ),
              ),
              child: busy
                  ? SizedBox(
                      width: size * 0.42,
                      height: size * 0.42,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: palette.text,
                      ),
                    )
                  : Icon(
                      icon,
                      size: size * 0.56,
                      color: color,
                      shadows: const [
                        Shadow(color: Colors.black87, blurRadius: 6),
                      ],
                    ),
            ),
            if (count > 0) ...[
              const SizedBox(width: 3),
              Text(
                '$count',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  shadows: const [
                    Shadow(color: Colors.black87, blurRadius: 6),
                  ],
                ),
              ),
            ],
            if (dot)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(left: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.black45),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LikeButton extends StatelessWidget {
  const _LikeButton({
    required this.palette,
    required this.like,
    required this.canLike,
    required this.pending,
    required this.onTap,
  });

  final AppThemePalette palette;
  final CardLike like;
  final bool canLike;
  final bool pending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final filled = like.likedByMe || (!canLike && like.count > 0);
    return _CardActionButton(
      palette: palette,
      icon: filled ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      count: like.count,
      color: filled ? const Color(0xFFF87171) : const Color(0xFFE2E8F0),
      size: 38,
      active: filled,
      busy: pending,
      onTap: canLike ? onTap : null,
    );
  }
}

class _InterestButton extends StatelessWidget {
  const _InterestButton({
    required this.palette,
    required this.marker,
    required this.isOwner,
    required this.busy,
    required this.onTap,
  });

  final AppThemePalette palette;
  final InterestMarker? marker;
  final bool isOwner;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = marker?.seekerCount ?? 0;
    final mine = marker?.hasMyInterest ?? false;
    final pending = (marker?.pendingCount ?? 0) > 0;
    final accepted = marker?.isAccepted ?? false;

    return _CardActionButton(
      palette: palette,
      icon: mine || accepted
          ? Icons.handshake_rounded
          : Icons.handshake_outlined,
      count: count,
      color: accepted ? palette.success : palette.accent,
      size: 44,
      active: mine || accepted || pending,
      dot: isOwner && pending,
      busy: busy,
      onTap: onTap,
    );
  }
}

class _NoImage extends StatelessWidget {
  const _NoImage({required this.palette, this.loading = false});

  final AppThemePalette palette;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: palette.surfaceAlt,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                Icons.image_not_supported_outlined,
                color: palette.muted,
                size: 26,
              ),
            if (!loading) ...[
              const SizedBox(height: 5),
              Text(
                'Bez obrázka',
                style: TextStyle(color: palette.muted, fontSize: 10),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.palette,
    this.icon,
    required this.text,
    this.small = false,
    this.accent = false,
  });

  final AppThemePalette palette;
  final IconData? icon;
  final String text;
  final bool small;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    // Neutral pills sit on the page background, so their text must use the
    // regular foreground colour. Using onAccent made them unreadable on every
    // theme whose accent is light (glass, poke, magic, stone).
    final foreground = accent ? palette.onAccent : palette.text;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 6 : 8,
        vertical: small ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: accent
            ? palette.accent.withValues(alpha: 0.88)
            : palette.background.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: accent ? const Color(0x44FFFFFF) : palette.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: foreground),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: foreground,
              fontSize: small ? 9 : 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCards extends StatelessWidget {
  const _EmptyCards({required this.palette});

  final AppThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.style_outlined, size: 44, color: palette.muted),
            SizedBox(height: 12),
            Text(
              'Balík je prázdny',
              style: TextStyle(
                color: palette.text,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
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

Color _rarityColor(String rarity) {
  final value = rarity.toLowerCase();
  if (value.contains('secret') ||
      value.contains('rainbow') ||
      value.contains('hyper')) {
    return const Color(0xFFF472B6);
  }
  if (value.contains('illustration') ||
      value.contains('alt art') ||
      value.contains('special')) {
    return const Color(0xFFA78BFA);
  }
  if (value.contains('ultra') ||
      value.contains('gold') ||
      value.contains('vmax') ||
      value.contains('vstar') ||
      value.contains('ex') ||
      value.contains('gx')) {
    return const Color(0xFFF59E0B);
  }
  if (value.contains('holo') || value.contains('foil')) {
    return const Color(0xFF8B5CF6);
  }
  if (value.contains('rare')) return const Color(0xFF3B82F6);
  if (value.contains('uncommon')) return const Color(0xFF22C55E);
  return const Color(0xFF64748B);
}
