import 'app_updates.dart';
import 'release_account.dart';
import 'support_center.dart';
import 'release_common.dart';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'food_orders.dart';
import 'food_tools.dart';
import 'food_photo.dart';
import 'deligo_design.dart';
import 'partner_food_alert.dart';
import 'food_operations.dart';
import 'platform_overview.dart';

String _t(int l, String ar, String fr, String en) => l == 1
    ? fr
    : l == 2
    ? en
    : ar;
Map<String, dynamic> _map(Object? value) {
  if (value is! Map) throw const FormatException('Invalid partner response');
  return Map<String, dynamic>.from(value);
}

List<Map<String, dynamic>> _rows(Object? value) {
  if (value is! List) throw const FormatException('Invalid partner list');
  return value.map(_map).toList(growable: false);
}

String _str(Map<String, dynamic> row, String k) => row[k]?.toString() ?? '';
String _status(int l, Object? v) => switch (v) {
  'pending' => _t(l, 'قيد الاعتماد', 'En attente', 'Pending approval'),
  'approved' => _t(l, 'معتمد', 'Approuvé', 'Approved'),
  'rejected' => _t(l, 'مرفوض', 'Refusé', 'Rejected'),
  'suspended' => _t(l, 'موقوف', 'Suspendu', 'Suspended'),
  _ => '—',
};
String _result(int l, String result) => switch (result) {
  'updated' => _t(l, 'تم الحفظ', 'Enregistré', 'Saved'),
  'reapproval_required' => _t(
    l,
    'تم إرسال البيانات الجديدة للمراجعة. المطعم مغلق حتى إعادة الاعتماد.',
    'Nouvelles données en cours de validation. Restaurant fermé jusqu’au nouvel agrément.',
    'Changes submitted for approval. Restaurant closed until reapproved.',
  ),
  'active_orders' => _t(
    l,
    'أكمل الطلبات الجارية قبل تعديل عنوان المطعم.',
    'Terminez les commandes en cours avant de changer l’adresse.',
    'Complete active orders before changing the store details.',
  ),
  'locked' => _t(
    l,
    'الحالة الحالية لا تسمح بتعديل الطلب.',
    'Modification impossible dans cet état.',
    'Changes not permitted in the current state.',
  ),
  'not_allowed' => _t(
    l,
    'هذه العملية غير مسموحة لهذا الحساب. تحقق من الاعتماد والصلاحية.',
    'Accès refusé. Vérifiez votre autorisation.',
    'Operation denied. Verify approval and access.',
  ),
  'no_change' => _t(l, 'لا توجد تغييرات', 'Aucun changement', 'No changes'),
  'version_changed' => _t(
    l,
    'تغيّرت البيانات. راجع النسخة الحالية.',
    'Données modifiées. Vérifiez la version actuelle.',
    'Data changed. Review the current version.',
  ),
  'invalid_values' => _t(
    l,
    'راجع القيم المدخلة والحدود المسموح بها.',
    'Vérifiez les valeurs et limites.',
    'Check the values and permitted bounds.',
  ),
  'menu_required' => _t(
    l,
    'أضف وجبة متاحة قبل فتح المطعم.',
    'Ajoutez un plat disponible.',
    'Add an available menu item first.',
  ),
  'limit_reached' => _t(
    l,
    'بلغت الحد التجريبي للعناصر.',
    'Limite de test atteinte.',
    'Test item limit reached.',
  ),
  _ => _t(
    l,
    'تعذر إتمام العملية. تحقق من الصلاحية والاتصال.',
    'Opération non confirmée. Vérifiez votre accès et la connexion.',
    'Operation not confirmed. Check access and connection.',
  ),
};
Future<dynamic> _rpc(String name, [Map<String, dynamic>? params]) => Supabase
    .instance
    .client
    .rpc(name, params: params)
    .timeout(const Duration(seconds: 18));

class _Field {
  const _Field(
    this.label,
    this.value, {
    this.number = false,
    this.decimal = false,
    this.max = 200,
  });
  final String label, value;
  final bool number, decimal;
  final int max;
}

class _Editor extends StatefulWidget {
  const _Editor({
    required this.language,
    required this.title,
    required this.fields,
  });
  final int language;
  final String title;
  final List<_Field> fields;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final List<TextEditingController> _controllers = widget.fields
      .map((f) => TextEditingController(text: f.value))
      .toList();
  @override
  void dispose() {
    for (final c in _controllers) c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 470,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < widget.fields.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  controller: _controllers[i],
                  maxLength: widget.fields[i].max,
                  keyboardType: widget.fields[i].number
                      ? TextInputType.numberWithOptions(
                          decimal: widget.fields[i].decimal,
                          signed: widget.fields[i].decimal,
                        )
                      : TextInputType.text,
                  textDirection: widget.fields[i].number
                      ? TextDirection.ltr
                      : null,
                  decoration: InputDecoration(
                    labelText: widget.fields[i].label,
                    counterText: '',
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(_t(widget.language, 'إلغاء', 'Annuler', 'Cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          _controllers.map((c) => c.text.trim()).toList(),
        ),
        child: Text(_t(widget.language, 'حفظ', 'Enregistrer', 'Save')),
      ),
    ],
  );
}

Future<List<String>?> _edit(
  BuildContext context,
  int l,
  String title,
  List<_Field> fields,
) => showDialog<List<String>>(
  context: context,
  builder: (_) => _Editor(language: l, title: title, fields: fields),
);

String partnerNormalizeDigits(String value) {
  const ar = '٠١٢٣٤٥٦٧٨٩', fa = '۰۱۲۳۴۵۶۷۸۹';
  return value
      .split('')
      .map((c) {
        final a = ar.indexOf(c), b = fa.indexOf(c);
        return a >= 0
            ? '$a'
            : b >= 0
            ? '$b'
            : c;
      })
      .join()
      .trim();
}

String _backendError(int language, Object error) {
  if (error is PostgrestException) {
    if (error.code == 'PGRST202' || error.code == '42883')
      return _t(
        language,
        'دالة قاعدة البيانات غير متاحة. أرسل نتيجة فحص المطعم للمدير.',
        'Fonction SQL manquante. Contactez le gestionnaire.',
        'Backend function missing. Contact the manager.',
      );
    if (error.code == '42501' || error.code == 'PGRST301')
      return _t(
        language,
        'رفضت قاعدة البيانات العملية حسب صلاحيات الحساب.',
        'Accès refusé.',
        'Account access denied.',
      );
    if (error.code == '23514' || error.code == '23502' || error.code == '22P02')
      return _result(language, 'invalid_values');
  }
  return _result(language, 'unknown');
}

class DeligoPartnerWorkspace extends StatefulWidget {
  const DeligoPartnerWorkspace({
    super.key,
    required this.language,
    required this.onLanguage,
  });
  final int language;
  final ValueChanged<int> onLanguage;
  @override
  State<DeligoPartnerWorkspace> createState() => _DeligoPartnerWorkspaceState();
}

class _DeligoPartnerWorkspaceState extends State<DeligoPartnerWorkspace> {
  Map<String, dynamic>? _partner;
  List<Map<String, dynamic>> _items = [];
  bool _busy = false, _failed = false, _loaded = false, _allowed = false;
  String? _message;
  int _tab = 0;
  bool _openedKitchen = false;
  final _scroll = ScrollController();
  final _menuSearch = TextEditingController();
  bool _stockOnly = false;
  void _selectTab(int tab) {
    setState(() => _tab = tab);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _menuSearch.dispose();
    super.dispose();
  }

  int get _availableCount => _items
      .where((i) => i['available'] == true && i['admin_enabled'] == true)
      .length;
  String t(String ar, String fr, String en) => _t(widget.language, ar, fr, en);
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final data = _map(await _rpc('deligo_partner_snapshot'));
      final allowed = data['allowed'] == true;
      final partner = allowed && data['partner'] != null
          ? _map(data['partner'])
          : null;
      final items = allowed ? _rows(data['items']) : <Map<String, dynamic>>[];
      if (mounted)
        setState(() {
          _allowed = allowed;
          _partner = partner;
          _items = items;
          _loaded = true;
          _failed = false;
          // Open an approved restaurant straight on its orders, once.
          if (!_openedKitchen && partner?['status'] == 'approved') {
            _openedKitchen = true;
            _tab = 2;
          }
        });
      // Photo metadata comes from the existing owner-authorized RPC. A photo network
      // failure must not block editing meals or changing the restaurant state.
      if (partner != null && items.isNotEmpty) {
        try {
          final photos = _map(
            await _rpc('deligo_food_manage_snapshot', {
              'p_partner': partner['id'],
            }),
          );
          if (photos['allowed'] == true && mounted) {
            final byId = {
              for (final item in _rows(photos['items'])) item['id']: item,
            };
            setState(
              () => _items = [
                for (final item in items)
                  {
                    ...item,
                    'photo_version': byId[item['id']]?['photo_version'],
                    'photo_status': byId[item['id']]?['photo_status'],
                  },
              ],
            );
          }
        } catch (_) {
          /* menu remains usable */
        }
      }
    } catch (error) {
      if (mounted)
        setState(() {
          _failed = true;
          _loaded = false;
          _allowed = false;
          _partner = null;
          _items = [];
          _message = _backendError(widget.language, error);
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mutate(String name, Map<String, dynamic> params) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await _rpc(name, params);
      if (mounted)
        setState(() => _message = _result(widget.language, result.toString()));
    } catch (error) {
      if (mounted)
        setState(() => _message = _backendError(widget.language, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) await _load();
  }

  Future<void> _apply() async {
    final p = _partner ?? {};
    final v = await _edit(
      context,
      widget.language,
      t('بيانات المطعم', 'Informations restaurant', 'Restaurant details'),
      [
        _Field(t('اسم المطعم', 'Nom', 'Name'), _str(p, 'name'), max: 80),
        _Field(
          t('عنوان المطعم التجريبي', 'Adresse test', 'Test address'),
          _str(p, 'address_label'),
          max: 200,
        ),
        _Field(
          t(
            'خط العرض (18 إلى 38)',
            'Latitude (18 à 38)',
            'Latitude (18 to 38)',
          ),
          _str(p, 'latitude'),
          number: true,
          decimal: true,
          max: 18,
        ),
        _Field(
          t(
            'خط الطول (-9 إلى 13)',
            'Longitude (-9 à 13)',
            'Longitude (-9 to 13)',
          ),
          _str(p, 'longitude'),
          number: true,
          decimal: true,
          max: 18,
        ),
      ],
    );
    if (v == null || !mounted) return;
    final lat = double.tryParse(
          partnerNormalizeDigits(v[2]).replaceAll(',', '.'),
        ),
        lon = double.tryParse(
          partnerNormalizeDigits(v[3]).replaceAll(',', '.'),
        );
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
      setState(() => _message = _result(widget.language, 'invalid_values'));
      return;
    }
    if (lat < 18 ||
        lat > 38 ||
        lon < -9 ||
        lon > 13 ||
        v[0].runes.length < 2 ||
        v[1].runes.length < 5) {
      setState(() => _message = _result(widget.language, 'invalid_values'));
      return;
    }
    if (p['status'] == 'approved') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            t('إعادة اعتماد المطعم', 'Nouvel agrément', 'Store reapproval'),
          ),
          content: Text(
            t(
              'سيغلق المطعم بعد تغيير بياناته حتى مراجعة المدير. لا تتغير الطلبات السابقة.',
              'Le restaurant sera fermé jusqu’à validation. Les commandes passées restent intactes.',
              'The restaurant will close until admin review. Previous orders are preserved.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('إلغاء', 'Annuler', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(
                t('إرسال للمراجعة', 'Soumettre', 'Submit for review'),
              ),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
    }
    await _mutate(
      p['status'] == 'approved'
          ? 'deligo_partner_update_details_v46'
          : 'deligo_partner_apply',
      {
        'p_expected': p['revision'],
        'p_name': v[0],
        'p_address': v[1],
        'p_lat': lat,
        'p_lon': lon,
      },
    );
  }

  Future<void> _editItem([Map<String, dynamic>? item]) async {
    final i = item ?? {};
    final v = await _edit(
      context,
      widget.language,
      t('وجبة', 'Plat', 'Menu item'),
      [
        _Field(t('الاسم', 'Nom', 'Name'), _str(i, 'name'), max: 80),
        _Field(
          t('الوصف', 'Description', 'Description'),
          _str(i, 'description'),
          max: 300,
        ),
        _Field(
          t('السعر بالدينار', 'Prix DZD', 'Price DZD'),
          _str(i, 'price_dzd'),
          number: true,
          max: 6,
        ),
      ],
    );
    if (v == null || !mounted) return;
    final price = int.tryParse(partnerNormalizeDigits(v[2]));
    if (price == null ||
        price < 1 ||
        price > 100000 ||
        v[0].trim().runes.length < 2) {
      setState(
        () => _message = t(
          'أدخل اسم وجبة من حرفين على الأقل وسعرًا صحيحًا من 1 إلى 100000 دج.',
          'Nom de 2 caractères minimum et prix entier entre 1 et 100000 DA.',
          'Enter a name of at least 2 characters and an integer price from 1 to 100000 DA.',
        ),
      );
      return;
    }
    await _mutate('deligo_partner_save_item', {
      'p_id': i['id'],
      'p_expected': i['revision'],
      'p_name': v[0],
      'p_description': v[1],
      'p_price': price,
      'p_available': i['available'] ?? true,
    });
    if (mounted) _selectTab(1);
  }

  Future<void> _availability(Map<String, dynamic> i, bool value) =>
      _mutate('deligo_food_stock_set', {
        'p_partner': _partner?['id'],
        'p_item': i['id'],
        'p_expected': i['revision'],
        'p_available': value,
      });
  Future<void> _showTools(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) await _load();
  }

  Widget _box(Widget child) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
  Widget _action(IconData icon, String text, VoidCallback? action) =>
      OutlinedButton.icon(
        onPressed: action,
        icon: Icon(icon),
        label: Text(text),
      );
  Widget _overview(
    Map<String, dynamic> p,
    bool approved,
    bool canEdit,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ReleaseAnnouncement(language: widget.language),
      Container(
        padding: const EdgeInsets.all(22),
        decoration: deligoHeroDecoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _str(p, 'name'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${_status(widget.language, p['status'])} · ${_str(p, 'address_label')}',
              style: const TextStyle(color: Colors.white70),
            ),
            if (approved)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  p['accepting_orders'] == true
                      ? t(
                          'مفتوح للطلبات',
                          'Ouvert aux commandes',
                          'Open for orders',
                        )
                      : t(
                          'مغلق للطلبات',
                          'Fermé aux commandes',
                          'Closed for orders',
                        ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  t(
                    'طلبات تجريبية دون دفع حقيقي',
                    'Test, sans paiement réel',
                    'Test only, no real payment',
                  ),
                  style: const TextStyle(color: Colors.white70),
                ),
                value: p['accepting_orders'] == true,
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v && _availableCount == 0) {
                          setState(() {
                            _message = _result(
                              widget.language,
                              'menu_required',
                            );
                            _tab = 1;
                          });
                          return;
                        }
                        _mutate('deligo_partner_set_open', {
                          'p_expected': p['revision'],
                          'p_open': v,
                        });
                      },
              ),
            if (p['status'] == 'pending' || p['status'] == 'rejected')
              OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                onPressed: _busy ? null : _apply,
                child: Text(
                  t(
                    'تعديل وإرسال طلب الاعتماد',
                    'Modifier la demande',
                    'Edit application',
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (approved && _availableCount == 0)
        _box(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t(
                  'أضف وجبة متاحة لفتح المطعم',
                  'Ajoutez un plat pour ouvrir',
                  'Add an available meal to open',
                ),
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                t(
                  'يجب أن تكون وجبة واحدة على الأقل متوفرة وغير محجوبة من المدير.',
                  'Un plat disponible et autorisé est nécessaire.',
                  'At least one available, admin-allowed meal is required.',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: canEdit ? () => _editItem() : null,
                icon: const Icon(Icons.add),
                label: Text(t('إضافة وجبة', 'Ajouter un plat', 'Add meal')),
              ),
            ],
          ),
        ),
      _box(
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('وجبات القائمة', 'Plats au menu', 'Menu items')),
                  Text(
                    '${_items.length}',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('متوفرة للطلبات', 'Disponibles', 'Available')),
                  Text(
                    '$_availableCount',
                    style: const TextStyle(
                      color: deligoGreen,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      if (approved) PartnerFoodAlert(language: widget.language),
      DeligoPlatformOverview(
        key: ValueKey('readiness-${p['revision']}'),
        language: widget.language,
      ),
      _action(
        Icons.restaurant_menu_outlined,
        t('إدارة قائمة الطعام', 'Gérer le menu', 'Manage menu'),
        () => _selectTab(1),
      ),
    ],
  );
  Widget _menu(Map<String, dynamic> p, bool canEdit) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              t('قائمة الطعام', 'Menu', 'Menu'),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          FilledButton.icon(
            onPressed: canEdit ? () => _editItem() : null,
            icon: const Icon(Icons.add),
            label: Text(t('وجبة جديدة', 'Nouveau plat', 'New meal')),
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (_items.isEmpty)
        _box(
          Text(
            t(
              'لا توجد وجبات بعد. اضغط وجبة جديدة.',
              'Aucun plat. Ajoutez-en un.',
              'No meals. Add a new meal.',
            ),
          ),
        ),
      const SizedBox(height: 8),
      TextField(
        controller: _menuSearch,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: t('ابحث عن وجبة', 'Rechercher un plat', 'Find a meal'),
        ),
      ),
      FilterChip(
        label: Text(
          t('المتوفرة فقط', 'Disponibles seulement', 'Available only'),
        ),
        selected: _stockOnly,
        onSelected: (v) => setState(() => _stockOnly = v),
      ),
      LayoutBuilder(builder:(context,c){
        final visible=_items.where((i)=>
          (!_stockOnly||i['available']==true&&i['admin_enabled']==true)&&
          "${i['name']} ${i['description']}".toLowerCase().contains(_menuSearch.text.trim().toLowerCase())).toList();
        if(c.maxWidth<820)return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      for (final i in _items.where(
        (i) =>
            (!_stockOnly ||
                i['available'] == true && i['admin_enabled'] == true) &&
            "${i['name']} ${i['description']}".toLowerCase().contains(
              _menuSearch.text.trim().toLowerCase(),
            ),
      ))
        _box(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  FoodPhoto(
                    target: i['id'],
                    version: i['photo_version'],
                    width: 68,
                    height: 62,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _str(i, 'name'),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                        Text(
                          _str(i, 'description'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${i['price_dzd']} DA',
                    style: const TextStyle(
                      color: deligoGreen,
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                    ),
                  ),
                ],
              ),
              if (i['admin_enabled'] != true)
                Text(
                  t('محجوبة من المدير', 'Bloqué par admin', 'Blocked by admin'),
                  style: const TextStyle(color: Color(0xFFB42318)),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t('متوفرة', 'Disponible', 'Available')),
                value: i['available'] == true,
                onChanged: canEdit ? (v) => _availability(i, v) : null,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _action(
                    Icons.edit_outlined,
                    t('تعديل الوجبة', 'Modifier', 'Edit meal'),
                    canEdit ? () => _editItem(i) : null,
                  ),
                  _action(
                    Icons.add_photo_alternate_outlined,
                    t('الصور والعروض', 'Photos et offres', 'Photos & offers'),
                    _busy
                        ? null
                        : () => _showTools(
                            FoodCatalogToolsPage(
                              language: widget.language,
                              partnerId: p['id'].toString(),
                              admin: false,
                              focusItemId: i['id'].toString(),
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
        ]);
        return Card(clipBehavior:Clip.antiAlias,child:SingleChildScrollView(scrollDirection:Axis.horizontal,
          child:ConstrainedBox(constraints:BoxConstraints(minWidth:c.maxWidth),child:DataTable(
            headingRowColor:const WidgetStatePropertyAll(Color(0xFFDCEFE5)),
            headingTextStyle:const TextStyle(color:deligoInk,fontWeight:FontWeight.w800),
            dataRowMinHeight:76,dataRowMaxHeight:96,columnSpacing:18,
            columns:[
              DataColumn(label:Text(t('الوجبة','Article','Item'))),
              DataColumn(label:Text(t('السعر','Prix','Price'))),
              DataColumn(label:Text(t('التوفر','Disponibilité','Availability'))),
              DataColumn(label:Text(t('الإجراءات','Actions','Actions'))),
            ],
            rows:[for(final i in visible)DataRow(cells:[
              DataCell(SizedBox(width:260,child:Row(children:[
                FoodPhoto(target:i['id'],version:i['photo_version'],width:62,height:56),
                const SizedBox(width:10),Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,
                  crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(_str(i,'name'),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.w800)),
                    Text(_str(i,'description'),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:deligoMuted,fontSize:12)),
                  ])),
              ]))),
              DataCell(Text("${i['price_dzd']} DA",style:const TextStyle(fontWeight:FontWeight.w800))),
              DataCell(Row(mainAxisSize:MainAxisSize.min,children:[
                Switch(value:i['available']==true,onChanged:canEdit?(v)=>_availability(i,v):null),
                Text(i['admin_enabled']!=true?t('محجوبة','Bloqué','Blocked'):
                  i['available']==true?t('متوفرة','Disponible','Available'):t('غير متوفرة','Indisponible','Unavailable'),
                  style:TextStyle(color:i['admin_enabled']==true&&i['available']==true?deligoGreen:deligoMuted)),
              ])),
              DataCell(Row(mainAxisSize:MainAxisSize.min,children:[
                OutlinedButton.icon(onPressed:canEdit?()=>_editItem(i):null,icon:const Icon(Icons.edit_outlined,size:17),
                  label:Text(t('تعديل','Modifier','Edit'))),
                IconButton(tooltip:t('الصور والعروض','Photos et offres','Photos & offers'),
                  onPressed:_busy?null:()=>_showTools(FoodCatalogToolsPage(language:widget.language,partnerId:p['id'].toString(),
                    admin:false,focusItemId:i['id'].toString())),icon:const Icon(Icons.more_horiz)),
              ])),
            ])],
          )),
        ));
      }),
      _action(
        Icons.photo_library_outlined,
        t(
          'إدارة صور المطعم والوجبات والتصنيفات',
          'Photos du restaurant, plats et catégories',
          'Store & meal photos, categories',
        ),
        _busy
            ? null
            : () => _showTools(
                FoodCatalogToolsPage(
                  language: widget.language,
                  partnerId: p['id'].toString(),
                  admin: false,
                ),
              ),
      ),
      const SizedBox(height: 6),
      Text(
        t(
          'الصور تحتاج اعتماد المدير قبل ظهورها للزبائن.',
          'Les photos nécessitent la validation du gestionnaire.',
          'Photos require manager approval before customer display.',
        ),
      ),
    ],
  );
  Widget _settings(Map<String, dynamic> p, bool canEdit) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        t('إعدادات المطعم', 'Paramètres du restaurant', 'Restaurant settings'),
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 12),
      _box(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _str(p, 'name'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(_str(p, 'address_label')),
            Text(
              '${_str(p, 'latitude')}, ${_str(p, 'longitude')}',
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 8),
            _action(
              Icons.edit_location_alt_outlined,
              t(
                'تعديل بيانات وموقع المطعم',
                'Modifier adresse et coordonnées',
                'Edit restaurant details & location',
              ),
              !_busy &&
                      ['pending', 'rejected', 'approved'].contains(p['status'])
                  ? _apply
                  : null,
            ),
          ],
        ),
      ),
      _action(
        Icons.photo_library_outlined,
        t(
          'الصور والتصنيفات والعروض والتقييمات',
          'Photos, catégories, offres et avis',
          'Photos, categories, offers & ratings',
        ),
        _busy
            ? null
            : () => _showTools(
                FoodCatalogToolsPage(
                  language: widget.language,
                  partnerId: p['id'].toString(),
                  admin: false,
                ),
              ),
      ),
      const SizedBox(height: 8),
      _action(
        Icons.schedule_outlined,
        t(
          'ساعات العمل، التحضير، المخزون والإضافات',
          'Horaires, préparation, stock et extras',
          'Hours, preparation, stock & extras',
        ),
        canEdit
            ? () => _showTools(
                FoodOperationsPage(
                  language: widget.language,
                  partnerId: p['id'].toString(),
                ),
              )
            : null,
      ),
      const SizedBox(height: 8),
      _action(
        Icons.receipt_long_outlined,
        t('سجل الطلبات', 'Historique des commandes', 'Order history'),
        _busy || p['status'] != 'approved'
            ? null
            : () => _showTools(
                FoodOrdersPage(language: widget.language, role: 'partner'),
              ),
      ),
      const SizedBox(height: 12),
      SupportCenterButton(language: widget.language, partner: true),
      const SizedBox(height: 8),
      DeligoUpdateButton(language: widget.language, role: 'partner'),
      if (p['status'] == 'suspended')
        _box(
          Text(
            t(
              'المطعم موقوف بقرار الإدارة.',
              'Restaurant suspendu.',
              'Restaurant suspended.',
            ),
          ),
        ),
    ],
  );
  List<({IconData icon, String label})> get _destinations => [
    (icon: Icons.dashboard_outlined, label: t('الرئيسية', 'Accueil', 'Home')),
    (icon: Icons.restaurant_menu_outlined, label: t('الوجبات', 'Menu', 'Menu')),
    (
      icon: Icons.receipt_long_outlined,
      label: t('الطلبات', 'Commandes', 'Orders'),
    ),
    (
      icon: Icons.account_balance_wallet_outlined,
      label: t('الأرباح', 'Gains', 'Earnings'),
    ),
    (
      icon: Icons.settings_outlined,
      label: t('الإعدادات', 'Paramètres', 'Settings'),
    ),
  ];
  Widget _sidebar() => Container(
    width: 232,
    color: deligoMidnight,
    child: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          const Row(
            children: [
              DeligoMark(size: 44, onDark: true),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Deligo Flow',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if(_partner!=null)Container(padding:const EdgeInsets.all(10),
            decoration:BoxDecoration(color:const Color(0xFF194441),borderRadius:BorderRadius.circular(12)),
            child:Row(children:[
              const Icon(Icons.storefront_outlined,color:deligoEmerald),const SizedBox(width:9),
              Expanded(child:Text(_str(_partner!,'name'),maxLines:2,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w700))),
            ])),
          const SizedBox(height: 14),
          for (var index = 0; index < _destinations.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: index == _tab ? const Color(0xFF12694E) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  key: ValueKey('partner-tab-$index'),
                  leading: Icon(
                    _destinations[index].icon,
                    color: index == _tab ? Colors.white : Colors.white70,
                  ),
                  title: Text(
                    _destinations[index].label,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onTap: () => _selectTab(index),
                ),
              ),
            ),
          const Divider(color: Colors.white24),
          Text(
            t(
              'حساب مطعم · بيئة تجريبية',
              'Restaurant · test',
              'Restaurant · test',
            ),
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final p = _partner, approved = _partner?['status'] == 'approved';
    final canEdit =
        p != null &&
        (p['status'] == 'pending' || p['status'] == 'approved') &&
        !_busy;
    final ready = _loaded && _allowed && p != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 900;
        final nav = _destinations;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              desktop && ready ? nav[_tab].label : 'Deligo Partner',
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (ready)
                SupportCenterButton(
                  language: widget.language,
                  partner: true,
                  compact: true,
                ),
              DeligoAccountButton(language: widget.language),
              PopupMenuButton<int>(
                icon: const Icon(Icons.language),
                initialValue: widget.language,
                onSelected: widget.onLanguage,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 0, child: Text('العربية')),
                  PopupMenuItem(value: 1, child: Text('Français')),
                  PopupMenuItem(value: 2, child: Text('English')),
                ],
              ),
              IconButton(
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh),
                tooltip: t('تحديث', 'Actualiser', 'Refresh'),
              ),
              IconButton(
                onPressed: _busy
                    ? null
                    : () => Supabase.instance.client.auth.signOut(),
                icon: const Icon(Icons.logout),
                tooltip: t('خروج', 'Déconnexion', 'Sign out'),
              ),
            ],
          ),
          bottomNavigationBar: ready && !desktop
              ? NavigationBar(
                  selectedIndex: _tab,
                  labelBehavior:
                      NavigationDestinationLabelBehavior.onlyShowSelected,
                  onDestinationSelected: _selectTab,
                  destinations: [
                    for (final n in nav)
                      NavigationDestination(icon: Icon(n.icon), label: n.label),
                  ],
                )
              : null,
          body: SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ready && desktop) _sidebar(),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: _tab == 2 ? 1440 : 1120,
                      ),
                      child: Scrollbar(
                        controller: _scroll,
                        thumbVisibility: desktop,
                        interactive: true,
                        child: ListView(
                          controller: _scroll,
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (_busy) const LinearProgressIndicator(),
                            if (_message != null)
                              _box(
                                Row(
                                  children: [
                                    Expanded(child: Text(_message!)),
                                    IconButton(
                                      onPressed: () =>
                                          setState(() => _message = null),
                                      icon: const Icon(Icons.close),
                                    ),
                                  ],
                                ),
                              ),
                            if (_failed)
                              _box(
                                Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      t(
                                        'تعذر تحميل لوحة المطعم.',
                                        'Chargement impossible.',
                                        'Could not load the restaurant portal.',
                                      ),
                                    ),
                                    _action(
                                      Icons.refresh,
                                      t('إعادة المحاولة', 'Réessayer', 'Retry'),
                                      _busy ? null : _load,
                                    ),
                                  ],
                                ),
                              ),
                            if (_loaded && !_allowed)
                              _box(
                                Text(
                                  t(
                                    'الحساب غير مخول.',
                                    'Compte non autorisé.',
                                    'Account not authorized.',
                                  ),
                                ),
                              ),
                            if (_loaded && _allowed) ...[
                              if (p == null)
                                _box(
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        t(
                                          'تسجيل مطعم جديد',
                                          'Inscrire un restaurant',
                                          'Register restaurant',
                                        ),
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall,
                                      ),
                                      const SizedBox(height: 12),
                                      FilledButton.icon(
                                        onPressed: _busy ? null : _apply,
                                        icon: const Icon(Icons.storefront),
                                        label: Text(
                                          t(
                                            'تسجيل مطعم',
                                            'Inscrire un restaurant',
                                            'Register restaurant',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else if (_tab == 0)
                                _overview(p, approved, canEdit)
                              else if (_tab == 1)
                                _menu(p, canEdit)
                              else if (_tab == 2)...[
                                Card(child:SwitchListTile(
                                  title:Text(_str(p,'name'),style:const TextStyle(fontWeight:FontWeight.w800)),
                                  subtitle:Text(p['accepting_orders']==true?t('مفتوح للطلبات','Ouvert aux commandes','Open for orders'):
                                    t('مغلق للطلبات','Fermé aux commandes','Closed for orders')),
                                  value:p['accepting_orders']==true,
                                  onChanged:!approved||_busy||_failed?null:(v){
                                    if(v&&_availableCount==0){
                                      setState(()=>_message=_result(widget.language,'menu_required'));
                                      _selectTab(1);return;
                                    }
                                    _mutate('deligo_partner_set_open',{'p_expected':p['revision'],'p_open':v});
                                  },
                                )),
                                FoodOrdersPage(
                                  key: const ValueKey('partner-orders'),
                                  language: widget.language,
                                  role: 'partner',
                                  embedded: true,
                                ),
                              ]
                              else if (_tab == 3)
                                DeligoPlatformOverview(
                                  key: const ValueKey('partner-earnings'),
                                  language: widget.language,
                                  finance: true,
                                )
                              else
                                _settings(p, canEdit),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
