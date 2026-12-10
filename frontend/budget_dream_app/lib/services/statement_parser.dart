/// Parseur de relevés bancaires — Budget Dream.
///
/// 100 % hors ligne : analyse les fichiers exportés par les banques
/// françaises (CSV, OFX, QIF) directement dans le navigateur, sans serveur.
///
/// Formats gérés :
///   - CSV  : séparateur ; ou , ou tabulation, dates FR (jj/mm/aaaa) ou ISO,
///            colonnes montant unique signée OU colonnes débit/crédit,
///            montants français (« 1 234,56 € »), encodage UTF-8 ou Latin-1.
///   - OFX  : version SGML (<STMTTRN>), format standard des banques FR.
///   - QIF  : Quicken (D/T/P/^), best effort.
///
/// Convention montant : positif = entrée d'argent, négatif = dépense.
library;

import 'dart:convert';

/// Une opération lue dans un relevé importé.
class StatementTx {
  final String date; // ISO yyyy-MM-dd
  final String label;
  final double amount; // négatif = dépense
  final String category;

  StatementTx({
    required this.date,
    required this.label,
    required this.amount,
    required this.category,
  });

  Map<String, dynamic> toJson() => {
    'd': date,
    'l': label,
    'a': amount,
    'c': category,
  };

  factory StatementTx.fromJson(Map<String, dynamic> j) => StatementTx(
    date: (j['d'] ?? '') as String,
    label: (j['l'] ?? '') as String,
    amount: (j['a'] as num?)?.toDouble() ?? 0.0,
    category: (j['c'] ?? 'Autres') as String,
  );

  String get key => '$date|$amount|$label';
}

/// Résultat du parsing d'un fichier relevé.
class ParsedStatement {
  final List<StatementTx> transactions;
  final String format; // CSV | OFX | QIF
  final List<String> warnings; // lignes ignorées, etc.

  ParsedStatement({
    required this.transactions,
    required this.format,
    required this.warnings,
  });
}

/// Décodage du fichier : essai UTF-8 strict, sinon Latin-1 (banques FR).
String decodeStatementBytes(List<int> bytes) {
  if (bytes.isEmpty) return '';
  try {
    var s = utf8.decode(bytes); // lève une exception si non UTF-8
    if (s.isNotEmpty && s.codeUnitAt(0) == 0xFEFF) s = s.substring(1);
    return s;
  } catch (_) {
    final s = latin1.decode(bytes, allowInvalid: true);
    return s.replaceAll('\uFEFF', '');
  }
}

/// Point d'entrée : analyse le contenu texte d'un relevé.
ParsedStatement parseStatement(String content) {
  final c = content.trim();
  final up = c.toUpperCase();
  if (up.contains('<OFX') || up.contains('<STMTTRN>')) {
    return parseOfx(c);
  }
  if (up.contains('!TYPE:') || up.contains('!TYPE :')) {
    return parseQif(c);
  }
  return parseCsv(c);
}

// ---------------------------------------------------------------------------
// OFX
// ---------------------------------------------------------------------------
ParsedStatement parseOfx(String content) {
  final warnings = <String>[];
  final blockRe = RegExp(r'<STMTTRN>(.*?)</STMTTRN>', dotAll: true);
  final fieldRe = RegExp(r'<([A-Z0-9]+)>\s*([^<\r\n]+)', multiLine: true);
  final out = <StatementTx>[];
  for (final m in blockRe.allMatches(content)) {
    final block = m.group(1) ?? '';
    final fields = <String, String>{};
    for (final f in fieldRe.allMatches(block)) {
      final name = (f.group(1) ?? '').toUpperCase();
      final value = (f.group(2) ?? '').trim();
      if (!fields.containsKey(name)) fields[name] = value;
    }
    final date = parseDate(fields['DTPOSTED'] ?? '');
    final amount = parseMontant(fields['TRNAMT'] ?? '');
    if (date == null || amount == null) {
      warnings.add('Operation OFX ignoree (date ou montant illisible)');
      continue;
    }
    var label = (fields['NAME'] ?? '').trim();
    if (label.isEmpty) label = (fields['PAYEE'] ?? '').trim();
    if (label.isEmpty) label = (fields['MEMO'] ?? '').trim();
    if (label.isEmpty) label = 'Operation banque';
    out.add(
      StatementTx(
        date: date,
        label: cleanLabel(label),
        amount: amount,
        category: categorize(label),
      ),
    );
  }
  return ParsedStatement(
    transactions: dedupe(out),
    format: 'OFX',
    warnings: warnings,
  );
}

// ---------------------------------------------------------------------------
// QIF
// ---------------------------------------------------------------------------
ParsedStatement parseQif(String content) {
  final warnings = <String>[];
  String? date;
  double? amount;
  String label = '';
  final out = <StatementTx>[];

  void close() {
    if (date != null && amount != null) {
      final l = label.isEmpty ? 'Operation banque' : label;
      out.add(
        StatementTx(
          date: date!,
          label: cleanLabel(l),
          amount: amount!,
          category: categorize(l),
        ),
      );
    } else {
      warnings.add('Operation QIF ignoree (incomplete)');
    }
    date = null;
    amount = null;
    label = '';
  }

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('!')) continue; // !Type:Bank etc.
    if (line.startsWith('^')) {
      close();
      continue;
    }
    final c = line.length > 1 ? line.substring(1).trim() : '';
    switch (line[0]) {
      case 'D':
      case 'd':
        date = parseDate(c) ?? date;
        break;
      case 'T':
      case 't':
        amount = parseMontant(c) ?? amount;
        break;
      case 'P':
      case 'p':
        if (label.isEmpty) label = c;
        break;
      case 'M':
      case 'm':
        if (label.isEmpty) label = c;
        break;
    }
  }
  close(); // dernière opération si le fichier ne finit pas par ^
  return ParsedStatement(
    transactions: dedupe(out),
    format: 'QIF',
    warnings: warnings,
  );
}

// ---------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------
ParsedStatement parseCsv(String content) {
  final warnings = <String>[];
  final lines = content
      .split('\n')
      .map((l) => l.trimRight())
      .where((l) => l.trim().isNotEmpty)
      .toList();
  if (lines.isEmpty) {
    return ParsedStatement(
      transactions: const [],
      format: 'CSV',
      warnings: ['Fichier vide'],
    );
  }

  // 1) Séparateur : celui le plus fréquent dans les 10 premières lignes.
  final sep = detectSeparator(lines.take(10).join('\n'));

  // 2) Ligne d'en-tête ?
  final header = findHeader(lines, sep);
  List<StatementTx> out;

  if (header != null) {
    out = parseCsvWithHeader(lines, sep, header, warnings);
  } else {
    out = parseCsvWithoutHeader(lines, sep, warnings);
  }
  out.sort((a, b) => b.date.compareTo(a.date));
  return ParsedStatement(
    transactions: dedupe(out),
    format: 'CSV',
    warnings: warnings,
  );
}

/// Détecte le séparateur (; , tabulation |).
String detectSeparator(String sample) {
  const seps = [';', '\t', ','];
  String best = ';';
  var bestCount = 0;
  for (final s in seps) {
    final n = s.allMatches(sample).length;
    if (n > bestCount) {
      best = s;
      bestCount = n;
    }
  }
  return best;
}

/// Découpe une ligne CSV en respectant les guillemets.
List<String> splitCsvLine(String line, String sep) {
  final cells = <String>[];
  final buf = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == '"') {
      // "" -> guillemet littéral
      if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
        buf.write('"');
        i++;
      } else {
        inQuotes = !inQuotes;
      }
    } else if (ch == sep && !inQuotes) {
      cells.add(buf.toString().trim());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  cells.add(buf.toString().trim());
  return cells;
}

class CsvHeader {
  final int dateCol;
  final int labelCol;
  final int amountCol; // montant unique signé (-1 si absent)
  final int debitCol; // -1 si absent
  final int creditCol; // -1 si absent
  final int rowIndex;
  CsvHeader({
    required this.dateCol,
    required this.labelCol,
    required this.amountCol,
    required this.debitCol,
    required this.creditCol,
    required this.rowIndex,
  });
}

/// Cherche une ligne d'en-tête dans les 15 premières lignes.
CsvHeader? findHeader(List<String> lines, String sep) {
  for (var i = 0; i < lines.length && i < 15; i++) {
    final cells = splitCsvLine(lines[i], sep);
    if (cells.length < 3) continue;
    final norm = cells.map(normalizeHeader).toList();
    var hasDate = false;
    var isHeader = true;
    for (var j = 0; j < norm.length; j++) {
      final c = norm[j];
      if (c.contains('date')) hasDate = true;
      if (parseDate(cells[j]) != null) isHeader = false;
    }
    if (!hasDate || !isHeader) continue;

    // Colonnes
    var dateCol = -1;
    var labelCol = -1;
    var amountCol = -1;
    var debitCol = -1;
    var creditCol = -1;
    for (var j = 0; j < norm.length; j++) {
      final c = norm[j];
      if (c == 'date' || c.startsWith('date ')) {
        if (dateCol == -1) dateCol = j;
      } else if (c.contains('valeur') && dateCol == -1) {
        dateCol = j;
      }
      if (c.contains('montant')) amountCol = j;
      if (c.contains('debit')) debitCol = j;
      if (c.contains('credit')) creditCol = j;
      if (labelCol == -1 &&
          (c.contains('libel') ||
              c.contains('operation') ||
              c.contains('nature') ||
              c.contains('descri') ||
              c.contains('designation') ||
              c.contains('label'))) {
        labelCol = j;
      }
    }
    if (dateCol == -1) continue;
    if (amountCol == -1 && debitCol == -1 && creditCol == -1) continue;
    return CsvHeader(
      dateCol: dateCol,
      labelCol: labelCol,
      amountCol: amountCol,
      debitCol: debitCol,
      creditCol: creditCol,
      rowIndex: i,
    );
  }
  return null;
}

List<StatementTx> parseCsvWithHeader(
  List<String> lines,
  String sep,
  CsvHeader h,
  List<String> warnings,
) {
  final out = <StatementTx>[];
  for (var i = h.rowIndex + 1; i < lines.length; i++) {
    final cells = splitCsvLine(lines[i], sep);
    if (cells.length <= h.dateCol) continue;
    final date = parseDate(cells[h.dateCol]);
    if (date == null) {
      // ligne de résumé / solde / séparateur -> ignorée silencieusement
      continue;
    }
    double? amount;
    if (h.amountCol >= 0 && h.amountCol < cells.length) {
      amount = parseMontant(cells[h.amountCol]);
    } else if (h.creditCol >= 0 || h.debitCol >= 0) {
      final credit = (h.creditCol >= 0 && h.creditCol < cells.length)
          ? parseMontant(cells[h.creditCol])
          : null;
      final debit = (h.debitCol >= 0 && h.debitCol < cells.length)
          ? parseMontant(cells[h.debitCol])
          : null;
      if (credit != null && credit > 0) {
        amount = credit;
      } else if (debit != null && debit > 0) {
        amount = -debit;
      }
    }
    if (amount == null) {
      warnings.add('Ligne ${i + 1} ignoree : montant illisible');
      continue;
    }
    var label = '';
    if (h.labelCol >= 0 && h.labelCol < cells.length) label = cells[h.labelCol];
    if (label.isEmpty) label = longestTextCell(cells, h.dateCol);
    out.add(
      StatementTx(
        date: date,
        label: cleanLabel(label),
        amount: amount,
        category: categorize(label),
      ),
    );
  }
  return out;
}

/// Sans en-tête : heuristique par ligne (date + dernier montant + libellé).
List<StatementTx> parseCsvWithoutHeader(
  List<String> lines,
  String sep,
  List<String> warnings,
) {
  final out = <StatementTx>[];
  for (var i = 0; i < lines.length; i++) {
    final cells = splitCsvLine(lines[i], sep);
    if (cells.length < 2) continue;
    var dateIdx = -1;
    for (var j = 0; j < cells.length; j++) {
      if (parseDate(cells[j]) != null) {
        dateIdx = j;
        break;
      }
    }
    if (dateIdx == -1) continue;
    final date = parseDate(cells[dateIdx])!;
    var amountIdx = -1;
    for (var j = cells.length - 1; j >= 0; j--) {
      if (j == dateIdx) continue;
      final v = parseMontant(cells[j]);
      if (v != null && v.abs() >= 0.01) {
        amountIdx = j;
        break;
      }
    }
    if (amountIdx == -1) continue;
    final amount = parseMontant(cells[amountIdx])!;
    final label = longestTextCell(cells, dateIdx);
    if (label.isEmpty) {
      warnings.add('Ligne ${i + 1} ignoree : libelle vide');
      continue;
    }
    out.add(
      StatementTx(
        date: date,
        label: cleanLabel(label),
        amount: amount,
        category: categorize(label),
      ),
    );
  }
  return out;
}

/// Le plus long libellé textuel hors colonne de date.
String longestTextCell(List<String> cells, int skipIdx) {
  var best = '';
  for (var j = 0; j < cells.length; j++) {
    if (j == skipIdx) continue;
    if (parseDate(cells[j]) != null) continue;
    final v = parseMontant(cells[j]);
    if (v != null) continue;
    final c = cells[j].trim();
    if (c.length > best.length) best = c;
  }
  return best;
}

// ---------------------------------------------------------------------------
// Utilitaires
// ---------------------------------------------------------------------------

/// Minuscules sans accents, pour comparer les en-têtes et les mots-clés.
String normalizeHeader(String s) {
  var r = s.trim().toLowerCase();
  const from = [
    'à',
    'á',
    'â',
    'ã',
    'ä',
    'é',
    'è',
    'ê',
    'ë',
    'í',
    'ì',
    'î',
    'ï',
    'ó',
    'ò',
    'ô',
    'õ',
    'ö',
    'ú',
    'ù',
    'û',
    'ü',
    'ç',
    'ñ',
    'œ',
    'æ',
  ];
  const to = [
    'a',
    'a',
    'a',
    'a',
    'a',
    'e',
    'e',
    'e',
    'e',
    'i',
    'i',
    'i',
    'i',
    'o',
    'o',
    'o',
    'o',
    'o',
    'u',
    'u',
    'u',
    'u',
    'c',
    'n',
    'oe',
    'ae',
  ];
  for (var i = 0; i < from.length; i++) {
    r = r.replaceAll(from[i], to[i]);
  }
  return r.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Nettoie un libellé (espaces multiples, longueur).
String cleanLabel(String s) {
  var r = s.replaceAll('"', ' ').trim();
  r = r.replaceAll(RegExp(r'\s+'), ' ');
  if (r.length > 60) r = r.substring(0, 60).trim();
  return r.isEmpty ? 'Operation banque' : r;
}

/// Analyse un montant français : « 1 234,56 € », « -12,34 », « 1,234.56 »...
double? parseMontant(String? raw) {
  if (raw == null) return null;
  var s = raw
      .replaceAll('\u00A0', '') // espace insécable
      .replaceAll('\u202F', '') // espace fine insécable
      .replaceAll(' ', '')
      .replaceAll('€', '')
      .trim();
  if (s.isEmpty) return null;
  var negatif = false;
  if (s.startsWith('-') || s.startsWith('–') || s.startsWith('−')) {
    negatif = true;
    s = s.substring(1).trim();
  } else if (s.startsWith('+')) {
    s = s.substring(1).trim();
  } else if (s.startsWith('(') && s.endsWith(')')) {
    negatif = true;
    s = s.substring(1, s.length - 1);
  }
  if (s.isEmpty) return null;
  if (s.contains(',') && s.contains('.')) {
    s = s.replaceAll(',', ''); // 1,234.56 (format EN avec milliers)
  } else {
    s = s.replaceAll(',', '.'); // 1234,56 (format FR)
  }
  final v = double.tryParse(s);
  if (v == null) return null;
  return negatif ? -v : v;
}

/// Analyse une date : jj/mm/aaaa, jj/mm/aa, aaaa-mm-jj, aaaammjj...
String? parseDate(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;

  // OFX : 20260110 ou 20260110120000 ou 20260110[-3:EST]
  final ofx = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(s);
  if (ofx != null) {
    final y = ofx.group(1)!;
    final m = int.parse(ofx.group(2)!);
    final d = int.parse(ofx.group(3)!);
    return validIso(y, m, d);
  }

  // ISO : 2026-01-10...
  final iso = RegExp(r'^(\d{4})[-/](\d{2})[-/](\d{2})').firstMatch(s);
  if (iso != null) {
    return validIso(
      iso.group(1)!,
      int.parse(iso.group(2)!),
      int.parse(iso.group(3)!),
    );
  }

  // FR : 10/01/2026, 10-01-26, 10.01.2026
  final fr = RegExp(r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})$').firstMatch(s);
  if (fr != null) {
    final d = int.parse(fr.group(1)!);
    final m = int.parse(fr.group(2)!);
    var y = int.parse(fr.group(3)!);
    if (y < 100) y += 2000;
    return validIso('$y', m, d);
  }
  return null;
}

String? validIso(String y, int m, int d) {
  if (m < 1 || m > 12) return null;
  if (d < 1 || d > 31) return null;
  final yy = int.tryParse(y);
  if (yy == null || yy < 1970 || yy > 2100) return null;
  final mm = m.toString().padLeft(2, '0');
  final dd = d.toString().padLeft(2, '0');
  return '$y-$mm-$dd';
}

/// Supprime les doublons (même date + montant + libellé), garde le premier.
List<StatementTx> dedupe(List<StatementTx> txs) {
  final seen = <String>{};
  final out = <StatementTx>[];
  for (final t in txs) {
    if (seen.contains(t.key)) continue;
    seen.add(t.key);
    out.add(t);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Catégorisation par mots-clés (étiquettes sans accents)
// ---------------------------------------------------------------------------
const _keywords = <String, List<String>>{
  'Revenus': [
    'salaire',
    'salairenet',
    'paie',
    'prime',
    'allocation',
    'alloc',
    'caf',
    'crous',
    'pole emploi',
    'france travail',
    'pension',
    'rente',
    'interet',
    'interets',
    'livret',
    'remboursement',
    'rembours',
    'honoraires',
    'dividende',
    'virement recu',
    'virement de',
  ],
  'Alimentation': [
    'carrefour',
    'lidl',
    'auchan',
    'intermarch',
    'leclerc',
    'monoprix',
    'casino',
    'aldi',
    'super u',
    'superu',
    'u express',
    'leader price',
    'franprix',
    'netto',
    'picard',
    'biocoop',
    'grand frais',
    'epicerie',
    'boulanger',
    'patiss',
    'supermarch',
    'aliment',
    'fromager',
    'boucher',
    'primeur',
    'marche ',
  ],
  'Transport': [
    'sncf',
    'ouigo',
    'thetrainline',
    'ratp',
    'navigo',
    'uber',
    'bolt',
    'g7',
    'taxi',
    'essence',
    'totalenergies',
    'total ',
    'shell',
    'esso',
    'bp ',
    'parking',
    'peage',
    'autoroute',
    'blablacar',
    'velib',
    'fuel',
  ],
  'Logement': [
    'loyer',
    'bail',
    'edf',
    'engie',
    'gdf',
    'veolia',
    'suez',
    'syndic',
    'habitation',
    'internet',
    'orange',
    'sfr',
    'bouygues',
    'free',
    'livebox',
    'foncia',
    'gaz',
    'eau ',
  ],
  'Santé': [
    'pharmac',
    'medec',
    'docteur',
    'clinique',
    'hopital',
    'laborat',
    'dentist',
    'optici',
    'mutuelle',
    'kine',
    'infirm',
  ],
  'Loisirs': [
    'netflix',
    'spotify',
    'deezer',
    'prime video',
    'canal',
    'cinema',
    'cine ',
    'steam',
    'epic games',
    'playstation',
    'xbox',
    'fnac',
    'decathlon',
    'culture',
    'voyag',
    'airbnb',
    'booking',
    'hotel',
    'expedia',
    'restaurant',
    'restau',
    'macdo',
    'mcdonald',
    'quick',
    'burger',
    'pizza',
    'sushi',
    'kebab',
    'brasser',
    'musee',
    'concert',
    'theatre',
    'fitness',
    'basic-fit',
    'neoness',
  ],
};

String categorize(String label) {
  final l = normalizeHeader(label);
  if (l.isEmpty) return 'Autres';
  for (final cat in [
    'Revenus',
    'Alimentation',
    'Transport',
    'Logement',
    'Santé',
    'Loisirs',
  ]) {
    for (final k in _keywords[cat] ?? []) {
      if (l.contains(k)) return cat;
    }
  }
  return 'Autres';
}
