/// Écran Budget — Budget Dream V2 : le budget est ALIMENTÉ, pas saisi à
/// l'aveugle. Le « Guide d'affectation » lit vos revenus et vos charges
/// fixes (détectés dans vos relevés importés, ou saisis à la main), calcule
/// ce qu'il vous reste, et vous demande combien vous voulez affecter à vos
/// achats et à vos rêves. Le budget du mois s'en déduit — plus besoin de
/// choisir un chiffre au hasard.
///
/// Sans relevés importés, le guide fonctionne aussi : deux champs à remplir
/// (revenus, charges fixes) et le reste à affecter s'affiche.
import 'dart:html' as html;

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../models/product.dart';
import '../services/recurring_service.dart';

class BudgetScreen extends StatefulWidget {
  const BudgetScreen({super.key});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  // Budget de démonstration affiché tant que le guide n'a pas été rempli.
  static const double _budgetDemo = 480.0;

  // Stockage local (aucun envoi ailleurs, cf. page confidentialité).
  static const _kAchats = 'bd_budget_achats';
  static const _kReves = 'bd_budget_reves';
  static const _kRevenus = 'bd_budget_revenus';
  static const _kCharges = 'bd_budget_charges';

  // Valeurs choisies dans le guide (null = guide pas encore fait).
  double? _achats;
  double? _reves;
  double? _revenusRef;
  double? _chargesRef;

  // Récurrences détectées (à partir des relevés importés).
  bool _hasImport = false;
  double _revDetectes = 0;
  double _chargesDetectees = 0;
  double _epargneDetectee = 0;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  void _charger() {
    _achats = _lire(_kAchats);
    _reves = _lire(_kReves);
    _revenusRef = _lire(_kRevenus);
    _chargesRef = _lire(_kCharges);
    _hasImport = RecurringService.aDesDonnees();
    _revDetectes = 0;
    _chargesDetectees = 0;
    _epargneDetectee = 0;
    if (_hasImport) {
      for (final it in RecurringService.buildItems()) {
        if (!it.active) continue;
        if (it.kind == 'revenu') {
          _revDetectes += it.monthlyAmount;
        } else if (it.kind == 'charge') {
          _chargesDetectees += it.monthlyAmount.abs();
        } else if (it.kind == 'epargne') {
          _epargneDetectee += it.monthlyAmount.abs();
        }
      }
    }
  }

  static double? _lire(String cle) {
    final v = double.tryParse(
        (html.window.localStorage[cle] ?? '').replaceAll(',', '.'));
    return (v == null || v <= 0) ? null : v;
  }

  static void _ecrire(String cle, double? v) {
    if (v == null || v <= 0) {
      html.window.localStorage.remove(cle);
    } else {
      html.window.localStorage[cle] = v.toString();
    }
  }

  Widget _pastille(String emoji, Color fond) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: fond, borderRadius: BorderRadius.circular(14)),
        alignment: Alignment.center,
        child: Text(emoji, style: const TextStyle(fontSize: 18)),
      );

  String _fmtEur(double v) {
    final s = v == v.roundToDouble()
        ? v.round().toString()
        : v.toStringAsFixed(2).replaceAll('.', ',');
    return '$s €';
  }

  // ---------------------------------------------------------------
  // Guide d'affectation
  // ---------------------------------------------------------------

  Future<void> _ouvrirGuide() async {
    final revCtrl = TextEditingController(
        text: _revDetectes > 0 ? _fmtEurSans(_revDetectes) : '');
    final chgCtrl = TextEditingController(
        text: _chargesDetectees > 0 ? _fmtEurSans(_chargesDetectees) : '');
    final eparCtrl = TextEditingController(
        text: _epargneDetectee > 0 ? _fmtEurSans(_epargneDetectee) : '0');
    final achatsCtrl = TextEditingController(
        text: _achats != null ? _fmtEurSans(_achats!) : '');
    final revesCtrl = TextEditingController(
        text: _reves != null ? _fmtEurSans(_reves!) : '');

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) {
          double nb(String s) =>
              double.tryParse(s.replaceAll(',', '.')) ?? 0;
          final revenus = nb(revCtrl.text);
          final charges = nb(chgCtrl.text);
          final epargne = nb(eparCtrl.text);
          final reste = revenus - charges - epargne;
          final affecte = nb(achatsCtrl.text) + nb(revesCtrl.text);
          final depasse = reste > 0 && affecte > reste;
          return AlertDialog(
            title: const Text('Guide d’affectation'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Combien entrez-vous et combien sort chaque mois ? '
                    'L’app calcule ce qu’il vous reste, vous décidez '
                    'ensuite pour vos achats et vos rêves.',
                    style: TextStyle(fontSize: 12.5, height: 1.4),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: revCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDialog(() {}),
                    decoration: InputDecoration(
                      labelText: 'Revenus mensuels (ex : 1500)',
                      hintText: _hasImport
                          ? 'détectés : ${_fmtEurSans(_revDetectes)} €'
                          : 'ex : 1500',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: chgCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDialog(() {}),
                    decoration: InputDecoration(
                      labelText:
                          'Charges fixes mensuelles (loyer, énergie, netflix...)',
                      hintText: _hasImport
                          ? 'détectées : ${_fmtEurSans(_chargesDetectees)} €'
                          : 'ex : 800',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: eparCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setDialog(() {}),
                    decoration: InputDecoration(
                      labelText: 'Épargne déjà programmée (livret, PEL...)',
                      hintText: _hasImport
                          ? 'détectée : ${_fmtEurSans(_epargneDetectee)} €'
                          : 'ex : 100',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    revenus > 0
                        ? 'Il vous reste ${_fmtEur(reste)} par mois.'
                        : 'Renseignez vos revenus pour voir ce qu’il vous reste.',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: reste >= 0 ? Colors.green : Colors.red,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: achatsCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Achats et vie courante par mois',
                      hintText: 'ex : 400',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: revesCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Rêves par mois (projets, épargne plaisir)',
                      hintText: 'ex : 100',
                    ),
                  ),
                  if (depasse)
                    const Padding(
                      padding: EdgeInsets.only(top: 10),
                      child: Text(
                        '⚠️ Vos achats + rêves dépassent ce qu’il reste : '
                        'vérifiez vos montants (c’est une simulation, '
                        'rien n’est bloqué).',
                        style: TextStyle(fontSize: 12.5, color: Colors.orange),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annuler'),
              ),
              FilledButton(
                onPressed: () {
                  final a = nb(achatsCtrl.text);
                  if (a <= 0) return; // le budget achats est obligatoire
                  setState(() {
                    _achats = a;
                    _reves = nb(revesCtrl.text);
                    _revenusRef = revenus > 0 ? revenus : null;
                    _chargesRef = charges > 0 ? charges : null;
                    _ecrire(_kAchats, _achats);
                    _ecrire(_kReves, _reves);
                    _ecrire(_kRevenus, _revenusRef);
                    _ecrire(_kCharges, _chargesRef);
                  });
                  Navigator.pop(ctx);
                },
                child: const Text('Enregistrer mon budget'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Montant sans « € » ni espaces, pour préremplir les champs.
  String _fmtEurSans(double v) {
    final s = v == v.roundToDouble()
        ? v.round().toString()
        : v.toStringAsFixed(2).replaceAll('.', ',');
    return s;
  }

  // ---------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    initializeDateFormatting('fr_FR', null);
    final now = DateTime.now();
    final dateTexte = DateFormat('EEEE d MMMM', 'fr_FR').format(now);

    final budget = _achats ?? _budgetDemo;
    final guideFait = _achats != null;
    final spent = demoTotalMoisEnCours();
    final pct = (spent / budget).clamp(0.0, 1.0);
    final reste = budget - spent;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Budget Dream'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 12),
            child: Center(
              child: Text('Sophie · Famille Martin',
                  style: TextStyle(fontSize: 12, color: Color(0xFF93A4C8))),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          // ---- En-tête dégradé -------------------------------------------------
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1D4ED8), Color(0xFF0EA5E9)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [
                BoxShadow(color: Color(0x332563EB), blurRadius: 24, offset: Offset(0, 10)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Bonjour Sophie 👋',
                    style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  dateTexte[0].toUpperCase() + dateTexte.substring(1),
                  style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                ),
                const SizedBox(height: 16),
                Text(eur(spent),
                    style: const TextStyle(color: Colors.white, fontSize: 38, fontWeight: FontWeight.w800, letterSpacing: -1)),
                const Text('dépensés ce mois-ci',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 16),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: pct),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Container(
                      height: 12,
                      color: Colors.white24,
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: v,
                        child: Container(color: Colors.white),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text('Budget : ${eur(budget)}',
                          style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text('Reste à vivre : ${eur(reste)}',
                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                if (!guideFait) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Budget de démonstration : ouvrez le guide ci-dessous '
                    'pour le régler sur vos vrais chiffres.',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ---- Guide d'affectation --------------------------------------------
          _carteGuide(guideFait),
          const SizedBox(height: 14),

          // ---- Deux cartes statistiques ---------------------------------------
          Row(
            children: [
              Expanded(
                child: Card(
                  color: const Color(0xFFECFDF5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                    side: const BorderSide(color: Color(0xFFB7ECD2)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text('💰', style: TextStyle(fontSize: 20)),
                        SizedBox(height: 8),
                        Text('127,60 €',
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF047857))),
                        Text('économisés depuis janvier',
                            style: TextStyle(fontSize: 11.5, color: Color(0xFF047857))),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Card(
                  color: const Color(0xFFF5F3FF),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                    side: const BorderSide(color: Color(0xFFDDD6FE)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text('🏷️', style: TextStyle(fontSize: 20)),
                        SizedBox(height: 8),
                        Text('38,45 €',
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF6D28D9))),
                        Text('économie possible cette semaine',
                            style: TextStyle(fontSize: 11.5, color: Color(0xFF6D28D9))),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ---- Objectifs -------------------------------------------------------
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                    child: Text('Objectifs du foyer',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                  ),
                  ListTile(
                    leading: _pastille('🛒', const Color(0xFFF5F3FF)),
                    title: const Text('Courses et vie courante', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: Text(
                        guideFait
                            ? 'Choisi dans votre guide d’affectation'
                            : 'Plafond de démonstration du foyer',
                        style: const TextStyle(fontSize: 11.5)),
                    trailing: Text('${_fmtEur(budget)} max',
                        style: TextStyle(color: Colors.grey.shade400, fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                  ListTile(
                    leading: _pastille('💰', const Color(0xFFECFDF5)),
                    title: const Text('Épargne mensuelle', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: const Text('Mise de côté chaque mois', style: TextStyle(fontSize: 11.5)),
                    trailing: Text(
                        '+${_fmtEur((_reves ?? 0) > 0 ? _reves! : _epargneDetectee)}',
                        style: const TextStyle(color: Color(0xFF047857), fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // ---- Dernières activités --------------------------------------------
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                    child: Text('Dernières activités',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                  ),
                  ListTile(
                    leading: _pastille('🛒', const Color(0xFFF5F3FF)),
                    title: const Text('Panier validé — Leclerc', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    trailing: Text('−84,20 €',
                        style: const TextStyle(color: Color(0xFF047857), fontWeight: FontWeight.w800, fontSize: 14)),
                  ),
                  ListTile(
                    leading: _pastille('🏷️', const Color(0xFFECFDF5)),
                    title: const Text('Promo détectée : café −30 %', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    trailing: Text('−3,90 €',
                        style: const TextStyle(color: Color(0xFF047857), fontWeight: FontWeight.w800, fontSize: 14)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _carteGuide(bool guideFait) {
    return Card(
      color: const Color(0xFF0B2337),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: Color(0xFF155E75)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.auto_fix_high, color: Color(0xFF22D3EE), size: 20),
                SizedBox(width: 8),
                Text('Guide d’affectation',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: Color(0xFFE8EEFF))),
              ],
            ),
            const SizedBox(height: 8),
            if (_hasImport) ...[
              Text(
                'D’après vos relevés : ${_fmtEur(_revDetectes)} de revenus '
                'détectés, ${_fmtEur(_chargesDetectees)} de charges fixes '
                '(loyer, énergie, abonnements...) et ${_fmtEur(_epargneDetectee)} '
                'd’épargne déjà en place.',
                style: const TextStyle(fontSize: 13, height: 1.45, color: Color(0xFFE8EEFF)),
              ),
              const SizedBox(height: 6),
              Text(
                'Il vous reste environ ${_fmtEur(_revDetectes - _chargesDetectees - _epargneDetectee)} par mois : '
                'combien voulez-vous y consacrer à vos achats et à vos rêves ?',
                style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF67E8F9)),
              ),
            ] else ...[
              const Text(
                'Importez vos relevés dans l’onglet Banque et ce guide '
                'calculera tout seul vos revenus et vos charges fixes. '
                'Sans relevés, vous pouvez aussi saisir vos chiffres à la '
                'main : l’app calcule ce qu’il vous reste.',
                style: TextStyle(fontSize: 13, height: 1.45, color: Color(0xFFE8EEFF)),
              ),
            ],
            if (guideFait) ...[
              const SizedBox(height: 8),
              Text(
                'En place : ${_fmtEur(_achats!)} par mois pour les achats'
                '${(_reves ?? 0) > 0 ? ' et ${_fmtEur(_reves!)} pour vos rêves' : ''}.',
                style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF4ADE80),
                    fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _ouvrirGuide,
              icon: const Icon(Icons.auto_fix_high, size: 18),
              label: Text(guideFait
                  ? 'Modifier mon budget'
                  : 'Ouvrir le guide d’affectation'),
            ),
          ],
        ),
      ),
    );
  }
}
