import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'auth/auth_gate.dart';

void _installVisibleWidgetErrorFallback() {
  ErrorWidget.builder = (FlutterErrorDetails details) {
    final errorText = details.exceptionAsString();
    debugPrint('MARKET_KG_WIDGET_BUILD_ERROR: $errorText');
    if (details.stack != null) {
      debugPrintStack(stackTrace: details.stack);
    }

    final languageCode =
        WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    final message = switch (languageCode) {
      'ky' => 'Экранды көрсөтүүдө ката кетти. Катанын маалыматы төмөндө:',
      'uz' => 'Ekranni ko‘rsatishda xatolik yuz berdi. Xato tafsiloti:',
      'tg' => 'Ҳангоми намоиши экран хато рух дод. Тафсилоти хато:',
      _ => 'Не удалось отобразить экран. Текст ошибки для диагностики:',
    };

    return Material(
      color: const Color(0xFFF7F5FC),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                message,
                style: const TextStyle(
                  color: Color(0xFF292536),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),
              SelectableText(
                errorText,
                style: const TextStyle(
                  color: Color(0xFF9B1C1C),
                  fontSize: 13,
                ),
              ),
            ],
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
