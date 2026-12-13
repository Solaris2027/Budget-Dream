/// Moteur de charges récurrentes — Budget Dream.
///
/// Détecte automatiquement, dans les opérations importées (relevés
/// CSV/OFX/QIF analysés par statement_parser.dart), les mouvements qui
/// se répètent : prélèvements SEPA et abonnements (eau, électricité,
/// internet, assurance...), salaires et prestations, virements d'épargne.
///
/// Règle de détection (simple et explicable) :
///   - même libellé normalisé, 3 fois ou plus ;
///   - intervalle régulier entre les dates (mensuel, trimestriel...) ;
///   - montants proches les uns des autres (tolérance 15 %).
///
/// L'utilisateur peut ensuite corriger librement : modifier un montant,
/// désactiver un élément, ajouter ses propres lignes (scénarios). Ces
/// corrections sont stockées dans le navigateur (localStorage).
///
/// 100 % local : rien n'est envoyé sur un serveur, cf. confidentialité.
library;

import 'dart:convert';
import 'dart:html' as html;

import 'statement_import_service.dart';
import 'statement_parser.dart';

/// Un mouvement récurrent : charge, revenu ou épargne.
class RecurringItem {
  final String id;
  final String label;
  final double monthlyAmount; // convention app : négatif = sort d'argent
  final String kind; // 'charge' | 'revenu' | 'epargne'
  final String category;
  final int occurrences;
  final int everyMonths; // 1 = mensuel, 3 = trimestriel, 12 = annuel...
  final bool fromImport; // true = détecté automatiquement
  bool active;

  RecurringItem({
    required this.id,
    required this.label,
    required this.monthlyAmount,
    required this.kind,
    required this.category,
    required this.occurrences,
    required this.everyMonths,
    required this.fromImport,
    required this.active,
  });

  double get montantMensuel => monthlyAmount.abs();

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'amount': monthlyAmount,
        'kind': kind,
        'category': category,
        'occ': occurrences,
        'freq': everyMonths,
        'import': fromImport,
        'active': active,
      };

  factory RecurringItem.fromJson(Map<String, dynamic> j) => RecurringItem(
        id: (j['id'] ?? '') as String,
        label: (j['label'] ?? '') as String,
        monthlyAmount: (j['amount'] as num?)?.toDouble() ?? 0.0,
        kind: (j['kind'] ?? 'charge') as String,
        category: (j['category'] ?? 'Autre') as String,
        occurrences: (j['occ'] as num?)?.toInt() ?? 0,
        everyMonths: (j['freq'] as num?)?.toInt() ?? 1,
        fromImport: (j['import'] as bool?) ?? false,
        active: (j['active'] as bool?) ?? true,
      );
}

class RecurringService {
  static const _storageKey = 'bd_recurring_v1';

  /// Intervalles acceptés (en jours, entre la 1re et la 2e moitié des
  /// occurrences) et leur fréquence mensuelle correspondante.
  static const List<List<int>> _frequences = [
    [25, 35, 1], // mensuel
    [55, 65, 2], // bimestriel
    [85, 95, 3], // trimestriel
    [170, 190, 6], // semestriel
    [355, 375, 12], // annuel
  ];

  /// Mots supprimés du libellé avant comparaison (bruit bancaire).
  static const List<String> _bruits = [
    'SEPA', 'PRLV', 'PRELEVEMENT', 'PRELEV', 'VIREMENT', 'VIR', 'CB',
    'EURO', 'EUR', 'PERIODIQUE', 'MENSUEL',
  ];

  /// Règles de catégorie : mot-clé -> libellé affiché.
  static const Map<String, String> _reglesCategorie = {
    'SALAIRE': 'Salaire',
    'PAIE': 'Salaire',
    'REMUNERATION': 'Salaire',
    'CPAM': 'Prestations',
    'CAF': 'Prestations',
    'ALLOC': 'Prestations',
    'RETRAITE': 'Prestations',
    'PENSION': 'Prestations',
    'CHOMAGE': 'Prestations',
    'LIVRET': 'Épargne',
    'PEL': 'Épargne',
    'CEL': 'Épargne',
    'LDDS': 'Épargne',
    'LEP': 'Épargne',
    'EPARGNE': 'Épargne',
    'AVIE': 'Épargne',
    'CEE': 'Épargne',
    'LOYER': 'Loyer',
    'EDF': 'Énergie',
    'GAZ': 'Énergie',
    'ENERGIE': 'Énergie',
    'ELECTRIC': 'Énergie',
    'ENGIE': 'Énergie',
    'TOTALENERGIES': 'Énergie',
    'ANTARGAZ': 'Énergie',
    'EAU': 'Eau',
    'SUEZ': 'Eau',
    'VEOLIA': 'Eau',
    'ORANGE': 'Télécom',
    'SFR': 'Télécom',
    'FREE': 'Télécom',
    'BOUYGUES': 'Télécom',
    'INTERNET': 'Télécom',
    'FIBRE': 'Télécom',
    'FORFAIT': 'Télécom',
    'NETFLIX': 'Abonnement',
    'SPOTIFY': 'Abonnement',
    'DEEZER': 'Abonnement',
    'DISNEY': 'Abonnement',
    'CANAL': 'Abonnement',
    'ABONNEMENT': 'Abonnement',
    'YOUTUBE': 'Abonnement',
    'ASSURANCE': 'Assurance',
    'AXA': 'Assurance',
    'MACIF': 'Assurance',
    'MAIF': 'Assurance',
    'GMF': 'Assurance',
    'MATMUT': 'Assurance',
    'ALLIANZ': 'Assurance',
    'MUTUELLE': 'Mutuelle',
    'MGEN': 'Mutuelle',
    'HARMONIE': 'Mutuelle',
    'CREDIT': 'Crédit',
    'PRET': 'Crédit',
    'ECHEANCE': 'Crédit',
    'SNCF': 'Transport',
    'NAVIGO': 'Transport',
  };

  static const Map<String, String> _accents = {
    'À': 'A', 'Á': 'A', 'Â': 'A', 'Ä': 'A', 'Ã': 'A',
    'É': 'E', 'È': 'E', 'Ê': 'E', 'Ë': 'E',
    'Î': 'I', 'Ï': 'I', 'Í': 'I', 'Ì': 'I',
    'Ô': 'O', 'Ö': 'O', 'Ò': 'O', 'Ó': 'O', 'Õ': 'O',
    'Û': 'U', 'Ü': 'U', 'Ù': 'U', 'Ú': 'U',
    'Ç': 'C', 'Ñ': 'N', 'Œ': 'OE',
  };

  /// ---------------------------------------------------------------
  /// API utilisée par l'écran Simulation annuelle
  /// ---------------------------------------------------------------

  /// Y a-t-il des opérations importées à analyser ?
  static bool aDesDonnees() => StatementImportService.loadTxs().isNotEmpty;

  /// Liste finale = détection automatique + corrections enregistrées
  /// (montants modifiés, éléments désactivés, lignes ajoutées à la main).
  static List<RecurringItem> buildItems() {
    final etat = _lireEtat();
    final edits = (etat['edits'] as Map).cast<String, dynamic>();
    final out = <RecurringItem>[];

    for (final it in detecter(StatementImportService.loadTxs())) {
      final e = edits[it.id];
      if (e is Map<String, dynamic>) {
        out.add(RecurringItem(
          id: it.id,
          label: (e['label'] as String?) ?? it.label,
          monthlyAmount: (e['amount'] as num?)?.toDouble() ?? it.monthlyAmount,
          kind: it.kind,
          category: it.category,
          occurrences: it.occurrences,
          everyMonths: it.everyMonths,
          fromImport: true,
          active: (e['active'] as bool?) ?? true,
        ));
      } else {
        out.add(it);
      }
    }

    for (final m in (etat['manual'] as List).cast<dynamic>()) {
      if (m is Map<String, dynamic>) out.add(RecurringItem.fromJson(m));
    }

    out.sort((a, b) => b.montantMensuel.compareTo(a.montantMensuel));
    return out;
  }

  static void setActive(String id, bool active) =>
      _majEdit(id, (e) => e['active'] = active);

  static void setAmount(String id, double amount) =>
      _majEdit(id, (e) => e['amount'] = amount);

  static void renameItem(String id, String label) =>
      _majEdit(id, (e) => e['label'] = label);

  /// Ajoute une ligne entièrement manuelle (simulation libre).
  /// [amount] suit la convention app : négatif pour une charge/épargne.
  static void addManual(String label, double amount, String kind) {
    final etat = _lireEtat();
    final manual = (etat['manual'] as List).cast<dynamic>().toList();
    manual.add(RecurringItem(
      id: 'manual|${DateTime.now().microsecondsSinceEpoch}',
      label: label.trim().isEmpty ? 'Ligne manuelle' : label.trim(),
      monthlyAmount: kind == 'revenu' ? amount.abs() : -amount.abs(),
      kind: kind,
      category: 'Autre',
      occurrences: 0,
      everyMonths: 1,
      fromImport: false,
      active: true,
    ).toJson());
    etat['manual'] = manual;
    _ecrireEtat(etat);
  }

  static void removeManual(String id) {
    final etat = _lireEtat();
    final manual = (etat['manual'] as List)
        .cast<dynamic>()
        .where((m) => !(m is Map<String, dynamic> && m['id'] == id))
        .toList();
    etat['manual'] = manual;
    _ecrireEtat(etat);
  }

  /// Efface toutes les corrections (remet la détection à zéro).
  static void reinitialiser() {
    html.window.localStorage.remove(_storageKey);
  }

  /// ---------------------------------------------------------------
  /// Détection automatique
  /// ---------------------------------------------------------------

  static List<RecurringItem> detecter(List<StatementTx> txs) {
    final groupes = <String, List<StatementTx>>{};
    for (final t in txs) {
      if (t.amount == 0) continue;
      final k = _norm(t.label);
      if (k.length < 3) continue;
      (groupes[k] ??= []).add(t);
    }

    final out = <RecurringItem>[];
    for (final entry in groupes.entries) {
      final g = entry.value;
      if (g.length < 3) continue;

      final dates = g
          .map((t) => DateTime.tryParse(t.date))
          .whereType<DateTime>()
          .toList()
        ..sort();
      if (dates.length < 3) continue;

      final gaps = <int>[];
      for (var i = 1; i < dates.length; i++) {
        gaps.add(dates[i].difference(dates[i - 1]).inDays);
      }
      gaps.sort();
      final medianGap = gaps[gaps.length ~/ 2];

      var every = 0;
      for (final f in _frequences) {
        if (medianGap >= f[0] && medianGap <= f[1]) every = f[2];
      }
      if (every == 0) continue;

      final montants = g.map((t) => t.amount).toList()..sort();
      final median = montants[montants.length ~/ 2];
      if (median == 0) continue;
      final ecart = (montants.last - montants.first).abs();
      final tolerance =
          median.abs() * 0.15 < 2.0 ? 2.0 : median.abs() * 0.15;
      if (ecart > tolerance) continue;

      final norm = entry.key;
      final kind = _kind(norm, median);
      out.add(RecurringItem(
        id: '$kind|$norm',
        label: _titrePropre(g.first.label),
        monthlyAmount: median / every,
        kind: kind,
        category: _categorie(norm),
        occurrences: g.length,
        everyMonths: every,
        fromImport: true,
        active: true,
      ));
    }
    return out;
  }

  /// ---------------------------------------------------------------
  /// Internes
  /// ---------------------------------------------------------------

  static String _norm(String s) {
    var t = s.toUpperCase();
    final buf = StringBuffer();
    for (final ch in t.split('')) {
      buf.write(_accents[ch] ?? ch);
    }
    t = buf.toString();
    t = t.replaceAll(RegExp(r'[0-9]+'), ' ');
    for (final b in _bruits) {
      // Suppression avec frontières de mots, deux passes (recouvrements).
      final re = RegExp('(^|[^A-Z])' + b + '([^A-Z]|\$)');
      t = t.replaceAll(re, ' ');
      t = t.replaceAll(re, ' ');
    }
    t = t.replaceAll(RegExp(r'[^A-Z ]'), ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t;
  }

  static bool _aMot(String norm, List<String> mots) {
    for (final m in mots) {
      if (m.contains(' ')) {
        if (norm.contains(m)) return true;
      } else if (RegExp('(^| )' + m + '( |\$)').hasMatch(norm)) {
        return true;
      }
    }
    return false;
  }

  static String _kind(String norm, double montant) {
    if (montant > 0) return 'revenu';
    if (_aMot(norm, [
      'LIVRET', 'PEL', 'CEL', 'LDDS', 'LEP', 'EPARGNE', 'AVIE', 'CEE',
    ])) {
      return 'epargne';
    }
    return 'charge';
  }

  static String _categorie(String norm) {
    for (final entry in _reglesCategorie.entries) {
      final mot = entry.key;
      if (mot.contains(' ')) {
        if (norm.contains(mot)) return entry.value;
      } else if (RegExp('(^| )' + mot + '( |\$)').hasMatch(norm)) {
        return entry.value;
      }
    }
    return 'Autre';
  }

  /// « PRLV SEPA EDF ELECTRICITE 123 » -> « Edf Electricite 123 »
  static String _titrePropre(String brut) {
    var t = brut
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (t.length > 40) t = t.substring(0, 40).trim();
    return t;
  }

  static void _majEdit(String id, void Function(Map<String, dynamic>) f) {
    final etat = _lireEtat();
    final edits = (etat['edits'] as Map).cast<String, dynamic>();
    final e = (edits[id] is Map<String, dynamic>)
        ? Map<String, dynamic>.from(edits[id] as Map<String, dynamic>)
        : <String, dynamic>{};
    f(e);
    edits[id] = e;
    etat['edits'] = edits;
    _ecrireEtat(etat);
  }

  static Map<String, dynamic> _lireEtat() {
    final raw = html.window.localStorage[_storageKey];
    if (raw == null || raw.isEmpty) return {'manual': [], 'edits': {}};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      m['manual'] ??= [];
      m['edits'] ??= {};
      return m;
    } catch (_) {
      return {'manual': [], 'edits': {}};
    }
  }

  static void _ecrireEtat(Map<String, dynamic> etat) {
    html.window.localStorage[_storageKey] = jsonEncode(etat);
  }
}
