/// Service d'import de relevés bancaires — Budget Dream.
///
/// Web uniquement (dart:html), même convention qu'open_prices_service.dart :
/// l'app est déployée sur GitHub Pages. Le fichier choisi par l'utilisateur
/// (CSV, OFX ou QIF exporté depuis sa banque en ligne) est lu et analysé
/// ENTIÈREMENT dans son navigateur : rien n'est envoyé sur un serveur,
/// aucune donnée ne quitte son appareil (RGPD, cf. page confidentialité).
///
/// Les opérations importées sont stockées dans le navigateur
/// (localStorage) et fusionnées avec détection des doublons.
///
/// V2 — plusieurs comptes :
///   - chaque import peut être rangé dans un compte (courant, joint,
///     livret A, PEL...) ; le nom est mémorisé par opération ;
///   - export d'un relevé CSV (tous comptes ou un seul) téléchargeable.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'dart:html' as html;

import 'statement_parser.dart';

class StatementImportService {
  static const _storageKey = 'bd_imported_tx';
  static const _comptesKey = 'bd_tx_comptes';
  static const _maxTxs = 500;
  static const _maxFileSize = 5 * 1024 * 1024; // 5 Mo

  /// Nom du compte par défaut (opérations importées sans précision).
  static const String compteDefaut = 'Compte courant';

  /// Valeur spéciale du filtre : « tous les comptes ».
  static const String tousLesComptes = '__tous__';

  /// Ouvre le sélecteur de fichiers, lit et analyse le relevé choisi.
  ///
  /// Retourne les opérations du fichier (pas encore fusionnées).
  /// Si l'utilisateur annule, retourne une liste vide.
  /// Lance une [FormatException] avec un message en français en cas de
  /// problème (fichier illisible, format inconnu, trop volumineux).
  static Future<List<StatementTx>> pickAndParse() async {
    final input = html.FileUploadInputElement()
      ..accept = '.csv,.ofx,.qif,.txt'
      ..multiple = false;

    final done = Completer<List<html.File>?>();
    input.onChange.listen((_) => done.complete(input.files));
    input.addEventListener('cancel', (_) => done.complete(null));
    input.click();
    final files = await done.future.timeout(
      const Duration(minutes: 10),
      onTimeout: () => null,
    );
    if (files == null || files.isEmpty) return []; // annulé par l'utilisateur

    final file = files.first;
    if (file.size > _maxFileSize) {
      throw const FormatException('Fichier trop volumineux (5 Mo maximum).');
    }

    // Lecture du fichier en binaire, puis décodage UTF-8 ou Latin-1.
    final reader = html.FileReader();
    reader.readAsArrayBuffer(file);
    await reader.onLoad.first;
    final buffer = reader.result;
    final List<int> bytes;
    if (buffer is ByteBuffer) {
      bytes = buffer.asUint8List();
    } else if (buffer is List<int>) {
      bytes = buffer;
    } else {
      throw const FormatException('Fichier illisible.');
    }
    if (bytes.isEmpty) {
      throw const FormatException('Fichier vide.');
    }

    final content = decodeStatementBytes(bytes);
    final parsed = parseStatement(content);
    if (parsed.transactions.isEmpty) {
      throw const FormatException(
        'Aucune opération reconnue dans ce fichier. Utilisez un export '
        'CSV ou OFX de votre banque en ligne (menu Téléchargement/Relevés).',
      );
    }
    return parsed.transactions;
  }

  /// Fusionne des opérations avec celles déjà stockées (doublons ignorés)
  /// et range les nouvelles dans [compte].
  /// Retourne le nombre d'opérations réellement ajoutées.
  static int merge(List<StatementTx> added, {String compte = compteDefaut}) {
    final existing = loadTxs();
    final keys = existing.map((t) => t.key).toSet();
    final merged = List<StatementTx>.from(existing);
    var n = 0;
    for (final t in added) {
      if (keys.contains(t.key)) continue;
      keys.add(t.key);
      merged.add(t);
      _setCompteInterne(t.key, compte);
      n++;
    }
    merged.sort((a, b) => b.date.compareTo(a.date));
    _save(merged);
    return n;
  }

  /// Opérations importées, triées du plus récent au plus ancien.
  static List<StatementTx> loadTxs() {
    final raw = html.window.localStorage[_storageKey];
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      final out = <StatementTx>[];
      for (final e in list) {
        if (e is Map<String, dynamic>) out.add(StatementTx.fromJson(e));
      }
      out.sort((a, b) => b.date.compareTo(a.date));
      return out;
    } catch (_) {
      return [];
    }
  }

  /// Efface toutes les opérations importées.
  static void clear() {
    html.window.localStorage.remove(_storageKey);
    html.window.localStorage.remove(_comptesKey);
  }

  // ---------------------------------------------------------------
  // Comptes (association clé d'opération -> nom de compte)
  // ---------------------------------------------------------------

  /// Liste des comptes présents dans les relevés importés
  /// (« Compte courant » en premier, puis par ordre alphabétique).
  static List<String> comptes() {
    final map = _lireComptes();
    final noms = map.values.toSet().toList()..sort();
    if (noms.isEmpty) return [compteDefaut];
    if (!noms.contains(compteDefaut)) noms.insert(0, compteDefaut);
    return noms;
  }

  /// Nom du compte associé à une opération importée.
  static String compteDe(String key) => _lireComptes()[key] ?? compteDefaut;

  /// Change le compte d'une opération déjà stockée.
  static void setCompte(String key, String compte) =>
      _setCompteInterne(key, compte.isEmpty ? compteDefaut : compte);

  static Map<String, String> _lireComptes() {
    final raw = html.window.localStorage[_comptesKey];
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw) as Map;
      return m.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return {};
    }
  }

  static void _setCompteInterne(String key, String compte) {
    final map = _lireComptes();
    map[key] = compte;
    html.window.localStorage[_comptesKey] = jsonEncode(map);
  }

  // ---------------------------------------------------------------
  // Export d'un relevé au format CSV (téléchargement navigateur)
  // ---------------------------------------------------------------

  /// Construit le CSV des opérations importées, éventuellement filtrées
  /// par compte. Colonnes : Date;Libellé;Montant;Catégorie;Compte.
  static String construireCsv({String? compte}) {
    final filtreActif = compte != null && compte != tousLesComptes;
    final sb = StringBuffer('Date;Libellé;Montant;Catégorie;Compte');
    for (final t in loadTxs()) {
      final c = compteDe(t.key);
      if (filtreActif && c != compte) continue;
      sb.writeln(_ligneCsv(t.date, t.label, t.amount, t.category, c));
    }
    return sb.toString();
  }

  static String _ligneCsv(String date, String label, double montant,
      String categorie, String compte) {
    String propre(String s) => s.replaceAll(';', ',').replaceAll('\n', ' ');
    final m = montant.toStringAsFixed(2).replaceAll('.', ',');
    return '$date;${propre(label)};$m;${propre(categorie)};${propre(compte)}';
  }

  /// Télécharge le relevé (tous comptes ou un seul) dans le navigateur.
  static void telechargerCsv({String? compte}) {
    final contenu = construireCsv(compte: compte);
    // BOM pour que Excel affiche correctement les accents.
    final bytes = utf8.encode('\uFEFF$contenu');
    final blob = html.Blob([bytes], 'text/csv;charset=utf-8');
    final url = html.Url.createObjectUrl(blob);
    html.AnchorElement(href: url)
      ..download =
          'releve-budget-dream-${DateTime.now().toIso8601String().substring(0, 10)}.csv'
      ..click();
    html.Url.revokeObjectUrl(url);
  }

  // ---------------------------------------------------------------
  // Interne
  // ---------------------------------------------------------------
  static void _save(List<StatementTx> txs) {
    final capped = txs.length > _maxTxs ? txs.sublist(0, _maxTxs) : txs;
    html.window.localStorage[_storageKey] = jsonEncode(
      capped.map((t) => t.toJson()).toList(),
    );
  }
}
