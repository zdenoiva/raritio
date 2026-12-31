import 'dart:convert';

import 'package:raritio/l10n/localized_material.dart';

import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';
import 'package:raritio/utils/card_finish.dart';
import 'package:raritio/widgets/card_interest_sheet.dart';
import 'package:raritio/widgets/holo_card_view.dart';

class SharedCardDetailScreen extends StatefulWidget {
  const SharedCardDetailScreen({
    super.key,
    required this.service,
    required this.summary,
    required this.card,
    required this.initialLike,
    required this.onLikeChanged,
    this.initialInterest,
    this.onInterestChanged,
    this.threadInterestId,
    this.theme = 'classic',
  });

  final SharedBinderService service;
  final SharedBinderSummary summary;
  final Map<String, dynamic> card;
  final CardLike initialLike;
  final ValueChanged<CardLike> onLikeChanged;
  final InterestMarker? initialInterest;
  final VoidCallback? onInterestChanged;

  /// Set when the detail was opened from an interest conversation, so the
  /// app bar can offer a direct way back to that conversation.
  final String? threadInterestId;
  final String theme;

  @override
  State<SharedCardDetailScreen> createState() => _SharedCardDetailScreenState();
}

class _SharedCardDetailScreenState extends State<SharedCardDetailScreen> {
  late final AppThemePalette _palette = AppThemePalette.forName(widget.theme);
  AppThemePalette get palette => _palette;
  late CardLike _like = widget.initialLike;
  late InterestMarker? _interest = widget.initialInterest;
  bool _pending = false;
  bool _interestBusy = false;

  Future<void> _toggleLike() async {
    if (_pending || widget.summary.isOwner) return;
    setState(() => _pending = true);
    try {
      final like = await widget.service.toggleCardLike(
        widget.summary.id,
        widget.card['id']?.toString() ?? '',
      );
      if (!mounted) return;
      setState(() {
        _like = like;
        _pending = false;
      });
      widget.onLikeChanged(like);
    } catch (e) {
      if (!mounted) return;
      setState(() => _pending = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Like sa nepodarilo uložiť: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    }
  }

  Future<void> _openInterest() async {
    if (_interestBusy || widget.summary.isOwner) return;
    setState(() => _interestBusy = true);
    final marker = _interest;
    await showCardInterestSheet(
      context: context,
      palette: palette,
      service: widget.service,
      binderId: widget.summary.id,
      binderName: widget.summary.name,
      card: widget.card,
      currentStatus: marker?.myStatus ?? '',
      currentInterestId: marker?.myInterestId ?? '',
    );
    try {
      final markers = await widget.service.getInterestMarkers(
        widget.summary.id,
      );
      if (!mounted) return;
      setState(() {
        _interest = markers[widget.card['id']?.toString() ?? ''];
        _interestBusy = false;
      });
      widget.onInterestChanged?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() => _interestBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final name = card['name']?.toString() ?? 'Karta';
    final set = card['set']?.toString() ?? '';
    final rarity = card['rarity']?.toString() ?? '';
    final number = card['number']?.toString() ?? '';
    final artist = card['artist']?.toString() ?? '';
    final language = card['language']?.toString() ?? '';
    final finish = primaryCardFinish(card);
    final price =
        double.tryParse(
          (card['priceEur'] ?? card['currentPrice'] ?? card['price'] ?? '')
              .toString(),
        ) ??
        0;
    final image = card['imageUri']?.toString() ?? '';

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
          title: Text('Detail karty'),
          actions: [
            if (widget.threadInterestId != null)
              IconButton(
                onPressed: () => Navigator.pop(context),
                tooltip: tr('Späť do konverzácie'),
                icon: const Icon(Icons.forum_outlined),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
          children: [
            HoloCardView(
              image: _cardImage(image),
              finish: finish,
              maxWidth: 320,
              borderRadius: 18,
            ),
            const SizedBox(height: 16),
            Text(
              name,
              style: TextStyle(
                color: palette.text,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              set.isEmpty ? '-' : set,
              style: TextStyle(color: palette.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            _infoRow(
              _infoCard('Jazyk', _languageValue(language)),
              _infoCard('Edícia', set.isEmpty ? '-' : set),
            ),
            const SizedBox(height: 10),
            _infoRow(
              _infoCard('Rarita', rarity.isEmpty ? '-' : rarity),
              _infoCard('Prevedenie', finishLabelFor(finish)),
            ),
            const SizedBox(height: 10),
            _infoRow(
              _infoCard('Číslo', number.isEmpty ? '-' : number),
              _infoCard('Autor', artist.isEmpty ? '-' : artist),
            ),
            const SizedBox(height: 10),
            _infoRow(
              _infoCard(
                'Cena',
                '${price.toStringAsFixed(2).replaceAll('.', ',')} \u20ac',
                valueColor: palette.success,
              ),
              _infoCard('Zdroj ceny', _priceSourceLabel(card)),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: palette.border),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.person_outline_rounded,
                    color: palette.accent,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${widget.summary.ownerNickname} · ${widget.summary.name}',
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _likeRow(),
            const SizedBox(height: 10),
            _interestRow(),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(Widget left, Widget right) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        const SizedBox(width: 10),
        Expanded(child: right),
      ],
    );
  }

  Widget _infoCard(String label, String value, {Color? valueColor}) {
    return Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: TextStyle(color: palette.muted, fontSize: 11)),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: valueColor ?? palette.text,
              fontWeight: FontWeight.w800,
              fontSize: 13,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _interestRow() {
    final owner = widget.summary.isOwner;
    final marker = _interest;
    final status = marker?.myStatus ?? '';
    final count = marker?.seekerCount ?? 0;

    final (String title, String action, Color color) = switch (status) {
      'accepted' => ('Záujem je prijatý', 'Napísať správu', palette.success),
      'declined' => (
        'Záujem bol odmietnutý',
        'Zavrieť',
        const Color(0xFFFCA5A5),
      ),
      '' => ('Máš o kartu záujem?', 'Mám záujem', palette.accent),
      _ => (
        'Záujem odoslaný, čaká na odpoveď',
        'Napísať správu',
        palette.accent,
      ),
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Icon(
            status.isEmpty ? Icons.handshake_outlined : Icons.handshake_rounded,
            color: color,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  owner ? 'Záujem o túto kartu' : title,
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  owner
                      ? count == 0
                            ? 'Zatiaľ nikto neprejavil záujem.'
                            : '$count ${count == 1 ? 'človek má' : 'ľudia majú'} záujem.'
                      : 'Krátka správa je nepovinná. Žiadne platby, len dohoda.',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 10.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (!owner && status != 'declined') ...[
            const SizedBox(width: 6),
            FilledButton(
              onPressed: _interestBusy ? null : _openInterest,
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: palette.onAccent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                minimumSize: Size.zero,
                textStyle: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: _interestBusy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(action),
            ),
          ],
        ],
      ),
    );
  }

  Widget _likeRow() {
    final owner = widget.summary.isOwner;
    final liked = _like.likedByMe;
    final count = _like.count;
    const likeColor = Color(0xFFF87171);
    final iconColor = liked || (owner && count > 0) ? likeColor : palette.muted;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        children: [
          Icon(
            liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            color: iconColor,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  owner
                      ? 'Lajky od kamošov'
                      : liked
                      ? 'Karta sa ti páči'
                      : 'Páči sa ti karta?',
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  count == 0
                      ? (owner ? 'Zatiaľ žiadny like.' : 'Zatiaľ bez likeov.')
                      : (owner
                            ? 'Kamoši dali $count ${_likeWord(count)}.'
                            : '$count ${_likeWord(count)}'),
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 10.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (!owner) ...[
            const SizedBox(width: 6),
            if (_pending)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (liked)
              OutlinedButton.icon(
                onPressed: _toggleLike,
                icon: const Icon(Icons.favorite_rounded, size: 16),
                label: const Text('Odobrať'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: likeColor,
                  side: const BorderSide(color: Color(0x66F87171)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  minimumSize: Size.zero,
                  textStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else
              FilledButton.icon(
                onPressed: _toggleLike,
                icon: const Icon(Icons.favorite_border_rounded, size: 16),
                label: const Text('Dať like'),
                style: FilledButton.styleFrom(
                  backgroundColor: likeColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  minimumSize: Size.zero,
                  textStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  String _likeWord(int count) {
    if (count == 1) return 'like';
    if (count >= 2 && count <= 4) return 'likey';
    return 'likeov';
  }

  String _languageValue(String value) {
    final code = value.toLowerCase().replaceAll('_', '-');
    if (code.startsWith('en')) return '🇬🇧 Angličtina';
    if (code.startsWith('ja')) return '🇯🇵 Japončina';
    if (code.startsWith('zh-tw') || code.startsWith('zh-hant')) {
      return '🇹🇼 Čínština (tradičná)';
    }
    if (code.startsWith('zh')) return '🇨🇳 Čínština';
    if (code.startsWith('ko')) return '🇰🇷 Kórejčina';
    if (code.startsWith('de')) return '🇩🇪 Nemčina';
    if (code.startsWith('fr')) return '🇫🇷 Francúzština';
    if (code.startsWith('es')) return '🇪🇸 Španielčina';
    if (code.startsWith('it')) return '🇮🇹 Taliančina';
    if (code.startsWith('pt')) return '🇵🇹 Portugalčina';
    return code.isEmpty ? '-' : value;
  }

  String _priceSourceLabel(Map<String, dynamic> card) {
    final source = (card['priceSource'] ?? card['source'] ?? '')
        .toString()
        .toLowerCase();
    if (source == 'pricecharting') return 'PriceCharting';
    if (source == 'cardmarket') return 'Cardmarket';
    if (source == 'tcgplayer') return 'TCGPlayer';
    if (source == 'scryfall') return 'Scryfall';
    if (source == 'tcgdex') return 'TCGdex';
    return source.isEmpty ? '-' : source;
  }

  Widget _cardImage(String uri) {
    if (uri.startsWith('data:image') && uri.contains(',')) {
      try {
        return Image.memory(
          base64Decode(uri.split(',').last),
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
          return _NoImage(palette: palette);
        },
      );
    }
    return _NoImage(palette: palette);
  }
}

class _NoImage extends StatelessWidget {
  const _NoImage({required this.palette});

  final AppThemePalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: palette.surfaceAlt,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.image_not_supported_outlined,
              size: 40,
              color: palette.muted,
            ),
            SizedBox(height: 8),
            Text(
              'Bez obrázka',
              style: TextStyle(color: palette.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
