import 'package:raritio/l10n/localized_material.dart';
import 'package:flutter/services.dart';

import 'package:raritio/services/app_pin_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';

Future<String?> showCreatePinDialog(
  BuildContext context, {
  required String title,
  String? subtitle,
  AppThemePalette? palette,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _CreatePinDialog(
      title: title,
      subtitle: subtitle,
      palette: palette ?? AppThemePalette.forName(null),
    ),
  );
}

Future<bool> showVerifyPinDialog(
  BuildContext context, {
  required String title,
  String? subtitle,
  required Future<bool> Function(String pin) verify,
  AppThemePalette? palette,
}) async {
  final result = await _showPinPrompt(
    context,
    title: title,
    subtitle: subtitle,
    verify: verify,
    palette: palette,
  );
  return result != null;
}

Future<String?> showPinEntryDialog(
  BuildContext context, {
  required String title,
  String? subtitle,
  String? helper,
  AppThemePalette? palette,
}) {
  return _showPinPrompt(
    context,
    title: title,
    subtitle: subtitle,
    helper: helper,
    palette: palette,
    verify: (_) async => true,
  );
}

Future<String?> _showPinPrompt(
  BuildContext context, {
  required String title,
  String? subtitle,
  String? helper,
  required Future<bool> Function(String pin) verify,
  AppThemePalette? palette,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _VerifyPinDialog(
      title: title,
      subtitle: subtitle,
      helper: helper,
      palette: palette ?? AppThemePalette.forName(null),
      verify: verify,
    ),
  );
}

class _PinField extends StatelessWidget {
  const _PinField({
    super.key,
    required this.controller,
    required this.palette,
    required this.label,
    required this.autofocus,
    this.focusNode,
    this.onSubmitted,
    this.onChanged,
    this.textInputAction,
  });

  final TextEditingController controller;
  final AppThemePalette palette;
  final String label;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      obscureText: true,
      keyboardType: TextInputType.number,
      textInputAction: textInputAction,
      textAlign: TextAlign.center,
      maxLength: 6,
      style: TextStyle(
        color: palette.text,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: 7,
      ),
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        isDense: true,
        filled: true,
        fillColor: palette.surfaceAlt,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        labelStyle: TextStyle(color: palette.muted, fontSize: 13),
        floatingLabelStyle: TextStyle(color: palette.muted, fontSize: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.accent, width: 1.5),
        ),
      ),
    );
  }
}

/// Compact, scrollable dialog shell shared by the PIN dialogs. It stays
/// usable with the keyboard open: the dialog shrinks above the keyboard and
/// its content scrolls instead of letting the buttons cover the PIN fields.
class _PinDialogShell extends StatelessWidget {
  const _PinDialogShell({required this.palette, required this.children});

  final AppThemePalette palette;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.border),
      ),
      child: ConstrainedBox(
        key: const ValueKey('pin-dialog-surface'),
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

Widget _pinDialogTitle(String text, AppThemePalette palette) {
  return Text(
    text,
    style: TextStyle(
      color: palette.text,
      fontWeight: FontWeight.w800,
      fontSize: 17,
      height: 1.2,
    ),
  );
}

Widget _pinDialogSubtitle(String? text, AppThemePalette palette) {
  return Text(
    text ?? '',
    style: TextStyle(color: palette.muted, height: 1.35, fontSize: 13),
  );
}

Widget _pinDialogActions({
  required List<Widget> children,
}) {
  return Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: children,
  );
}

class _CreatePinDialog extends StatefulWidget {
  const _CreatePinDialog({
    required this.title,
    required this.subtitle,
    required this.palette,
  });

  final String title;
  final String? subtitle;
  final AppThemePalette palette;

  @override
  State<_CreatePinDialog> createState() => _CreatePinDialogState();
}

class _CreatePinDialogState extends State<_CreatePinDialog> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  final _secondFocus = FocusNode();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _secondFocus.dispose();
    super.dispose();
  }

  void _save() {
    final pin = _first.text.trim();
    final confirm = _second.text.trim();
    final problem = AppPinService.validatePin(pin);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    if (pin != confirm) {
      setState(() => _error = 'Zadané PINy sa nezhodujú.');
      return;
    }
    Navigator.pop(context, pin);
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return _PinDialogShell(
      palette: palette,
      children: [
        _pinDialogTitle(widget.title, palette),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 6),
          _pinDialogSubtitle(widget.subtitle, palette),
        ],
        const SizedBox(height: 14),
        _PinField(
          key: const ValueKey('pin-create-first'),
          controller: _first,
          palette: palette,
          label: 'Nový 6-miestny PIN',
          autofocus: true,
          textInputAction: TextInputAction.next,
          onChanged: (value) {
            if (_error != null) setState(() => _error = null);
            if (value.length == 6) _secondFocus.requestFocus();
          },
          onSubmitted: (_) => _secondFocus.requestFocus(),
        ),
        const SizedBox(height: 8),
        _PinField(
          key: const ValueKey('pin-create-second'),
          controller: _second,
          focusNode: _secondFocus,
          palette: palette,
          label: 'Zopakovať PIN',
          autofocus: false,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _save(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            key: const ValueKey('pin-create-error'),
            style: TextStyle(
              color: palette.accentAlt,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 6),
        _pinDialogActions(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Zrušiť', style: TextStyle(color: palette.muted)),
            ),
            const SizedBox(width: 4),
            FilledButton(
              key: const ValueKey('pin-create-save'),
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.onAccent,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: _save,
              child: const Text('Uložiť PIN'),
            ),
          ],
        ),
      ],
    );
  }
}

class _VerifyPinDialog extends StatefulWidget {
  const _VerifyPinDialog({
    required this.title,
    required this.subtitle,
    required this.palette,
    required this.verify,
    this.helper,
  });

  final String title;
  final String? subtitle;
  final String? helper;
  final AppThemePalette palette;
  final Future<bool> Function(String pin) verify;

  @override
  State<_VerifyPinDialog> createState() => _VerifyPinDialogState();
}

class _VerifyPinDialogState extends State<_VerifyPinDialog> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final pin = _controller.text.trim();
    if (pin.length != 6) {
      setState(() => _error = 'Zadaj 6-miestny PIN.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.verify(pin);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, pin);
    } else {
      setState(() {
        _busy = false;
        _error = 'Nesprávny PIN.';
        _controller.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    return _PinDialogShell(
      palette: palette,
      children: [
        _pinDialogTitle(widget.title, palette),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 6),
          _pinDialogSubtitle(widget.subtitle, palette),
        ],
        const SizedBox(height: 14),
        _PinField(
          key: const ValueKey('pin-verify-input'),
          controller: _controller,
          palette: palette,
          label: 'PIN',
          autofocus: true,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
        if (widget.helper != null) ...[
          const SizedBox(height: 8),
          Text(
            widget.helper!,
            style: TextStyle(color: palette.muted, fontSize: 12, height: 1.35),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            key: const ValueKey('pin-verify-error'),
            style: TextStyle(
              color: palette.accentAlt,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 6),
        _pinDialogActions(
          children: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: Text('Zrušiť', style: TextStyle(color: palette.muted)),
            ),
            const SizedBox(width: 4),
            FilledButton(
              key: const ValueKey('pin-verify-submit'),
              style: FilledButton.styleFrom(
                backgroundColor: palette.accent,
                foregroundColor: palette.onAccent,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 16),
              ),
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Pokračovať'),
            ),
          ],
        ),
      ],
    );
  }
}
