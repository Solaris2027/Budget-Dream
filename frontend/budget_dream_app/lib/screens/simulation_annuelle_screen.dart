import 'package:flutter/material.dart';

import '../services/recurring_service.dart';

/// Simulation annuelle — Budget Dream.
///
/// Ouvre depuis l'onglet Suivi. Construit un budget annuel à partir des
/// charges récurrentes détectées dans les relevés importés (eau,
/// électricité, abonnements, loyer...), des revenus récurrents (salaire,
/// prestations) et de l'épargne récurrente (virements vers un livret).
///
/// L'utilisateur garde la main sur tout : modifier un montant, activer /
/// désactiver une ligne, ajouter ses propres données pour simuler un
/// scénario (hausse d'énergie, arrêt d'un abonnement, projet d'épargne).
/// La projection se recalcule instantanément, 100 % sur l'appareil.
class SimulationAnnuelleScreen extends StatefulWidget {
  const SimulationAnnuelleScreen({super.key});

  @override
  State<SimulationAnnuelleScreen> createState() =>
      _SimulationAnnuelleScreenState();
}

class _SimulationAnnuelleScreenState extends State<SimulationAnnuelleScreen> {
  static const _cyan = Color(0xFF22D3EE);
  static const _vert = Color(0xFF4ADE80);
  static const _rouge = Color(0xFFF87171);
  static const _encre = Color(0xFFE8EEFF);
  static const _gris = Color(0xFF8FA3C8);

  List<RecurringItem> _items = [];
  bool _hasImport = false;
  bool _charge = false;

  /// Mois de départ de la projection : les 12 mois simulés partent du
  /// mois choisi (par défaut : le mois en cours = 12 mois glissants).
  DateTime _debut = DateTime(DateTime.now().year, DateTime.now().month, 1);

  @override
  void initState() {
    super.initState();
    _recharger();
  }

  void _recharger() {
    setState(() {
      _hasImport = RecurringService.aDesDonnees();
      _items = _hasImport ? RecurringService.buildItems() : [];
      _charge = true;
    });
  }

  // ---------------------------------------------------------------
  // Formatage
  // ---------------------------------------------------------------

  String _fmtN(double v) {
    final abs = v.abs();
    final s = (abs == abs.roundToDouble())
        ? abs.round().toString()
        : abs.toStringAsFixed(2).replaceAll('.', ',');
    return s;
  }

  String _fmtEur(double v) => _fmtN(v) + ' €';

  // ---------------------------------------------------------------
  // Totaux mensuels par nature
  // ---------------------------------------------------------------

  double _sommeMensuelle(String kind) {
    var t = 0.0;
    for (final it in _items) {
      if (!it.active || it.kind != kind) continue;
      t += it.monthlyAmount;
    }
    return t;
  }

  List<RecurringItem> _itemsDe(String kind) =>
      _items.where((it) => it.kind == kind).toList();

  String _freqLabel(int everyMonths) {
    switch (everyMonths) {
      case 1:
        return 'chaque mois';
      case 3:
        return 'chaque trimestre';
      case 6:
        return 'chaque semestre';
      case 12:
        return 'chaque année';
      default:
        return 'tous les $everyMonths mois';
    }
  }

  // ---------------------------------------------------------------
  // Période simulée (12 mois à partir du mois choisi)
  // ---------------------------------------------------------------

  static const _moisNoms = [
    'Janvier', 'Février', 'Mars', 'Avril', 'Mai', 'Juin',
    'Juillet', 'Août', 'Septembre', 'Octobre', 'Novembre', 'Décembre',
  ];

  static const _moisAbr = [
    'Jan', 'Fév', 'Mar', 'Avr', 'Mai', 'Juin',
    'Juil', 'Août', 'Sep', 'Oct', 'Nov', 'Déc',
  ];

  /// Le 12e mois simulé (11 mois après le mois de départ).
  DateTime get _fin => DateTime(_debut.year, _debut.month + 11, 1);

  String _libellePeriode() =>
      '${_moisAbr[_debut.month - 1]} ${_debut.year} à '
      '${_moisAbr[_fin.month - 1]} ${_fin.year}';

  void _choisirMois(int? mois, int? annee) {
    setState(() {
      _debut = DateTime(
        annee ?? _debut.year,
        mois ?? _debut.month,
        1,
      );
    });
  }

  // ---------------------------------------------------------------
  // Dialogues
  // ---------------------------------------------------------------

  Future<void> _modifierMontant(RecurringItem it) async {
    final ctrl = TextEditingController(text: _fmtN(it.montantMensuel));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Modifier le montant mensuel'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(it.label, style: const TextStyle(color: _gris, fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                hintText: 'Montant en euros (ex : 45,90)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final v = double.tryParse(ctrl.text.replaceAll(',', '.'));
    if (v == null || v <= 0) return;
    setState(() {
      RecurringService.setAmount(it.id, it.kind == 'revenu' ? v : -v);
      _items = RecurringService.buildItems();
    });
  }

  Future<void> _ajouterManuel() async {
    final labelCtrl = TextEditingController();
    final montantCtrl = TextEditingController();
    var kind = 'charge';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Ajouter une ligne à la main'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: labelCtrl,
                decoration: const InputDecoration(
                    hintText: 'Nom (ex : Électricité, Salaire...)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: montantCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    hintText: 'Montant mensuel en euros'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: kind,
                decoration: const InputDecoration(labelText: 'Nature'),
                items: const [
                  DropdownMenuItem(value: 'charge', child: Text('Charge')),
                  DropdownMenuItem(value: 'revenu', child: Text('Revenu')),
                  DropdownMenuItem(
                      value: 'epargne', child: Text('Épargne')),
                ],
                onChanged: (v) => setDialog(() => kind = v ?? 'charge'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ajouter'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final v = double.tryParse(montantCtrl.text.replaceAll(',', '.'));
    if (v == null || v <= 0) return;
    setState(() {
      RecurringService.addManual(labelCtrl.text, v, kind);
      _items = RecurringService.buildItems();
    });
  }

  Future<void> _reinitialiser() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tout réinitialiser ?'),
        content: const Text(
            'Vos corrections et lignes ajoutées à la main seront effacées. '
            'La détection repartira des relevés importés.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Réinitialiser'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      RecurringService.reinitialiser();
      _items = RecurringService.buildItems();
    });
  }

  // ---------------------------------------------------------------
  // Construction des listes
  // ---------------------------------------------------------------

  Widget _ligne(RecurringItem it, Color accent) {
    return ListTile(
      dense: true,
      onTap: () => _modifierMontant(it),
      title: Text(
        it.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
            fontWeight: FontWeight.w600, color: it.active ? _encre : _gris),
      ),
      subtitle: Text(
        it.fromImport
            ? '${it.category} · détecté ${it.occurrences} fois · ${_freqLabel(it.everyMonths)}'
            : '${it.category} · ajouté à la main',
        style: const TextStyle(fontSize: 11.5, color: _gris),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _fmtEur(it.montantMensuel),
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: it.active ? accent : _gris),
          ),
          if (!it.fromImport)
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20),
              color: _gris,
              tooltip: 'Supprimer',
              onPressed: () => setState(() {
                RecurringService.removeManual(it.id);
                _items = RecurringService.buildItems();
              }),
            ),
          Switch(
            value: it.active,
            activeColor: _cyan,
            onChanged: (v) => setState(() {
              RecurringService.setActive(it.id, v);
              _items = RecurringService.buildItems();
            }),
          ),
        ],
      ),
    );
  }

  Widget _groupe(String titre, String sousTitre, String kind, Color accent) {
    final liste = _itemsDe(kind);
    if (liste.isEmpty) {
      // Ne jamais laisser la section des revenus vide sans explication :
      // le salaire peut être absent des relevés ou importé sur un seul mois.
      if (kind == 'revenu') {
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titre,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15)),
                const SizedBox(height: 6),
                const Text(
                  'Aucun revenu détecté pour le moment. Si votre salaire ou '
                  'vos aides n\'apparaissent pas dans les relevés (ou si '
                  'vous n\'avez importé qu\'un mois), ajoutez-les à la main : '
                  'la projection s\'en servira immédiatement.',
                  style: TextStyle(fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _ajouterManuel,
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter un revenu à la main'),
                ),
              ],
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(titre,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 15)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(sousTitre,
                  style: const TextStyle(fontSize: 11.5, color: _gris)),
            ),
            const SizedBox(height: 4),
            ...liste.map((it) => _ligne(it, accent)),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------
  // Carte de choix de la période
  // ---------------------------------------------------------------

  Widget _cartePeriode() {
    final annees = <int>[
      for (var a = DateTime.now().year - 1; a <= DateTime.now().year + 3; a++) a
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Période simulée',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 4),
            Text(
              '12 mois à partir de votre choix : ${_libellePeriode()}',
              style: const TextStyle(fontSize: 11.5, color: _gris),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: _debut.month,
                    decoration:
                        const InputDecoration(labelText: 'Mois de départ'),
                    items: [
                      for (var m = 1; m <= 12; m++)
                        DropdownMenuItem(
                            value: m, child: Text(_moisNoms[m - 1])),
                    ],
                    onChanged: (v) => _choisirMois(v, null),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: _debut.year,
                    decoration: const InputDecoration(labelText: 'Année'),
                    items: [
                      for (final a in annees)
                        DropdownMenuItem(value: a, child: Text('$a')),
                    ],
                    onChanged: (v) => _choisirMois(null, v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ActionChip(
                  label: const Text('12 mois glissants'),
                  onPressed: () => _choisirMois(
                      DateTime.now().month, DateTime.now().year),
                ),
                ActionChip(
                  label: Text(
                      'Année ${DateTime.now().year} (Janvier à Décembre)'),
                  onPressed: () => _choisirMois(1, DateTime.now().year),
                ),
                ActionChip(
                  label: Text(
                      'Année ${DateTime.now().year + 1} (Janvier à Décembre)'),
                  onPressed: () => _choisirMois(1, DateTime.now().year + 1),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------
  // Tableau annuel (projection 12 mois à partir du mois choisi)
  // ---------------------------------------------------------------

  Widget _tableauAnnuelle(double revenus, double charges, double epargne,
      double reste) {
    final entetes = <String>[''];
    for (var m = 0; m < 12; m++) {
      final d = DateTime(_debut.year, _debut.month + m, 1);
      entetes.add('${_moisAbr[d.month - 1]} ${d.year.toString().substring(2)}');
    }
    entetes.add('Total');

    TextStyle styleCell(Color c, [bool gras = false]) => TextStyle(
        fontSize: 10.5, color: c, fontWeight: gras ? FontWeight.w700 : null);

    DataRow ligne(String titre, double mensuel, Color c, {bool gras = false}) {
      final valeur = mensuel.abs();
      return DataRow(
        cells: [
          DataCell(Text(titre, style: styleCell(c, true))),
          for (var m = 0; m < 12; m++)
            DataCell(Text(_fmtN(valeur), style: styleCell(c))),
          DataCell(Text(_fmtN(valeur * 12), style: styleCell(c, true))),
        ],
      );
    }

    final resteVal = reste.abs();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Votre année, mois par mois',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 4),
            Text(
              'Projection sur 12 mois (${_libellePeriode()}), à partir de '
              'vos charges et revenus récurrents du moment.',
              style: const TextStyle(fontSize: 11.5, color: _gris),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 34,
                dataRowMinHeight: 30,
                dataRowMaxHeight: 30,
                columnSpacing: 10,
                headingTextStyle: const TextStyle(
                    fontSize: 10.5, fontWeight: FontWeight.w700, color: _gris),
                columns: [
                  for (final h in entetes)
                    DataColumn(label: Text(h, textAlign: TextAlign.center)),
                ],
                rows: [
                  ligne('Revenus', revenus, _vert),
                  ligne('Charges', charges, _rouge),
                  ligne('Épargne', epargne, _cyan),
                  DataRow(
                    color: WidgetStatePropertyAll(
                        reste >= 0 ? _vert.withOpacity(0.08) : _rouge.withOpacity(0.12)),
                    cells: [
                      DataCell(Text('Reste',
                          style: styleCell(
                              reste >= 0 ? _vert : _rouge, true))),
                      for (var m = 0; m < 12; m++)
                        DataCell(Text(_fmtN(resteVal),
                            style: styleCell(reste >= 0 ? _vert : _rouge))),
                      DataCell(Text(_fmtN(resteVal * 12),
                          style: styleCell(reste >= 0 ? _vert : _rouge, true))),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              reste >= 0
                  ? 'Votre plan tient l\'année : ${_fmtEur(reste * 12)} de marge annuelle.'
                  : 'Attention : ce plan dépasse de ${_fmtEur(reste * 12)} sur l\'année. Décochez ou réduisez une ligne.',
              style: TextStyle(
                  fontSize: 12.5,
                  color: reste >= 0 ? _vert : _rouge,
                  fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kpi(String titre, String valeur, Color c) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF111A33),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF233257)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titre,
                style: const TextStyle(fontSize: 11, color: _gris)),
            const SizedBox(height: 4),
            Text(valeur,
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w800, color: c)),
            Text('/ an', style: const TextStyle(fontSize: 10, color: _gris)),
          ],
        ),
      );

  // ---------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (!_charge) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (!_hasImport) {
      return Scaffold(
        appBar: AppBar(title: const Text('Simulation annuelle')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: const [
            Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Importez d\'abord un relevé',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    SizedBox(height: 8),
                    Text(
                      'La simulation annuelle s\'appuie sur vos relevés '
                      'importés. Allez dans l\'onglet Banque, puis '
                      '« Importer un relevé » : choisissez le fichier CSV ou '
                      'OFX téléchargé depuis votre banque en ligne. '
                      'Importez plusieurs mois pour une détection encore '
                      'plus juste.',
                      style: TextStyle(fontSize: 14, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final revenus = _sommeMensuelle('revenu');
    final charges = _sommeMensuelle('charge').abs();
    final epargne = _sommeMensuelle('epargne').abs();
    final reste = revenus - charges - epargne;
    final vide = _items.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Simulation annuelle'),
        actions: [
          IconButton(
            icon: const Icon(Icons.restart_alt),
            tooltip: 'Réinitialiser mes corrections',
            onPressed: _reinitialiser,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (vide)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Aucune récurrence détectée pour le moment',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 8),
                    const Text(
                      'La détection a besoin de plusieurs mois de relevés : '
                      'même libellé, montant proche, intervalle régulier. '
                      'En attendant, ajoutez vos charges et revenus à la '
                      'main pour simuler votre année.',
                      style: TextStyle(fontSize: 14, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _ajouterManuel,
                      icon: const Icon(Icons.add),
                      label: const Text('Ajouter une ligne à la main'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            _cartePeriode(),
            const SizedBox(height: 12),
            _kpiRow(revenus, charges, epargne, reste),
            const SizedBox(height: 12),
            _tableauAnnuelle(revenus, charges, epargne, reste),
            const SizedBox(height: 12),
            _groupe(
              'Charges récurrentes',
              'Eau, électricité, abonnements, loyer, assurance... Modifiez '
              'un montant ou désactivez une ligne pour simuler.',
              'charge',
              _rouge,
            ),
            const SizedBox(height: 12),
            _groupe(
              'Revenus récurrents',
              'Salaire, prestations, pensions détectés dans vos relevés.',
              'revenu',
              _vert,
            ),
            const SizedBox(height: 12),
            _groupe(
              'Épargne récurrente',
              'Virements réguliers vers vos livrets et plans d\'épargne.',
              'epargne',
              _cyan,
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Simuler un scénario',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 6),
                    const Text(
                      'Touchez une ligne pour corriger son montant, '
                      'désactivez un abonnement avec l\'interrupteur, ou '
                      'ajoutez vos propres données : la projection annuelle '
                      'se recalcule instantanément. Rien n\'est envoyé '
                      'ailleurs : tout reste sur votre appareil.',
                      style: TextStyle(fontSize: 13, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _ajouterManuel,
                      icon: const Icon(Icons.add),
                      label: const Text('Ajouter une ligne à la main'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpiRow(double revenus, double charges, double epargne,
      double reste) {
    final cReste = reste >= 0 ? _vert : _rouge;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
                child: _kpi('Revenus',
                    _fmtEur(revenus * 12), _vert)),
            const SizedBox(width: 10),
            Expanded(
                child: _kpi('Charges',
                    _fmtEur(charges * 12), _rouge)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
                child: _kpi('Épargne',
                    _fmtEur(epargne * 12), _cyan)),
            const SizedBox(width: 10),
            Expanded(
                child: _kpi('Reste',
                    _fmtEur(reste * 12), cReste)),
          ],
        ),
      ],
    );
  }
}
