import 'dart:math';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _ticketNonce() {
  final r = Random.secure(), b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  final s = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
}

String supportCategory(String? code, int lang) => switch (code) {
  'restaurant' => [
    'المطعم والاعتماد',
    'Restaurant et agrément',
    'Restaurant & approval',
  ][lang],
  'menu' => ['القائمة والصور', 'Menu et photos', 'Menu & photos'][lang],
  'orders' => ['طلبات الوجبات', 'Commandes de repas', 'Food orders'][lang],
  'trip' => [
    'الرحلة أو التوصيل',
    'Course ou livraison',
    'Trip or delivery',
  ][lang],
  'pricing' => ['التسعير', 'Tarification', 'Pricing'][lang],
  'safety' => ['الأمان', 'Sécurité', 'Safety'][lang],
  'account' => ['الحساب', 'Compte', 'Account'][lang],
  _ => ['أخرى', 'Autre', 'Other'][lang],
};
String supportStatus(String? code, int lang) => switch (code) {
  'open' => ['مفتوحة', 'Ouverte', 'Open'][lang],
  'in_review' => ['قيد المراجعة', 'En cours', 'In review'][lang],
  'resolved' => ['تمت المعالجة', 'Résolue', 'Resolved'][lang],
  _ => '—',
};
String supportDate(Object? raw) {
  final d = raw is String ? DateTime.tryParse(raw)?.toLocal() : null;
  return d == null
      ? '—'
      : '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String _short(Object? raw) => raw is String && raw.length > 8
    ? raw.substring(0, 8)
    : raw?.toString() ?? '—';

class SupportCenterButton extends StatelessWidget {
  const SupportCenterButton({
    super.key,
    required this.language,
    this.rideId,
    this.partner = false,
    this.compact = false,
  });
  final int language;
  final String? rideId;
  final bool partner, compact;
  @override
  Widget build(BuildContext context) {
    final label = rideId == null
        ? ['الدعم والمساعدة', 'Aide et support', 'Help & support'][language]
        : [
            'الإبلاغ عن مشكلة',
            'Signaler un problème',
            'Report a problem',
          ][language];
    void open() {
      final owner = Supabase.instance.client.auth.currentUser?.id;
      if (owner == null) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _SupportPage(
            owner: owner,
            language: language,
            rideId: rideId,
            partner: partner,
          ),
        ),
      );
    }

    return compact
        ? IconButton(
            onPressed: open,
            tooltip: label,
            icon: const Icon(Icons.support_agent_outlined),
          )
        : OutlinedButton.icon(
            onPressed: open,
            icon: const Icon(Icons.support_agent_outlined),
            label: Text(label),
          );
  }
}

class _SupportPage extends StatefulWidget {
  const _SupportPage({
    required this.owner,
    required this.language,
    this.rideId,
    required this.partner,
  });
  final String owner;
  final int language;
  final String? rideId;
  final bool partner;
  @override
  State<_SupportPage> createState() => _SupportPageState();
}

class _SupportPageState extends State<_SupportPage> {
  final _client = Supabase.instance.client;
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true, _failed = false;
  String t(String ar, String fr, String en) => [ar, fr, en][widget.language];
  bool get _owner => _client.auth.currentUser?.id == widget.owner;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (!mounted || !_owner) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await _client
          .rpc('deligo_support_my_tickets')
          .timeout(const Duration(seconds: 12));
      if (!mounted || !_owner) return;
      if (result is! List || result.length > 30)
        throw const FormatException('tickets');
      setState(
        () => _rows = result
            .map((x) => Map<String, dynamic>.from(x as Map))
            .toList(),
      );
    } catch (_) {
      if (mounted)
        setState(() {
          _rows = [];
          _failed = true;
        });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    if (!_owner) return;
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => Directionality(
        textDirection: widget.language == 0
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: _NewTicket(
          owner: widget.owner,
          language: widget.language,
          rideId: widget.rideId,
          partner: widget.partner,
        ),
      ),
    );
    if (created == true && mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) => !_owner
      ? const Scaffold(body: Center(child: Text('—')))
      : Directionality(
          textDirection: widget.language == 0
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                t('الدعم والمساعدة', 'Aide et support', 'Help & support'),
              ),
              actions: [
                IconButton(
                  onPressed: _loading ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            body: SafeArea(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      t(
                        'أرسل مشكلة للإدارة وتابع الرد هنا. هذه القناة ليست خدمة طوارئ ولا تضمن ردًا فوريًا.',
                        'Envoyez un problème et suivez la réponse ici. Ce n’est pas un service d’urgence.',
                        'Send an issue and follow the reply here. This is not an emergency service.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _loading ? null : _create,
                      icon: const Icon(Icons.add),
                      label: Text(
                        widget.rideId == null
                            ? t(
                                'طلب دعم جديد',
                                'Nouvelle demande',
                                'New support request',
                              )
                            : t(
                                'شكوى بخصوص الطلب',
                                'Signaler cette demande',
                                'Report this request',
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_loading) const LinearProgressIndicator(),
                    if (_failed)
                      Text(
                        t(
                          'تعذر تحميل الطلبات.',
                          'Chargement impossible.',
                          'Unable to load tickets.',
                        ),
                      ),
                    if (!_loading && !_failed && _rows.isEmpty)
                      Text(
                        t(
                          'لا توجد طلبات دعم بعد.',
                          'Aucune demande.',
                          'No support requests yet.',
                        ),
                      ),
                    for (final row in _rows)
                      Card(
                        child: ExpansionTile(
                          key: PageStorageKey(row['id']),
                          leading: const Icon(Icons.support_agent),
                          title: Text(
                            supportCategory(
                              row['category'] as String?,
                              widget.language,
                            ),
                          ),
                          subtitle: Text(
                            '${supportStatus(row['status'] as String?, widget.language)} · #${_short(row['id'])}',
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(supportDate(row['created_at'])),
                                  if (row['ride_id'] != null)
                                    Text('#${_short(row['ride_id'])}'),
                                  const SizedBox(height: 8),
                                  Text(row['body'] as String? ?? '—'),
                                  const Divider(),
                                  Text(
                                    t('رد الإدارة', 'Réponse', 'Admin reply'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    row['reply'] as String? ??
                                        t(
                                          'في انتظار الرد',
                                          'En attente',
                                          'Waiting for reply',
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
}

class _NewTicket extends StatefulWidget {
  const _NewTicket({
    required this.owner,
    required this.language,
    this.rideId,
    required this.partner,
  });
  final String owner;
  final int language;
  final String? rideId;
  final bool partner;
  @override
  State<_NewTicket> createState() => _NewTicketState();
}

class _NewTicketState extends State<_NewTicket> {
  final _body = TextEditingController();
  late String _category = widget.partner ? 'restaurant' : 'trip';
  String? _error, _nonce, _lastBody, _lastCategory;
  bool _busy = false;
  String t(String ar, String fr, String en) => [ar, fr, en][widget.language];
  Future<void> _send() async {
    if (_busy) return;
    final body = _body.text.trim();
    if (body.runes.length < 5 || body.runes.length > 600) {
      setState(
        () => _error = t(
          'اكتب وصفًا من 5 إلى 600 حرف.',
          'Décrivez le problème (5–600 caractères).',
          'Describe the issue (5–600 characters).',
        ),
      );
      return;
    }
    final client = Supabase.instance.client;
    if (client.auth.currentUser?.id != widget.owner) return;
    if (_lastBody != body || _lastCategory != _category || _nonce == null)
      _nonce = _ticketNonce();
    _lastBody = body;
    _lastCategory = _category;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await client
          .rpc(
            'deligo_support_create',
            params: {
              'p_client_id': _nonce,
              'p_ride': widget.rideId,
              'p_category': _category,
              'p_body': body,
            },
          )
          .timeout(const Duration(seconds: 12));
      if (!mounted || client.auth.currentUser?.id != widget.owner) return;
      if (result == 'created') {
        setState(() => _busy = false);
        Navigator.pop(context, true);
        return;
      }
      setState(
        () => _error = switch (result) {
          'rate_limit' => t(
            'حد 3 طلبات في الساعة.',
            '3 demandes par heure.',
            'Limit: 3 tickets per hour.',
          ),
          'open_limit' => t(
            'عالج الطلبات المفتوحة أولًا.',
            'Trop de demandes ouvertes.',
            'Too many open tickets.',
          ),
          _ => t(
            'تعذر قبول الطلب.',
            'Demande refusée.',
            'Request not accepted.',
          ),
        },
      );
    } catch (_) {
      if (mounted)
        setState(
          () => _error = t(
            'تعذر تأكيد الإرسال. أعد المحاولة بنفس النص.',
            'Envoi non confirmé. Réessayez.',
            'Send unconfirmed. Retry the same text.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(t('طلب دعم', 'Demande de support', 'Support request')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.rideId != null) Text('#${_short(widget.rideId)}'),
          DropdownButton<String>(
            value: _category,
            isExpanded: true,
            onChanged: _busy
                ? null
                : (v) {
                    if (v != null) setState(() => _category = v);
                  },
            items: [
              for (final k
                  in (widget.partner
                      ? [
                          'restaurant',
                          'menu',
                          'orders',
                          'pricing',
                          'safety',
                          'account',
                          'other',
                        ]
                      : ['trip', 'pricing', 'safety', 'account', 'other']))
                DropdownMenuItem(
                  value: k,
                  child: Text(supportCategory(k, widget.language)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _body,
            enabled: !_busy,
            minLines: 3,
            maxLines: 5,
            maxLength: 600,
            decoration: InputDecoration(
              labelText: t(
                'صف المشكلة',
                'Décrivez le problème',
                'Describe the issue',
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          Text(
            t(
              'لا تكتب كلمة مرور أو بيانات دفع.',
              'Ne partagez ni mot de passe ni données de paiement.',
              'Do not include passwords or payment details.',
            ),
            style: const TextStyle(fontSize: 12),
          ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.red)),
          if (_busy) const LinearProgressIndicator(),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text(t('إلغاء', 'Annuler', 'Cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : _send,
          child: Text(t('إرسال للإدارة', 'Envoyer', 'Submit')),
        ),
      ],
    ),
  );
}
