import 'dart:js_util' as js;

import 'package:flutter/material.dart';

/// M3 : liste de courses (articles + quantités, suggestions rapides).
/// V5 : design « Nuit électrique » + DICTÉE VOCALE de la liste de courses.
///
/// La dictée utilise l'API Web Speech (SpeechRecognition / webkitSpeechRecognition),
/// disponible dans Safari sur iPhone (iOS 14.5+) et dans Chrome — aucune
/// dépendance supplémentaire. L'utilisateur autorise le micro à la première
/// utilisation, parle (« lait, œufs et pain »), et les articles sont ajoutés
/// automatiquement (1 × chaque article).

class ListeScreen extends StatefulWidget {
  final List<Map<String, dynamic>> cart; // {"name": String, "qty": int}
  final void Function(String name, int qty) onAdd;
  final void Function(String name)? onRemove;

  const ListeScreen({
    super.key,
    required this.cart,
    required this.onAdd,
    this.onRemove,
  });

  @override
  State<ListeScreen> createState() => _ListeScreenState();
}

class _ListeScreenState extends State<ListeScreen>
    with SingleTickerProviderStateMixin {
  final _ctrl = TextEditingController();
  int _qty = 1;

  static const suggestions = [
    'Lait demi-écrémé 1L', 'Pain de mie complet', 'Œufs x12', 'Pâtes 500g',
    'Café moulu 250g', 'Lessive 40 doses',
  ];

  // --- état de la dictée ---
  bool _listening = false;
  bool _supported = false;
  String _heard = '';
  String _finalText = '';
  String? _erreur;
  Object? _rec;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
    lowerBound: 0,
    upperBound: 1,
  );

  bool _speechDispo() {
    try {
      return js.hasProperty(js.globalThis, 'SpeechRecognition') ||
          js.hasProperty(js.globalThis, 'webkitSpeechRecognition');
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _supported = _speechDispo();
  }

  @override
  void dispose() {
    try {
      if (_rec != null) js.callMethod(_rec!, 'stop', []);
    } catch (_) {}
    _pulse.dispose();
    super.dispose();
  }

  void _startDictation() {
    if (!_speechDispo()) {
      setState(() => _erreur =
          'La dictée n’est pas disponible sur ce navigateur (essayez Chrome ou Safari).');
      return;
    }
    try {
      final nom = js.hasProperty(js.globalThis, 'SpeechRecognition')
          ? 'SpeechRecognition'
          : 'webkitSpeechRecognition';
      final ctor = js.getProperty(js.globalThis, nom);
      final rec = js.callConstructor(ctor, []);
      js.setProperty(rec, 'lang', 'fr-FR');
      js.setProperty(rec, 'interimResults', true);
      js.setProperty(rec, 'continuous', false);
      js.setProperty(rec, 'maxAlternatives', 1);

      void onResult(dynamic event) {
        if (!mounted) return;
        final results = js.getProperty(event, 'results');
        final len = js.getProperty(results, 'length') as num;
        for (var i = 0; i < len; i++) {
          final res = js.callMethod(results, 'item', [i]);
          final isFinal = js.getProperty(res, 'isFinal') == true;
          final alt = js.getProperty(res, '0');
          final t = js.getProperty(alt, 'transcript') as String;
          if (isFinal) {
            _finalText += '$t ';
          } else {
            setState(() => _heard = (_finalText + t).trim());
          }
        }
      }

      void onEnd([dynamic e]) {
        if (!mounted) return;
        setState(() => _listening = false);
        _pulse.stop();
        _pulse.value = 0;
        // N'ajoute que si des mots ont bien été entendus : sinon on garde
        // le message d'erreur déjà affiché (ex. « Micro refusé »).
        if (_finalText.trim().isNotEmpty) _ajouterDepuisVoix();
      }

      void onError(dynamic event) {
        if (!mounted) return;
        final err = '${js.getProperty(event, 'error')}';
        setState(() {
          _listening = false;
          _erreur = switch (err) {
            'not-allowed' || 'service-not-allowed' =>
              'Micro refusé — autorisez le microphone pour ce site (réglages du navigateur).',
            'no-speech' => 'Je n’ai rien entendu — réessayez.',
            'network' => 'Réseau indisponible pour la dictée.',
            _ => 'Dictée interrompue ($err).',
          };
        });
      }

      js.setProperty(rec, 'onresult', js.allowInterop(onResult));
      js.setProperty(rec, 'onend', js.allowInterop(onEnd));
      js.setProperty(rec, 'onerror', js.allowInterop(onError));

      setState(() {
        _listening = true;
        _heard = '';
        _finalText = '';
        _erreur = null;
      });
      _pulse.repeat(reverse: true);
      _rec = rec;
      js.callMethod(rec, 'start', []);
    } catch (_) {
      setState(() {
        _listening = false;
        _erreur = 'Impossible de démarrer la dictée sur cet appareil.';
      });
    }
  }

  void _stopDictation() {
    try {
      if (_rec != null) js.callMethod(_rec!, 'stop', []);
    } catch (_) {}
  }

  /// Découpe la phrase entendue en articles : « lait, œufs et pain »
  /// -> [Lait, Œufs, Pain].
  List<String> _decouper(String t) {
    var s = t.toLowerCase().trim();
    s = s.replaceAll(RegExp(r"[.;!?]"), ',');
    s = s.replaceAll(
        RegExp(r"^(achete[rz]?|ajoute[rz]?|je voudrais|j'aimerais)\s+"), '');
    final morceaux =
        s.split(RegExp(r',|\bet\b')).map((m) => m.trim()).where((m) {
      if (m.length < 2) return false;
      const vides = ['ma', 'la', 'liste', 'de', 'des', 'course', 'courses'];
      return !vides.contains(m);
    }).toList();
    return [
      for (final m in morceaux) m[0].toUpperCase() + m.substring(1),
    ];
  }

  void _ajouterDepuisVoix() {
    final items = _decouper(_finalText);
    if (items.isEmpty) {
      setState(() =>
          _erreur = 'Rien à ajouter — réessayez en citant des articles.');
      return;
    }
    for (final it in items) {
      widget.onAdd(it, 1);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            '🎤 ${items.length} article${items.length > 1 ? 's' : ''} ajouté${items.length > 1 ? 's' : ''} : ${items.join(', ')}'),
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF2563EB),
      ),
    );
    setState(() => _heard = '');
  }

  void _ajouterSaisi() {
    final t = _ctrl.text.trim();
    if (t.isEmpty) return;
    widget.onAdd(t, _qty);
    _ctrl.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Ma liste (${widget.cart.length})')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          // ---- Dictée vocale ---------------------------------------------------
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Row(
                    children: [
                      Transform.scale(
                        scale: _listening ? 1 + 0.10 * _pulse.value : 1.0,
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: _listening
                                ? const Color(0xFF22D3EE)
                                : const Color(0xFF1B2547),
                            shape: BoxShape.circle,
                            boxShadow: _listening
                                ? const [
                                    BoxShadow(
                                        color: Color(0x6622D3EE),
                                        blurRadius: 18,
                                        spreadRadius: 2)
                                  ]
                                : null,
                          ),
                          child: Icon(
                            _listening ? Icons.graphic_eq : Icons.mic_none,
                            color: _listening
                                ? Colors.white
                                : const Color(0xFF22D3EE),
                            size: 26,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _listening
                                  ? 'J’écoute… parlez maintenant'
                                  : 'Dictez votre liste',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _listening && _heard.isNotEmpty
                                  ? '“$_heard”'
                                  : 'Exemple : « lait, œufs et pain » — 1 × chaque article',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12.5,
                                  fontStyle: _listening && _heard.isNotEmpty
                                      ? FontStyle.italic
                                      : FontStyle.normal,
                                  color: Colors.grey.shade400),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _supported
                            ? (_listening ? _stopDictation : _startDictation)
                            : null,
                        icon:
                            Icon(_listening ? Icons.stop : Icons.mic, size: 18),
                        label: Text(_listening ? 'Stop' : 'Dictée'),
                      ),
                    ],
                  ),
                  if (_erreur != null) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(_erreur!,
                          style: const TextStyle(
                              fontSize: 12.5, color: Color(0xFFFCA5A5))),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (!_supported) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                'La dictée vocale nécessite Safari (iPhone) ou Chrome. Le bouton sera actif là.',
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade400),
              ),
            ),
          ],
          const SizedBox(height: 14),

          // ---- Saisie manuelle -------------------------------------------------
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      onSubmitted: (_) => _ajouterSaisi(),
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: 'Ajouter un article…',
                        isDense: true,
                        filled: true,
                        fillColor: const Color(0xFF1B2547),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<int>(
                    value: _qty,
                    underline: const SizedBox(),
                    items: [1, 2, 3, 4, 6]
                        .map((q) =>
                            DropdownMenuItem(value: q, child: Text('×$q')))
                        .toList(),
                    onChanged: (q) => setState(() => _qty = q ?? 1),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    onPressed: _ajouterSaisi,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // ---- Suggestions -----------------------------------------------------
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text('Suggestions rapides',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade400)),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: suggestions
                .map((s) => ActionChip(
                      avatar: const Icon(Icons.add, size: 15, color: Color(0xFF22D3EE)),
                      label: Text(s),
                      onPressed: () => widget.onAdd(s, _qty),
                    ))
                .toList(),
          ),
          const SizedBox(height: 14),

          // ---- Articles --------------------------------------------------------
          if (widget.cart.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text('Articles (${widget.cart.length})',
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey.shade400)),
              ),
            ),
          ...widget.cart.map((i) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B2547),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: const Text('🛒', style: TextStyle(fontSize: 16)),
                  ),
                  title: Text(i["name"] as String,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('×${i["qty"]}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF22D3EE))),
                      if (widget.onRemove != null)
                        IconButton(
                          icon: Icon(Icons.delete_outline,
                              size: 20, color: Colors.grey.shade400),
                          tooltip: 'Retirer',
                          onPressed: () =>
                              widget.onRemove!(i["name"] as String),
                        ),
                    ],
                  ),
                ),
              )),
          if (widget.cart.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    Icon(Icons.shopping_cart_outlined,
                        size: 40, color: Colors.grey.shade400),
                    const SizedBox(height: 10),
                    Text('Liste vide',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Colors.grey.shade300)),
                    const SizedBox(height: 4),
                    Text('Dictez ou touchez une suggestion ci-dessus 👆',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey.shade400)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
