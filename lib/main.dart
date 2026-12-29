import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'auth/auth_gate.dart';

void _installVisibleWidgetErrorFallback() {
  ErrorWidget.builder = (FlutterErrorDetails details) {
    // Keep the original exception in device logs so the real cause can be
    // diagnosed instead of leaving users with Flutter's blank grey box.
    debugPrint('MARKET_KG_WIDGET_BUILD_ERROR: ${details.exceptionAsString()}');
    if (details.stack != null) {
      debugPrintStack(stackTrace: details.stack);
    }

    final languageCode =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    final message = switch (languageCode) {
      'ky' => 'Экранды көрсөтүүдө ката кетти. Колдонмону кайра ачып көрүңүз.',
      'uz' => 'Ekranni ko‘rsatishda xatolik yuz berdi. Ilovani qayta oching.',
      'tg' => 'Ҳангоми намоиши экран хато рух дод. Барномаро аз нав кушоед.',
      _ => 'Не удалось отобразить часть экрана. Закройте и снова откройте приложение.',
    };

    return Material(
      color: const Color(0xFFF7F5FC),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF292536),
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  };
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _installVisibleWidgetErrorFallback();

  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  if (supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty) {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabasePublishableKey,
    );
    runApp(const MarketAuthApp());
  } else {
    runApp(const SuluktuMarketApp());
  }
}
