import 'package:flutter/material.dart';
import 'release_common.dart';
import 'special_services.dart';

class SpecialAdminPanel extends StatefulWidget {
  const SpecialAdminPanel({super.key, required this.language});
  final int language;
  @override State<SpecialAdminPanel> createState() => _SpecialAdminPanelState();
}
class _SpecialAdminPanelState extends State<SpecialAdminPanel> {
  Map<String,dynamic> _state = {};
  bool _busy = true;
  String tr(String a,String f,String e) => releaseText(widget.language,a,f,e);
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    if (mounted) setState(() => _busy = true);
    try { final data = releaseMap(await releaseRpc('deligo_premium_admin_settings'));
      if (mounted) setState(() => _state = data);
    } catch (_) { if (mounted) setState(() => _state = {}); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _save({bool? enrollment, bool? dispatch}) async {
    if (_busy || _state['allowed'] != true) return;
    setState(() => _busy = true);
    try {
      final r = await releaseRpc('deligo_premium_admin_save', {
        'p_expected': _state['revision'],
        'p_enrollment': enrollment ?? _state['auto_rider'] == true,
        'p_dispatch': dispatch ?? _state['auto_special'] == true,
      });
      if (mounted) releaseNotice(context, r == 'updated' ? tr('تم الحفظ','Enregistré','Saved') : releaseError(widget.language,r));
    } catch (_) { if (mounted) releaseNotice(context,releaseError(widget.language,null)); }
    finally { if (mounted) await _load(); }
  }
  @override Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text(tr('إدارة الخدمات والطلبات','Services et demandes','Services & requests'),style: Theme.of(context).textTheme.headlineSmall),
    const SizedBox(height: 12),
    if (_busy) const LinearProgressIndicator(),
    if (_state['allowed'] == true) Card(child: Column(children: [
      SwitchListTile(value: _state['auto_rider'] == true, onChanged: _busy ? null : (v) => _save(enrollment:v),
        title: Text(tr('اعتماد الزبون بعد تأكيد البريد','Validation passager après confirmation','Approve confirmed riders'))),
      SwitchListTile(value: _state['auto_special'] == true, onChanged: _busy ? null : (v) => _save(dispatch:v),
        title: Text(tr('توزيع الخدمات الإضافية تلقائيًا','Distribution automatique des services','Auto-dispatch additional services')),
        subtitle: Text(tr('بعد قبول السعر، ضمن نطاق GPS وللسائقين المؤهلين. النقل البحري يدوي فقط.','Après devis accepté, chauffeurs agréés à proximité.','After quote confirmation, for eligible nearby drivers only.'))),
    ])) else if (!_busy) OutlinedButton(onPressed: _load, child: Text(tr('إعادة تحميل الإعدادات','Recharger','Reload settings'))),
    const SizedBox(height: 12),
    SpecialServicesButton(language:widget.language,role:'admin'),
  ]);
}
