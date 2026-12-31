import 'dart:async';

import 'package:raritio/l10n/localized_material.dart';

import 'package:raritio/services/app_security_controller.dart';
import 'package:raritio/theme/app_theme_palette.dart';

/// Native PIN gate shown above the whole Navigator while the app is locked.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key, required this.controller});

  final AppLockController controller;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  static const int _pinLength = 6;
  static const int _attemptsPerCooldown = 5;

  String _digits = '';
  bool _busy = false;
  String? _message;
  int _failedAttempts = 0;
  DateTime? _cooldownUntil;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  int get _cooldownSeconds {
    final until = _cooldownUntil;
    if (until == null) return 0;
    final left = until.difference(DateTime.now()).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  bool get _coolingDown => _cooldownSeconds > 0;

  void _startCooldownTimer() {
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (!_coolingDown) {
        timer.cancel();
        _cooldownUntil = null;
        setState(() {
          _message = null;
        });
      } else {
        setState(() {});
      }
    });
  }

  void _onDigit(String digit) {
    if (_busy || _coolingDown || _digits.length >= _pinLength) return;
    setState(() {
      _digits += digit;
      _message = null;
    });
    if (_digits.length == _pinLength) {
      unawaited(_submit());
    }
  }

  void _onBackspace() {
    if (_busy || _coolingDown || _digits.isEmpty) return;
    setState(() {
      _digits = _digits.substring(0, _digits.length - 1);
      _message = null;
    });
  }

  Future<void> _submit() async {
    final pin = _digits;
    setState(() => _busy = true);
    final ok = await widget.controller.unlock(pin);
    if (!mounted) return;
    if (ok) {
      setState(() {
        _busy = false;
        _digits = '';
        _failedAttempts = 0;
        _message = null;
      });
      return;
    }
    _failedAttempts += 1;
    final block = _failedAttempts % _attemptsPerCooldown == 0;
    if (block) {
      final round = _failedAttempts ~/ _attemptsPerCooldown;
      final seconds = 30 * (1 << (round - 1).clamp(0, 4));
      _cooldownUntil = DateTime.now().add(Duration(seconds: seconds));
      _startCooldownTimer();
      setState(() {
        _busy = false;
        _digits = '';
        _message = null;
      });
    } else {
      setState(() {
        _busy = false;
        _digits = '';
        _message = 'Nesprávny PIN. Skús to znova.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppThemePalette.forName(widget.controller.themeId);
    final coolingDown = _coolingDown;
    final statusText = coolingDown
        ? 'Príliš veľa pokusov. Skús znova o $_cooldownSeconds s.'
        : (_message ?? 'Zadaj 6-miestny PIN');

    return Material(
      color: palette.background,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              palette.background,
              Color.alphaBlend(
                palette.accent.withValues(alpha: 0.10),
                palette.background,
              ),
              Color.alphaBlend(
                palette.accentAlt.withValues(alpha: 0.10),
                palette.background,
              ),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: palette.accentGradient),
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: palette.accent.withValues(alpha: 0.28),
                            blurRadius: 28,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.lock_rounded,
                        color: palette.onAccent,
                        size: 34,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Raritio je zamknuté',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Zadaj PIN na odomknutie aplikácie.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 13.5,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 26),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(_pinLength, (index) {
                        final filled = index < _digits.length;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: filled
                                ? palette.accent
                                : palette.surfaceAlt,
                            border: Border.all(
                              color: filled ? palette.accent : palette.border,
                              width: 1.4,
                            ),
                          ),
                        );
                      }),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 22,
                      child: Center(
                        child: _busy
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: palette.accent,
                                ),
                              )
                            : Text(
                                statusText,
                                key: const ValueKey('lock-status'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: coolingDown || _message != null
                                      ? const Color(0xFFF0B48A)
                                      : palette.muted,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _Keypad(
                      palette: palette,
                      enabled: !_busy && !coolingDown,
                      onDigit: _onDigit,
                      onBackspace: _onBackspace,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.palette,
    required this.enabled,
    required this.onDigit,
    required this.onBackspace,
  });

  final AppThemePalette palette;
  final bool enabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    Widget digitKey(String digit) {
      return _KeyButton(
        key: ValueKey('lock-key-$digit'),
        palette: palette,
        label: digit,
        enabled: enabled,
        onTap: () => onDigit(digit),
      );
    }

    return Column(
      children: [
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [for (final digit in row) Expanded(child: digitKey(digit))],
            ),
          ),
        Row(
          children: [
            const Expanded(child: SizedBox(height: 58)),
            Expanded(child: digitKey('0')),
            Expanded(
              child: _KeyButton(
                key: const ValueKey('lock-key-backspace'),
                palette: palette,
                icon: Icons.backspace_outlined,
                enabled: enabled,
                onTap: onBackspace,
                semanticLabel: 'Vymazať číslicu',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _KeyButton extends StatelessWidget {
  const _KeyButton({
    super.key,
    required this.palette,
    required this.enabled,
    required this.onTap,
    this.label,
    this.icon,
    this.semanticLabel,
  });

  final AppThemePalette palette;
  final bool enabled;
  final VoidCallback onTap;
  final String? label;
  final IconData? icon;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final child = icon != null
        ? Icon(icon, color: palette.text, size: 22)
        : Text(
            label ?? '',
            style: TextStyle(
              color: palette.text,
              fontSize: 23,
              fontWeight: FontWeight.w700,
            ),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Semantics(
        button: true,
        label: semanticLabel ?? label,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: Material(
            color: palette.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: palette.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: enabled ? onTap : null,
              child: SizedBox(height: 58, child: Center(child: child)),
            ),
          ),
        ),
      ),
    );
  }
}
