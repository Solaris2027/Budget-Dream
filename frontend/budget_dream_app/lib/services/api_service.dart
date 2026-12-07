/// Client API Budget Dream — avec fallback hors-ligne (données de démo intégrées).
/// Pour utiliser l'API locale :
///   - Chrome / desktop : http://localhost:8000
///   - Émulateur Android : http://10.0.2.2:8000
///   - Appareil physique : http://<IP-de-votre-PC>:8000
///
/// V4 : le moteur de démo lit le catalogue partagé (models/product.dart) :
/// 8 produits de référence x 9 enseignes. ⚠️ Prix INVENTÉS mais plausibles,
/// uniquement pour présenter la mécanique de comparaison — un bandeau
/// « prix de démonstration » est affiché dans l'onglet Panier.
import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;

import '../models/product.dart';
import '../models/credit.dart';

class ApiService {
  // Mettre à null pour forcer le mode démo hors-ligne.
  static String? baseUrl = null; // ex. "http://localhost:8000"

  static Future<SimulationResult> simulate(List<CartItem> cart) async {
    if (baseUrl != null) {
      try {
        final res = await http
            .post(
              Uri.parse("$baseUrl/api/simulate"),
              headers: {"Content-Type": "application/json"},
              body: jsonEncode({
                "items": cart.map((e) => e.toJson()).toList(),
              }),
            )
            .timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          return SimulationResult.fromJson(jsonDecode(res.body));
        }
      } catch (_) {
        // API injoignable -> fallback démo ci-dessous
      }
    }
    return _demoSimulate(cart);
  }

  /// Module M13 : simulation de crédit immo/conso + verdict budgétaire.
  static Future<CreditResult> creditSimulate(CreditRequest req) async {
    if (baseUrl != null) {
      try {
        final res = await http
            .post(
              Uri.parse("$baseUrl/api/credit/simulate"),
              headers: {"Content-Type": "application/json"},
              body: jsonEncode(req.toJson()),
            )
            .timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          return CreditResult.fromJson(jsonDecode(res.body));
        }
      } catch (_) {
        // API injoignable -> fallback démo ci-dessous
      }
    }
    return _demoCredit(req);
  }

  /// Réplique locale du moteur crédit (mêmes règles R6–R10 que le backend).
  static CreditResult _demoCredit(CreditRequest req) {
    final notaryPct = req.creditType == "immo"
        ? (req.propertyType == "neuf" ? 0.025 : 0.075)
        : 0.0;
    final notary = double.parse((req.price * notaryPct).toStringAsFixed(2));
    var capital = req.price + notary - req.downPayment;
    if (capital < 0) capital = 0;

    double mensualite(double k, double tauxAnnuel, int ans) {
      final r = tauxAnnuel / 100 / 12;
      final n = ans * 12;
      if (k <= 0) return 0;
      if (r == 0) return k / n;
      return k * r / (1 - math.pow(1 + r, -n));
    }

    final monthly = double.parse(mensualite(capital, req.annualRate, req.years).toStringAsFixed(2));
    final insMonthly = double.parse((capital * req.insuranceAnnualPct / 100 / 12).toStringAsFixed(2));
    final mWithIns = double.parse((monthly + insMonthly).toStringAsFixed(2));
    final housing = req.creditType == "immo" ? 425.0 : 0.0;
    final effort = double.parse((mWithIns + housing + req.existingCharges).toStringAsFixed(2));
    final debtRatio = req.income > 0 ? effort / req.income : 1.0;
    final remainder = double.parse((req.income - effort).toStringAsFixed(2));

    String verdict, verdictLabel;
    if (debtRatio > 0.45 || remainder <= 0) {
      verdict = "no";
      verdictLabel = "❌ Hors budget";
    } else if (debtRatio > 0.35 || remainder < 300) {
      verdict = "tight";
      verdictLabel = "⚠️ Tendu";
    } else {
      verdict = "ok";
      verdictLabel = "✅ Faisable";
    }

    final levers = <String>[];
    if (verdict != "ok") {
      final longerYears = req.years + 5 > 25 ? 25 : req.years + 5;
      final mLonger = mensualite(capital, req.annualRate, longerYears);
      if (mLonger < monthly - 1) {
        levers.add("Allonger la durée à $longerYears ans : −${(monthly - mLonger).round()} €/mois");
      }
      final betterRate = req.annualRate - 0.7;
      if (betterRate > 0) {
        final mBetter = mensualite(capital, betterRate, req.years);
        levers.add("Négocier le taux à ${betterRate.toStringAsFixed(1)} % : −${(monthly - mBetter).round()} €/mois");
      }
      if (req.creditType == "immo") {
        final moreDown = req.downPayment + 10000;
        final cap2 = req.price + notary - moreDown;
        if (cap2 > 0) {
          final m3 = mensualite(cap2, req.annualRate, req.years);
          levers.add("Augmenter l'apport à ${(moreDown / 1000).round()} k€ : −${(monthly - m3).round()} €/mois");
        }
      }
    }

    return CreditResult(
      notaryFees: notary,
      capital: capital,
      monthly: monthly,
      insuranceMonthly: insMonthly,
      monthlyWithInsurance: mWithIns,
      totalCost: double.parse((mWithIns * req.years * 12).toStringAsFixed(2)),
      totalInterests: double.parse((mWithIns * req.years * 12 - capital).toStringAsFixed(2)),
      taegEstimate: double.parse((req.annualRate + req.insuranceAnnualPct + (notary / (capital > 0 ? capital : 1)) * 100 / req.years).toStringAsFixed(2)),
      effortTotal: effort,
      debtRatio: double.parse(debtRatio.toStringAsFixed(4)),
      remainderToLive: remainder,
      verdict: verdict,
      verdictLabel: verdictLabel,
      levers: levers,
      warnings: const [],
    );
  }

  /// Reconnaissance floue : rattache un article (ex. « lait » dicté à la voix)
  /// à une référence du catalogue de démo (« Lait demi-écrémé 1L »).
  /// Correspondance exacte, puis préfixe dans l'un ou l'autre sens,
  /// insensible à la casse. Renvoie null si rien ne correspond.
  static String? _matchProduit(String nom) {
    final n = nom.toLowerCase().trim();
    for (final k in demoPrix.keys) {
      if (k.toLowerCase() == n) return k;
    }
    for (final k in demoPrix.keys) {
      if (k.toLowerCase().startsWith(n)) return k;
    }
    for (final k in demoPrix.keys) {
      if (n.startsWith(k.toLowerCase())) return k;
    }
    return null;
  }

  /// Réplique locale du moteur de comparaison : lit le catalogue partagé
  /// (demoPrix / demoPromos / demoEnseignes dans models/product.dart).
  static SimulationResult _demoSimulate(List<CartItem> cart) {
    // Articles reconnus dans le catalogue (rapprochement flou).
    final known = <CartItem>[];
    for (final i in cart) {
      final k = _matchProduit(i.name);
      if (k != null) known.add(CartItem(name: k, qty: i.qty));
    }

    double unit(String name, String store, int qty) {
      var p = demoPrix[name]![store]!;
      final promo = demoPromos[name]?[store];
      if (promo != null && qty >= (promo[0] as int)) {
        if (promo[2] == "pct") {
          p *= 1 - (promo[1] as double) / 100;
        } else {
          p = (p - (promo[1] as double) / qty).clamp(0.0, double.infinity);
        }
      }
      return p;
    }

    final totals = <String, double>{};
    for (final s in demoEnseignes) {
      totals[s] = known.fold(0.0, (t, i) => t + unit(i.name, s, i.qty) * i.qty);
    }
    final best = totals.entries.reduce((a, b) => a.value <= b.value ? a : b);
    final max = totals.values.reduce((a, b) => a > b ? a : b);
    return SimulationResult(
      stores: demoEnseignes
          .map((s) => StoreTotal(store: s, total: totals[s]!, isBest: s == best.key))
          .toList(),
      bestStore: best.key,
      bestTotal: best.value,
      maxTotal: max,
      savings: max - best.value,
    );
  }
}
