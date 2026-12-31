import 'package:raritio/l10n/localized_material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';

/// "Poslať balík": sends a private copy of the binder. The copy has no
/// sender name, no likes and no link back to the sender's binder.
Future<void> showSendBinderSheet(
  BuildContext context, {
  required String name,
  required Map<String, dynamic> snapshot,
  required int cardCount,
  required double totalValue,
  required SharedBinderService service,
  String theme = 'classic',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _SendBinderSheet(
      name: name,
      snapshot: snapshot,
      cardCount: cardCount,
      totalValue: totalValue,
      service: service,
      theme: theme,
    ),
  );
}

class _SendBinderSheet extends StatefulWidget {
  const _SendBinderSheet({
    required this.name,
    required this.snapshot,
    required this.cardCount,
    required this.totalValue,
    required this.service,
    required this.theme,
  });

  final String name;
  final Map<String, dynamic> snapshot;
  final int cardCount;
  final double totalValue;
  final SharedBinderService service;
  final String theme;

  @override
  State<_SendBinderSheet> createState() => _SendBinderSheetState();
}

class _SendBinderSheetState extends State<_SendBinderSheet> {
  String _token = '';
  bool _creating = true;
  String? _error;

  bool _loadingFriends = true;
  String? _friendsError;
  List<FriendProfile> _friends = const [];
  final Set<String> _selectedFriendIds = <String>{};
  bool _sendingFriends = false;

  @override
  void initState() {
    super.initState();
    _createTransfer();
    _loadFriends();
  }

  Future<void> _createTransfer() async {
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final token = await widget.service.createBinderTransfer(
        name: widget.name,
        snapshot: widget.snapshot,
        cardCount: widget.cardCount,
        totalValue: widget.totalValue,
      );
      if (!mounted) return;
      setState(() {
        _token = token;
        _creating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadFriends() async {
    try {
      final friends = await widget.service.getFriends();
      if (!mounted) return;
      setState(() {
        _friends = friends;
        _loadingFriends = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingFriends = false;
        _friendsError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  String _money(num value) =>
      '${value.toStringAsFixed(2).replaceAll('.', ',')} €';

  Future<void> _copyCode() async {
    if (_token.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _token));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Kód balíka je skopírovaný.')));
  }

  Future<void> _copyLink() async {
    if (_token.isEmpty) return;
    await Clipboard.setData(
      ClipboardData(text: widget.service.receiveLink(_token)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Odkaz na balík je skopírovaný.')),
    );
  }

  Future<void> _share() async {
    if (_token.isEmpty) return;
    final text =
        'Posielam ti balík „${widget.name}“ v Raritio.\n'
        'Kód: $_token\n${widget.service.receiveLink(_token)}';
    await SharePlus.instance.share(
      ShareParams(text: text, subject: 'Raritio - ${widget.name}'),
    );
  }

  Future<void> _sendToFriends() async {
    if (_token.isEmpty || _selectedFriendIds.isEmpty || _sendingFriends) return;
    setState(() {
      _sendingFriends = true;
      _error = null;
    });
    try {
      final sent = await widget.service.sendBinderTransferToFriends(
        name: widget.name,
        snapshot: widget.snapshot,
        cardCount: widget.cardCount,
        totalValue: widget.totalValue,
        friendIds: _selectedFriendIds.toList(),
      );
      if (!mounted) return;
      setState(() {
        _sendingFriends = false;
        _selectedFriendIds.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sent > 0
                ? 'Balík poslaný kamošom: $sent. Upozornenie dostanú v appke.'
                : 'Nepodarilo sa poslať balík — vybraní kamoši sa nenašli.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sendingFriends = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    final palette = AppThemePalette.forName(widget.theme);
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.92,
      ),
      decoration: BoxDecoration(
        color: palette.background,
        border: Border(top: BorderSide(color: palette.border)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      ),
      padding: EdgeInsets.fromLTRB(18, 12, 18, 18 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: palette.accentGradient),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(
                    Icons.send_rounded,
                    color: palette.onAccent,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Poslať balík',
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${widget.name} · ${widget.cardCount} kariet · ${_money(widget.totalValue)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: palette.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Kamoš dostane kópiu celého balíka bez tvojho mena. Po prijatí si ju uloží ako vlastný balík — môže ho upravovať presne ako svoj.',
              style: TextStyle(
                color: palette.muted,
                fontSize: 12,
                height: 1.42,
              ),
            ),
            const SizedBox(height: 14),
            if (_creating)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 30),
                child: Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: palette.accent,
                  ),
                ),
              )
            else if (_token.isNotEmpty) ...[
              Center(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: QrImageView(
                    data: widget.service.receiveLink(_token),
                    version: QrVersions.auto,
                    size: 190,
                    padding: EdgeInsets.zero,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Color(0xFF0A0A0C),
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Color(0xFF0A0A0C),
                    ),
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              InkWell(
                onTap: _copyCode,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.border),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.vpn_key_rounded,
                        size: 18,
                        color: palette.accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SelectableText(
                          _token,
                          style: TextStyle(
                            color: palette.text,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.4,
                            fontFamily: 'monospace',
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Icon(Icons.copy_rounded, size: 18, color: palette.muted),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Platí 7 dní · jednorazový kód. Kamoš ho zadá v Balíky → Prijať balík alebo naskenuje QR.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 10.5,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _share,
                icon: const Icon(Icons.android_rounded, size: 18),
                label: const Text('Poslať cez aplikácie'),
                style: FilledButton.styleFrom(
                  backgroundColor: palette.accent,
                  foregroundColor: palette.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _copyCode,
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('Kopírovať kód'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.accent,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _copyLink,
                      icon: const Icon(Icons.link_rounded, size: 17),
                      label: const Text('Kopírovať odkaz'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.accent,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (_error != null && _error!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0x22EF4444),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: const Color(0x66EF4444)),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFFCA5A5),
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ),
            ],
            if (_token.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: palette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Poslať kamošovi v Raritio',
                      style: TextStyle(
                        color: palette.text,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Kamoš dostane upozornenie v appke. Po kliknutí sa mu rovno otvorí obrazovka na prijatie balíka.',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 11,
                        height: 1.38,
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (_loadingFriends)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: palette.accent,
                            ),
                          ),
                        ),
                      )
                    else if (_friendsError != null)
                      Text(
                        _friendsError!,
                        style: const TextStyle(
                          color: Color(0xFFFCA5A5),
                          fontSize: 11,
                        ),
                      )
                    else if (_friends.isEmpty)
                      Text(
                        'Zatiaľ nemáš kamošov. Pridaj si ich v Zdieľané → Kamoši.',
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 11,
                          height: 1.35,
                        ),
                      )
                    else ...[
                      ..._friends.map(
                        (friend) => Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                          value: _selectedFriendIds.contains(friend.id),
                          onChanged: (checked) {
                            setState(() {
                              if (checked == true) {
                                _selectedFriendIds.add(friend.id);
                              } else {
                                _selectedFriendIds.remove(friend.id);
                              }
                            });
                          },
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          activeColor: palette.accent,
                          checkColor: palette.onAccent,
                          title: Text(
                            friend.nickname,
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                            subtitle: Text(
                              'Friend kód: ${friend.friendCode}',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed:
                              _selectedFriendIds.isEmpty || _sendingFriends
                              ? null
                              : _sendToFriends,
                          icon: _sendingFriends
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: palette.onAccent,
                                  ),
                                )
                              : const Icon(
                                  Icons.notifications_active_rounded,
                                  size: 18,
                                ),
                          label: Text(
                            _sendingFriends
                                ? 'Posielam…'
                                : 'Poslať kamošom (${_selectedFriendIds.length})',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.accent,
                            foregroundColor: palette.onAccent,
                            disabledBackgroundColor: palette.surfaceAlt,
                            disabledForegroundColor: palette.muted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.text,
                side: BorderSide(color: palette.border),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              child: const Text('Zavrieť'),
            ),
          ],
        ),
      ),
    );
  }
}
