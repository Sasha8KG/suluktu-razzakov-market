import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:suluktu_razzakov_market/app.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('marketplace opens in Kyrgyz by default', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    expect(find.text('МАРКЕТ KG'), findsOneWidget);
    expect(find.text('Салам! Кош келиңиз'), findsOneWidget);
    expect(find.text('Категориялар'), findsOneWidget);
  });

  testWidgets('user can switch interface language to Russian', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('KY'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('🇷🇺 Русский'));
    await tester.pumpAndSettle();

    expect(find.text('Здравствуйте! Добро пожаловать'), findsOneWidget);
    expect(find.text('Категории'), findsOneWidget);
  });

  testWidgets('new listing is restored after app restart', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Жарыя кошуу'));
    await tester.pumpAndSettle();

    expect(find.textContaining('VIP жазылуусу 1 000 сом турат'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Сыналгы');
    await tester.enterText(fields.at(1), '12000');
    await tester.tap(find.text('Сактоо'));
    await tester.pumpAndSettle();

    expect(find.text('Сыналгы'), findsOneWidget);
    final favoriteButton = find.byKey(const ValueKey('favorite_button'));
    await tester.ensureVisible(favoriteButton);
    await tester.tap(favoriteButton);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.textContaining('VIP-подписка стоит 1 000 сом'), findsNothing);

    // Let the confirmation banner finish its entrance animation before
    // simulating the app being closed and reopened.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    expect(find.text('Сыналгы'), findsOneWidget);
    expect(find.textContaining('12000 сом'), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
  });
}
