import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'providers/category_provider.dart';
import 'providers/category_rule_provider.dart';
import 'providers/recurring_rule_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/transaction_provider.dart';
import 'screens/main_navigation_screen.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Set preferred orientations on mobile
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  runApp(const CentlyApp());
}

class CentlyApp extends StatelessWidget {
  const CentlyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => CategoryProvider()..loadData(),
        ),
        ChangeNotifierProvider(
          create: (_) => CategoryRuleProvider()..loadRules(),
        ),
        ChangeNotifierProvider(
          create: (_) => RecurringRuleProvider()..loadRules(),
        ),
        ChangeNotifierProvider(
          create: (_) => TransactionProvider()..loadCurrentMonth(),
        ),
        ChangeNotifierProvider(
          create: (_) => SettingsProvider()
            ..loadThemeMode()
            ..loadAutoCheckUpdate(),
        ),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settings, _) => MaterialApp(
          title: '分厘',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: settings.themeMode,
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [
            Locale('zh', 'CN'),
            Locale('zh'),
            Locale('en', 'US'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const MainNavigationScreen(),
        ),
      ),
    );
  }
}
