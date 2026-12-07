import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import '../models/product.dart';

/// M1–M2 : tableau de bord budget du foyer.
/// V5 : accueil « Nuit électrique » — en-tête dégradé bleu électrique,
/// montant calculé depuis les données partagées (demoTotalMoisEnCours), barre de progression animée,
/// cartes statistiques. Les onglets Budget et Suivi affichent toujours
/// le même total.
class BudgetScreen extends StatelessWidget {
  const BudgetScreen({super.key});

  static const double _budget = 480.0;

  Widget _pastille(String emoji, Color fond) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: fond, borderRadius: BorderRadius.circular(14)),
        alignment: Alignment.center,
        child: Text(emoji, style: const TextStyle(fontSize: 18)),
      );

  @override
  Widget build(BuildContext context) {
    initializeDateFormatting('fr_FR', null);
    final now = DateTime.now();
    final dateTexte = DateFormat('EEEE d MMMM', 'fr_FR').format(now);

    final spent = demoTotalMoisEnCours();
    final pct = (spent / _budget).clamp(0.0, 1.0);
    final reste = _budget - spent;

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
                      child: Text('Budget : ${eur(_budget)}',
                          style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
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
              ],
            ),
          ),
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
                    title: const Text('Courses alimentaires', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: const Text('Plafond mensuel du foyer', style: TextStyle(fontSize: 11.5)),
                    trailing: Text('480 € max',
                        style: TextStyle(color: Colors.grey.shade400, fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                  ListTile(
                    leading: _pastille('💰', const Color(0xFFECFDF5)),
                    title: const Text('Épargne mensuelle', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    subtitle: const Text('Mise de côté chaque mois', style: TextStyle(fontSize: 11.5)),
                    trailing: Text('+200 €',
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
}
