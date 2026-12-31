import 'app_updates.dart';
import 'package:flutter/material.dart';
import 'release_common.dart';
// DELIGO39: services managed under the dedicated admin section.
class ReleaseSettingsPanel extends StatefulWidget{
 const ReleaseSettingsPanel({super.key,required this.language});final int language;
 @override State<ReleaseSettingsPanel> createState()=>_ReleaseSettingsPanelState();
}
class _ReleaseSettingsPanelState extends State<ReleaseSettingsPanel>{
 final ar=TextEditingController(),fr=TextEditingController(),en=TextEditingController();
 Map<String,dynamic> config={};bool busy=true,failed=false;
 String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
 @override void initState(){super.initState();_load();}
 @override void dispose(){ar.dispose();fr.dispose();en.dispose();super.dispose();}
 Future<void> _load()async{
 setState((){busy=true;failed=false;});
 try{final r=releaseMap(await releaseRpc('deligo_release_admin'));if(r['allowed']!=true)throw StateError('denied');
 if(mounted)setState((){config=releaseMap(r['config']);ar.text=config['announcement_ar']?.toString()??'';fr.text=config['announcement_fr']?.toString()??'';en.text=config['announcement_en']?.toString()??'';});}
 catch(_){if(mounted)setState(()=>failed=true);}finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> _save()async{
 if(busy||config['revision']==null)return;setState(()=>busy=true);
 try{final r=await releaseRpc('deligo_release_save',{'p_expected':config['revision'],'p_email':config['email_registration']==true,'p_google':config['google_login']==true,'p_recovery':config['recovery_enabled']==true,'p_change':config['email_change_enabled']==true,'p_services':config['extra_services_enabled']==true,'p_ar':ar.text,'p_fr':fr.text,'p_en':en.text});
 if(!mounted)return;if(r=='updated'){releaseNotice(context,tr('تم الحفظ','Enregistré','Saved'));await _load();}else releaseNotice(context,releaseError(widget.language,r));}
 catch(_){if(mounted)releaseNotice(context,releaseError(widget.language,null));}finally{if(mounted)setState(()=>busy=false);}
 }
 Widget _toggle(String key,String label)=>SwitchListTile(value:config[key]==true,onChanged:busy?null:(v)=>setState(()=>config[key]=v),title:Text(label));
 @override Widget build(BuildContext context)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 DeligoUpdateButton(language:widget.language,role:'admin'),
 if(busy)const LinearProgressIndicator(),
 if(failed)...[Text(releaseError(widget.language,null)),OutlinedButton(onPressed:busy?null:_load,child:Text(tr('إعادة التحميل','Recharger','Reload')))],
 if(config['revision']!=null)...[
 Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text(tr('طرق الدخول والتسجيل','Méthodes de connexion','Sign-in methods'),style:Theme.of(context).textTheme.titleLarge),
 Text(tr('المفاتيح هنا تتحكم في ظهور الأزرار فقط. اضبط موفري Auth وSMTP وقواعد البريد في Supabase أولًا.','Ces options contrôlent l’interface seulement. Configurez Auth, SMTP et les modèles Supabase.','These switches control UI only. Configure Supabase Auth, SMTP and email templates first.')),
 _toggle('email_registration',tr('التسجيل بالبريد والكود','Inscription e-mail + code','Email + code signup')),
 _toggle('google_login',tr('الدخول عبر Google','Connexion Google','Google sign-in')),
 _toggle('recovery_enabled',tr('استعادة كلمة المرور','Récupération du mot de passe','Password recovery')),
 _toggle('email_change_enabled',tr('تغيير البريد المؤكد','Changement d’e-mail','Verified email change')),
 _toggle('extra_services_enabled',tr('تفعيل الخدمات الإضافية التجريبية','Activer services test','Enable additional test services')),
 ]))),
 Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Text(tr('إعلان داخل التطبيقات','Annonce dans les applications','In-app announcement'),style:Theme.of(context).textTheme.titleLarge),
 TextField(controller:ar,enabled:!busy,maxLength:240,decoration:const InputDecoration(labelText:'العربية')),
 TextField(controller:fr,enabled:!busy,maxLength:240,decoration:const InputDecoration(labelText:'Français')),
 TextField(controller:en,enabled:!busy,maxLength:240,decoration:const InputDecoration(labelText:'English')),
 FilledButton.icon(onPressed:busy?null:_save,icon:const Icon(Icons.save_outlined),label:Text(tr('حفظ الإعدادات','Enregistrer','Save settings'))),
 OutlinedButton(onPressed:busy?null:_load,child:Text(tr('إعادة التحميل','Recharger','Reload'))),
 ]))),
 // DELIGO39: open the dedicated additional-services section.
 ],
 ]);
}
