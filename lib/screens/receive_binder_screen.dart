import 'package:raritio/l10n/localized_material.dart';
import 'package:flutter/services.dart';

import 'package:raritio/screens/qr_scan_screen.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';

typedef ImportTransferCallback = Future<void> Function(BinderTransferPreview preview);

/// Receive a private binder copy ("Poslať balík"). The screen shows a normal
/// binder preview without any sender information and imports it as a local
/// binder.
class ReceiveBinderScreen extends StatefulWidget {
  const ReceiveBinderScreen({
    super.key,
    required this.service,
    this.theme = 'classic',
    this.token = '',
    this.onImported,
  });

  final SharedBinderService service;
  final String theme;
  final String token;
  final ImportTransferCallback? onImported;

  @override
  State<ReceiveBinderScreen> createState() => _ReceiveBinderScreenState();
}

class _ReceiveBinderScreenState extends State<ReceiveBinderScreen> {
  late final AppThemePalette _palette = AppThemePalette.forName(widget.theme);
  late final TextEditingController _tokenController;
  BinderTransferPreview? _preview;
  bool _loading = false;
  bool _claiming = false;
  String? _error;
  String _loadedToken = '';

  @override
  void initState() {
    super.initState();
    _tokenController = TextEditingController(
      text: SharedBinderService.normalizeTransferToken(widget.token),
    );
    if (widget.token.trim().isNotEmpty) {
      _loadToken(widget.token);
    }
  }

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  String _money(num value) =>
      '${value.toStringAsFixed(2).replaceAll('.', ',')} €';

  Future<void> _loadToken(String raw) async {
    final token = SharedBinderService.extractTransferToken(raw);
    if (token.isEmpty) {
      setState(() => _error = 'Zadaj alebo naskenuj kód balíka.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
      _loadedToken = token;
      _tokenController.text = token;
    });
    try {
      final preview = await widget.service.getBinderTransfer(token);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _preview = preview;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _scanQr() async {
    final raw = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (context) => const QrScanScreen(title: 'Naskenovať QR balíka'),
      ),
    );
    if (!mounted || raw == null || raw.trim().isEmpty) return;
    await _loadToken(raw);
  }

  Future<void> _claim() async {
    final preview = _preview;
    if (preview == null || _claiming) return;
    setState(() {
      _claiming = true;
      _error = null;
    });
    try {
      final claimed = await widget.service.claimBinderTransfer(
        _loadedToken.isEmpty ? preview.token : _loadedToken,
      );
      await widget.onImported?.call(claimed);
      if (!mounted) return;
      Navigator.pop(context, claimed);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _claiming = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Widget _cardPreview(BinderTransferPreview preview) {
    final cards = (preview.snapshot['cards'] is List)
        ? (preview.snapshot['cards'] as List)
        : const [];
    final images = <String>[];
    for (final raw in cards) {
      if (raw is! Map) continue;
      final uri = (raw['imageUri'] ?? '').toString();
      if (uri.startsWith('http') && !images.contains(uri)) images.add(uri);
      if (images.length >= 3) break;
    }
    final count = preview.cardCount > 0
        ? preview.cardCount
        : cards.fold<int>(
            0,
            (sum, raw) =>
                sum +
                (raw is Map
                    ? (int.tryParse(raw['quantity']?.toString() ?? '') ?? 1)
                    : 1),
          );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF16161A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF2D2D35)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            height: 82,
            child: Stack(
              children: [
                for (var i = 0; i < 3; i++)
                  Positioned(
                    left: i == 0 ? 0 : i == 1 ? 18 : 36,
                    top: i == 1 ? 0 : 4,
                    child: Transform.rotate(
                      angle: (i - 1) * 0.16,
                      child: Container(
                        width: 42,
                        height: 58,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E1E24),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0x33FFFFFF),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: images.isNotEmpty
                            ? Image.network(
                                images[i % images.length],
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const SizedBox(),
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  preview.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFF8FAFC),
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$count kariet · ${_money(preview.totalValue)}',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = _palette;
    final preview = _preview;
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: palette.accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: palette.accent,
          onPrimary: palette.onAccent,
          surface: palette.surface,
          onSurface: palette.text,
        ),
        scaffoldBackgroundColor: palette.background,
        appBarTheme: AppBarTheme(
          backgroundColor: palette.background,
          foregroundColor: palette.text,
        ),
      ),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Prijať balík'),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(
                'Balík sa uloží medzi tvoje balíky ako vlastný. Môžeš ho premenovať, triediť aj upravovať.',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              if (preview == null) ...[
                TextField(
                  controller: _tokenController,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9A-Za-z\-\s]')),
                    LengthLimitingTextInputFormatter(40),
                  ],
                  style: const TextStyle(
                    color: Color(0xFFF8FAFC),
                    fontFamily: 'monospace',
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('Kód balíka'),
                    hintText: tr('napr. 7F3A9C2B8D10'),
                    filled: true,
                    fillColor: const Color(0xFF16161A),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(13),
                      borderSide: const BorderSide(color: Color(0xFF2D2D35)),
                    ),
                  ),
                  onSubmitted: _loadToken,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _loading
                            ? null
                            : () => _loadToken(_tokenController.text),
                        icon: const Icon(Icons.search_rounded, size: 18),
                        label: Text(_loading ? 'Načítavam…' : 'Načítať balík'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _scanQr,
                      icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                      label: const Text('QR kód'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Zrušiť'),
                ),
              ] else ...[
                _cardPreview(preview),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16161A),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: const Color(0xFF2D2D35)),
                  ),
                  child: const Text(
                    'Po prijatí to bude úplne normálny balík v tvojej zbierke. Karty sa načítajú z tvojich zdrojov a ceny sa budú aktualizovať rovnako ako pri vlastnom balíku.',
                    style: TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _claiming ? null : _claim,
                  icon: _claiming
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_done_rounded, size: 18),
                  label: Text(
                    _claiming ? 'Pridávam…' : 'Pridať medzi moje balíky',
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _claiming
                      ? null
                      : () {
                          Navigator.pop(context);
                        },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  child: const Text('Zrušiť'),
                ),
              ],
              if (_error != null && _error!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: const Color(0x22EF4444),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: const Color(0x66EF4444)),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      color: Color(0xFFFCA5A5),
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
