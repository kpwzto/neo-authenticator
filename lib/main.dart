import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';

import 'app/controller.dart';
import 'core/drive.dart';
import 'core/system_keyring.dart';
import 'core/vault_store.dart';
import 'l10n/l10n.dart';
import 'ui/screens/gate_screens.dart';
import 'ui/platform.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/mobile_home_screen.dart';
import 'ui/theme.dart';
import 'ui/widgets/neon.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final dir = await getApplicationSupportDirectory();
  final controller = AppController(
    store: VaultStore(directory: dir, keyring: SystemKeyring()),
    drive: DriveClient(),
    theme: await readThemeChoice(),
    skin: await readSkin(),
    language: await readLanguageChoice(),
  );
  controller
    ..applyLanguage()
    ..start();
  runApp(AuthenticatorApp(controller: controller));
}

class AuthenticatorApp extends StatefulWidget {
  const AuthenticatorApp({super.key, required this.controller});
  final AppController controller;

  @override
  State<AuthenticatorApp> createState() => _AuthenticatorAppState();
}

class _AuthenticatorAppState extends State<AuthenticatorApp> with WidgetsBindingObserver {
  final _navigator = GlobalKey<NavigatorState>();
  final _home = GlobalKey<State<HomeScreen>>();
  bool _wasLocked = false;
  AppLanguage _shownLanguage = activeLanguage;

  /// Phones: cover the codes while the app is in the app switcher.
  bool _covered = false;

  /// Window regains focus → pick up changes from other machines (desktop "resumed").
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onHide: () => c.onAppHidden(),
    onResume: () {
      c.onAppResumed();
      c.onWindowFocus();
    },
    onStateChange: (state) {
      if (!isMobile) return;
      final covered = state != AppLifecycleState.resumed;
      if (covered != _covered) setState(() => _covered = covered);
    },
  );

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _lifecycle;
    c.addListener(_closeDialogsOnLock);
    c.addListener(_followLanguage);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    c.removeListener(_closeDialogsOnLock);
    c.removeListener(_followLanguage);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The system language changed while the app follows it.
  @override
  void didChangeLocales(List<Locale>? locales) => c.applyLanguage();

  /// Text is read when a widget builds, and const widgets are not rebuilt by
  /// their parents: after a language change every widget on screen builds again.
  void _followLanguage() {
    if (_shownLanguage == activeLanguage) return;
    _shownLanguage = activeLanguage;
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    if (mounted) (context as Element).visitChildren(rebuild);
  }

  /// Locking hides everything: drop any open dialog along with the vault.
  void _closeDialogsOnLock() {
    final locked = c.locked || c.vault == null;
    if (locked && !_wasLocked) _navigator.currentState?.popUntil((route) => route.isFirst);
    _wasLocked = locked;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final platformDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
        final glass = c.skin == Skin.glass;
        // The glass look has one palette: white on deep purple.
        final dark =
            glass ||
            switch (c.theme) {
              ThemeChoice.dark => true,
              ThemeChoice.light => false,
              ThemeChoice.system => platformDark,
            };
        final palette = glass ? Neon.frosted : (dark ? Neon.night : Neon.day);
        final appLocked = c.appLocked && !c.booting && !c.locked && c.vault != null;
        return MaterialApp(
          title: 'Neo Authenticator',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigator,
          locale: Locale(activeLanguage.code),
          supportedLocales: [for (final language in AppLanguage.values) Locale(language.code)],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: buildTheme(palette),
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
            ),
            // Glass cards sample one shared backdrop instead of one each.
            child: BackdropGroup(
              child: Stack(
                children: [
                  // The app lock sits above every route instead of closing them, so a
                  // half-filled dialog is still there after Face ID.
                  Offstage(
                    offstage: appLocked,
                    child: ExcludeFocus(
                      excluding: appLocked,
                      child: TickerMode(enabled: !appLocked, child: child!),
                    ),
                  ),
                  if (appLocked) Positioned.fill(child: AppLockScreen(controller: c)),
                  // Above every route, so the app-switcher snapshot never shows a code.
                  if (_covered) const Positioned.fill(child: _PrivacyCover()),
                ],
              ),
            ),
          ),
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: NeonBackdrop(
              child: Builder(
                builder: (context) {
                  if (c.booting) return const BootScreen();
                  if (c.bootError != null) return BootErrorScreen(controller: c);
                  if (c.locked || c.vault == null) return LockScreen(controller: c);
                  if (isMobile) return MobileHomeScreen(controller: c);
                  return HomeShortcuts(
                    homeKey: _home,
                    controller: c,
                    child: HomeScreen(key: _home, controller: c),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();

  @override
  Widget build(BuildContext context) {
    final neon = context.neon;
    return ColoredBox(
      color: neon.bg,
      child: const NeonBackdrop(child: Center(child: BrandMark(size: 96))),
    );
  }
}
