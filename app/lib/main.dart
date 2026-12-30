import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'home_page.dart';
import 'settings_page.dart';
import 'store.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: C.bg,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
  ));
  runApp(const UsDashboardApp());
}

class UsDashboardApp extends StatelessWidget {
  const UsDashboardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '美股新手看板',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: C.bg,
        colorScheme: ColorScheme.fromSeed(seedColor: C.accent, surface: C.bg),
      ),
      home: const AppShell(),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final GlobalKey<HomePageState> _homeKey = GlobalKey<HomePageState>();

  Future<void> _openSettings() async {
    final s = await Store.load();
    if (!mounted) return;
    final srcs = ((_homeKey.currentState?.data?['sources'] as List?) ?? const []).map((e) => e.toString()).toList();
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => SettingsPage(settings: s, sources: srcs)),
    );
    final home = _homeKey.currentState;
    if (home == null) return;
    final saved = await Store.load();
    home.settings = saved;
    await home.refreshRemote();
    if (result == 'generate') {
      await home.generate();
    }
  }

  @override
  Widget build(BuildContext context) {
    return HomePage(key: _homeKey, onOpenSettings: _openSettings);
  }
}
