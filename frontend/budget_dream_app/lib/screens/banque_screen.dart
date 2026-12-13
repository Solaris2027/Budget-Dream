/// Écran Banque — Budget Dream V4 (M11 connexion + import multi-comptes).
///
/// Deux façons de voir ses finances :
///   A. Connexion DSP2 via agrégateur (mock en démo / Powens en prod) :
///      1. [Connecter ma banque] -> POST /api/bank/webview (session créée)
///      2. (mock) finalisation immédiate ; (powens) webview SCA puis deep link
///      3. Comptes + transactions importés, catégorisés automatiquement
///      4. Synthèse budgétaire alimentant le module Budget (M1)
///   B. Import de relevé SANS connexion : l'utilisateur exporte un fichier
///      CSV/OFX/QIF depuis sa banque en ligne et l'importe ici. Lecture et
///      analyse 100 % locales dans le navigateur (aucun envoi de données,
///      RGPD), stockage dans le navigateur, fusion avec dédoublonnage.
///
/// Aucun identifiant bancaire n'est saisi dans l'app : conformité DSP2.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/bank.dart';
import '../services/bank_service.dart';
import '../services/statement_import_service.dart';
import '../services/statement_parser.dart';

class BanqueScreen extends StatefulWidget {
  const BanqueScreen({super.key});

  @override
  State<BanqueScreen> createState() => _BanqueScreenState();
}

class _BanqueScreenState extends State<BanqueScreen> {
  static const violet = Color(0xFF2563EB);
  static final euro = NumberFormat.currency(
    locale: 'fr_FR',
    symbol: '€',
    decimalDigits: 2,
  );

  bool _loading = true;
  bool _connecting = false;
  bool _importing = false;
  BankStatus? _status;
  List<ConnectedAccount> _accounts = [];
  List<ConnectedTransaction> _transactions = [];
  List<StatementTx> _imported = [];
  BudgetSummary? _summary;
  String? _error;

  /// Filtre courant : tous les comptes, ou un nom de compte précis.
  String _filtreCompte = StatementImportService.tousLesComptes;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await BankService.status();
      final accounts = await BankService.accounts();
      final transactions = await BankService.transactions(limit: 60);
      BudgetSummary? summary;
      if (accounts.isNotEmpty) {
        final now = DateTime.now();
        final start = DateTime(
          now.year,
          now.month - 2,
          1,
        ).toIso8601String().substring(0, 10);
        final end = now.toIso8601String().substring(0, 10);
        summary = await BankService.budgetSummary(start, end);
      }
      if (!mounted) return;
      setState(() {
        _status = status;
        _accounts = accounts;
        _transactions = transactions;
        _imported = StatementImportService.loadTxs();
        _summary = summary;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = "API bancaire injoignable (${e.toString().split(':').first})";
        _loading = false;
      });
    }
  }

  /// Connexion : en mode mock, session + finalisation immédiate.
  /// En mode powens, il faudra ouvrir la webview SCA puis rappeler finalize
  /// avec le connection_uuid du deep link (voir README V3, étape webview).
  Future<void> _connect() async {
    setState(() => _connecting = true);
    try {
      final sessionId = await BankService.startConnection(null);
      await Future.delayed(
        const Duration(milliseconds: 600),
      ); // temps d'auth simulée
      await BankService.finalize(sessionId);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              '🎉 Banque connectée — comptes et transactions importés',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Connexion échouée : $e')));
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  /// Import d'un relevé bancaire (CSV, OFX, QIF) — 100 % local.
  /// Le relevé est rangé dans le compte choisi avant l'ouverture du fichier.
  Future<void> _importerReleve() async {
    final compte = await _demanderCompte();
    if (compte == null) return; // annulé
    setState(() => _importing = true);
    try {
      final parsed = await StatementImportService.pickAndParse();
      if (!mounted) return;
      final added =
          StatementImportService.merge(parsed, compte: compte);
      await _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added > 0
                ? '✅ $added opération(s) importée(s) dans « $compte »'
                : 'Rien de nouveau : toutes ces opérations étaient déjà importées',
          ),
        ),
      );
    } on FormatException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Import impossible. Vérifiez que le fichier est un export '
              'CSV ou OFX de votre banque, puis réessayez.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// Demande dans quel compte ranger le relevé (existant ou nouveau).
  /// Retourne null si l'utilisateur annule.
  Future<String?> _demanderCompte() async {
    final comptes = StatementImportService.comptes();
    final nouveauCtrl = TextEditingController();
    var choix = comptes.isNotEmpty
        ? comptes.first
        : StatementImportService.compteDefaut;
    var creerNouveau = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Ranger dans quel compte ?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Vous pouvez importer plusieurs comptes : compte courant, '
                'compte joint, livret A, PEL... Chaque relevé est rangé '
                'dans le compte que vous choisissez ici.',
                style: TextStyle(fontSize: 12.5, height: 1.4),
              ),
              const SizedBox(height: 8),
              for (final c in comptes)
                RadioListTile<String>(
                  value: c,
                  groupValue: creerNouveau ? null : choix,
                  onChanged: (v) => setDialog(() {
                    choix = v ?? choix;
                    creerNouveau = false;
                  }),
                  title: Text(c, style: const TextStyle(fontSize: 14)),
                  dense: true,
                ),
              RadioListTile<String>(
                value: '__nouveau__',
                groupValue: creerNouveau ? '__nouveau__' : null,
                onChanged: (_) => setDialog(() => creerNouveau = true),
                title: const Text('Nouveau compte...',
                    style: TextStyle(fontSize: 14)),
                dense: true,
              ),
              if (creerNouveau)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: TextField(
                    controller: nouveauCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Nom du compte (ex : Livret A)',
                    ),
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
              child: const Text('Continuer'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return null;
    if (creerNouveau) {
      final nom = nouveauCtrl.text.trim();
      return nom.isEmpty ? StatementImportService.compteDefaut : nom;
    }
    return choix;
  }

  /// Efface toutes les opérations importées (confirmation demandée).
  Future<void> _clearImports() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Effacer les relevés importés ?'),
        content: const Text(
          'Toutes les opérations importées depuis vos fichiers seront '
          'supprimées de cet appareil. Cette action est irréversible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Tout effacer'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    StatementImportService.clear();
    await _refresh();
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Relevés importés effacés')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Banque'),
        backgroundColor: violet,
        foregroundColor: Colors.white,
        actions: [
          if (_accounts.isNotEmpty) ...[
            IconButton(
              icon: const Icon(Icons.sync),
              tooltip: 'Synchroniser',
              onPressed: _sync,
            ),
            IconButton(
              icon: const Icon(Icons.link_off),
              tooltip: 'Déconnecter',
              onPressed: _disconnect,
            ),
          ],
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _ErrorView(message: _error!, onRetry: _refresh)
          : _accounts.isEmpty
          ? _buildNoBank(context)
          : _buildConnected(context),
    );
  }

  // ---------- Vue sans banque connectée ----------
  Widget _buildNoBank(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _EmptyState(
          mode: _status?.mode ?? 'mock',
          connecting: _connecting,
          importing: _importing,
          onConnect: _connect,
          onImport: _importerReleve,
        ),
        if (_imported.isNotEmpty) ...[
          const SizedBox(height: 12),
          _importsSection(context),
        ],
      ],
    );
  }

  // ---------- Vue connectée ----------
  Widget _buildConnected(BuildContext context) {
    final totalBalance = _accounts.fold<double>(0, (sum, a) => sum + a.balance);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Solde total
          Card(
            color: violet,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Solde total',
                    style: TextStyle(color: Colors.white70),
                  ),
                  Text(
                    euro.format(totalBalance),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_accounts.length} compte(s) — mode ${_status?.mode ?? "?"}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Comptes
          ..._accounts.map(_accountTile),
          const SizedBox(height: 12),

          // Synthèse budgétaire automatique (lien module M1)
          if (_summary != null) _summaryCard(_summary!),
          const SizedBox(height: 12),

          // Transactions catégorisées
          Text(
            'Transactions récentes',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          ..._transactions.take(30).map(_transactionTile),

          // Relevés importés localement (sans connexion bancaire)
          const SizedBox(height: 16),
          _importsSection(context),
        ],
      ),
    );
  }

  /// Section « Mes relevés importés » : comptes, filtres, synthèse,
  /// opérations, export CSV et boutons.
  Widget _importsSection(BuildContext context) {
    if (_imported.isEmpty) return const SizedBox.shrink();

    final comptes = StatementImportService.comptes();
    final filtreActif =
        _filtreCompte != StatementImportService.tousLesComptes;
    final visibles = filtreActif
        ? _imported
            .where((t) =>
                StatementImportService.compteDe(t.key) == _filtreCompte)
            .toList()
        : _imported;

    var revenus = 0.0;
    var depenses = 0.0;
    final byCat = <String, double>{};
    final parCompte = <String, List<StatementTx>>{};
    for (final t in visibles) {
      final cpte = StatementImportService.compteDe(t.key);
      (parCompte[cpte] ??= []).add(t);
      if (t.amount >= 0) {
        revenus += t.amount;
      } else {
        depenses += t.amount.abs();
        final c = (t.category == null || t.category!.isEmpty)
            ? 'Autres'
            : t.category!;
        byCat[c] = (byCat[c] ?? 0) + t.amount.abs();
      }
    }
    final net = revenus - depenses;
    final cats = byCat.keys.toList()
      ..sort((a, b) => (byCat[b] ?? 0).compareTo(byCat[a] ?? 0));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.upload_file, color: violet),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mes relevés importés (${_imported.length})',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Tout effacer',
                  onPressed: _clearImports,
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Filtre par compte : « Tous » ou un compte précis.
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  label: Text('Tous (${_imported.length})'),
                  selected: !filtreActif,
                  onSelected: (_) => setState(() =>
                      _filtreCompte = StatementImportService.tousLesComptes),
                ),
                for (final c in comptes)
                  if (parCompte[c] != null)
                    ChoiceChip(
                      label: Text('$c (${parCompte[c]!.length})'),
                      selected: _filtreCompte == c,
                      onSelected: (_) => setState(() => _filtreCompte = c),
                    ),
              ],
            ),
            const SizedBox(height: 12),
            if (filtreActif && visibles.isEmpty)
              const Text('Aucune opération dans ce compte.'),
            if (visibles.isNotEmpty) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _kv('Revenus', euro.format(revenus), Colors.green),
                  _kv('Dépenses', euro.format(depenses),
                      Colors.red.shade400),
                  _kv(
                    'Net',
                    euro.format(net),
                    net >= 0 ? Colors.green : Colors.red,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (cats.isNotEmpty) ...[
              const Text(
                'Dépenses par catégorie',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              const SizedBox(height: 6),
              ...cats
                  .take(5)
                  .map(
                    (c) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              c,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          Text(
                            euro.format(byCat[c] ?? 0),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
              ],
              Text(
                'Analyse 100 % locale : vos fichiers et vos données restent '
                'dans votre navigateur, rien n\'est envoyé sur Internet.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
              ),
              const Divider(height: 24),
              Text(
                filtreActif
                    ? 'Opérations — $_filtreCompte'
                    : 'Opérations (tous comptes)',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              ...visibles.take(15).map(_importedTxTile),
              if (visibles.length > 15)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '… et ${visibles.length - 15} opération(s) plus ancienne(s)',
                    style:
                        TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _importing ? null : _importerReleve,
                  icon: _importing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_file),
                  label: Text(
                    _importing
                        ? 'Import en cours…'
                        : 'Importer un autre relevé (CSV, OFX)',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: visibles.isEmpty
                      ? null
                      : () => StatementImportService.telechargerCsv(
                          compte: _filtreCompte),
                  icon: const Icon(Icons.download),
                  label: Text(
                    filtreActif
                        ? 'Télécharger ce relevé (CSV)'
                        : 'Télécharger le relevé (CSV)',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Astuce : dans votre banque en ligne, menu « Relevés » puis '
              '« Télécharger » au format CSV ou OFX. Importez chaque compte '
              'séparément (courant, livret...) pour tout retrouver ici.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
            ),
          ],
        ),
      ),
    );
  }

  /// Ligne d'une opération importée, avec son compte.
  Widget _importedTxTile(StatementTx t) {
    final isIncome = t.amount >= 0;
    final cat = (t.category == null || t.category!.isEmpty)
        ? 'Autres'
        : t.category!;
    final filtreActif =
        _filtreCompte != StatementImportService.tousLesComptes;
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor:
            isIncome ? Colors.green.shade50 : Colors.grey.shade100,
        child: Text(
          isIncome ? '＋' : '−',
          style: TextStyle(
            color: isIncome ? Colors.green : Colors.red.shade400,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      title: Text(
        t.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: Text(
        '${_fmtDate(t.date)} · $cat'
        '${filtreActif ? '' : ' · ${StatementImportService.compteDe(t.key)}'}',
        style: const TextStyle(fontSize: 12),
      ),
      trailing: Text(
        '${isIncome ? "+" : ""}${euro.format(t.amount)}',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: isIncome ? Colors.green : Colors.red.shade400,
        ),
      ),
    );
  }

  Widget _accountTile(ConnectedAccount a) {
    final isSavings = a.type == 'savings';
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: isSavings
              ? Colors.green.shade50
              : violet.withValues(alpha: 0.1),
          child: Icon(
            isSavings ? Icons.savings : Icons.account_balance,
            color: isSavings ? Colors.green : violet,
          ),
        ),
        title: Text(a.label),
        subtitle: a.ibanMasked != null ? Text(a.ibanMasked!) : null,
        trailing: Text(
          euro.format(a.balance),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
      ),
    );
  }

  Widget _summaryCard(BudgetSummary s) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Budget automatique (3 mois)',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _kv('Revenus', euro.format(s.income), Colors.green),
                _kv('Dépenses', euro.format(s.expenses), Colors.red.shade400),
                _kv(
                  'Net',
                  euro.format(s.net),
                  s.net >= 0 ? Colors.green : Colors.red,
                ),
              ],
            ),
            const Divider(height: 24),
            ...s.byCategory.take(5).map((c) {
              final color = Colors
                  .primaries[s.byCategory.indexOf(c) % Colors.primaries.length];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 110,
                      child: Text(
                        c.category,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: c.share.clamp(0.0, 1.0),
                          backgroundColor: Colors.white10,
                          color: color,
                          minHeight: 8,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 80,
                      child: Text(
                        euro.format(c.total),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _kv(String label, String value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade400)),
      Text(
        value,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    ],
  );

  Widget _transactionTile(ConnectedTransaction t) {
    final isIncome = t.amount >= 0;
    final cat = t.category ?? 'Autres';
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: isIncome ? Colors.green.shade50 : Colors.grey.shade100,
        child: Text(
          isIncome ? '＋' : '−',
          style: TextStyle(
            color: isIncome ? Colors.green : Colors.red.shade400,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      title: Text(
        t.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: Text(
        '${_fmtDate(t.date)} · $cat',
        style: const TextStyle(fontSize: 12),
      ),
      trailing: Text(
        '${isIncome ? "+" : ""}${euro.format(t.amount)}',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: isIncome ? Colors.green : Colors.red.shade400,
        ),
      ),
    );
  }

  String _fmtDate(String iso) {
    try {
      final d = DateTime.parse(iso);
      return DateFormat('dd/MM').format(d);
    } catch (_) {
      return iso;
    }
  }

  // ---------- Actions ----------
  Future<void> _sync() async {
    if (_accounts.isEmpty) return;
    final connectionId = _accounts.first.providerAccountId.split('-ccp').first;
    try {
      final n = await BankService.sync(connectionId);
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              n > 0 ? '✅ $n nouvelle(s) transaction(s)' : 'Déjà à jour',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Sync échouée : $e')));
      }
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Déconnecter la banque ?'),
        content: const Text(
          'La connexion sera révoquée chez l\'agrégateur et toutes les données '
          'locales seront supprimées (conformité RGPD).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Déconnecter'),
          ),
        ],
      ),
    );
    if (confirmed != true || _accounts.isEmpty) return;
    try {
      await BankService.disconnect(
        _accounts.first.providerAccountId.split('-ccp').first,
      );
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Banque déconnectée, données purgées')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Échec : $e')));
      }
    }
  }
}

// ---------- États vides / erreur ----------
class _EmptyState extends StatelessWidget {
  final String mode;
  final bool connecting;
  final bool importing;
  final VoidCallback onConnect;
  final VoidCallback onImport;

  const _EmptyState({
    required this.mode,
    required this.connecting,
    required this.importing,
    required this.onConnect,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(Icons.account_balance, size: 64, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            const Text(
              'Aucune banque connectée',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              mode == 'mock'
                  ? 'Mode démo : la connexion est simulée (aucune donnée réelle).\n'
                        'En production, l\'authentification se fait chez votre banque\n'
                        'via la webview sécurisée de l\'agrégateur agréé (SCA, DSP2).'
                  : 'Vous allez être redirigé vers la webview sécurisée\n'
                        'de l\'agrégateur agréé pour vous authentifier chez votre banque.\n'
                        'Budget Dream ne voit jamais vos identifiants.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade400, fontSize: 13),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
              ),
              onPressed: connecting ? null : onConnect,
              icon: connecting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.link),
              label: Text(connecting ? 'Connexion...' : 'Connecter ma banque'),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'OU',
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 12),
                  ),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Sans connexion : importez simplement votre relevé bancaire.\n'
              'Ouvrez votre banque en ligne, téléchargez-le en CSV ou OFX,\n'
              'puis importez-le ici. Analyse 100 % locale, aucun compte requis.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: importing ? null : onImport,
              icon: importing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.upload_file),
              label: Text(
                importing
                    ? 'Import en cours…'
                    : 'Importer un relevé (CSV, OFX)',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Réessayer'),
            ),
          ],
        ),
      ),
    );
  }
}
