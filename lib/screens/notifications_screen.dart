import 'package:raritio/l10n/localized_material.dart';

import 'package:raritio/screens/interest_thread_screen.dart';
import 'package:raritio/screens/receive_binder_screen.dart';
import 'package:raritio/screens/shared_binder_detail_screen.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';
import 'package:raritio/utils/notification_text.dart';

/// In-app inbox. Raritio does not use push notifications: everything that
/// happened while the app was closed is loaded here on open.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.service,
    this.theme = 'classic',
    this.onChanged,
    this.onImportTransfer,
  });

  final SharedBinderService service;
  final String theme;
  final VoidCallback? onChanged;
  final ImportTransferCallback? onImportTransfer;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final AppThemePalette _palette = AppThemePalette.forName(widget.theme);
  AppThemePalette get palette => _palette;
  List<NotificationEntry> _entries = const [];
  Set<String> _unreadIds = const {};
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
      final items = await widget.service.getNotifications();
      final entries = buildNotificationEntries(items);
      final unread = <String>{};
      for (final entry in entries) {
        if (entry.isUnread) unread.addAll(entry.ids);
      }
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _unreadIds = unread;
        _loading = false;
      });
      // The user is looking at the inbox now; the badge can go away while the
      // unread highlight stays for this visit.
      if (unread.isNotEmpty) {
        await widget.service.markNotificationsRead();
        widget.onChanged?.call();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _markAllRead() async {
    await widget.service.markNotificationsRead();
    if (!mounted) return;
    setState(() => _unreadIds = const {});
    widget.onChanged?.call();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Všetky upozornenia sú prečítané.')),
    );
  }

  Future<void> _openEntry(NotificationEntry entry) async {
    final item = entry.primary;
    switch (notificationTargetFor(item)) {
      case NotificationTarget.friendRequests:
        // Straight to the Hráči tab where the request can be accepted.
        Navigator.pop(context, 'friend_requests');
        return;
      case NotificationTarget.friends:
        Navigator.pop(context, 'friends');
        return;
      case NotificationTarget.transfer:
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ReceiveBinderScreen(
              service: widget.service,
              theme: widget.theme,
              token: item.transferToken,
              onImported: widget.onImportTransfer,
            ),
          ),
        );
        if (!mounted) return;
        widget.onChanged?.call();
        await _load();
        return;
      case NotificationTarget.interestThread:
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => InterestThreadScreen(
              service: widget.service,
              interestId: item.interestId,
              theme: widget.theme,
              onChanged: widget.onChanged,
            ),
          ),
        );
        if (!mounted) return;
        widget.onChanged?.call();
        await _load();
        return;
      case NotificationTarget.binder:
        await _openBinder(item.binderId);
        return;
      case NotificationTarget.none:
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Obsah upozornenia už nie je dostupný.')),
        );
        return;
    }
  }

  Future<void> _openBinder(String binderId) async {
    try {
      final data = await widget.service.getSharedBinder(binderId);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => SharedBinderDetailScreen(
            service: widget.service,
            summary: data.summary,
            theme: widget.theme,
          ),
        ),
      );
      if (!mounted) return;
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  IconData _icon(RaritioNotification item) {
    if (item.isLike) return Icons.favorite_rounded;
    if (item.isInterest) return Icons.handshake_outlined;
    if (item.isMessage) return Icons.chat_bubble_outline_rounded;
    if (item.isAnswer) return Icons.reply_rounded;
    if (item.isFriendRequest) return Icons.person_add_alt_1_rounded;
    if (item.isBinderTransfer) return Icons.inventory_2_outlined;
    return Icons.how_to_reg_rounded;
  }

  Color _iconColor(RaritioNotification item) {
    if (item.isLike) return const Color(0xFFF87171);
    if (item.isFriendRequest) return palette.accentAlt;
    return palette.accent;
  }

  @override
  Widget build(BuildContext context) {
    final unread = _unreadIds.isNotEmpty;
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
      ),
      child: Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(
          backgroundColor: palette.background,
          foregroundColor: palette.text,
          title: const Text('Upozornenia'),
          actions: [
            if (unread)
              TextButton.icon(
                onPressed: _markAllRead,
                icon: const Icon(Icons.done_all_rounded, size: 18),
                label: const Text('Prečítať'),
              ),
            IconButton(
              onPressed: _load,
              tooltip: tr('Obnoviť'),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_off_rounded, size: 46, color: palette.muted),
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: palette.text),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _load,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Skúsiť znova'),
                      ),
                    ],
                  ),
                ),
              )
            : _entries.isEmpty
            ? _empty()
            : RefreshIndicator(
                onRefresh: _load,
                color: palette.accent,
                backgroundColor: palette.surface,
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 26),
                  itemCount: _entries.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) return _intro();
                    return _tile(_entries[index - 1]);
                  },
                ),
              ),
      ),
    );
  }

  Widget _intro() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 12),
      child: Text(
        'Lajky, záujmy o karty, správy a prijaté balíky od kamošov. Raritio neposiela push notifikácie, preto sa všetko načíta po otvorení appky.',
        style: TextStyle(color: palette.muted, fontSize: 11.5, height: 1.4),
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.notifications_none_rounded,
              size: 48,
              color: palette.muted,
            ),
            const SizedBox(height: 12),
            Text(
              'Žiadne upozornenia',
              style: TextStyle(
                color: palette.text,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Keď niekto lajkne tvoju kartu, prejaví záujem alebo ti napíše, objaví sa to tu.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.muted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(NotificationEntry entry) {
    final item = entry.primary;
    final highlight = _unreadIds.contains(item.id) || entry.isUnread;
    final color = _iconColor(item);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: highlight
            ? palette.accent.withValues(alpha: 0.09)
            : palette.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: highlight
              ? palette.accent.withValues(alpha: 0.42)
              : palette.border,
        ),
      ),
      child: InkWell(
        onTap: () => _openEntry(entry),
        borderRadius: BorderRadius.circular(15),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 10, 10, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(_icon(item), size: 19, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: highlight
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    if (entry.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        entry.subtitle,
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                    if (item.isMessage && item.body.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.text.withValues(alpha: 0.78),
                          fontSize: 11.5,
                          fontStyle: FontStyle.italic,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    notificationAge(entry.createdAt),
                    style: TextStyle(color: palette.muted, fontSize: 9.5),
                  ),
                  const SizedBox(height: 6),
                  if (highlight)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
