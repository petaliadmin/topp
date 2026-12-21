import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'core/widgets.dart';
import 'data/app_store.dart';
import 'features/account/account_page.dart';
import 'features/add/add_tracker_page.dart';
import 'features/alerts/alerts_page.dart';
import 'features/auth/sign_in_page.dart';
import 'features/domain/domain_picker_page.dart';
import 'features/map/map_page.dart';
import 'features/services/services_page.dart';

class ToppApp extends StatelessWidget {
  const ToppApp({required this.store, super.key});

  final AppStore store;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Topp',
    debugShowCheckedModeBanner: false,
    theme: toppTheme(Brightness.light),
    darkTheme: toppTheme(Brightness.dark),
    // D'abord le domaine, puis la connexion, puis l'accueil.
    home: ListenableBuilder(
      listenable: store,
      builder: (context, _) => store.domain == null
          ? DomainPickerPage(store: store)
          : store.needsSignIn
          ? SignInPage(store: store)
          : HomeShell(store: store),
    ),
  );
}

class HomeShell extends StatefulWidget {
  const HomeShell({required this.store, super.key});

  final AppStore store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  static const _addTab = 2;

  int _tab = 0;
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Après l'affichage : Android n'autorise le GPS qu'appli visible.
    WidgetsBinding.instance.addPostFrameCallback((_) => _comeBack());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _comeBack();
  }

  /// Au retour dans Topp (après un redémarrage, les réglages ou l'avis
  /// d'arrêt) : relit les réglages et reprend le suivi s'il était voulu.
  Future<void> _comeBack() async {
    final store = widget.store;
    await store.refreshPhoneStatus();
    if (await store.resumeTrackingIfWanted() && mounted) {
      showMessage(context, 'Suivi repris.');
    }
  }

  Future<void> _select(int index) async {
    if (index != _addTab) {
      setState(() => _tab = index);
      if (index == 1) widget.store.markAlertsSeen();
      return;
    }
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => AddTrackerPage(store: widget.store)),
    );
    if (id == null || !mounted) return;
    setState(() {
      _selectedId = id;
      _tab = 0;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final store = widget.store;
      return Scaffold(
        // IndexedStack garde la carte en mémoire entre deux onglets.
        body: IndexedStack(
          index: _tab,
          children: [
            MapPage(
              store: store,
              selectedId: _selectedId,
              onSelect: (id) => setState(() => _selectedId = id),
              onAdd: () => _select(_addTab),
            ),
            AlertsPage(store: store),
            const SizedBox.shrink(),
            ServicesPage(store: store),
            AccountPage(store: store),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _select,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.place_outlined),
              selectedIcon: Icon(Icons.place),
              label: 'Suivre',
            ),
            NavigationDestination(
              icon: Badge.count(
                count: store.unseenAlerts,
                isLabelVisible: store.unseenAlerts > 0,
                child: const Icon(Icons.notifications_outlined),
              ),
              label: 'Alertes',
            ),
            const NavigationDestination(
              icon: Icon(Icons.add_circle_outline),
              label: 'Ajouter',
            ),
            const NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              label: 'Services',
            ),
            const NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              label: 'Réglages',
            ),
          ],
        ),
      );
    },
  );
}
