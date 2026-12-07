import 'package:flutter/material.dart';

import '../models/product.dart';
import '../services/api_service.dart';

/// M4–M6 : simulation du panier + comparaison multi-enseignes + recommandation.
/// V4 : classement des 9 enseignes (moins chère -> plus chère), meilleur
/// enseigne mise en évidence, et bandeau « prix de démonstration » pour
/// rester honnête tant que l'app n'est pas branchée sur de vraies sources.
class SimulationScreen extends StatefulWidget {
  final List<Map<String, dynamic>> cart;

  const SimulationScreen({super.key, required this.cart});

  @override
  State<SimulationScreen> createState() => _SimulationScreenState();
}

class _SimulationScreenState extends State<SimulationScreen> {
  SimulationResult? _result;
  bool _loading = false;

  Future<void> _run() async {
    setState(() => _loading = true);
    final cart = widget.cart
        .map((i) => CartItem(name: i["name"] as String, qty: i["qty"] as int))
        .toList();
    final res = await ApiService.simulate(cart);
    if (mounted) setState(() { _result = res; _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('Simulation du panier')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (widget.cart.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    Icon(Icons.calculate_outlined, size: 40, color: Colors.grey.shade400),
                    const SizedBox(height: 10),
                    Text('Panier vide',
                        style: TextStyle(fontWeight: FontWeight.w700, color: Colors.grey.shade700)),
                    const SizedBox(height: 4),
                    Text('Ajoutez d’abord des articles dans l’onglet Liste 👈',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600)),
                  ],
                ),
              ),
            ),
          if (widget.cart.isNotEmpty)
            FilledButton.icon(
              onPressed: _loading ? null : _run,
              icon: const Icon(Icons.rocket_launch),
              label: Text(_loading ? 'Calcul en cours…' : 'Comparer les 9 enseignes'),
            ),
          const SizedBox(height: 14),

          // ---- Bandeau honnêteté : prix de démonstration -----------------------
          Container(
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
                    'Prix de DÉMONSTRATION — inventés mais plausibles. Les vrais prix arriveront avec l’accès aux catalogues officiels et aux tickets de caisse des utilisateurs.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade800, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (r != null) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(8, 10, 8, 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Classement (moins cher en premier)',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                      ),
                    ),
                    for (final s in _classe(r)) _ligne(s),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: const Color(0xFFECFDF5),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: Color(0xFFB7ECD2)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '💰 Économie réalisable : ${eur(r.savings)} entre l’enseigne la plus chère (${eur(r.maxTotal)}) et ${r.bestStore} (${eur(r.bestTotal)}).',
                  style: const TextStyle(fontSize: 13.5, height: 1.4, color: Color(0xFF065F46)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<StoreTotal> _classe(SimulationResult r) {
    final copie = r.stores.toList()..sort((a, b) => a.total.compareTo(b.total));
    return copie;
  }

  Widget _ligne(StoreTotal s) {
    final medaille = s.isBest ? '🏆' : null;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: s.isBest ? const Color(0xFFF0FDF4) : const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: s.isBest ? const Color(0xFF34D399) : Colors.transparent,
          width: 1.6,
        ),
      ),
      child: Row(
        children: [
          if (medaille != null)
            Text(medaille, style: const TextStyle(fontSize: 17))
          else
            Text('•', style: TextStyle(color: Colors.grey.shade400)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.store,
                    style: TextStyle(
                        fontWeight: s.isBest ? FontWeight.w800 : FontWeight.w600,
                        fontSize: 14,
                        color: s.isBest ? const Color(0xFF065F46) : const Color(0xFF111827))),
                if (s.isBest)
                  const Text('Option optimale',
                      style: TextStyle(fontSize: 11, color: Color(0xFF047857), fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          Text(eur(s.total),
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14.5,
                  color: s.isBest ? const Color(0xFF065F46) : const Color(0xFF374151))),
        ],
      ),
    );
  }
}
