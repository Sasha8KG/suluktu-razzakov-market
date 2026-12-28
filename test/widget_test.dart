import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:suluktu_razzakov_market/app.dart';
import 'package:suluktu_razzakov_market/core/theme/app_theme.dart';
import 'package:suluktu_razzakov_market/widgets/listing_shimmer.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> dismissTransientSnackbars(WidgetTester tester) async {
    final messenger = find.byType(ScaffoldMessenger);
    if (messenger.evaluate().isNotEmpty) {
      tester.state<ScaffoldMessengerState>(messenger).clearSnackBars();
    }
    // Let the outgoing SnackBar animation and its hit-test overlay finish.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('branded splash transitions to the marketplace', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    expect(find.text('МАРКЕТ KG'), findsOneWidget);
    expect(find.text('Сүлүктү • Раззаков'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Салам! Кош келиңиз'), findsOneWidget);
  });

  testWidgets('listing shimmer renders lightweight feed placeholders', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ListingShimmer(itemCount: 3)),
      ),
    );
    expect(find.byKey(const ValueKey('listing_shimmer')), findsOneWidget);
    expect(find.byType(Card), findsNWidgets(3));
    await tester.pumpAndSettle();
  });

  testWidgets('marketplace opens in Kyrgyz by default', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    expect(find.text('МАРКЕТ KG'), findsOneWidget);
    expect(find.text('Салам! Кош келиңиз'), findsOneWidget);
    expect(find.text('Категориялар'), findsOneWidget);
    expect(find.textContaining('Электроника'), findsOneWidget);
    expect(find.textContaining('Үй жана бакча'), findsOneWidget);
    expect(find.textContaining('Кийим-кече'), findsOneWidget);
    expect(find.textContaining('Кызматтар'), findsOneWidget);
  });

  testWidgets('mobile home has a labeled bottom navigation bar', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home_bottom_navigation')), findsOneWidget);
    expect(find.text('Башкы бет'), findsOneWidget);
    expect(find.text('Тандалгандар'), findsOneWidget);
    expect(find.text('Билдирүүлөр'), findsOneWidget);
  });

  testWidgets('home welcome banner uses the branded gradient design', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    final banner = tester.widget<Container>(
      find.byKey(const ValueKey('home_welcome_banner')),
    );
    final decoration = banner.decoration as BoxDecoration;
    expect(decoration.gradient, AppTheme.heroGradient);
    expect(decoration.color, isNull);
    expect(decoration.borderRadius, BorderRadius.circular(28));
    expect(decoration.boxShadow, isNotEmpty);
    expect(banner.padding, isNull);
    expect(banner.child, isA<Stack>());
    expect(find.text('Suluktu • Razzakov'), findsOneWidget);
    expect(find.byType(Positioned), findsWidgets);
    final welcome = tester.widget<Text>(
      find.text('Салам! Кош келиңиз'),
    );
    expect(welcome.style?.color, Colors.white);
    expect(welcome.style?.fontWeight, FontWeight.w800);
    final search = tester.widget<TextField>(find.byType(TextField).first);
    expect(search.textCapitalization, TextCapitalization.none);
    expect(search.autocorrect, isFalse);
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
    final terms = find.byKey(const ValueKey('accept_listing_terms'));
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Сыналгы');
    await tester.enterText(fields.at(1), '12000');
    await tester.tap(find.text('Сактоо'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Сыналгы'), 400, scrollable: find.byType(Scrollable).first);
    expect(find.text('Сыналгы'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Сыналгы'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Сыналгы'), findsWidgets);
    expect(find.textContaining('12000 KGS'), findsWidgets);
    // A newly created listing is not automatically in the favorites list.
    final restoredFavoriteButton = tester.widget<IconButton>(find.byKey(const ValueKey('favorite_button')));
    expect((restoredFavoriteButton.icon as Icon).icon, Icons.favorite_border);
  });
  testWidgets('cached listings with duplicate IDs are restored only once', (tester) async {
    SharedPreferences.setMockInitialValues({
      'market_listings_v1_guest': '[{"id":"cache-1","title":"Cache listing","price":"100","category":"electronics"},{"id":"cache-1","title":"Cache listing","price":"100","category":"electronics"}]',
    });
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    // The feed is below the initial viewport; reveal it before counting both sections.
    await tester.scrollUntilVisible(
      find.text('Cache listing').last,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // Each unique listing appears once in the featured strip and once in the feed.
    expect(find.text('Cache listing'), findsNWidgets(2));
  });

  testWidgets('broken listing cache does not prevent the home screen from opening', (tester) async {
    SharedPreferences.setMockInitialValues({
      'market_listings_v1_guest': 'not valid json',
    });
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    expect(find.text('МАРКЕТ KG'), findsOneWidget);
    expect(find.text('Категориялар'), findsOneWidget);
  });

  testWidgets('favorites filter shows favorite listings', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Жарыя кошуу'));
    await tester.pumpAndSettle();
    final terms = find.byKey(const ValueKey('accept_listing_terms'));
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Велосипед');
    await tester.enterText(find.byType(TextFormField).at(1), '8000');
    await tester.tap(find.text('Сактоо'));
    await tester.pumpAndSettle();
    await dismissTransientSnackbars(tester);

    await tester.scrollUntilVisible(
      find.text('Велосипед'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await dismissTransientSnackbars(tester);
    final favoriteButton = find.byKey(const ValueKey('favorite_button'));
    await tester.ensureVisible(favoriteButton);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(favoriteButton).onPressed, isNotNull);
    tester.widget<IconButton>(favoriteButton).onPressed!();
    await tester.pumpAndSettle();
    expect((tester.widget<IconButton>(favoriteButton).icon as Icon).icon, Icons.favorite);

    await dismissTransientSnackbars(tester);
    final favoritesFilter = find.byKey(const ValueKey('favorites_filter_button'));
    await tester.ensureVisible(favoritesFilter);
    expect(tester.widget<IconButton>(favoritesFilter).onPressed, isNotNull);
    tester.widget<IconButton>(favoritesFilter).onPressed!();
    await tester.pumpAndSettle();
    expect(find.text('Велосипед'), findsWidgets);
    expect((tester.widget<IconButton>(favoriteButton).icon as Icon).icon, Icons.favorite);
  });

  testWidgets('favorite selection is restored after app restart', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Жарыя кошуу'));
    await tester.pumpAndSettle();
    final terms = find.byKey(const ValueKey('accept_listing_terms'));
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Ноутбук');
    await tester.enterText(find.byType(TextFormField).at(1), '25000');
    await tester.tap(find.text('Сактоо'));
    await tester.pumpAndSettle();
    await dismissTransientSnackbars(tester);

    await tester.scrollUntilVisible(
      find.text('Ноутбук'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    final favoriteButton = find.byKey(const ValueKey('favorite_button'));
    await tester.ensureVisible(favoriteButton);
    await tester.pumpAndSettle();
    tester.widget<IconButton>(favoriteButton).onPressed!();
    await tester.pumpAndSettle();
    await dismissTransientSnackbars(tester);
    expect(
      (tester.widget<IconButton>(favoriteButton).icon as Icon).icon,
      Icons.favorite,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Ноутбук'),
      400,
      scrollable: find.byType(Scrollable).first,
    );

    final restoredFavoriteButton =
        find.byKey(const ValueKey('favorite_button'));
    expect(
      (tester.widget<IconButton>(restoredFavoriteButton).icon as Icon).icon,
      Icons.favorite,
    );
  });

  testWidgets('listing can be edited and deleted with confirmation', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Жарыя кошуу'));
    await tester.pumpAndSettle();
    final terms = find.byKey(const ValueKey('accept_listing_terms'));
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Эски аталыш');
    await tester.enterText(find.byType(TextFormField).at(1), '1000');
    await tester.tap(find.text('Сактоо'));
    await tester.pumpAndSettle();

    final oldListing = find.text('Эски аталыш');
    await tester.scrollUntilVisible(oldListing, 400, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(oldListing.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Өзгөртүү'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Жаңы аталыш');
    await tester.enterText(find.byType(TextFormField).at(1), '2500');
    await tester.tap(find.text('Жаңыртуу'));
    await tester.pumpAndSettle();
    expect(find.text('Жаңы аталыш'), findsWidgets);
    expect(find.text('Эски аталыш'), findsNothing);

    await tester.tap(find.text('Жаңы аталыш').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Өчүрүү').first);
    await tester.pumpAndSettle();
    final confirmationDialog = find.byType(AlertDialog).last;
    await tester.tap(
      find.descendant(
        of: confirmationDialog,
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Жаңы аталыш'), findsNothing);
  });

  testWidgets('zero price is rejected when creating a listing', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Жарыя кошуу'));
    await tester.pumpAndSettle();
    final terms = find.byKey(const ValueKey('accept_listing_terms'));
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Сыналгы');
    await tester.enterText(find.byType(TextFormField).at(1), '0');
    await tester.tap(find.text('Сактоо'));
    await tester.pumpAndSettle();

    expect(find.text('Бааны туура сан менен жазыңыз'), findsOneWidget);
    expect(find.text('Жаңы жарыя'), findsOneWidget);
  });


  testWidgets('selected language is remembered after app restart', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('KY'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🇷🇺 Русский'));
    await tester.pumpAndSettle();
    expect(find.text('Здравствуйте! Добро пожаловать'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    expect(find.text('Здравствуйте! Добро пожаловать'), findsOneWidget);
    expect(find.text('Категории'), findsOneWidget);
  });

  testWidgets('changing a vehicle listing into a house is blocked', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Жарыя кошуу'));
    await tester.pumpAndSettle();
    final terms = find.byKey(const ValueKey('accept_listing_terms'));
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'Продам автомобиль Toyota',
    );
    await tester.enterText(find.byType(TextFormField).at(1), '500000');
    await tester.tap(find.text('Сактоо'));
    await tester.pumpAndSettle();

    final listing = find.text('Продам автомобиль Toyota');
    await tester.scrollUntilVisible(
      listing, 400, scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(listing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Өзгөртүү'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'Продам дом');
    await tester.tap(find.text('Жаңыртуу'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Жарыянын темасын өзгөртүүгө болбойт'),
      findsOneWidget,
    );

    // Dismiss the warning and editor, then verify the persisted listing
    // still has its original title (the edited text was never saved).
    await tester.tap(find.text('Жокко чыгаруу').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Жокко чыгаруу').last);
    await tester.pumpAndSettle();
    expect(find.text('Продам автомобиль Toyota'), findsWidgets);
    expect(find.text('Продам дом'), findsNothing);
  });


  testWidgets('changing a listing category is blocked even when its title stays the same', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Жарыя кошуу'));
    await tester.pumpAndSettle();
    final terms = find.byKey(const ValueKey('accept_listing_terms'));
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'Продам автомобиль Toyota',
    );
    await tester.enterText(find.byType(TextFormField).at(1), '500000');
    await tester.tap(find.text('Сактоо'));
    await tester.pumpAndSettle();

    final listing = find.text('Продам автомобиль Toyota');
    await tester.scrollUntilVisible(
      listing, 400, scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(listing);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Өзгөртүү'));
    await tester.pumpAndSettle();

    final categoryDropdown = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(categoryDropdown);
    await tester.pumpAndSettle();
    await tester.tap(categoryDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Унаа').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Жаңыртуу'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Жарыянын темасын өзгөртүүгө болбойт'),
      findsOneWidget,
    );
    await tester.tap(find.text('Жокко чыгаруу').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Жокко чыгаруу').last);
    await tester.pumpAndSettle();
    expect(find.text('Продам автомобиль Toyota'), findsWidgets);
  });

  testWidgets('home search and sorting controls expose stable targets', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('home_search_field')), findsOneWidget);

    // The sort controls are below the hero and category section in the scroll view.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_sort_menu')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('home_search_field')),
      'несуществующий товар',
    );
    await tester.pumpAndSettle();
    expect(find.text('несуществующий товар'), findsNWidgets(2));
    expect(find.byType(InputChip), findsWidgets);
  });

  testWidgets('home categories stay compact until the user expands them', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    final collapsed = tester.widget<Wrap>(
      find.byKey(const ValueKey('home_categories_grid')),
    );
    expect(collapsed.children, hasLength(4));
    expect(find.text('Дагы категориялар'), findsOneWidget);

    await tester.tap(find.text('Дагы категориялар'));
    await tester.pumpAndSettle();

    final expanded = tester.widget<Wrap>(
      find.byKey(const ValueKey('home_categories_grid')),
    );
    expect(expanded.children.length, greaterThan(4));
    expect(find.text('Жыйноо'), findsOneWidget);

    final firstCategory = find.byType(ChoiceChip).first;
    await tester.tap(firstCategory);
    await tester.pumpAndSettle();

    final afterSelection = tester.widget<Wrap>(
      find.byKey(const ValueKey('home_categories_grid')),
    );
    expect(afterSelection.children, hasLength(4));
    expect(find.text('Дагы категориялар'), findsOneWidget);
  });


  testWidgets('services category is visible, counts subcategories, and filters all services', (tester) async {
    SharedPreferences.setMockInitialValues({
      'market_listings_v1_guest': '[{"id":"svc-1","title":"Тамада","price":"5000","category":"service_tamada"},{"id":"svc-2","title":"Сантехник","price":"2000","category":"service_plumbing"},{"id":"other-1","title":"Телефон","price":"10000","category":"electronics"}]',
    });
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    final categories = tester.widget<Wrap>(
      find.byKey(const ValueKey('home_categories_grid')),
    );
    expect(categories.children, hasLength(4));
    expect(find.text('Кызматтар (2)'), findsOneWidget);

    // Scroll the category row into the visible test viewport before tapping it.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Кызматтар (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Кызматтар (2)'));
    await tester.pumpAndSettle();

    expect(find.text('Тамада'), findsWidgets);
    expect(find.text('Сантехник'), findsWidgets);
    expect(find.text('Телефон'), findsNothing);
  });

  testWidgets('photo viewer supports accessible previous and next navigation', (tester) async {
    SharedPreferences.setMockInitialValues({
      'market_listings_v1_guest': '[{"id":"photo-test","title":"Фото товар","price":"1500","category":"electronics","photo_urls":["https://example.com/photo-one.jpg","https://example.com/photo-two.jpg"]}]',
    });
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Фото товар').last);
    await tester.pumpAndSettle();
    expect(find.text('1/2'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('listing_photo_gallery_image_0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('listing_photo_next')), findsOneWidget);
    expect(find.byTooltip('Кийинки сүрөт'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('listing_photo_next')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('2/2'), findsWidgets);
    expect(find.byKey(const ValueKey('listing_photo_previous')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('listing_photo_previous')));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('1/2'), findsWidgets);
    expect(find.byTooltip('Жабуу'), findsOneWidget);
  });


  testWidgets('selected listing sort is restored after app restart', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    // Sorting is lower on the home page and may not be built until scrolled into view.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('home_sort_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home_sort_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Адегенде арзандары').last);
    await tester.pumpAndSettle();

    expect(
      tester.widget<PopupMenuButton<String>>(
        find.byKey(const ValueKey('home_sort_menu')),
      ).initialValue,
      'priceLow',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    // A restarted home screen starts at the top; build the lazy list item again.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('home_sort_menu')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<PopupMenuButton<String>>(
        find.byKey(const ValueKey('home_sort_menu')),
      ).initialValue,
      'priceLow',
    );
  });

  testWidgets('expanded categories remain expanded after app restart', (tester) async {
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Дагы категориялар'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Wrap>(find.byKey(const ValueKey('home_categories_grid'))).children.length,
      greaterThan(4),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SuluktuMarketApp());
    await tester.pumpAndSettle();

    expect(
      tester.widget<Wrap>(find.byKey(const ValueKey('home_categories_grid'))).children.length,
      greaterThan(4),
    );
  });



}
