import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app.dart';
import 'auth_page.dart';

class MarketAuthApp extends StatelessWidget {
  const MarketAuthApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Сүлүктү Раззаков МАРКЕТ KG',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6739D5)),
        useMaterial3: true,
      ),
      home: StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, snapshot) {
          // Keep the recovery form visible while the temporary recovery session is active.
          if (snapshot.data?.event == AuthChangeEvent.passwordRecovery) {
            return const AuthPage();
          }
          final session = Supabase.instance.client.auth.currentSession;
          if (session != null) return const SuluktuMarketApp();
          return const AuthPage();
        },
      ),
    );
  }
}
