import 'package:flutter/material.dart';

import 'core/config/app_localizations.dart';
import 'core/theme/app_theme.dart';

class SuluktuMarketApp extends StatefulWidget {
  const SuluktuMarketApp({super.key});

  @override
  State<SuluktuMarketApp> createState() => _SuluktuMarketAppState();
}

class _SuluktuMarketAppState extends State<SuluktuMarketApp> {
  Locale _locale = const Locale('ky');

  void _setLocale(String languageCode) {
    setState(() => _locale = Locale(languageCode));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Сүлүктү Раззаков Маркет KG',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      // Flutter's built-in MaterialLocalizations does not include ky, uz, or tg.
      // Keep framework widgets on English while the marketplace's own text
      // continues to use the selected app locale in MarketHomePage.
      locale: const Locale('en'),
      supportedLocales: const [Locale('en')],
      home: MarketHomePage(
        locale: _locale,
        onLocaleChanged: _setLocale,
      ),
    );
  }
}

class MarketHomePage extends StatelessWidget {
  const MarketHomePage({
    required this.locale,
    required this.onLocaleChanged,
    super.key,
  });

  final Locale locale;
  final ValueChanged<String> onLocaleChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations(locale);
    return Scaffold(
      appBar: AppBar(
        title: const Text('SR MARKET KG'),
        actions: [
          PopupMenuButton<String>(
            tooltip: t.text('language'),
            initialValue: locale.languageCode,
            onSelected: onLocaleChanged,
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'ky', child: Text('🇰🇬 Кыргызча')),
              PopupMenuItem(value: 'ru', child: Text('🇷🇺 Русский')),
              PopupMenuItem(value: 'uz', child: Text('🇺🇿 O‘zbekcha')),
              PopupMenuItem(value: 'tg', child: Text('🇹🇯 Тоҷикӣ')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(child: Text(locale.languageCode.toUpperCase())),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF6739D5), Color(0xFFFF762E)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.text('welcome'),
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      t.text('tagline'),
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      decoration: InputDecoration(
                        hintText: t.text('search'),
                        prefixIcon: const Icon(Icons.search),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Text(t.text('categories'),
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _CategoryChip(label: t.text('electronics'), icon: Icons.phone_android),
                  _CategoryChip(label: t.text('home'), icon: Icons.chair_alt),
                  _CategoryChip(label: t.text('clothing'), icon: Icons.checkroom),
                  _CategoryChip(label: t.text('transport'), icon: Icons.directions_car),
                  _CategoryChip(label: t.text('other'), icon: Icons.grid_view),
                ],
              ),
              const SizedBox(height: 32),
              Text(t.text('latest'),
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Icon(Icons.storefront, size: 42, color: Color(0xFF6739D5)),
                      const SizedBox(height: 8),
                      Text(t.text('empty'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {},
        icon: const Icon(Icons.add),
        label: Text(t.text('addListing')),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Chip(
        avatar: Icon(icon, size: 18),
        label: Text(label),
        padding: const EdgeInsets.all(8),
      );
}
