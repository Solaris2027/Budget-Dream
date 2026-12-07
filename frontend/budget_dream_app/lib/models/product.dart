import 'dart:math' as math;

/// Modèles de données — Budget Dream app.

class CartItem {
  final String name;
  final int qty;

  const CartItem({required this.name, required this.qty});

  Map<String, dynamic> toJson() => {"name": name, "qty": qty};
}

class StoreTotal {
  final String store;
  final double total;
  final bool isBest;

  const StoreTotal({required this.store, required this.total, this.isBest = false});

  factory StoreTotal.fromJson(Map<String, dynamic> j) => StoreTotal(
        store: j["store"] as String,
        total: (j["total"] as num).toDouble(),
        isBest: j["is_best"] as bool? ?? false,
      );
}

class SimulationResult {
  final List<StoreTotal> stores;
  final String bestStore;
  final double bestTotal;
  final double maxTotal;
  final double savings;

  const SimulationResult({
    required this.stores,
    required this.bestStore,
    required this.bestTotal,
    required this.maxTotal,
    required this.savings,
  });

  factory SimulationResult.fromJson(Map<String, dynamic> j) => SimulationResult(
        stores: (j["stores"] as List).map((s) => StoreTotal.fromJson(s)).toList(),
        bestStore: j["best_store"] as String,
        bestTotal: (j["best_total"] as num).toDouble(),
        maxTotal: (j["max_total"] as num).toDouble(),
        savings: (j["savings"] as num).toDouble(),
      );
}

String eur(double v) => "${v.toStringAsFixed(2).replaceAll(".", ",")} €";

// ---------------------------------------------------------------------------
// Données de démo partagées (V4) : dépenses quotidiennes déterministes.
//
// Utilisées à la fois par l'onglet Budget et l'onglet Suivi pour que les
// deux écrans affichent toujours le même total du mois en cours, quel que
// soit le jour du mois. Motif volontairement réaliste : grosse course le
// samedi, compléments le mercredi, petit achat imprévu de temps en temps,
// rien certains jours. Les jours futurs valent 0.
// ---------------------------------------------------------------------------

double _alea(int graine, double min, double max) {
  final r = math.Random(graine);
  return min + r.nextDouble() * (max - min);
}

/// Dépense de démo d'un jour donné (0 si le jour est futur).
double demoDepenseJour(DateTime d, {DateTime? aujourdhui}) {
  final now = aujourdhui ?? DateTime.now();
  final jour = DateTime(d.year, d.month, d.day);
  final auj = DateTime(now.year, now.month, now.day);
  if (jour.isAfter(auj)) return 0;
  final g = d.year * 372 + d.month * 31 + d.day;
  if (d.weekday == DateTime.saturday) {
    return _alea(g, 60, 85); // course principale du samedi
  }
  if (d.weekday == DateTime.wednesday) {
    return _alea(g, 10, 26); // compléments du mercredi
  }
  if (_alea(g * 7 + 3, 0, 1) < 0.15) {
    return _alea(g * 13 + 5, 8, 20); // petit achat imprévu
  }
  return 0; // pas de course ce jour-là
}

/// Total dépensé depuis le 1er jour du mois en cours (graine fixe : le
/// résultat ne change pas d'une ouverture à l'autre pour un même jour).
double demoTotalMoisEnCours({DateTime? aujourdhui}) {
  final now = aujourdhui ?? DateTime.now();
  var total = 0.0;
  for (var j = 1; j <= now.day; j++) {
    total += demoDepenseJour(DateTime(now.year, now.month, j), aujourdhui: now);
  }
  return total;
}

// ---------------------------------------------------------------------------
// Catalogue de DÉMONSTRATION (V4) : 8 produits de référence x 9 enseignes.
//
// ⚠️ Les prix ci-dessous sont INVENTÉS mais plausibles : ils servent à
// présenter la mécanique de comparaison tant que l'app n'est pas branchée
// sur de vraies sources (catalogues officiels, tickets de caisse, prix
// signalés par les utilisateurs). Ils ne sont PAS fiables pour un vrai
// panier — d'où le bandeau affiché dans l'onglet Panier.
// ---------------------------------------------------------------------------

const List<String> demoEnseignes = [
  "Leclerc", "Carrefour", "Intermarché", "Auchan", "Super U",
  "Lidl", "Aldi", "Grand Frais", "Monoprix",
];

const Map<String, Map<String, double>> demoPrix = {
  "Lait demi-écrémé 1L": {
    "Leclerc": 1.09, "Carrefour": 1.15, "Intermarché": 1.12, "Auchan": 1.19,
    "Super U": 1.12, "Lidl": 1.05, "Aldi": 0.99, "Grand Frais": 1.19, "Monoprix": 1.45,
  },
  "Pain de mie complet": {
    "Leclerc": 1.89, "Carrefour": 1.79, "Intermarché": 1.95, "Auchan": 1.85,
    "Super U": 1.82, "Lidl": 1.69, "Aldi": 1.55, "Grand Frais": 2.10, "Monoprix": 2.30,
  },
  "Œufs x12": {
    "Leclerc": 3.49, "Carrefour": 3.29, "Intermarché": 3.59, "Auchan": 3.39,
    "Super U": 3.42, "Lidl": 3.09, "Aldi": 2.95, "Grand Frais": 3.69, "Monoprix": 4.10,
  },
  "Pâtes 500g": {
    "Leclerc": 0.95, "Carrefour": 0.89, "Intermarché": 0.99, "Auchan": 0.92,
    "Super U": 0.94, "Lidl": 0.85, "Aldi": 0.79, "Grand Frais": 1.05, "Monoprix": 1.25,
  },
  "Café moulu 250g": {
    "Leclerc": 3.19, "Carrefour": 2.99, "Intermarché": 3.35, "Auchan": 3.25,
    "Super U": 3.15, "Lidl": 2.99, "Aldi": 2.85, "Grand Frais": 3.40, "Monoprix": 3.80,
  },
  "Lessive 40 doses": {
    "Leclerc": 8.90, "Carrefour": 9.50, "Intermarché": 8.75, "Auchan": 9.10,
    "Super U": 8.95, "Lidl": 8.20, "Aldi": 7.90, "Grand Frais": 9.60, "Monoprix": 10.90,
  },
  "Poulet entier": {
    "Leclerc": 5.20, "Carrefour": 5.45, "Intermarché": 5.10, "Auchan": 5.60,
    "Super U": 5.25, "Lidl": 5.05, "Aldi": 4.95, "Grand Frais": 5.35, "Monoprix": 6.10,
  },
  "Yaourts x8": {
    "Leclerc": 2.80, "Carrefour": 2.65, "Intermarché": 2.90, "Auchan": 2.75,
    "Super U": 2.78, "Lidl": 2.55, "Aldi": 2.45, "Grand Frais": 2.95, "Monoprix": 3.30,
  },
};

const Map<String, Map<String, List<Object>>> demoPromos = {
  "Pâtes 500g": {"Carrefour": [4, 30.0, "pct"]},
  "Café moulu 250g": {"Intermarché": [2, 1.50, "eur"]},
  "Yaourts x8": {"Leclerc": [3, 20.0, "pct"]},
  "Œufs x12": {"Lidl": [2, 10.0, "pct"]},
  "Lessive 40 doses": {"Aldi": [1, 1.00, "eur"]},
};
