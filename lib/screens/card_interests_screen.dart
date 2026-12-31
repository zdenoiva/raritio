import 'package:raritio/l10n/localized_material.dart';
import 'package:intl/intl.dart';

import 'package:raritio/screens/interest_thread_screen.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';

/// All card interests of the current player: received and sent.
class CardInterestsScreen extends StatefulWidget {
  const CardInterestsScreen({
    super.key,
    required this.service,
    this.theme = 'classic',
    this.onChanged,
  });

  final SharedBinderService service;
  final String theme;
  final VoidCallback? onChanged;

  @override
  State<CardInterestsScreen> createState() => _CardInterestsScreenState();
}

class _CardInterestsScreenState extends State<CardInterestsScreen> {
  late final AppThemePalette _palette = AppThemePalette.forName(widget.theme);
  AppThemePalette get palette => _palette;
  List<CardInterest> _interests = const [];
  bool _loading = true;
  String? _error;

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
      final interests = await widget.service.getMyCardInterests();
      if (!mounted) return;
      setState(() {
        _interests = interests;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _open(CardInterest interest) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => InterestThreadScreen(
          service: widget.service,
          interestId: interest.id,
          theme: widget.theme,
          onChanged: widget.onChanged,
        ),
      ),
    );
    if (!mounted) return;
    widget.onChanged?.call();
    await _load();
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
        tabBarTheme: TabBarThemeData(
          indicatorColor: palette.accent,
          labelColor: palette.text,
          unselectedLabelColor: palette.muted,
        ),
      ),
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          backgroundColor: palette.background,
          appBar: AppBar(
            backgroundColor: palette.background,
            foregroundColor: palette.text,
            title: const Text('Zájmy o karty'),
            actions: [
              IconButton(
                onPressed: _load,
                tooltip: tr('Obnoviť'),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
            bottom: TabBar(
              tabs: [
                Tab(text: tr('Prijaté')),
                Tab(text: tr('Odoslané')),
              ],
            ),
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? _ErrorView(
                  message: _error!,
                  palette: _palette,
                  onRetry: _load,
                )
              : TabBarView(
                  children: [
                    _list(
                      _interests.where((item) => item.isOwner).toList(),
                      ownerSide: true,
                    ),
                    _list(
                      _interests.where((item) => !item.isOwner).toList(),
                      ownerSide: false,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _list(List<CardInterest> items, {required bool ownerSide}) {
    return RefreshIndicator(
      onRefresh: _load,
      color: palette.accent,
      backgroundColor: palette.surface,
      child: items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(28, 60, 28, 28),
              children: [
                Icon(
                  Icons.handshake_outlined,
                  size: 48,
                  color: palette.muted,
                ),
                const SizedBox(height: 12),
                Text(
                  ownerSide
                      ? 'Zatiaľ nikto nemá záujem o tvoje karty'
                      : 'Zatiaľ si neprejavil záujem o žiadnu kartu',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  ownerSide
                      ? 'Keď niekto klikne na „Mám záujem“ pri karte v tvojom zdieľanom balíku, objaví sa tu.'
                      : 'V zdieľanom balíku kamoša klikni na handshake pri karte, o ktorú máš záujem.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
              itemCount: items.length,
              itemBuilder: (context, index) => _tile(items[index]),
            ),
    );
  }

  Widget _tile(CardInterest interest) {
    final time = interest.lastMessageAt?.toLocal();
    final timeText = time == null ? '' : DateFormat('d. M. HH:mm').format(time);
    final color = switch (interest.status) {
      'accepted' => palette.success,
      'declined' => const Color(0xFFFCA5A5),
      _ => palette.accent,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: interest.unreadCount > 0
              ? palette.accent.withValues(alpha: 0.6)
              : palette.border,
        ),
      ),
      child: InkWell(
        onTap: () => _open(interest),
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: palette.accent,
                    foregroundColor: palette.onAccent,
                    child: Text(
                      interest.counterpartNickname.isEmpty
                          ? '?'
                          : interest.counterpartNickname.characters.first
                                .toUpperCase(),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (interest.unreadCount > 0)
                    Positioned(
                      right: -2,
                      top: -2,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444),
                          shape: BoxShape.circle,
                          border: Border.all(color: palette.surface, width: 2),
                        ),
                        child: Text(
                          '${interest.unreadCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            interest.counterpartNickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.text,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Text(
                          timeText,
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          Icons.handshake_outlined,
                          size: 13,
                          color: palette.accent,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '${interest.cardName} · ${interest.binderName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (interest.lastMessage.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        interest.lastMessage,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.text.withValues(alpha: 0.82),
                          fontSize: 11.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        interest.statusLabel,
                        style: TextStyle(
                          color: color,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: palette.muted, size: 20),
            ],
          ),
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
