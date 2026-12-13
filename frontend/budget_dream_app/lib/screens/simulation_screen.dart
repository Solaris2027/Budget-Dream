/// Panier Budget Dream — V6 « Vrais prix » :
///  - comparaison multi-enseignes (prix de DÉMONSTRATION, honnêteté affichée) ;
///  - NOUVEAU : « Vrais prix » via l'API publique Open Prices (Open Food
///    Facts) — base collaborative sous licence ODbL, attribution affichée ;
///  - NOUVEAU : contribution photo (étiquette / ticket de caisse) vers
///    Open Prices avec compte Open Food Facts ;
///  - NOUVEAU : assistant « promos de la semaine » → sites officiels des
///    enseignes (consultation manuelle, pas de robot).
import 'dart:html' as html;
import 'dart:typed_data';
import 'package:flutter/material.dart';

import '../models/product.dart';
import '../services/api_service.dart';
import '../services/open_prices_service.dart';

/// Palette « Nuit électrique » (alignée sur main.dart).
class _c {
  static const fond = Color(0xFF0A1128);
  static const carte = Color(0xFF111A33);
  static const contour = Color(0xFF233257);
  static const cyan = Color(0xFF22D3EE);
  static const bleu = Color(0xFF2563EB);
  static const encre = Color(0xFFE8EEFF);
  static const gris = Color(0xFF8FA3C8);
  static const vert = Color(0xFF34D399);
  static const orange = Color(0xFFFBBF24);
}

/// Sites officiels des enseignes (catalogues promo — consultation manuelle).
const Map<String, String> _sitesOfficiels = {
  'Leclerc': 'https://www.e.leclerc/',
  'Carrefour': 'https://www.carrefour.fr/',
  'Intermarché': 'https://www.intermarche.com/',
  'Auchan': 'https://www.auchan.fr/',
  'Super U': 'https://www.coursesu.com/',
  'Lidl': 'https://www.lidl.fr/',
  'Aldi': 'https://www.aldi.fr/',
  'Grand Frais': 'https://www.grandfrais.com/',
  'Monoprix': 'https://www.monoprix.fr/',
};

void _ouvrir(String url) => html.window.open(url, '_blank');

String _dateFr(String iso) {
  final p = iso.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : iso;
}

class SimulationScreen extends StatefulWidget {
  final List<Map<String, dynamic>> cart;

  const SimulationScreen({super.key, required this.cart});

  @override
  State<SimulationScreen> createState() => _SimulationScreenState();
}

class _SimulationScreenState extends State<SimulationScreen> {
  // Comparaison (prix de démonstration)
  SimulationResult? _result;
  bool _loading = false;

  // Vrais prix (Open Prices)
  final _searchCtrl = TextEditingController();
  bool _searching = false;
  List<OpProduct> _candidates = [];
  OpProduct? _product;
  List<OpPrice> _prices = [];
  bool _pricesBusy = false;
  String? _pricesMsg;

  // Vérifier ma liste
  final List<Map<String, String>> _listChecks = [];
  String? _listProgress;

  // Connexion Open Food Facts (pour contribuer)
  final _loginUserCtrl = TextEditingController();
  final _loginPassCtrl = TextEditingController();
  bool _loginBusy = false;
  String? _loginMsg;
  bool _isLogged = false;

  @override
  void initState() {
    super.initState();
    OpenPricesService.loadSession();
    _isLogged = OpenPricesService.isLogged;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _loginUserCtrl.dispose();
    _loginPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() => _loading = true);
    final cart = widget.cart
        .map((i) => CartItem(name: i["name"] as String, qty: i["qty"] as int))
        .toList();
    final res = await ApiService.simulate(cart);
    if (mounted) setState(() { _result = res; _loading = false; });
  }

  // ------------------------------------------------------------------
  // Vrais prix — recherche produit + chargement des prix
  // ------------------------------------------------------------------
  Future<void> _chercherProduit(String query) async {
    final q = query.trim();
    if (q.isEmpty || _searching) return;
    setState(() {
      _searching = true;
      _candidates = [];
      _product = null;
      _prices = [];
      _pricesMsg = null;
    });
    final prods = await OpenPricesService.searchProducts(q);
    if (!mounted) return;
    if (prods.isEmpty) {
      setState(() {
        _searching = false;
        _pricesMsg =
            'Aucun produit trouvé — essayez un mot plus simple (ex : « lait », « pâtes »).';
      });
      return;
    }
    setState(() {
      _candidates = prods;
      _searching = false;
    });
    // On essaie jusqu'à 3 produits du classement jusqu'à trouver des prix
    // réels (la couverture d'Open Prices est encore partielle).
    OpProduct? choisi;
    List<OpPrice> prix = [];
    for (final cand in prods.take(3)) {
      final pr = await OpenPricesService.pricesFor(cand.code);
      if (pr.isNotEmpty) {
        choisi = cand;
        prix = pr;
        break;
      }
      await Future.delayed(const Duration(milliseconds: 200));
    }
    choisi ??= prods.first;
    await _selectionnerEtCharger(choisi, prix);
  }

  Future<void> _choisirProduit(OpProduct p) => _selectionnerEtCharger(p, null);

  /// Sélectionne le produit, charge sa fiche lisible puis ses prix.
  Future<void> _selectionnerEtCharger(OpProduct p,
      List<OpPrice>? prixCaches) async {
    setState(() {
      _product = p;
      _pricesBusy = true;
      _prices = [];
      _pricesMsg = null;
    });
    // Fiche produit lisible : produits venus d'Open Prices déjà propres ;
    // pour les autres, on enrichit via l'API produit d'Open Food Facts.
    final affiche = p.fromPrices ? p : (await OpenPricesService.productDetails(p.code) ?? p);
    final prices = prixCaches ?? await OpenPricesService.pricesFor(p.code);
    if (!mounted) return;
    setState(() {
      _product = affiche;
      _prices = prices;
      _pricesBusy = false;
    });
  }

  /// Pour chaque article du panier : cherche le produit sur Open Food Facts
  /// puis ses prix Open Prices (2 essais de produit, 8 articles max).
  Future<void> _verifierListe() async {
    if (widget.cart.isEmpty || _listProgress != null) return;
    final items = widget.cart.take(8).toList();
    setState(() {
      _listChecks.clear();
      _listProgress = '0 / ${items.length}';
    });
    var i = 0;
    for (final item in items) {
      i++;
      final nom = (item['name'] ?? '').toString();
      String texte;
      String ok = '0';
      final prods = await OpenPricesService.searchProducts(nom);
      OpProduct? found;
      List<OpPrice> prices = [];
      for (final p in prods.take(2)) {
        final pr = await OpenPricesService.pricesFor(p.code);
        if (pr.isNotEmpty) {
          prices = pr;
          found = p;
          break;
        }
      }
      if (found != null && prices.isNotEmpty) {
        final avg = prices.map((p) => p.price).reduce((a, b) => a + b) /
            prices.length;
        texte =
            '≈ ${eur(avg)} en moyenne · ${prices.length} prix relevés — ${found.label}';
        ok = '1';
      } else {
        texte = 'pas encore de prix relevés — soyez le premier à contribuer !';
      }
      if (!mounted) return;
      setState(() {
        _listChecks.add({'nom': nom, 'texte': texte, 'ok': ok});
        _listProgress = '$i / ${items.length}';
      });
      await Future.delayed(const Duration(milliseconds: 250));
    }
    if (mounted) setState(() => _listProgress = null);
  }

  Future<void> _connexion() async {
    final u = _loginUserCtrl.text.trim();
    final p = _loginPassCtrl.text;
    if (u.isEmpty || p.isEmpty) {
      setState(() => _loginMsg = 'Renseignez votre pseudo et votre mot de passe.');
      return;
    }
    setState(() { _loginBusy = true; _loginMsg = 'Connexion en cours…'; });
    final ok = await OpenPricesService.login(u, p);
    if (!mounted) return;
    setState(() {
      _loginBusy = false;
      _isLogged = ok;
      _loginMsg = ok
          ? null
          : 'Connexion refusée — vérifiez votre pseudo et votre mot de passe Open Food Facts.';
      if (ok) _loginPassCtrl.clear();
    });
  }

  // ------------------------------------------------------------------
  // UI
  // ------------------------------------------------------------------
  InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: _c.gris, fontSize: 13),
        filled: true,
        fillColor: const Color(0xFF0D1530),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _c.contour),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _c.cyan, width: 1.4),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _c.contour),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('Simulation du panier')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (widget.cart.isEmpty) _carteVide(),
          if (widget.cart.isNotEmpty) ...[
            _carteMonPanier(),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _loading ? null : _run,
              icon: const Icon(Icons.rocket_launch),
              label: Text(_loading ? 'Calcul en cours…' : 'Comparer les 9 enseignes'),
            ),
          ],
          const SizedBox(height: 14),

          _bandeauDemo(),
          const SizedBox(height: 14),

          if (r != null) ...[
            _carteClassement(r),
            const SizedBox(height: 12),
            _carteEconomie(r),
            const SizedBox(height: 12),
          ],

          _carteVraisPrix(),
          const SizedBox(height: 12),
          _assistantPromos(),
          const SizedBox(height: 12),
          _carteContribution(),
          const SizedBox(height: 16),
          _piedAttribution(),
        ],
      ),
    );
  }

  Widget _carteVide() => Card(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            children: [
              Icon(Icons.calculate_outlined, size: 40, color: _c.gris),
              const SizedBox(height: 10),
              const Text('Panier vide',
                  style: TextStyle(
                      fontWeight: FontWeight.w700, color: _c.encre)),
              const SizedBox(height: 4),
              Text('Ajoutez d’abord des articles dans l’onglet Liste 👈',
                  style: const TextStyle(fontSize: 12.5, color: _c.gris)),
            ],
          ),
        ),
      );

  // ------------------------------------------------------------------
  // Panier malin : addition des courses + meilleur prix par article
  // ------------------------------------------------------------------

  /// Rapprochement flou avec le catalogue (même logique que ApiService).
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

  /// Prix unitaire d’un produit dans une enseigne, promo incluse
  /// (même mécanique que le moteur de comparaison).
  double _prixUnitaire(String name, String store, int qty) {
    var p = demoPrix[name]![store]!;
    final promo = demoPromos[name]?[store];
    if (promo != null && qty >= (promo[0] as int)) {
      if (promo[2] == 'pct') {
        p *= 1 - (promo[1] as double) / 100;
      } else {
        p = (p - (promo[1] as double) / qty).clamp(0.0, double.infinity);
      }
    }
    return p;
  }

  /// (enseigne, prix unitaire) la moins chère pour un produit du catalogue.
  MapEntry<String, double> _meilleureEnseigne(String name, int qty) {
    var best = demoEnseignes.first;
    var prix = _prixUnitaire(name, best, qty);
    for (final s in demoEnseignes.skip(1)) {
      final p = _prixUnitaire(name, s, qty);
      if (p < prix) {
        prix = p;
        best = s;
      }
    }
    return MapEntry(best, prix);
  }

  /// Somme du panier dans une enseigne donnée (hors articles inconnus).
  double _totalEnseigne(String store, List<CartItem> items) {
    var t = 0.0;
    for (final i in items) {
      final k = _matchProduit(i.name);
      if (k == null) continue;
      t += _prixUnitaire(k, store, i.qty) * i.qty;
    }
    return t;
  }

  /// Carte « Mon panier » : addition instantanée, article par article,
  /// avec l’enseigne qui propose chaque article le moins cher.
  Widget _carteMonPanier() {
    final items = widget.cart
        .map((i) => CartItem(name: i['name'] as String, qty: i['qty'] as int))
        .toList();

    var totalMalin = 0.0;
    final lignes = <Map<String, Object>>[];
    for (final i in items) {
      final k = _matchProduit(i.name);
      if (k == null) {
        lignes.add({'nom': i.name, 'qty': i.qty, 'connu': false});
        continue;
      }
      final best = _meilleureEnseigne(k, i.qty);
      totalMalin += best.value * i.qty;
      lignes.add({
        'nom': i.name,
        'qty': i.qty,
        'connu': true,
        'enseigne': best.key,
        'unitaire': best.value,
        'total': best.value * i.qty,
      });
    }

    // À titre de comparaison : tout au même endroit.
    String? meilleurEnseigne;
    var meilleurTotal = double.infinity;
    for (final s in demoEnseignes) {
      final t = _totalEnseigne(s, items);
      if (t < meilleurTotal) {
        meilleurTotal = t;
        meilleurEnseigne = s;
      }
    }
    final tousConnus = lignes.isNotEmpty && lignes.every((l) => l['connu'] == true);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.receipt_long, color: _c.cyan, size: 20),
                SizedBox(width: 8),
                Text('Mon panier, article par article',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: _c.encre)),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Vos courses s’additionnent ici : pour chaque article, '
              'l’enseigne qui le propose le moins cher (prix de '
              'démonstration — le comparatif complet est plus bas).',
              style: TextStyle(fontSize: 12.5, color: _c.gris, height: 1.35),
            ),
            const SizedBox(height: 10),
            for (final l in lignes)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D1530),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _c.contour),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        (l['connu'] as bool)
                            ? Icons.check_circle
                            : Icons.help_outline,
                        size: 16,
                        color: (l['connu'] as bool) ? _c.vert : _c.gris,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${l['nom']} ×${l['qty']}',
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: _c.encre),
                            ),
                            Text(
                              (l['connu'] as bool)
                                  ? 'meilleur prix : '
                                      '${eur(l['unitaire'] as double)} chez '
                                      '${l['enseigne']}'
                                  : 'hors catalogue de démonstration — '
                                      'comparé dès qu’il est connu',
                              style: const TextStyle(
                                  fontSize: 11.5, color: _c.gris),
                            ),
                          ],
                        ),
                      ),
                      if (l['connu'] as bool)
                        Text(
                          eur(l['total'] as double),
                          style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: _c.cyan),
                        ),
                    ],
                  ),
                ),
              ),
            const Divider(height: 20),
            Row(
              children: [
                const Expanded(
                  child: Text('Total de mon panier',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _c.encre)),
                ),
                Text(eur(totalMalin),
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _c.cyan)),
              ],
            ),
            if (tousConnus && meilleurEnseigne != null) ...[
              const SizedBox(height: 6),
              Text(
                (meilleurTotal - totalMalin) > 0.01
                    ? 'Tout dans la même enseigne : dès ${eur(meilleurTotal)} '
                        'chez $meilleurEnseigne. Le panier malin (meilleur '
                        'prix de chaque article, magasins différents) coûte '
                        '${eur(meilleurTotal - totalMalin)} de moins.'
                    : 'Bonne nouvelle : votre panier est déjà au meilleur '
                        'prix dans une seule enseigne ($meilleurEnseigne).',
                style: const TextStyle(
                    fontSize: 12.5, height: 1.4, color: _c.gris),
              ),
            ] else if (!tousConnus) ...[
              const SizedBox(height: 6),
              const Text(
                'Certains articles ne sont pas dans le catalogue de '
                'démonstration : le total ne les compte pas encore. '
                '« Vérifier ma liste » plus bas utilise les vrais prix.',
                style: TextStyle(fontSize: 12.5, height: 1.4, color: _c.gris),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _bandeauDemo() => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('🧪', style: TextStyle(fontSize: 16)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'La comparaison des 9 enseignes utilise des prix de DÉMONSTRATION (inventés mais plausibles). Les VRAIS prix relevés par des bénévoles sont dans « Vrais prix — Open Prices » ci-dessous.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade800, height: 1.35),
              ),
            ),
          ],
        ),
      );

  Widget _carteClassement(SimulationResult r) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(8, 10, 8, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Classement (moins cher en premier) — prix démo',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          color: _c.encre)),
                ),
              ),
              for (final s in _classe(r)) _ligne(s),
            ],
          ),
        ),
      );

  Widget _carteEconomie(SimulationResult r) => Card(
        color: const Color(0xFF0B2337),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: Color(0xFF155E75)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            '💰 Économie réalisable : ${eur(r.savings)} entre l’enseigne la plus chère (${eur(r.maxTotal)}) et ${r.bestStore} (${eur(r.bestTotal)}).',
            style: const TextStyle(
                fontSize: 13.5, height: 1.4, color: Color(0xFF67E8F9)),
          ),
        ),
      );

  List<StoreTotal> _classe(SimulationResult r) {
    final copie = r.stores.toList()..sort((a, b) => a.total.compareTo(b.total));
    return copie;
  }

  Widget _ligne(StoreTotal s) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: s.isBest ? const Color(0xFF0B2A4A) : const Color(0xFF0D1530),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: s.isBest ? _c.cyan : _c.contour,
            width: s.isBest ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            if (s.isBest)
              const Text('🏆', style: TextStyle(fontSize: 17))
            else
              Text('•', style: TextStyle(color: Colors.grey.shade500)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.store,
                      style: TextStyle(
                          fontWeight: s.isBest ? FontWeight.w800 : FontWeight.w600,
                          fontSize: 14,
                          color: s.isBest ? _c.cyan : _c.encre)),
                  if (s.isBest)
                    const Text('Option optimale',
                        style: TextStyle(
                            fontSize: 11, color: _c.cyan, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            Text(eur(s.total),
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: s.isBest ? _c.cyan : _c.encre)),
          ],
        ),
      );

  // ------------------------------------------------------------------
  // Carte « Vrais prix — Open Prices »
  // ------------------------------------------------------------------
  Widget _carteVraisPrix() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.verified, color: _c.cyan, size: 20),
                  SizedBox(width: 8),
                  Text('Vrais prix — Open Prices',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: _c.encre)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Des bénévoles photographient des étiquettes et des tickets partout en France : leurs prix réels s’affichent ici (couverture encore partielle — un produit peut manquer).',
                style: const TextStyle(fontSize: 12.5, color: _c.gris, height: 1.35),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      style: const TextStyle(color: _c.encre, fontSize: 14),
                      decoration: _deco('Rechercher (ex : lait demi-écrémé)'),
                      textInputAction: TextInputAction.search,
                      onSubmitted: _chercherProduit,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed:
                        _searching ? null : () => _chercherProduit(_searchCtrl.text),
                    style: IconButton.styleFrom(
                      backgroundColor: _c.bleu,
                      foregroundColor: Colors.white,
                    ),
                    icon: _searching
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.search),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final n in demoPrix.keys)
                    ActionChip(
                      label: Text(n,
                          style: const TextStyle(fontSize: 12, color: _c.encre)),
                      backgroundColor: const Color(0xFF0D1530),
                      side: const BorderSide(color: _c.contour),
                      onPressed: () {
                        _searchCtrl.text = n;
                        _chercherProduit(n);
                      },
                    ),
                ],
              ),
              if (widget.cart.isNotEmpty) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _listProgress != null ? null : _verifierListe,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _c.cyan,
                    side: const BorderSide(color: _c.contour),
                  ),
                  icon: const Icon(Icons.checklist, size: 18),
                  label: Text(
                      'Vérifier ma liste (${widget.cart.length} articles) avec les vrais prix'),
                ),
                if (_listProgress != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: _c.cyan),
                      ),
                      const SizedBox(width: 8),
                      Text('Vérification des prix réels… $_listProgress',
                          style: const TextStyle(fontSize: 12, color: _c.gris)),
                    ],
                  ),
                ],
                for (final chk in _listChecks) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D1530),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _c.contour),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                            chk['ok'] == '1'
                                ? Icons.check_circle
                                : Icons.help_outline,
                            size: 16,
                            color: chk['ok'] == '1' ? _c.vert : _c.gris),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(chk['nom'] ?? '',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: _c.encre)),
                              Text(chk['texte'] ?? '',
                                  style: const TextStyle(
                                      fontSize: 11.5, color: _c.gris, height: 1.3)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 12),
              _blocProduit(),
              if (_pricesMsg != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(_pricesMsg!,
                      style: const TextStyle(fontSize: 12.5, color: _c.orange)),
                ),
            ],
          ),
        ),
      );

  Widget _blocProduit() {
    final p = _product;
    if (_pricesBusy) {
      return const Row(
        children: [
          SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: _c.cyan)),
          SizedBox(width: 10),
          Text('Recherche des prix réels…',
              style: TextStyle(fontSize: 12.5, color: _c.gris)),
        ],
      );
    }
    if (p == null) return const SizedBox.shrink();
    final double? avg = _prices.isEmpty
        ? null
        : _prices.map((x) => x.price).reduce((a, b) => a + b) / _prices.length;
    final rows = _prices.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF0B2A4A),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _c.contour),
          ),
          child: Row(
            children: [
              const Icon(Icons.inventory_2, size: 16, color: _c.cyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(p.label,
                    style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _c.encre)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (avg != null) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(eur(avg),
                  style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: _c.cyan,
                      height: 1)),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                    'prix moyen relevé · ${_prices.length} prix en France',
                    style: const TextStyle(fontSize: 11.5, color: _c.gris)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final pr in rows) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                SizedBox(
                  width: 74,
                  child: Text(_dateFr(pr.date),
                      style: const TextStyle(fontSize: 11.5, color: _c.gris)),
                ),
                Expanded(
                  child: Text(
                    (pr.store ?? 'Magasin') +
                        (pr.city == null ? '' : ' — ${pr.city}'),
                    style: const TextStyle(fontSize: 12.5, color: _c.encre),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(eur(pr.price),
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _c.encre)),
              ],
            ),
          ],
          if (_prices.length > rows.length)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('+ ${_prices.length - rows.length} autres prix…',
                  style: const TextStyle(fontSize: 11.5, color: _c.gris)),
            ),
        ] else ...[
          const Text(
            'Aucun prix relevé en France pour ce produit — soyez le premier à contribuer !',
            style: TextStyle(fontSize: 12.5, color: _c.gris),
          ),
        ],
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => ouvrirFeuilleContribution(context, produit: p),
          style: OutlinedButton.styleFrom(
            foregroundColor: _c.cyan,
            side: const BorderSide(color: _c.cyan),
          ),
          icon: const Icon(Icons.photo_camera_outlined, size: 18),
          label: const Text('Contribuer un prix pour ce produit'),
        ),
        if (_candidates.length > 1) ...[
          const SizedBox(height: 8),
          Text('Autres produits trouvés (taper pour changer) :',
              style: const TextStyle(fontSize: 11.5, color: _c.gris)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final cand in _candidates)
                if (cand.code != p.code)
                  ActionChip(
                    label: Text(
                      cand.joliNom.length > 28
                          ? '${cand.joliNom.substring(0, 28)}…'
                          : cand.joliNom,
                      style: const TextStyle(fontSize: 11, color: _c.gris),
                    ),
                    backgroundColor: const Color(0xFF0D1530),
                    side: const BorderSide(color: _c.contour),
                    onPressed: () => _choisirProduit(cand),
                  ),
            ],
          ),
        ],
      ],
    );
  }

  // ------------------------------------------------------------------
  // Assistant « promos de la semaine »
  // ------------------------------------------------------------------
  Widget _assistantPromos() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.storefront, color: _c.cyan, size: 20),
                  SizedBox(width: 8),
                  Text('Promos de la semaine — sites officiels',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: _c.encre)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Les catalogues promo changent chaque semaine et sont souvent en images. Budget Dream ouvre le site officiel de chaque enseigne : vous consultez comme un humain — légal, simple, sans robot.',
                style: const TextStyle(fontSize: 12.5, color: _c.gris, height: 1.35),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in demoEnseignes)
                    ActionChip(
                      avatar: const Icon(Icons.open_in_new,
                          size: 14, color: _c.cyan),
                      label: Text(e,
                          style: const TextStyle(fontSize: 12.5, color: _c.encre)),
                      backgroundColor: const Color(0xFF0D1530),
                      side: const BorderSide(color: _c.contour),
                      onPressed: () => _ouvrir(_sitesOfficiels[e]!),
                    ),
                ],
              ),
            ],
          ),
        ),
      );

  // ------------------------------------------------------------------
  // Contribution (connexion + envoi photo)
  // ------------------------------------------------------------------
  Widget _carteContribution() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.volunteer_activism, color: _c.cyan, size: 20),
                  SizedBox(width: 8),
                  Text('Contribuer aux vrais prix',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15.5,
                          color: _c.encre)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Vos photos d’étiquettes et de tickets alimentent la base ouverte utilisée par tout le monde (et par cette app). Merci à vous !',
                style: const TextStyle(fontSize: 12.5, color: _c.gris, height: 1.35),
              ),
              const SizedBox(height: 12),
              if (!_isLogged) ...[
                Text('Connexion (compte Open Food Facts — gratuit) :',
                    style: const TextStyle(fontSize: 12.5, color: _c.encre)),
                const SizedBox(height: 8),
                TextField(
                  controller: _loginUserCtrl,
                  style: const TextStyle(color: _c.encre, fontSize: 14),
                  decoration: _deco('Pseudo Open Food Facts'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _loginPassCtrl,
                  obscureText: true,
                  style: const TextStyle(color: _c.encre, fontSize: 14),
                  decoration: _deco('Mot de passe'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: _loginBusy ? null : _connexion,
                      icon: _loginBusy
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.login, size: 18),
                      label: const Text('Se connecter'),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () =>
                          _ouvrir('https://prices.openfoodfacts.org/'),
                      child: const Text('Créer un compte gratuit',
                          style: TextStyle(color: _c.cyan, fontSize: 12.5)),
                    ),
                  ],
                ),
                Text('Utilisez votre pseudo Open Food Facts (pas votre e-mail).',
                    style: const TextStyle(fontSize: 11, color: _c.gris)),
                if (_loginMsg != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_loginMsg!,
                        style:
                            const TextStyle(fontSize: 12, color: _c.orange)),
                  ),
              ] else ...[
                Row(
                  children: [
                    const Icon(Icons.check_circle, size: 16, color: _c.vert),
                    const SizedBox(width: 6),
                    Text('Connecté : ${OpenPricesService.username ?? ''}',
                        style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: _c.encre)),
                    const Spacer(),
                    TextButton(
                      onPressed: () =>
                          setState(() { OpenPricesService.logout(); _isLogged = false; }),
                      child: const Text('Se déconnecter',
                          style: TextStyle(fontSize: 12, color: _c.gris)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  onPressed: () => ouvrirFeuilleContribution(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _c.cyan,
                    side: const BorderSide(color: _c.cyan),
                  ),
                  icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                  label: const Text('Envoyer une photo (étiquette / ticket)'),
                ),
              ],
            ],
          ),
        ),
      );

  Widget _piedAttribution() => Center(
        child: InkWell(
          onTap: () => _ouvrir('https://prices.openfoodfacts.org/'),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                const Text(
                  'Sources des vrais prix : Open Prices & Open Food Facts',
                  style: TextStyle(
                      fontSize: 11.5,
                      color: _c.gris,
                      decoration: TextDecoration.underline),
                ),
                const SizedBox(height: 2),
                Text(
                  'Données ouvertes (licence ODbL) · magasins via OpenStreetMap · merci aux bénévoles !',
                  style: TextStyle(
                      fontSize: 10.5, color: _c.gris.withValues(alpha: 0.75)),
                ),
              ],
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Feuille de contribution : photo + prix + magasin → Open Prices
// ---------------------------------------------------------------------------

Future<void> ouvrirFeuilleContribution(BuildContext context,
    {OpProduct? produit}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF0D1530),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _FeuilleContribution(produit: produit),
  );
}

class _FeuilleContribution extends StatefulWidget {
  final OpProduct? produit;

  const _FeuilleContribution({this.produit});

  @override
  State<_FeuilleContribution> createState() => _FeuilleContributionState();
}

class _FeuilleContributionState extends State<_FeuilleContribution> {
  String _type = 'PRICE_TAG'; // ou RECEIPT
  Uint8List? _photo;
  String? _photoName;
  final _prixCtrl = TextEditingController();
  final _magCtrl = TextEditingController();
  final _villeCtrl = TextEditingController();
  List<OpStore> _stores = [];
  OpStore? _store;
  bool _searchingStores = false;
  bool _busy = false;
  String? _msg;
  bool _ok = false;

  @override
  void initState() {
    super.initState();
    // Si pas encore connecté(e), on prévient tout de suite — sinon l'envoi
    // échouerait à la fin avec un message trompeur.
    OpenPricesService.loadSession();
    if (!OpenPricesService.isLogged) {
      _msg = 'Connectez-vous d’abord à votre compte Open Food Facts '
          '(gratuit) : fermez cette fenêtre, puis utilisez le formulaire '
          '« Contribuer aux vrais prix » plus bas dans l’onglet.';
      _ok = false;
    }
  }

  @override
  void dispose() {
    _prixCtrl.dispose();
    _magCtrl.dispose();
    _villeCtrl.dispose();
    super.dispose();
  }

  InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: _c.gris, fontSize: 13),
        filled: true,
        fillColor: const Color(0xFF0A1128),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _c.contour),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _c.cyan, width: 1.4),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _c.contour),
        ),
      );

  void _pickPhoto() {
    final input = html.FileUploadInputElement()..accept = 'image/*';
    input.click();
    input.onChange.listen((_) {
      final files = input.files;
      if (files == null || files.isEmpty) return;
      final file = files.first;
      final reader = html.FileReader();
      reader.onLoadEnd.listen((_) {
        final result = reader.result;
        if (result is ByteBuffer && mounted) {
          setState(() {
            _photo = result.asUint8List();
            _photoName = file.name;
            _msg = null;
            _ok = false;
          });
        }
      });
      reader.readAsArrayBuffer(file);
    });
  }

  Future<void> _chercherMagasins() async {
    final nom = _magCtrl.text.trim();
    if (nom.isEmpty) return;
    setState(() { _searchingStores = true; _stores = []; });
    final res = await OpenPricesService.searchStores(
      nom,
      city: _villeCtrl.text,
    );
    if (!mounted) return;
    setState(() { _stores = res; _searchingStores = false; });
  }

  Future<void> _envoyer() async {
    OpenPricesService.loadSession();
    if (!OpenPricesService.isLogged) {
      setState(() {
        _msg = 'Connectez-vous d’abord à votre compte Open Food Facts '
            '(gratuit) : fermez cette fenêtre, puis utilisez le formulaire '
            '« Contribuer aux vrais prix » plus bas dans l’onglet.';
        _ok = false;
      });
      return;
    }
    final photo = _photo;
    if (photo == null) {
      setState(() { _msg = 'Choisissez d’abord une photo.'; _ok = false; });
      return;
    }
    setState(() { _busy = true; _msg = 'Envoi en cours…'; _ok = false; });
    final proofId = await OpenPricesService.uploadProof(
      bytes: photo,
      filename: _photoName ?? 'photo.jpg',
      type: _type,
      locationOsmId: _store?.osmId.toString(),
      locationOsmType: _store?.osmType,
    );
    if (!mounted) return;
    if (proofId == null) {
      setState(() {
        _busy = false;
        _msg = 'Échec de l’envoi — vérifiez la connexion puis réessayez.';
      });
      return;
    }
    final p = widget.produit;
    final prixTxt = _prixCtrl.text.replaceAll(',', '.');
    final prix = double.tryParse(prixTxt);
    if (_type == 'PRICE_TAG' && p != null && prix != null && prix > 0) {
      final ok = await OpenPricesService.createPrice(
        proofId: proofId,
        productCode: p.code,
        price: prix,
        productName: p.name,
        locationOsmId: _store?.osmId.toString(),
        locationOsmType: _store?.osmType,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _ok = ok;
        _msg = ok
            ? 'Merci ! Photo + prix envoyés à Open Prices.'
            : 'Photo envoyée, mais le prix n’a pas pu être enregistré — ajoutez-le sur prices.openfoodfacts.org.';
      });
    } else {
      setState(() {
        _busy = false;
        _ok = true;
        _msg = 'Merci ! Votre photo a été envoyée à Open Prices.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.volunteer_activism, color: _c.cyan, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Contribuer à Open Prices',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: _c.encre)),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, size: 20, color: _c.gris),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Votre photo (et le prix) rejoignent la base ouverte utilisée par tout le monde. Les bénévoles vérifient les contributions.',
              style: const TextStyle(fontSize: 12, color: _c.gris, height: 1.35),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                      value: 'PRICE_TAG',
                      icon: Icon(Icons.sell_outlined, size: 16),
                      label: Text('Étiquette de prix')),
                  ButtonSegment(
                      value: 'RECEIPT',
                      icon: Icon(Icons.receipt_long, size: 16),
                      label: Text('Ticket de caisse')),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
                style: const ButtonStyle(
                  textStyle: WidgetStatePropertyAll(
                      TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (widget.produit != null) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B2A4A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _c.contour),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.inventory_2, size: 15, color: _c.cyan),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(widget.produit!.label,
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _c.encre)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _prixCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: _c.encre, fontSize: 14),
                decoration: _deco('Prix relevé en € (ex : 1,19)'),
              ),
              const SizedBox(height: 12),
            ],
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickPhoto,
              style: OutlinedButton.styleFrom(
                foregroundColor: _c.cyan,
                side: const BorderSide(color: _c.contour),
              ),
              icon: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: Text(_photoName == null
                  ? 'Choisir / prendre une photo'
                  : 'Photo choisie ✓'),
            ),
            if (_photo != null) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.memory(_photo!,
                    height: 130, width: double.infinity, fit: BoxFit.cover),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _magCtrl,
                    style: const TextStyle(color: _c.encre, fontSize: 14),
                    decoration: _deco('Magasin (ex : Carrefour)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _villeCtrl,
                    style: const TextStyle(color: _c.encre, fontSize: 14),
                    decoration: _deco('Ville (option)'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  onPressed:
                      _searchingStores ? null : _chercherMagasins,
                  style: IconButton.styleFrom(
                    backgroundColor: _c.bleu,
                    foregroundColor: Colors.white,
                  ),
                  icon: _searchingStores
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.store_mall_directory, size: 18),
                ),
              ],
            ),
            if (_store != null) ...[
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B2A4A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _c.vert),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle, size: 15, color: _c.vert),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('Magasin : ${_store!.label}',
                          style: const TextStyle(
                              fontSize: 12, color: _c.encre)),
                    ),
                    GestureDetector(
                      onTap: () => setState(() => _store = null),
                      child: const Icon(Icons.close,
                          size: 15, color: _c.gris),
                    ),
                  ],
                ),
              ),
            ] else if (_stores.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Touchez votre magasin :',
                  style: const TextStyle(fontSize: 11.5, color: _c.gris)),
              for (final s in _stores.take(5))
                InkWell(
                  onTap: () => setState(() { _store = s; _stores = []; }),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A1128),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _c.contour),
                    ),
                    child: Text(s.label,
                        style: const TextStyle(
                            fontSize: 12.5, color: _c.encre)),
                  ),
                ),
            ] else if (_searchingStores) ...[
              const SizedBox(height: 8),
              const Text('Recherche du magasin…',
                  style: TextStyle(fontSize: 11.5, color: _c.gris)),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _envoyer,
                icon: _busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.cloud_upload_outlined, size: 18),
                label: const Text('Envoyer à Open Prices'),
              ),
            ),
            if (_msg != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    if (_ok)
                      const Icon(Icons.check_circle,
                          size: 16, color: _c.vert)
                    else
                      const Icon(Icons.info_outline,
                          size: 16, color: _c.orange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_msg!,
                          style: TextStyle(
                              fontSize: 12.5,
                              color: _ok ? _c.vert : _c.orange,
                              height: 1.3)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
