import 'package:flutter/material.dart';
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
    this.onSubmitted,
  });

  final TextEditingController controller;
  final AppThemePalette palette;
  final String label;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      obscureText: true,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      maxLength: 6,
      style: TextStyle(
        color: palette.text,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: 8,
      ),
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        filled: true,
        fillColor: palette.surfaceAlt,
        labelStyle: TextStyle(color: palette.muted),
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
    return AlertDialog(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.border),
      ),
      title: Text(
        widget.title,
        style: TextStyle(color: palette.text, fontWeight: FontWeight.w800),
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.subtitle != null) ...[
              Text(
                widget.subtitle!,
                style: TextStyle(color: palette.muted, height: 1.4),
              ),
              const SizedBox(height: 16),
            ],
            _PinField(
              key: const ValueKey('pin-create-first'),
              controller: _first,
              palette: palette,
              label: 'Nový 6-miestny PIN',
              autofocus: true,
              onSubmitted: (_) => _secondFocus.requestFocus(),
            ),
            const SizedBox(height: 10),
            _PinField(
              key: const ValueKey('pin-create-second'),
              controller: _second,
              palette: palette,
              label: 'Zopakovať PIN',
              autofocus: false,
              onSubmitted: (_) => _save(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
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
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Zrušiť', style: TextStyle(color: palette.muted)),
        ),
        FilledButton(
          key: const ValueKey('pin-create-save'),
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: palette.onAccent,
          ),
          onPressed: _save,
          child: const Text('Uložiť PIN'),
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
    return AlertDialog(
      backgroundColor: palette.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.border),
      ),
      title: Text(
        widget.title,
        style: TextStyle(color: palette.text, fontWeight: FontWeight.w800),
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.subtitle != null) ...[
              Text(
                widget.subtitle!,
                style: TextStyle(color: palette.muted, height: 1.4),
              ),
              const SizedBox(height: 16),
            ],
            _PinField(
              key: const ValueKey('pin-verify-input'),
              controller: _controller,
              palette: palette,
              label: 'PIN',
              autofocus: true,
              onSubmitted: (_) => _submit(),
            ),
            if (widget.helper != null) ...[
              const SizedBox(height: 8),
              Text(
                widget.helper!,
                style: TextStyle(color: palette.muted, fontSize: 12, height: 1.4),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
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
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text('Zrušiť', style: TextStyle(color: palette.muted)),
        ),
        FilledButton(
          key: const ValueKey('pin-verify-submit'),
          style: FilledButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: palette.onAccent,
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
    );
  }
}
