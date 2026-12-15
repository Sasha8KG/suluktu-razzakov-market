import 'package:flutter_test/flutter_test.dart';
import 'package:suluktu_razzakov_market/app.dart';

void main() {
  testWidgets('marketplace opens in Kyrgyz by default', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());

    expect(find.text('SR MARKET KG'), findsOneWidget);
    expect(find.text('Салам! Кош келиңиз'), findsOneWidget);
    expect(find.text('Категориялар'), findsOneWidget);
  });

  testWidgets('user can switch interface language to Russian', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());

    await tester.tap(find.text('KY'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('🇷🇺 Русский'));
    await tester.pumpAndSettle();

    expect(find.text('Здравствуйте! Добро пожаловать'), findsOneWidget);
    expect(find.text('Категории'), findsOneWidget);
  });
}
