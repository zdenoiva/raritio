import 'dart:async';

import 'package:raritio/l10n/localized_material.dart';
import 'package:intl/intl.dart';

import 'package:raritio/screens/shared_card_detail_screen.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';

/// A very small conversation about one card: short texts, no attachments.
class InterestThreadScreen extends StatefulWidget {
  const InterestThreadScreen({
    super.key,
    required this.service,
    required this.interestId,
    this.theme = 'classic',
    this.onChanged,
  });

  final SharedBinderService service;
  final String interestId;
  final String theme;
  final VoidCallback? onChanged;

  @override
  State<InterestThreadScreen> createState() => _InterestThreadScreenState();
}

class _InterestThreadScreenState extends State<InterestThreadScreen> {
  late final AppThemePalette _palette = AppThemePalette.forName(widget.theme);
  AppThemePalette get palette => _palette;
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  Timer? _timer;
  CardInterest? _interest;
  List<InterestMessage> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  bool _responding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) {
      final resumed =
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (mounted && !_loading && !_sending && resumed) {
        _load(quiet: true);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    _scrollController.dispose();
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
      final interest = await widget.service.getCardInterest(widget.interestId);
      if (interest == null) {
        throw Exception('Záujem už nie je dostupný.');
      }
      final messages = await widget.service.getInterestMessages(
        widget.interestId,
      );
      await widget.service.markInterestRead(widget.interestId);
      if (!mounted) return;
      final grew = messages.length != _messages.length;
      setState(() {
        _interest = interest;
        _messages = messages;
        _loading = false;
        _error = null;
      });
      widget.onChanged?.call();
      if (grew) _scrollToEnd();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final body = _controller.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.service.sendInterestMessage(widget.interestId, body);
      _controller.clear();
      if (!mounted) return;
      setState(() => _sending = false);
      await _load(quiet: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      _showError(e);
    }
  }

  Future<void> _respond(bool accept) async {
    if (_responding) return;
    setState(() => _responding = true);
    try {
      await widget.service.respondCardInterest(widget.interestId, accept);
      if (!mounted) return;
      setState(() => _responding = false);
      await _load(quiet: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            accept
                ? 'Záujem je prijatý. Môžete sa dohodnúť v správach.'
                : 'Záujem je odmietnutý.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _responding = false);
      _showError(e);
    }
  }

  void _showError(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final interest = _interest;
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
          title: Text(
            interest?.counterpartNickname ?? 'Záujem',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: _loading && interest == null
            ? const Center(child: CircularProgressIndicator())
            : _error != null && interest == null
            ? _ErrorView(
                message: _error!,
                palette: _palette,
                onRetry: () => _load(),
              )
            : Column(
                children: [
                  if (interest != null) _header(interest),
                  Expanded(
                    child: _messages.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Text(
                                'Zatiaľ žiadne správy. Napíš prvú.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: palette.muted),
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                            itemCount: _messages.length,
                            itemBuilder: (context, index) => _bubble(
                              _messages[index],
                              _messages[index].isMine,
                            ),
                          ),
                  ),
                  if (interest != null) _composer(interest),
                ],
              ),
      ),
    );
  }

  Future<void> _openCard() async {
    final interest = _interest;
    if (interest == null) return;
    try {
      final data = await widget.service.getSharedBinder(interest.binderId);
      Map<String, dynamic>? card;
      final rawCards = data.snapshot['cards'];
      if (rawCards is List) {
        for (final raw in rawCards) {
          if (raw is! Map) continue;
          final map = Map<String, dynamic>.from(raw);
          if (map['id']?.toString() == interest.cardId) {
            card = map;
            break;
          }
        }
      }
      if (card == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Karta už v balíku nie je.')),
        );
        return;
      }

      var like = const CardLike(count: 0, likedByMe: false);
      try {
        like =
            (await widget.service.getCardLikes(
              interest.binderId,
            ))[interest.cardId] ??
            const CardLike(count: 0, likedByMe: false);
      } catch (_) {
        // Likes are optional in the card detail.
      }
      InterestMarker? marker;
      try {
        marker = (await widget.service.getInterestMarkers(
          interest.binderId,
        ))[interest.cardId];
      } catch (_) {
        // Interest markers are optional too.
      }

      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => SharedCardDetailScreen(
            service: widget.service,
            summary: data.summary,
            card: card!,
            initialLike: like,
            onLikeChanged: (_) {},
            initialInterest: marker,
            threadInterestId: interest.id,
            theme: widget.theme,
          ),
        ),
      );
      if (mounted) await _load(quiet: true);
    } catch (e) {
      if (!mounted) return;
      _showError(e);
    }
  }

  Widget _header(CardInterest interest) {
    final color = switch (interest.status) {
      'accepted' => palette.success,
      'declined' => const Color(0xFFFCA5A5),
      _ => palette.accent,
    };
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openCard,
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        padding: const EdgeInsets.all(13),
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
                Icon(Icons.handshake_outlined, size: 18, color: palette.accent),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    interest.cardName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.text,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    interest.statusLabel,
                    style: TextStyle(
                      color: color,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: palette.muted,
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '${interest.binderName} · ${interest.isOwner ? 'má záujem ${interest.counterpartNickname}' : 'balík ${interest.counterpartNickname}'}',
              style: TextStyle(color: palette.muted, fontSize: 11),
            ),
            const SizedBox(height: 2),
            Text(
              'Ťukni na kartu pre jej detail',
              style: TextStyle(color: palette.muted, fontSize: 10),
            ),
            if (interest.isOwner && interest.isOpen) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _responding ? null : () => _respond(true),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Prijať záujem'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _responding ? null : () => _respond(false),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('Odmietnuť'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFCA5A5),
                        side: const BorderSide(color: Color(0x66FCA5A5)),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _composer(CardInterest interest) {
    if (interest.isDeclined) {
      return Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          12 + MediaQuery.of(context).padding.bottom,
        ),
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(top: BorderSide(color: palette.border)),
        ),
        child: Text(
          'Záujem bol odmietnutý. Konverzácia je uzavretá.',
          textAlign: TextAlign.center,
          style: TextStyle(color: palette.muted, fontSize: 12),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.fromLTRB(
        12,
        10,
        12,
        10 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(top: BorderSide(color: palette.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              minLines: 1,
              maxLines: 4,
              maxLength: 300,
              enabled: !_sending,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              style: TextStyle(color: palette.text, fontSize: 13),
              decoration: InputDecoration(
                hintText: tr('Napíš krátku správu…'),
                hintStyle: TextStyle(color: palette.muted),
                counterText: '',
                isDense: true,
                filled: true,
                fillColor: palette.background,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: palette.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: palette.accent),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            onPressed: _sending ? null : _send,
            style: IconButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: palette.onAccent,
            ),
            icon: _sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_rounded, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _bubble(InterestMessage message, bool mine) {
    final created = message.createdAt?.toLocal();
    final time = created == null
        ? ''
        : DateFormat('d. M. HH:mm').format(created);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
        decoration: BoxDecoration(
          color: mine ? palette.accent : palette.surface,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(14),
            topRight: const Radius.circular(14),
            bottomLeft: Radius.circular(mine ? 14 : 4),
            bottomRight: Radius.circular(mine ? 4 : 14),
          ),
          border: mine ? null : Border.all(color: palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.body,
              style: TextStyle(
                color: mine ? palette.onAccent : palette.text,
                fontSize: 13,
                height: 1.32,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              time,
              style: TextStyle(
                color: mine
                    ? palette.onAccent.withValues(alpha: 0.7)
                    : palette.muted,
                fontSize: 9,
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
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Skúsiť znova'),
            ),
          ],
        ),
      ),
    );
  }
}
