import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'deligo_design.dart';
import 'special_services.dart' show specialName;

typedef PlatformLoader = Future<Map<String, dynamic>> Function(int days);
String _t(int l, String a, String f, String e) => l == 0
    ? a
    : l == 1
    ? f
    : e;
Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<Map<String, dynamic>> _rows(Object? value) => value is List
    ? value.whereType<Map>().map((r) => Map<String, dynamic>.from(r)).toList()
    : <Map<String, dynamic>>[];
String _number(Object? x) => x is num ? x.toInt().toString() : '—';

/// Uses only the role-checked v46 RPCs. No client-computed wallet or real payment.
class DeligoPlatformOverview extends StatefulWidget {
  const DeligoPlatformOverview({
    super.key,
    required this.language,
    this.admin = false,
    this.finance = false,
    this.loader,
  });
  final int language;
  final bool admin, finance;
  final PlatformLoader? loader;
  @override
  State<DeligoPlatformOverview> createState() => _DeligoPlatformOverviewState();
}

class _DeligoPlatformOverviewState extends State<DeligoPlatformOverview> {
  int _days = 7, _generation = 0;
  bool _loading = true, _failed = false;
  String? _user;
  Map<String, dynamic>? _data;
  String t(String a, String f, String e) => _t(widget.language, a, f, e);
  @override
  void initState() {
    super.initState();
    if (widget.loader == null)
      _user = Supabase.instance.client.auth.currentUser?.id;
    _load();
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  Future<void> _load() async {
    final g = ++_generation;
    setState(() {
      _loading = true;
      _failed = false;
      _data = null;
    });
    try {
      final d = widget.loader != null
          ? await widget.loader!(_days)
          : _map(
              await Supabase.instance.client
                  .rpc(
                    widget.admin
                        ? 'deligo_admin_platform_v46'
                        : 'deligo_partner_dashboard_v46',
                    params: widget.admin ? null : {'p_days': _days},
                  )
                  .timeout(const Duration(seconds: 18)),
            );
      if (!mounted || g != _generation) return;
      if (widget.loader == null &&
          _user != Supabase.instance.client.auth.currentUser?.id)
        return;
      setState(() {
        _data = d['allowed'] == true && d['test_only'] == true ? d : null;
        _failed = _data == null;
      });
    } catch (_) {
      if (mounted && g == _generation) setState(() => _failed = true);
    } finally {
      if (mounted && g == _generation) setState(() => _loading = false);
    }
  }

  Widget _metric(
    String label,
    Object? v,
    IconData icon, {
    bool money = false,
  }) => SizedBox(
    width: 190,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: deligoGreen),
            const SizedBox(height: 8),
            Text(label, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 5),
            Text(
              '${_number(v)}${money ? ' DA' : ''}',
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              textDirection: TextDirection.ltr,
            ),
          ],
        ),
      ),
    ),
  );
  Widget _flag(String label, Object? value) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      value == true
          ? Icons.check_circle_outline
          : value == false
          ? Icons.pause_circle_outline
          : Icons.help_outline,
      color: value == true ? deligoGreen : Colors.orange.shade800,
    ),
    title: Text(label),
    trailing: Text(
      value == true
          ? t('نعم', 'Oui', 'Yes')
          : value == false
          ? t('لا', 'Non', 'No')
          : '—',
    ),
  );
  Widget _group(String heading, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(heading, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
  String _service(String code) => specialName(widget.language, code);
  Widget _finance(Map<String, dynamic> d) {
    final totals = _map(d['totals']), daily = _rows(d['daily']);
    final chart = daily.length <= 7 ? daily : daily.sublist(daily.length - 7);
    final max = chart.fold<double>(1, (m, r) {
      final n = r['net'];
      return n is num && n > m ? n.toDouble() : m;
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                t(
                  'الفترة المنتهية اليوم (الجزائر)',
                  'Période à ce jour (Algérie)',
                  'Period ending today (Algeria)',
                ),
              ),
            ),
            DropdownButton<int>(
              value: _days,
              onChanged: _loading
                  ? null
                  : (v) {
                      if (v != null) {
                        setState(() => _days = v);
                        _load();
                      }
                    },
              items: [
                for (final n in [1, 7, 30, 90])
                  DropdownMenuItem(
                    value: n,
                    child: Text('$n ${t('يوم', 'j', 'days')}'),
                  ),
              ],
            ),
          ],
        ),
        Text(
          t(
            'تقديرات التسليمات التجريبية المكتملة فقط. ليست أموالاً قابلة للسحب.',
            'Estimations des livraisons test terminées. Aucun solde retirable.',
            'Completed test deliveries only. Not a withdrawable balance.',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _metric(
              t('مبيعات الوجبات', 'Ventes repas', 'Food sales'),
              totals['gross'],
              Icons.receipt_long,
              money: true,
            ),
            _metric(
              t('العمولة', 'Commission', 'Commission'),
              totals['commission'],
              Icons.percent,
              money: true,
            ),
            _metric(
              t('حصة المطعم', 'Part restaurant', 'Merchant share'),
              totals['net'],
              Icons.account_balance_wallet_outlined,
              money: true,
            ),
            _metric(
              t('تم تسليمها', 'Livrées', 'Delivered'),
              totals['n'],
              Icons.check_circle_outline,
            ),
          ],
        ),
        _group(t('آخر أيام الفترة', 'Derniers jours', 'Latest days'), [
          for (final r in chart)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 95,
                    child: Text(
                      r['day']?.toString() ?? '—',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: r['net'] is num
                          ? ((r['net'] as num) / max).clamp(0.0, 1.0).toDouble()
                          : 0,
                      minHeight: 10,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 90,
                    child: Text(
                      '${_number(r['net'])} DA',
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            ),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loader == null &&
        _user != Supabase.instance.client.auth.currentUser?.id)
      return const SizedBox.shrink();
    final d = _data,
        counts = _map(d?[widget.admin ? 'restaurants' : 'counts']),
        flags = _map(d?['flags']);
    final totals = _map(d?['food_income']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.admin
                    ? t(
                        'جاهزية المنصة',
                        'État de la plateforme',
                        'Platform readiness',
                      )
                    : widget.finance
                    ? t(
                        'الأرباح التقديرية',
                        'Gains estimés',
                        'Estimated earnings',
                      )
                    : t(
                        'جاهزية المطعم',
                        'État du restaurant',
                        'Restaurant readiness',
                      ),
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: t('تحديث', 'Actualiser', 'Refresh'),
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_failed)
          Text(
            t(
              'تعذر التحقق من البيانات. تحقق من الاتصال أو تحديث المرحلة 46.',
              'Données indisponibles. Vérifiez la connexion ou la mise à jour 46.',
              'Data unavailable. Check connectivity or Step 46 update.',
            ),
          ),
        if (d != null) ...[
          if (widget.finance && !widget.admin)
            _finance(d)
          else if (widget.admin) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _metric(
                  t(
                    'المطاعم المعتمدة',
                    'Restaurants agréés',
                    'Approved restaurants',
                  ),
                  counts['approved'],
                  Icons.storefront,
                ),
                _metric(
                  t('مفتوحة الآن', 'Ouverts maintenant', 'Open now'),
                  counts['open'],
                  Icons.store,
                ),
                _metric(
                  t('طلبات الاعتماد', 'Demandes', 'Pending approval'),
                  counts['pending'],
                  Icons.assignment_outlined,
                ),
                _metric(
                  t('صور للمراجعة', 'Photos à vérifier', 'Photos to review'),
                  counts['pending_photos'],
                  Icons.photo_library_outlined,
                ),
                _metric(
                  t('طلبات جديدة', 'Nouvelles commandes', 'New orders'),
                  counts['pending_orders'],
                  Icons.receipt_long,
                ),
              ],
            ),
            _group(
              t('إعدادات الوجبات', 'Configuration repas', 'Food configuration'),
              [
                _flag(
                  t('الكتالوج', 'Catalogue', 'Catalog'),
                  flags['catalog_enabled'],
                ),
                _flag(
                  t('الطلبات', 'Commandes', 'Ordering'),
                  flags['ordering_enabled'],
                ),
                _flag(t('الصور', 'Photos', 'Photos'), flags['photos_enabled']),
                _flag(
                  t('العروض', 'Promotions', 'Promotions'),
                  flags['promotions_enabled'],
                ),
                _flag(
                  t('التقييمات', 'Avis', 'Ratings'),
                  flags['ratings_enabled'],
                ),
              ],
            ),
            _group(
              t(
                'الخدمات الإضافية',
                'Services supplémentaires',
                'Additional services',
              ),
              [
                for (final s in _rows(d['services']))
                  _flag(_service(s['code']?.toString() ?? '—'), s['enabled']),
              ],
            ),
            _group(
              t(
                'ملخص المطاعم – تجريبي',
                'Restaurants – test',
                'Food summary – test',
              ),
              [
                Text(
                  t(
                    'التسليمات المكتملة فقط؛ ليست مدفوعات حقيقية.',
                    'Livraisons terminées uniquement, sans paiement réel.',
                    'Completed deliveries only; not actual payments.',
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _metric(
                      t('المكتملة', 'Terminées', 'Completed'),
                      totals['completed'],
                      Icons.done_all,
                    ),
                    _metric(
                      t('حصة المطاعم', 'Part restaurants', 'Merchant share'),
                      totals['merchant_net'],
                      Icons.restaurant,
                      money: true,
                    ),
                    _metric(
                      t(
                        'عمولة الوجبات بعد الكوبون',
                        'Commission nette repas',
                        'Net food commission',
                      ),
                      totals['merchant_commission_net'],
                      Icons.percent,
                      money: true,
                    ),
                    _metric(
                      t(
                        'عمولة التوصيل',
                        'Commission livraison',
                        'Delivery commission',
                      ),
                      totals['delivery_commission'],
                      Icons.delivery_dining,
                      money: true,
                    ),
                  ],
                ),
              ],
            ),
          ] else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _metric(
                  t('طلبات جديدة', 'Nouvelles commandes', 'New orders'),
                  counts['submitted'],
                  Icons.receipt_long,
                ),
                _metric(
                  t('قيد التحضير', 'En préparation', 'Preparing'),
                  counts['preparing'],
                  Icons.restaurant,
                ),
                _metric(
                  t('قيد التوصيل', 'En livraison', 'Delivering'),
                  counts['delivering'],
                  Icons.delivery_dining,
                ),
                _metric(
                  t(
                    'صور للمراجعة',
                    'Photos à vérifier',
                    'Photos awaiting review',
                  ),
                  counts['pending_photos'],
                  Icons.photo_library_outlined,
                ),
              ],
            ),
            _group(
              t(
                'شروط استقبال الطلبات',
                'Conditions de commande',
                'Order readiness',
              ),
              [
                _flag(
                  t('اعتماد الإدارة', 'Agrément', 'Admin approval'),
                  d['status'] == 'approved',
                ),
                _flag(
                  t('المطعم مفتوح', 'Restaurant ouvert', 'Accepting orders'),
                  d['accepting_orders'],
                ),
                _flag(
                  t('ساعات العمل', 'Horaires', 'Within schedule'),
                  flags['hours_open'],
                ),
                _flag(
                  t('وجبة متاحة', 'Plat disponible', 'Available meal'),
                  (counts['available_meals'] as num? ?? 0) > 0,
                ),
                _flag(
                  t('الكتالوج مفعل', 'Catalogue activé', 'Catalog enabled'),
                  flags['catalog_enabled'],
                ),
                _flag(
                  t('الطلبات مفعلة', 'Commandes activées', 'Ordering enabled'),
                  flags['ordering_enabled'],
                ),
                _flag(
                  t('الصور مفعلة', 'Photos activées', 'Photos enabled'),
                  flags['photos_enabled'],
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
