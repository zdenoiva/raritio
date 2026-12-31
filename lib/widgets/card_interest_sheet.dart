import 'package:raritio/l10n/localized_material.dart';

import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';

/// Bottom sheet where a viewer says "Mám záujem" about one shared card.
///
/// Returns the interest id when the user asked to open the conversation, so
/// the caller can push the thread after refreshing its own state.
Future<String?> showCardInterestSheet({
  required BuildContext context,
  required AppThemePalette palette,
  required SharedBinderService service,
  required String binderId,
  required String binderName,
  required Map<String, dynamic> card,
  String currentStatus = '',
  String currentInterestId = '',
}) async {
  final controller = TextEditingController();
  var sending = false;
  String? error;

  final hasInterest = currentStatus.isNotEmpty;
  final closed = currentStatus == 'declined';
  final cardName = card['name']?.toString() ?? 'Karta';
  final setName = card['set']?.toString() ?? '';

  final result = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
      ),
      child: StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          Future<void> submit() async {
            final message = controller.text.trim();
            if (message.isEmpty) {
              setSheetState(() => error = 'Napíš krátku správu.');
              return;
            }
            setSheetState(() {
              sending = true;
              error = null;
            });
            try {
              final interest = await service.sendCardInterest(
                binderId: binderId,
                cardId: card['id']?.toString() ?? '',
                cardName: cardName,
                message: message,
              );
              if (!sheetContext.mounted) return;
              Navigator.pop(sheetContext, interest?.id ?? '');
            } catch (e) {
              if (!sheetContext.mounted) return;
              setSheetState(() {
                sending = false;
                error = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          return Container(
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(26),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.of(sheetContext).padding.bottom,
            ),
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
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: palette.accent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.handshake_outlined,
                          color: palette.accent,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              hasInterest ? 'Tvoj záujem' : 'Mám záujem',
                              style: TextStyle(
                                color: palette.text,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '$cardName · $binderName',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (hasInterest)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _statusColor(
                              currentStatus,
                              palette,
                            ).withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _statusLabel(currentStatus),
                            style: TextStyle(
                              color: _statusColor(currentStatus, palette),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.surfaceAlt,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.border),
                    ),
                    child: Text(
                      hasInterest
                          ? 'Majiteľ už vie, že máš záujem. Môžeš mu poslať ďalšiu krátku správu.'
                          : 'Majiteľ dostane upozornenie, že máš o kartu záujem. Krátka správa pomôže dohodnúť sa.',
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                  if (setName.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      setName,
                      style: TextStyle(color: palette.muted, fontSize: 11),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (closed)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.surfaceAlt,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: palette.border),
                      ),
                      child: Text(
                        'Záujem bol odmietnutý, preto sa už nedá poslať ďalšia správa.',
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    )
                  else ...[
                  TextField(
                    controller: controller,
                    maxLines: 3,
                    minLines: 2,
                    maxLength: 300,
                    enabled: !sending,
                    textCapitalization: TextCapitalization.sentences,
                    style: TextStyle(color: palette.text, fontSize: 13),
                    decoration: InputDecoration(
                      labelText: tr('Krátka správa (nepovinné)'),
                      hintText: tr('napr. Máš ju ešte? Viem ponúknuť…'),
                      labelStyle: TextStyle(color: palette.muted),
                      hintStyle: TextStyle(color: palette.muted),
                      counterStyle: TextStyle(color: palette.muted),
                      filled: true,
                      fillColor: palette.background,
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
                  if (error != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: Color(0xFFFCA5A5),
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: sending ? null : submit,
                    icon: sending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded, size: 18),
                    label: Text(
                      hasInterest ? 'Poslať správu' : 'Poslať záujem',
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                  ],
                  if (hasInterest && currentInterestId.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    TextButton.icon(
                      onPressed: sending
                          ? null
                          : () => Navigator.pop(
                              sheetContext,
                              currentInterestId,
                            ),
                      icon: const Icon(Icons.forum_outlined, size: 18),
                      label: const Text('Otvoriť konverzáciu'),
                      style: TextButton.styleFrom(
                        foregroundColor: palette.accent,
                      ),
                    ),
                  ],
                  TextButton(
                    onPressed: sending
                        ? null
                        : () => Navigator.pop(sheetContext),
                    child: Text(
                      'Zavrieť',
                      style: TextStyle(color: palette.muted),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  controller.dispose();
  return result;
}

String _statusLabel(String status) {
  return switch (status) {
    'accepted' => 'Prijaté',
    'declined' => 'Odmietnuté',
    _ => 'Čaká na odpoveď',
  };
}

Color _statusColor(String status, AppThemePalette palette) {
  return switch (status) {
    'accepted' => palette.success,
    'declined' => const Color(0xFFFCA5A5),
    _ => palette.accent,
  };
}
