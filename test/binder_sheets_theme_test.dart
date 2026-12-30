import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raritio/services/shared_binder_service.dart';
import 'package:raritio/theme/app_theme_palette.dart';
import 'package:raritio/widgets/send_binder_sheet.dart';
import 'package:raritio/widgets/share_binder_sheet.dart';

class _FakeSharedBinderService implements SharedBinderService {
  @override
  Future<List<FriendProfile>> getFriends() async => const [
    FriendProfile(
      id: 'f1',
      nickname: 'Kamoš',
      friendCode: 'FRIEND1',
    ),
  ];

  @override
  Future<Set<String>> getSharedBinderFriendIds(String sharedId) async => {};

  @override
  Future<void> setSharedBinderFriends(
    String sharedId,
    Iterable<String> friendIds,
  ) async {}

  @override
  Future<void> stopSharing(String sharedId) async {}

  @override
  Future<String> createBinderTransfer({
    required String name,
    required Map<String, dynamic> snapshot,
    required int cardCount,
    required double totalValue,
  }) async => 'TESTTOKEN';

  @override
  Future<int> sendBinderTransferToFriends({
    required String name,
    required Map<String, dynamic> snapshot,
    required int cardCount,
    required double totalValue,
    required List<String> friendIds,
  }) async => friendIds.length;

  @override
  String shareLink(String token) => 'https://zdenoiva.github.io/raritio/?share=$token';

  @override
  String receiveLink(String token) =>
      'https://zdenoiva.github.io/raritio/?receive=$token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SharedBinderSummary _summary({required bool isOwner}) {
  return SharedBinderSummary(
    id: 's1',
    ownerId: 'u1',
    ownerNickname: 'Zdeno',
    name: 'Testovací balík',
    cardCount: 12,
    totalValue: 345.6,
    updatedAt: DateTime.utc(2026, 12, 30),
    shareToken: 'SHARETOKEN',
    isActive: true,
    isOwner: isOwner,
  );
}

Future<void> _openShare(
  WidgetTester tester,
  String theme, {
  required bool isOwner,
}) async {
  final service = _FakeSharedBinderService();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showShareBinderSheet(
              context,
              summary: _summary(isOwner: isOwner),
              service: service,
              theme: theme,
            ),
            child: const Text('open-share'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open-share'));
  await tester.pumpAndSettle();
}

Future<void> _openSend(WidgetTester tester, String theme) async {
  final service = _FakeSharedBinderService();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSendBinderSheet(
              context,
              name: 'Testovací balík',
              snapshot: const {'cards': []},
              cardCount: 12,
              totalValue: 345.6,
              service: service,
              theme: theme,
            ),
            child: const Text('open-send'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open-send'));
  await tester.pumpAndSettle();
}

void _expectPalette(WidgetTester tester, AppThemePalette palette) {
  expect(
    find.byWidgetPredicate((widget) {
      if (widget is! Container) return false;
      final decoration = widget.decoration;
      return decoration is BoxDecoration &&
          decoration.color == palette.background;
    }),
    findsWidgets,
  );
  expect(
    find.byWidgetPredicate((widget) {
      if (widget is! Container) return false;
      final decoration = widget.decoration;
      if (decoration is! BoxDecoration) return false;
      final gradient = decoration.gradient;
      return gradient is LinearGradient &&
          gradient.colors.length == 2 &&
          gradient.colors[0] == palette.accent &&
          gradient.colors[1] == palette.accentAlt;
    }),
    findsWidgets,
  );
}

void main() {
  for (final theme in ['poke', 'magic', 'glass']) {
    final palette = AppThemePalette.forName(theme);

    testWidgets('share sheet follows the $theme palette', (tester) async {
      await _openShare(tester, theme, isOwner: false);
      expect(find.text('Zdieľať balík'), findsOneWidget);
      _expectPalette(tester, palette);

      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Zdieľať cez Android'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.style?.backgroundColor?.resolve({}), palette.accent);
      expect(button.style?.foregroundColor?.resolve({}), palette.onAccent);
    });

    testWidgets('send sheet follows the $theme palette', (tester) async {
      await _openSend(tester, theme);
      expect(find.text('Poslať balík'), findsOneWidget);
      expect(find.text('TESTTOKEN'), findsOneWidget);
      _expectPalette(tester, palette);

      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('Poslať cez aplikácie'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.style?.backgroundColor?.resolve({}), palette.accent);
      expect(button.style?.foregroundColor?.resolve({}), palette.onAccent);
    });
  }

  testWidgets('stop sharing keeps the copper destructive accent', (
    tester,
  ) async {
    await _openShare(tester, 'glass', isOwner: true);
    final button = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('Zrušiť zdieľanie'),
        matching: find.byType(OutlinedButton),
      ),
    );
    expect(button.style?.foregroundColor?.resolve({}), const Color(0xFFF0B48A));
    expect(
      button.style?.side?.resolve({})?.color,
      const Color(0x80B86B3A),
    );
  });
}
