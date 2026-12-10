---
> **© 2026 Noemie — Budget Dream. Tous droits réservés.**
>
> Ce projet et son code source sont la propriété exclusive de
> leur auteure. Toute copie, réutilisation ou diffusion sans
> autorisation écrite est interdite. Le nom « Budget Dream »
> est réservé en vue de son exploitation commerciale.
---
> import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/product.dart';

/// M7 : historique, économies cumulées, écran Premium.
/// V3.2 : onglet Suivi — graphique « Dépenses vs Budget » avec
/// sélecteur de période (semaine / mois / trimestre / année).
///
/// Le graphique est dessiné avec CustomPaint : aucune dépendance externe
/// n'est ajoutée au pubspec. Les données de démo sont déterministes
/// (tirage aléatoire avec graine fixe : le graphique ne change pas à
/// chaque ouverture) et cohérentes avec l'onglet Budget : le total du
/// mois en cours est calé sur 89,30 €, le montant affiché par le module M1.

/// Périodes disponibles dans l'onglet Suivi.
enum Periode { semaine, mois, trimestre, annee }

/// Budget total de référence pour chaque période (démo).
/// Le budget mensuel de référence est 480 € (module M1) :
///   semaine   : 480 € / 30,44 jours x 7       ≈ 110 €
///   mois      : 480 €
///   trimestre : 480 € x 3                     = 1 440 €
///   année     : 480 € x 12                    = 5 760 €
class _PeriodeConf {
  final String label;
  final double budgetTotal;
  const _PeriodeConf(this.label, this.budgetTotal);
}

const Map<Periode, _PeriodeConf> _conf = {
  Periode.semaine: _PeriodeConf('semaine', 110),
  Periode.mois: _PeriodeConf('mois', 480),
  Periode.trimestre: _PeriodeConf('trimestre', 1440),
  Periode.annee: _PeriodeConf('annee', 5760),
};

/// Une barre du graphique : une journée, une semaine ou un mois écoulé.
class _Bucket {
  final String label;
  final double depenses;
  final bool futur; // période pas encore écoulée -> pas de barre
  const _Bucket(this.label, this.depenses, {this.futur = false});
}

String eurCourt(double v) => "${v.round()} €";

class SuiviScreen extends StatelessWidget {
  const SuiviScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Suivi & économies')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          _CarteGraphique(),
          SizedBox(height: 12),
          _CarteEconomies(),
          SizedBox(height: 12),
          _CarteHistorique(),
          SizedBox(height: 12),
          _CartePremium(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Carte principale : sélecteur de période + graphique Dépenses vs Budget
// ---------------------------------------------------------------------------

class _CarteGraphique extends StatefulWidget {
  const _CarteGraphique();

  @override
  State<_CarteGraphique> createState() => _CarteGraphiqueState();
}

class _CarteGraphiqueState extends State<_CarteGraphique> {
  Periode _periode = Periode.mois;

  // Tirage déterministe : même graine -> mêmes valeurs, pour que le
  // graphique reste stable d'une ouverture à l'autre.
  double _demo(int graine, double min, double max) {
    final r = math.Random(graine);
    return min + r.nextDouble() * (max - min);
  }

  // Facteur d'échelle du mois en cours (clé : année x 12 + mois).
  final Map<int, double> _facteurs = {};

  /// Dépense de démo d'un jour donné, avant mise à l'échelle.
  /// Motif volontairement réaliste : grosse course le samedi,
  /// compléments le mercredi, petit achat imprévu de temps en temps,
  /// rien certains jours.
  double _demoJour(DateTime d) {
    final g = d.year * 372 + d.month * 31 + d.day;
    if (d.weekday == DateTime.saturday) {
      return _demo(g, 60, 85); // course principale du samedi
    }
    if (d.weekday == DateTime.wednesday) {
      return _demo(g, 10, 26); // compléments du mercredi
    }
    if (_demo(g * 7 + 3, 0, 1) < 0.15) {
      return _demo(g * 13 + 5, 8, 20); // petit achat imprévu
    }
    return 0; // pas de course ce jour-là
  }

  /// Dépense réellement affichée pour un jour donné.
  ///
  /// Cohérence avec l'onglet Budget : le total du mois en cours est calé
  /// sur 89,30 € (montant affiché par le module M1). Les mois passés
  /// gardent leur motif naturel (tout en restant sous les 480 €), et les
  /// jours futurs valent 0.
  double _depenseJour(DateTime d) {
    final now = DateTime.now();
    final jour = DateTime(d.year, d.month, d.day);
    final aujourdhui = DateTime(now.year, now.month, now.day);
    if (jour.isAfter(aujourdhui)) return 0;
    if (d.year == now.year && d.month == now.month) {
      final cle = d.year * 12 + d.month;
      final f = _facteurs.putIfAbsent(cle, () {
        var somme = 0.0;
        for (var j = 1; j <= now.day; j++) {
          somme += _demoJour(DateTime(now.year, now.month, j));
        }
        return somme > 0 ? 89.30 / somme : 1.0;
      });
      return _demoJour(d) * f;
    }
    return _demoJour(d);
  }

  List<_Bucket> _construireBuckets(Periode p) {
    switch (p) {
      case Periode.semaine:
        return _bucketsSemaine();
      case Periode.mois:
        return _bucketsMois();
      case Periode.trimestre:
        return _bucketsTrimestre();
      case Periode.annee:
        return _bucketsAnnee();
    }
  }

  /// Semaine en cours : une barre par jour (lundi -> dimanche).
  List<_Bucket> _bucketsSemaine() {
    final now = DateTime.now();
    final lundi = now.subtract(Duration(days: now.weekday - 1));
    const jours = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
    final out = <_Bucket>[];
    for (var i = 0; i < 7; i++) {
      final d = lundi.add(Duration(days: i));
      final futur = d.isAfter(now);
      out.add(_Bucket(jours[i], futur ? 0 : _depenseJour(d), futur: futur));
    }
    return out;
  }

  /// Mois en cours : une barre par jour (1 -> fin du mois).
  List<_Bucket> _bucketsMois() {
    final now = DateTime.now();
    final joursDansMois = DateTime(now.year, now.month + 1, 0).day;
    final out = <_Bucket>[];
    for (var d = 1; d <= joursDansMois; d++) {
      final date = DateTime(now.year, now.month, d);
      final futur = date.isAfter(now);
      out.add(_Bucket('$d', futur ? 0 : _depenseJour(date), futur: futur));
    }
    return out;
  }

  /// Trimestre en cours : une barre par semaine (S1 -> S13),
  /// chaque semaine étant la somme de ses 7 jours.
  List<_Bucket> _bucketsTrimestre() {
    final now = DateTime.now();
    final moisDebut = ((now.month - 1) ~/ 3) * 3 + 1;
    final debut = DateTime(now.year, moisDebut, 1);
    final out = <_Bucket>[];
    for (var w = 0; w < 13; w++) {
      final debutSemaine = debut.add(Duration(days: 7 * w));
      final futur = debutSemaine.isAfter(now);
      var v = 0.0;
      if (!futur) {
        for (var j = 0; j < 7; j++) {
          v += _depenseJour(debutSemaine.add(Duration(days: j)));
        }
      }
      out.add(_Bucket('S${w + 1}', v, futur: futur));
    }
    return out;
  }

  /// Année en cours : une barre par mois (J -> D), le mois en cours
  /// étant affiché avec son total partiel.
  List<_Bucket> _bucketsAnnee() {
    final now = DateTime.now();
    const mois = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
    final out = <_Bucket>[];
    for (var m = 0; m < 12; m++) {
      final debutMois = DateTime(now.year, m + 1, 1);
      final futur = debutMois.isAfter(now);
      var v = 0.0;
      if (!futur) {
        final nbJours = DateTime(now.year, m + 2, 0).day;
        for (var j = 1; j <= nbJours; j++) {
          v += _depenseJour(DateTime(now.year, m + 1, j));
        }
      }
      out.add(_Bucket(mois[m], v, futur: futur));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final conf = _conf[_periode]!;
    final buckets = _construireBuckets(_periode);
    final total = buckets
        .where((b) => !b.futur)
        .fold(0.0, (t, b) => t + b.depenses);
    final pct = (total / conf.budgetTotal).clamp(0.0, 1.0);
    final reste = conf.budgetTotal - total;
    final budgetParBarre = conf.budgetTotal / buckets.length;
    final unite = _periode == Periode.trimestre
        ? 'semaine'
        : (_periode == Periode.annee ? 'mois' : 'jour');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Dépenses vs Budget',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 12),
            SegmentedButton<Periode>(
              segments: const [
                ButtonSegment(value: Periode.semaine, label: Text('Semaine')),
                ButtonSegment(value: Periode.mois, label: Text('Mois')),
                ButtonSegment(value: Periode.trimestre, label: Text('Trimestre')),
                ButtonSegment(value: Periode.annee, label: Text('Année')),
              ],
              selected: {_periode},
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              onSelectionChanged: (s) => setState(() => _periode = s.first),
            ),
            const SizedBox(height: 16),
            Text(
              'Dépensé : ${eur(total)} sur ${eur(conf.budgetTotal)}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: pct,
              minHeight: 10,
              borderRadius: BorderRadius.circular(99),
            ),
            const SizedBox(height: 6),
            Text(
              reste >= 0
                  ? 'Reste : ${eur(reste)}  ·  ${(pct * 100).round()} % du budget ${conf.label} utilisé'
                  : 'Dépassement : ${eur(-reste)}  ·  ${(pct * 100).round()} % du budget ${conf.label}',
              style: TextStyle(
                fontSize: 12,
                color: reste >= 0 ? Colors.green.shade700 : Colors.red.shade700,
              ),
            ),
            const SizedBox(height: 14),
            _Legende(unite: unite, budgetParBarre: budgetParBarre),
            const SizedBox(height: 8),
            SizedBox(
              height: 220,
              child: CustomPaint(
                painter: _GraphiquePainter(
                  buckets: buckets,
                  budgetParBarre: budgetParBarre,
                  labelChaque: _periode == Periode.mois ? 3 : 1,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Légende
// ---------------------------------------------------------------------------

class _Legende extends StatelessWidget {
  final String unite;
  final double budgetParBarre;

  const _Legende({required this.unite, required this.budgetParBarre});

  Widget _puce(Color c, String texte) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 5),
          Text(texte, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _puce(const Color(0xFF7C3AED), 'Dépenses'),
        _puce(const Color(0xFFF97316), 'Dépassement'),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              height: 8,
              child: CustomPaint(painter: _LigneBudgetMini()),
            ),
            const SizedBox(width: 5),
            Text(
              'Budget ${eurCourt(budgetParBarre)} / $unite',
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
            ),
          ],
        ),
      ],
    );
  }
}

class _LigneBudgetMini extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final p = Paint()
      ..color = const Color(0xFF7C3AED)
      ..strokeWidth = 1.6;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 3, size.width), y), p);
      x += 5;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ---------------------------------------------------------------------------
// Le graphique lui-même (CustomPaint, sans dépendance externe)
// ---------------------------------------------------------------------------

class _GraphiquePainter extends CustomPainter {
  final List<_Bucket> buckets;
  final double budgetParBarre;
  final int labelChaque;

  _GraphiquePainter({
    required this.buckets,
    required this.budgetParBarre,
    this.labelChaque = 1,
  });

  static const _violet = Color(0xFF7C3AED);
  static const _orange = Color(0xFFF97316);
  static const _grille = Color(0xFFE2E8F0);
  static const _texteGris = Color(0xFF64748B);

  /// Arrondit un maximum à une « belle » valeur d'axe (10, 20, 25, 100…).
  double _arrondiSympa(double v) {
    if (v <= 0) return 10;
    final mag = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    final n = v / mag;
    double k;
    if (n <= 1) {
      k = 1;
    } else if (n <= 1.5) {
      k = 1.5;
    } else if (n <= 2) {
      k = 2;
    } else if (n <= 2.5) {
      k = 2.5;
    } else if (n <= 5) {
      k = 5;
    } else {
      k = 10;
    }
    return k * mag;
  }

  void _texte(Canvas canvas, String s, Offset pos,
      {required Color color, double taille = 10, bool gras = false, bool centre = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          color: color,
          fontSize: taille,
          fontWeight: gras ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    var dx = pos.dx;
    if (centre) dx -= tp.width / 2;
    tp.paint(canvas, Offset(dx, pos.dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    const gauche = 44.0;
    const haut = 10.0;
    const bas = 18.0;
    const droite = 8.0;
    final zoneW = size.width - gauche - droite;
    final zoneH = size.height - haut - bas;

    // Plafond de l'axe : le plus grand des deux, avec une marge.
    double maxDep = 0;
    for (final b in buckets) {
      if (!b.futur && b.depenses > maxDep) maxDep = b.depenses;
    }
    final brut = math.max(maxDep * 1.08, budgetParBarre * 1.15);
    final plafond = _arrondiSympa(brut);

    // Grille horizontale + valeurs en euros.
    const fractions = [1.0, 2.0 / 3, 1.0 / 3];
    for (final f in fractions) {
      final y = haut + zoneH * (1 - f);
      canvas.drawLine(
        Offset(gauche, y),
        Offset(gauche + zoneW, y),
        Paint()
          ..color = _grille
          ..strokeWidth = 1,
      );
      _texte(canvas, eurCourt(plafond * f), Offset(2, y - 6),
          color: _texteGris, taille: 9);
    }

    final slot = zoneW / buckets.length;
    final barreW = math.min(slot * 0.62, 26.0);
    final ySol = haut + zoneH;

    // Barres : violet sous le budget, orange au-delà.
    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final cx = gauche + slot * i + slot / 2;
      if (!b.futur && b.depenses <= 0) {
        // Petit repère au sol : journée sans courses.
        canvas.drawLine(
          Offset(cx - barreW / 4, ySol),
          Offset(cx + barreW / 4, ySol),
          Paint()
            ..color = _grille
            ..strokeWidth = 2,
        );
      } else if (!b.futur) {
        final hTot = b.depenses / plafond * zoneH;
        if (b.depenses > budgetParBarre) {
          final hOk = budgetParBarre / plafond * zoneH;
          canvas.drawRect(
            Rect.fromLTRB(cx - barreW / 2, ySol - hOk, cx + barreW / 2, ySol),
            Paint()..color = _violet,
          );
          canvas.drawRRect(
            RRect.fromLTRBAndCorners(
              cx - barreW / 2, ySol - hTot, cx + barreW / 2, ySol - hOk + 1,
              topLeft: const Radius.circular(4),
              topRight: const Radius.circular(4),
            ),
            Paint()..color = _orange,
          );
        } else {
          canvas.drawRRect(
            RRect.fromLTRBAndCorners(
              cx - barreW / 2, ySol - hTot, cx + barreW / 2, ySol,
              topLeft: const Radius.circular(4),
              topRight: const Radius.circular(4),
            ),
            Paint()..color = _violet,
          );
        }
      }
      // Étiquette sous la barre (axe des x).
      if (i % labelChaque == 0) {
        _texte(canvas, b.label, Offset(cx, ySol + 4),
            color: _texteGris, taille: 9, centre: true);
      }
    }

    // Ligne du budget : halo blanc + pointillés violets (lisible sur les barres).
    final yLigne = ySol - budgetParBarre / plafond * zoneH;
    canvas.drawLine(
      Offset(gauche, yLigne),
      Offset(gauche + zoneW, yLigne),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 3.2,
    );
    final p = Paint()
      ..color = _violet
      ..strokeWidth = 1.4;
    var x = gauche;
    while (x < gauche + zoneW) {
      canvas.drawLine(Offset(x, yLigne), Offset(math.min(x + 5, gauche + zoneW), yLigne), p);
      x += 9;
    }
    // Libellé de la ligne (au-dessus, ou en dessous si la ligne est trop haute).
    if (yLigne < haut + 16) {
      _texte(canvas, 'Budget', Offset(gauche + zoneW - 38, yLigne + 3),
          color: _violet, taille: 9, gras: true);
    } else {
      _texte(canvas, 'Budget', Offset(gauche + zoneW - 38, yLigne - 12),
          color: _violet, taille: 9, gras: true);
    }
  }

  @override
  bool shouldRepaint(covariant _GraphiquePainter oldDelegate) =>
      oldDelegate.buckets != buckets ||
      oldDelegate.budgetParBarre != budgetParBarre ||
      oldDelegate.labelChaque != labelChaque;
}

// ---------------------------------------------------------------------------
// Cartes conservées de la V3 (économies, historique, Premium)
// ---------------------------------------------------------------------------

class _CarteEconomies extends StatelessWidget {
  const _CarteEconomies();

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.green.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text('Vos économies cumulées', style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(height: 2),
            Text('127,60 €',
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.green)),
            Text('depuis janvier grâce aux comparaisons et promotions'),
          ],
        ),
      ),
    );
  }
}

class _CarteHistorique extends StatelessWidget {
  const _CarteHistorique();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: const [
          ListTile(dense: true, leading: Text('🛒'), title: Text('Leclerc — 24 sept.'), trailing: Text('84,20 €')),
          ListTile(dense: true, leading: Text('🛒'), title: Text('Carrefour — 17 sept.'), trailing: Text('96,75 €')),
          ListTile(dense: true, leading: Text('🛒'), title: Text('Intermarché — 10 sept.'), trailing: Text('78,10 €')),
        ],
      ),
    );
  }
}

class _CartePremium extends StatelessWidget {
  const _CartePremium();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('⭐ Premium — 3,99 €/mois',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 8),
            const Text('✓ Comparaison illimitée (9 enseignes)\n✓ Multi-magasins automatique\n✓ Alertes baisse de prix'),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => const AlertDialog(
                    title: Text('Démo'),
                    content: Text('Écran d’achat : 3,99 €/mois ou 39,99 €/an — essai 7 jours (à brancher sur RevenueCat/Stripe).')),
              ),
              child: const Text('Passer Premium'),
            ),
          ],
        ),
      ),
    );
  }
}
