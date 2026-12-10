/// Service « Vrais prix » Budget Dream.
///
/// Sources de données :
///  - Open Prices (projet Open Food Facts) : https://prices.openfoodfacts.org
///    Base de prix collaborative tenue par des bénévoles du monde entier.
///    Lecture publique gratuite et légale (licence ouverte ODbL) :
///    l'app affiche la source dans l'onglet Panier (attribution requise).
///    Contribuer nécessite un compte Open Food Facts (gratuit).
///  - Open Food Facts : recherche de produits par nom → code-barres.
///
/// ⚠️ Honnêteté : la couverture est partielle — tous les produits n'ont pas
/// encore de prix relevés. L'app l'indique clairement quand il n'y a pas de
/// donnée, et garde les prix de démonstration bien séparés.
///
/// Web uniquement (dart:html) — l'app est déployée sur GitHub Pages.
import 'dart:convert';
import 'dart:html' as html;
import 'package:http/http.dart' as http;

/// Un produit trouvé (Open Prices ou Open Food Facts).
class OpProduct {
  final String code; // code-barres
  final String name;
  final String? brands;
  final String? quantity;

  /// true = produit trouvé via Open Prices (a déjà des prix relevés,
  /// fiche déjà propre → pas besoin d'appeler l'API produit d'OFF).
  final bool fromPrices;

  const OpProduct({
    required this.code,
    required this.name,
    this.brands,
    this.quantity,
    this.fromPrices = false,
  });

  factory OpProduct.fromJson(Map<String, dynamic> j) {
    String? s(Object? v) {
      final t = (v ?? '').toString().trim();
      return t.isEmpty ? null : t;
    }

    return OpProduct(
      code: (j['code'] ?? '').toString(),
      name: s(j['product_name']) ?? 'Produit sans nom',
      brands: s(j['brands']),
      quantity: s(j['quantity']),
    );
  }

  /// Nettoie les collages majuscule/minuscule des noms Open Prices
  /// (« ECREMEOrigine France » → « ECREME Origine France »).
  String get joliNom {
    var n = name.replaceAllMapped(
        RegExp('([a-zà-ÿ])([A-Z])'), (m) => '${m.group(1)} ${m.group(2)}');
    n = n.replaceAllMapped(
        RegExp('([A-ZÉÈÊÀÙÇ])([A-ZÉÈÊÀÙÇ][a-zà-ÿ])'),
        (m) => '${m.group(1)} ${m.group(2)}');
    return n;
  }

  /// « Lait UHT 1/2 écrémé · 1 L · Pâturages »
  String get label {
    final parts = <String>[joliNom];
    if (quantity != null) parts.add(quantity!);
    if (brands != null) parts.add(brands!);
    return parts.join(' · ');
  }
}

/// Un prix relevé par un bénévole (Open Prices).
class OpPrice {
  final double price;
  final String currency;
  final String date; // yyyy-MM-dd
  final String? store; // nom du magasin (données OpenStreetMap)
  final String? city;
  final String? country; // code pays (fr, de, …) — peut être absent

  const OpPrice({
    required this.price,
    required this.currency,
    required this.date,
    this.store,
    this.city,
    this.country,
  });

  factory OpPrice.fromJson(Map<String, dynamic> j) {
    final loc = (j['location'] is Map) ? j['location'] as Map : const {};
    String? s(Object? v) {
      final t = (v ?? '').toString().trim();
      return t.isEmpty ? null : t;
    }

    return OpPrice(
      price: (j['price'] as num?)?.toDouble() ?? 0,
      currency: s(j['currency']) ?? 'EUR',
      date: s(j['date']) ?? '',
      store: s(loc['osm_name']),
      city: s(loc['osm_address_city']),
      country: s(loc['osm_address_country_code']),
    );
  }

  /// Prix probablement relevé en France (ou pays non renseigné).
  bool get enFrance =>
      country == null || country!.toLowerCase() == 'fr' || country!.isEmpty;
}

/// Un magasin (lieu OpenStreetMap) pour rattacher une contribution.
class OpStore {
  final int osmId;
  final String osmType; // NODE / WAY / RELATION
  final String name;
  final String? city;

  const OpStore({
    required this.osmId,
    required this.osmType,
    required this.name,
    this.city,
  });

  String get label => city == null ? name : '$name — $city';
}

class OpenPricesService {
  static const _base = 'https://prices.openfoodfacts.org/api/v1';

  // ------------------------------------------------------------------
  // Session (compte Open Food Facts, requis uniquement pour contribuer)
  // ------------------------------------------------------------------
  static String? _token;
  static String? _username;
  static bool _sessionLoaded = false;

  static void loadSession() {
    if (_sessionLoaded) return;
    _sessionLoaded = true;
    try {
      _token = html.window.localStorage['bd_op_token'];
      _username = html.window.localStorage['bd_op_user'];
    } catch (_) {
      _token = null;
      _username = null;
    }
  }

  static bool get isLogged {
    loadSession();
    return _token != null && _token!.isNotEmpty;
  }

  static String? get username {
    loadSession();
    return _username;
  }

  static void logout() {
    _token = null;
    _username = null;
    try {
      html.window.localStorage.remove('bd_op_token');
      html.window.localStorage.remove('bd_op_user');
    } catch (_) {}
  }

  /// Connexion avec le pseudo + mot de passe Open Food Facts.
  /// Renvoie true si le token a été obtenu.
  static Future<bool> login(String username, String password) async {
    try {
      final res = await http.post(
        Uri.parse('$_base/auth'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {'username': username.trim(), 'password': password},
      );
      if (res.statusCode != 200) return false;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final t = (j['access_token'] ?? '').toString();
      if (t.isEmpty) return false;
      _token = t;
      _username = username.trim();
      _sessionLoaded = true;
      html.window.localStorage['bd_op_token'] = t;
      html.window.localStorage['bd_op_user'] = _username!;
      return true;
    } catch (_) {
      return false;
    }
  }

  // ------------------------------------------------------------------
  // Lecture publique (aucune authentification)
  // ------------------------------------------------------------------

  /// Nettoie les marques : peut être une chaîne ou une liste de tags
  /// (« xx:marque-repere » → « marque repere »).
  static String? _cleanBrands(Object? v) {
    if (v is List) {
      final s = v
          .map((e) => e
              .toString()
              .replaceFirst(RegExp('^xx:'), '')
              .replaceAll('-', ' '))
          .take(2)
          .join(', ')
          .trim();
      return s.isEmpty ? null : s;
    }
    final t = (v ?? '').toString().trim();
    return t.isEmpty ? null : t;
  }

  /// Met la requête en minuscules sans accents ni ponctuation
  /// (« Lait demi-écrémé 1L » → « lait demi ecreme 1l »).
  static String _normalizeQuery(String s) {
    var t = s.toLowerCase();
    const from = 'àâäéèêëîïôöûùüçœ';
    const to = 'aaaeeeeiiooouuucoe';
    for (var i = 0; i < from.length; i++) {
      t = t.replaceAll(from[i], to[i]);
    }
    return t.replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();
  }

  /// Recherche de produits par nom (« lait demi-écrémé 1L »).
  ///
  /// Stratégie :
  ///  1. produits Open Prices qui ONT déjà des prix (product_name__like +
  ///     price_count__gte, classés par nombre de prix) → meilleur taux de
  ///     réussite, fiche déjà propre ;
  ///  2. sinon service de recherche Open Food Facts (hits) ;
  ///  3. sinon api/v2/search du site principal.
  static Future<List<OpProduct>> searchProducts(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];

    // 1) Produits Open Prices avec prix réels.
    try {
      final nq = _normalizeQuery(q);
      if (nq.isNotEmpty) {
        final variants = <String>[nq];
        final words = nq.split(' ');
        if (words.length > 3) variants.add(words.take(3).join(' '));
        for (final v in variants) {
          final u = Uri.parse('$_base/products').replace(queryParameters: {
            'product_name__like': v,
            'price_count__gte': '1',
            'order_by': '-price_count',
            'size': '6',
          });
          final res = await http.get(u).timeout(const Duration(seconds: 15));
          if (res.statusCode == 200) {
            final j = jsonDecode(res.body) as Map<String, dynamic>;
            final list = (j['items'] as List? ?? const []);
            final out = <OpProduct>[];
            for (final p in list) {
              if (p is Map<String, dynamic>) {
                String? s(Object? x) {
                  final t = (x ?? '').toString().trim();
                  return t.isEmpty ? null : t;
                }

                final prod = OpProduct(
                  code: (p['code'] ?? '').toString(),
                  name: s(p['product_name']) ?? 'Produit sans nom',
                  brands: _cleanBrands(p['brands']),
                  quantity: s(p['quantity']),
                  fromPrices: true,
                );
                if (prod.code.length >= 8) out.add(prod);
              }
            }
            if (out.isNotEmpty) return out;
          }
        }
      }
    } catch (_) {
      // on tente les recherches OFF ci-dessous
    }

    // 2) Service de recherche dédié d'Open Food Facts.
    try {
      final u = Uri.parse('https://search.openfoodfacts.org/search')
          .replace(queryParameters: {'q': q, 'page_size': '6'});
      final res = await http.get(u).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        final list = (j['hits'] as List? ?? const []);
        final out = <OpProduct>[];
        for (final h in list) {
          if (h is Map<String, dynamic>) {
            final prod = OpProduct(
              code: (h['code'] ?? '').toString(),
              name: ((h['product_name'] ?? '')).toString().trim().isEmpty
                  ? 'Produit sans nom'
                  : h['product_name'].toString(),
              brands: _cleanBrands(h['brands']),
              quantity:
                  ((h['quantity'] ?? h['product_quantity'] ?? ''))
                          .toString()
                          .trim()
                          .isEmpty
                      ? null
                      : (h['quantity'] ?? h['product_quantity']).toString(),
            );
            if (prod.code.length >= 8) out.add(prod);
          }
        }
        if (out.isNotEmpty) return out;
      }
    } catch (_) {
      // on tente le fallback ci-dessous
    }

    // 3) Fallback : api/v2/search.
    try {
      final u = Uri.parse('https://world.openfoodfacts.org/api/v2/search')
          .replace(queryParameters: {
        'q': q,
        'page_size': '6',
        'fields': 'code,product_name,brands,quantity',
      });
      final res = await http.get(u).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return [];
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final list = (j['products'] as List? ?? const []);
      final out = <OpProduct>[];
      for (final p in list) {
        if (p is Map<String, dynamic>) {
          final prod = OpProduct(
            code: (p['code'] ?? '').toString(),
            name: ((p['product_name'] ?? '')).toString().trim().isEmpty
                ? 'Produit sans nom'
                : p['product_name'].toString(),
            brands: _cleanBrands(p['brands']),
            quantity: ((p['quantity'] ?? '')).toString().trim().isEmpty
                ? null
                : p['quantity'].toString(),
          );
          if (prod.code.length >= 8) out.add(prod);
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  /// Fiche produit propre (nom, marque, quantité) via l'API produit v2.
  /// Renvoie null si le produit n'existe pas ou en cas d'échec réseau.
  static Future<OpProduct?> productDetails(String code) async {
    if (code.isEmpty) return null;
    try {
      final u = Uri.parse(
              'https://world.openfoodfacts.org/api/v2/product/$code.json')
          .replace(queryParameters: {
        'fields': 'code,product_name,brands,quantity',
      });
      final res = await http.get(u).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      if ((j['status'] ?? 0) != 1) return null;
      final p = j['product'];
      if (p is! Map<String, dynamic>) return null;
      return OpProduct(
        code: (p['code'] ?? code).toString(),
        name: ((p['product_name'] ?? '')).toString().trim().isEmpty
            ? 'Produit sans nom'
            : p['product_name'].toString(),
        brands: _cleanBrands(p['brands']),
        quantity: ((p['quantity'] ?? '')).toString().trim().isEmpty
            ? null
            : p['quantity'].toString(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Prix réels relevés pour un code-barres, du plus récent au plus ancien.
  static Future<List<OpPrice>> pricesFor(String code) async {
    if (code.isEmpty) return [];
    try {
      final u = Uri.parse('$_base/prices').replace(queryParameters: {
        'product_code': code,
        'ordering': '-date',
        'page': '1',
        'page_size': '40',
      });
      final res = await http.get(u).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return [];
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final list = (j['items'] as List? ?? const []);
      final out = <OpPrice>[];
      for (final it in list) {
        if (it is Map<String, dynamic>) {
          final p = OpPrice.fromJson(it);
          if (p.enFrance) out.add(p); // l'app cible la France
        }
      }
      // L'API ignore le paramètre ordering → tri local du plus récent
      // au plus ancien (dates yyyy-MM-dd : le tri alphabétique suffit).
      out.sort((a, b) => b.date.compareTo(a.date));
      return out;
    } catch (_) {
      return [];
    }
  }

  /// Recherche d'un magasin pour la contribution (nom + ville).
  static Future<List<OpStore>> searchStores(String name, {String? city}) async {
    final n = name.trim();
    if (n.isEmpty) return [];
    final q = <String, String>{'osm_name__like': n, 'size': '10'};
    final c = (city ?? '').trim();
    if (c.isNotEmpty) q['osm_address_city__like'] = c;
    try {
      final u = Uri.parse('$_base/locations').replace(queryParameters: q);
      final res = await http.get(u).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return [];
      final j = jsonDecode(res.body) as Map<String, dynamic>;
      final list = (j['items'] as List? ?? const []);
      final out = <OpStore>[];
      for (final it in list) {
        if (it is! Map<String, dynamic>) continue;
        final id = (it['osm_id'] as num?)?.toInt();
        final type = (it['osm_type'] ?? '').toString();
        final nm = (it['osm_name'] ?? '').toString();
        if (id == null || type.isEmpty || nm.isEmpty) continue;
        out.add(OpStore(
          osmId: id,
          osmType: type,
          name: nm,
          city: (it['osm_address_city'] ?? '').toString().trim().isEmpty
              ? null
              : it['osm_address_city'].toString(),
        ));
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  // ------------------------------------------------------------------
  // Contribution (token requis)
  // ------------------------------------------------------------------

  /// Envoie une photo (ticket de caisse ou étiquette de prix) à Open Prices.
  /// Renvoie l'identifiant de la preuve, ou null en cas d'échec.
  static Future<int?> uploadProof({
    required List<int> bytes,
    required String filename,
    required String type, // PRICE_TAG ou RECEIPT
    String? locationOsmId,
    String? locationOsmType,
  }) async {
    loadSession();
    final t = _token;
    if (t == null || t.isEmpty) return null;
    try {
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('$_base/proofs/upload'),
      )
        ..headers['Authorization'] = 'Bearer $t'
        ..files.add(http.MultipartFile.fromBytes('file', bytes,
            filename: filename))
        ..fields['type'] = type
        ..fields['currency'] = 'EUR'
        ..fields['date'] = todayIso()
        ..fields['ready_for_llm_processing'] = 'true';
      if (locationOsmId != null && locationOsmType != null) {
        req.fields['location_osm_id'] = locationOsmId;
        req.fields['location_osm_type'] = locationOsmType;
      }
      final res = await req.send().timeout(const Duration(seconds: 60));
      final body = await res.stream.bytesToString();
      if (res.statusCode != 200 && res.statusCode != 201) return null;
      final j = jsonDecode(body);
      if (j is Map<String, dynamic>) {
        return (j['id'] as num?)?.toInt();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Crée un prix produit rattaché à une preuve envoyée juste avant.
  static Future<bool> createPrice({
    required int proofId,
    required String productCode,
    required double price,
    String? productName,
    String? locationOsmId,
    String? locationOsmType,
  }) async {
    loadSession();
    final t = _token;
    if (t == null || t.isEmpty) return false;
    try {
      final map = <String, dynamic>{
        'proof_id': proofId,
        'product_code': productCode,
        'price': price,
        'currency': 'EUR',
        'date': todayIso(),
        'type': 'PRODUCT',
      };
      if (productName != null && productName.isNotEmpty) {
        map['product_name'] = productName;
      }
      if (locationOsmId != null && locationOsmType != null) {
        map['location_osm_id'] = int.tryParse(locationOsmId);
        map['location_osm_type'] = locationOsmType;
      }
      final res = await http
          .post(
            Uri.parse('$_base/prices'),
            headers: {
              'Authorization': 'Bearer $t',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(map),
          )
          .timeout(const Duration(seconds: 30));
      return res.statusCode == 200 || res.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  /// Date du jour au format yyyy-MM-dd (fuseau local).
  static String todayIso() {
    final d = DateTime.now();
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }
}
