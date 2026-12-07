import 'package:flutter/material.dart';

import 'screens/budget_screen.dart';
import 'screens/liste_screen.dart';
import 'screens/simulation_screen.dart';
import 'screens/credit_screen.dart';
import 'screens/banque_screen.dart';
import 'screens/reves_screen.dart';
import 'screens/suivi_screen.dart';

void main() => runApp(const BudgetDreamApp());

/// V5 — charte graphique « Nuit électrique » :
///   fond bleu nuit spatial, cartes vitre très arrondies avec contour
///   discret, accent cyan néon + bleu électrique, navigation lumineuse.
class BudgetDreamApp extends StatelessWidget {
  const BudgetDreamApp({super.key});

  static const _bleu = Color(0xFF2563EB);
  static const _cyan = Color(0xFF22D3EE);
  static const _encre = Color(0xFFE8EEFF);
  static const _fond = Color(0xFF0A1128);
  static const _carte = Color(0xFF111A33);
  static const _contour = Color(0xFF233257);

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Budget Dream',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: _bleu,
            brightness: Brightness.dark,
            primary: _cyan,
            secondary: _bleu,
            surface: _carte,
          ),
          scaffoldBackgroundColor: _fond,
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: false,
            foregroundColor: _encre,
            titleTextStyle: TextStyle(
              color: _encre,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          cardTheme: CardThemeData(
            color: _carte,
            elevation: 0,
            surfaceTintColor: _carte,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: _contour),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: ButtonStyle(
              backgroundColor: const WidgetStatePropertyAll(_bleu),
              foregroundColor: const WidgetStatePropertyAll(Colors.white),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              textStyle: const WidgetStatePropertyAll(
                TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          chipTheme: ChipThemeData(
            backgroundColor: _carte,
            side: const BorderSide(color: _contour),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            labelStyle: const TextStyle(color: _encre, fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          snackBarTheme: const SnackBarThemeData(
            backgroundColor: Color(0xFF1B2A55),
            contentTextStyle: TextStyle(color: _encre),
          ),
          dividerTheme: const DividerThemeData(color: _contour, thickness: 1),
        ),
        home: const HomeShell(),
      );
}

/// Coquille principale : navigation 7 onglets
/// (Budget / Liste / Panier / Banque / Crédit / Rêves / Suivi).
/// V5 : barre de navigation « nuit » (fond sombre, accent cyan néon).
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  final List<Map<String, dynamic>> _cart = []; // [{"name":..., "qty":...}]

  void addToCart(String name, int qty) => setState(() {
        _cart.add({"name": name, "qty": qty});
      });

  void removeFromCart(String name) => setState(() {
        _cart.removeWhere((e) => e["name"] == name);
      });

  @override
  Widget build(BuildContext context) {
    final screens = [
      const BudgetScreen(),
      ListeScreen(cart: _cart, onAdd: addToCart, onRemove: removeFromCart),
      SimulationScreen(cart: _cart),
      const BanqueScreen(),
      const CreditScreen(),
      const RevesScreen(),
      const SuiviScreen(),
    ];
    return Scaffold(
      body: screens[_index],
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF0D1530),
          border: Border(top: BorderSide(color: BudgetDreamApp._contour)),
        ),
        child: BottomNavigationBar(
          currentIndex: _index,
          onTap: (i) => setState(() => _index = i),
          type: BottomNavigationBarType.fixed,
          backgroundColor: const Color(0xFF0D1530),
          elevation: 0,
          selectedFontSize: 11,
          unselectedFontSize: 11,
          selectedItemColor: BudgetDreamApp._cyan,
          unselectedItemColor: const Color(0xFF7C8DB0),
          selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700),
          items: const [
            BottomNavigationBarItem(
                icon: Icon(Icons.dashboard_outlined),
                activeIcon: Icon(Icons.dashboard),
                label: 'Budget'),
            BottomNavigationBarItem(icon: Icon(Icons.edit_note), label: 'Liste'),
            BottomNavigationBarItem(
                icon: Icon(Icons.calculate_outlined),
                activeIcon: Icon(Icons.calculate),
                label: 'Panier'),
            BottomNavigationBarItem(
                icon: Icon(Icons.account_balance_outlined),
                activeIcon: Icon(Icons.account_balance),
                label: 'Banque'),
            BottomNavigationBarItem(
                icon: Icon(Icons.home_outlined),
                activeIcon: Icon(Icons.home),
                label: 'Crédit'),
            BottomNavigationBarItem(
                icon: Icon(Icons.auto_awesome_outlined),
                activeIcon: Icon(Icons.auto_awesome),
                label: 'Rêves'),
            BottomNavigationBarItem(
                icon: Icon(Icons.trending_up), label: 'Suivi'),
          ],
        ),
      ),
    );
  }
}
