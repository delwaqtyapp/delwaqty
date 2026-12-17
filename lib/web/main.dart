import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:delwaqty/config/config_validator.dart';
import 'package:delwaqty/core/bootstrap/startup_error_page.dart';
import 'package:delwaqty/core/bootstrap/backend_bootstrap.dart';
import 'package:delwaqty/core/localization/admin_locale_provider.dart';
import 'package:delwaqty/core/localization/dynamic_locale.dart';
import 'package:delwaqty/core/localization/locale_provider.dart';
import 'package:delwaqty/data/datasources/local/shared_preferences_service.dart';
import 'package:delwaqty/features/_shared/auth/presentation/widgets/auth_scope_gate.dart';
import 'package:delwaqty/core/theme/app_theme.dart';
import 'package:delwaqty/features/admin/admin_web/presentation/pages/admin_web_gate.dart';
import 'package:delwaqty/l10n/app_localizations.dart';
import 'package:delwaqty/shared/widgets/language_picker.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final configResult = ConfigValidator.validate();
  if (configResult.warnings.isNotEmpty && kDebugMode) {
    for (final warning in configResult.warnings) {
      debugPrint('⚠ Config warning: $warning');
    }
  }
  if (configResult.hasErrors) {
    debugPrint(configResult.toString());
    runApp(ProviderScope(child: StartupErrorPage(result: configResult)));
    return;
  }

  // The admin web follows the same dynamic language rule as the apps:
  // the browser language unless a manual choice is saved. That needs
  // the preferences service the locale notifiers read.
  SharedPreferencesService? sharedPrefsService;
  try {
    final prefs = await SharedPreferences.getInstance();
    sharedPrefsService = SharedPreferencesService(prefs);
  } catch (e) {
    debugPrint('Local startup initialization failed: $e');
  }

  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    publishableKey: const String.fromEnvironment('SUPABASE_ANON_KEY'),
    // The admin web signs in with email and password only. PKCE is pinned
    // and URL session detection is off, so a page URL carrying
    // #access_token=<redacted>
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
      detectSessionInUri: false,
    ),
  );
  runApp(
    AuthScopeGate(
      bootstrap: BackendBootstrap()..complete(),
      overrides: [
        if (sharedPrefsService != null)
          sharedPreferencesProvider.overrideWithValue(sharedPrefsService),
      ],
      child: sharedPrefsService == null
          ? const _AdminWebFallbackApp()
          : const AdminWebApp(),
    ),
  );
}

class AdminWebApp extends ConsumerWidget {
  const AdminWebApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(adminLocaleProvider);
    final localeSelection = ref.watch(adminLocaleSelectionProvider);
    return MaterialApp(
      title: 'Delwaqty Admin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      locale: locale,
      builder: (context, child) => FirstRunLanguageGate(
        selection: localeSelection,
        onPickLanguage: (code) => ref
            .read(adminLocaleSelectionProvider.notifier)
            .setLocale(Locale(code)),
        onPickPhone: () =>
            ref.read(adminLocaleSelectionProvider.notifier).usePhoneLanguage(),
        child: child ?? const SizedBox.shrink(),
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AdminWebGate(),
    );
  }
}

/// Provider-free fallback for the (near-impossible) case that
/// SharedPreferences cannot be opened on web: the language still
/// follows the browser dynamically and the first-run picker still
/// asks, but a manual pick lasts only for the session because there
/// is nowhere to save it. The locale notifiers are not watched here:
/// they require the preferences service this path could not build.
class _AdminWebFallbackApp extends StatefulWidget {
  const _AdminWebFallbackApp();

  @override
  State<_AdminWebFallbackApp> createState() => _AdminWebFallbackAppState();
}

class _AdminWebFallbackAppState extends State<_AdminWebFallbackApp> {
  late LocaleSelection _selection;

  @override
  void initState() {
    super.initState();
    final resolution = resolveDynamicLocale(
      savedCode: null,
      deviceLocales: PlatformDispatcher.instance.locales,
      supported: AppLocalizations.supportedLocales,
    );
    _selection = LocaleSelection(
      locale: resolution.locale,
      isManual: false,
      needsFirstRunChoice: !resolution.matched,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Delwaqty Admin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme(),
      locale: _selection.locale,
      builder: (context, child) => FirstRunLanguageGate(
        selection: _selection,
        onPickLanguage: (code) async {
          setState(() {
            _selection = LocaleSelection(
              locale: Locale(code),
              isManual: true,
              needsFirstRunChoice: false,
            );
          });
        },
        onPickPhone: () async {
          setState(() {
            _selection = LocaleSelection(
              locale: _selection.locale,
              isManual: false,
              needsFirstRunChoice: false,
            );
          });
        },
        child: child ?? const SizedBox.shrink(),
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AdminWebGate(),
    );
  }
}
