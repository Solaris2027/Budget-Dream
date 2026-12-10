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
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'dart:html' as html;

import 'statement_parser.dart';

class StatementImportService {
  static const _storageKey = 'bd_imported_tx';
  static const _maxTxs = 500;
  static const _maxFileSize = 5 * 1024 * 1024; // 5 Mo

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

  /// Fusionne des opérations avec celles déjà stockées (doublons ignorés).
  /// Retourne le nombre d'opérations réellement ajoutées.
  static int merge(List<StatementTx> added) {
    final existing = loadTxs();
    final keys = existing.map((t) => t.key).toSet();
    final merged = List<StatementTx>.from(existing);
    var n = 0;
    for (final t in added) {
      if (keys.contains(t.key)) continue;
      keys.add(t.key);
      merged.add(t);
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
