import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'release_common.dart';
class DeligoAccountButton extends StatelessWidget{
 const DeligoAccountButton({super.key,required this.language});final int language;
 @override Widget build(BuildContext context)=>IconButton(icon:const Icon(Icons.person_outline),tooltip:releaseText(language,'الملف الشخصي','Mon profil','My profile'),onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>DeligoAccountPage(language:language))));
}
class DeligoAccountPage extends StatefulWidget{
 const DeligoAccountPage({super.key,required this.language});final int language;
 @override State<DeligoAccountPage> createState()=>_DeligoAccountPageState();
}
class _DeligoAccountPageState extends State<DeligoAccountPage>{
 final _name=TextEditingController(),_phone=TextEditingController();
 Map<String,dynamic> _account={},_flags={};bool _busy=true,_error=false;
 String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
 @override void initState(){super.initState();_load();}
 @override void dispose(){_name.dispose();_phone.dispose();super.dispose();}
 Future<void> _load()async{
 setState((){_busy=true;_error=false;});
 try{final a=releaseMap(await releaseRpc('deligo_release_account'));
 final f=releaseMap(await releaseRpc('deligo_release_public'));
 if(mounted)setState((){_account=a;_flags=f;_name.text=a['name']?.toString()??'';_phone.text=a['phone']?.toString()??'';});}
 catch(_){if(mounted)setState(()=>_error=true);}finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _action(String rpc,Map<String,dynamic> params)async{
 if(_busy)return;setState(()=>_busy=true);
 try{final r=await releaseRpc(rpc,params);
 if(!mounted)return;
 if(r=='updated'){releaseNotice(context,tr('تم الحفظ','Enregistré','Saved'));await _load();}
 else releaseNotice(context,releaseError(widget.language,r));}
 catch(_){if(mounted)releaseNotice(context,releaseError(widget.language,null));}finally{if(mounted)setState(()=>_busy=false);}
 }
 String _normalPhone(){final p=_phone.text.replaceAll(RegExp(r'[\s-]'),'');return RegExp(r'^0[0-9]{9}$').hasMatch(p)?'+213${p.substring(1)}':p;}
 Future<void> _address([Map<String,dynamic>? existing])async{
 final label=TextEditingController(text:existing?['label']?.toString()??''),address=TextEditingController(text:existing?['address']?.toString()??'');
 final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:Text(tr('عنوان محفوظ','Adresse favorite','Saved address')),content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:label,maxLength:35,decoration:InputDecoration(labelText:tr('الاسم','Nom','Label'))),TextField(controller:address,maxLength:220,decoration:InputDecoration(labelText:tr('العنوان','Adresse','Address')))]),actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(tr('إلغاء','Annuler','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(tr('حفظ','Enregistrer','Save')))]));
 final l=label.text.trim(),a=address.text.trim();label.dispose();address.dispose();
 if(ok==true&&mounted)await _action('deligo_release_address',{'p_id':existing?['id'],'p_label':l,'p_address':a,'p_remove':false});
 }
 @override Widget build(BuildContext context)=>Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(appBar:AppBar(title:Text(tr('حسابي','Mon compte','My account')),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),body:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:650),child:ListView(padding:const EdgeInsets.all(20),children:[
 if(_busy)const LinearProgressIndicator(),
 if(_error||(!_busy&&_account['allowed']!=true))Text(releaseError(widget.language,null)),
 if(_account['allowed']==true)...[
 TextField(controller:_name,enabled:!_busy,maxLength:80,decoration:InputDecoration(labelText:tr('الاسم','Nom','Name'))),
 const SizedBox(height:8),TextField(controller:_phone,enabled:!_busy,keyboardType:TextInputType.phone,decoration:InputDecoration(labelText:tr('رقم اتصال غير مؤكد','Téléphone non vérifié','Unverified contact phone'),hintText:'+213')),
 const SizedBox(height:12),FilledButton(onPressed:_busy?null:()=>_action('deligo_release_account_save',{'p_name':_name.text.trim(),'p_phone':_normalPhone()}),child:Text(tr('حفظ الملف','Enregistrer le profil','Save profile'))),
 ListTile(leading:const Icon(Icons.email_outlined),title:Text(Supabase.instance.client.auth.currentUser?.email??''),
 trailing:_flags['email_change_enabled']==true?TextButton(onPressed:_busy?null:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>_EmailChangePage(language:widget.language))),child:Text(tr('تغيير','Modifier','Change'))):null),
 const Divider(),Row(children:[Expanded(child:Text(tr('العناوين المفضلة','Adresses favorites','Saved addresses'),style:Theme.of(context).textTheme.titleLarge)),IconButton(onPressed:_busy?null:()=>_address(),icon:const Icon(Icons.add_location_alt_outlined))]),
 for(final a in releaseRows(_account['addresses']))Card(child:ListTile(leading:const Icon(Icons.place_outlined),title:Text('${a['label']}'),subtitle:Text('${a['address']}'),onTap:_busy?null:()=>_address(a),trailing:IconButton(icon:const Icon(Icons.delete_outline),onPressed:_busy?null:()=>_action('deligo_release_address',{'p_id':a['id'],'p_label':'','p_address':'','p_remove':true})))),
 ],
 ])))));
}
class _EmailChangePage extends StatefulWidget{
 const _EmailChangePage({required this.language});final int language;
 @override State<_EmailChangePage> createState()=>_EmailChangePageState();
}
class _EmailChangePageState extends State<_EmailChangePage>{
 final _new=TextEditingController(),_oldCode=TextEditingController(),_newCode=TextEditingController();
 final _auth=Supabase.instance.client.auth;late final String _old=_auth.currentUser?.email??'';
 String _target='',_message='';bool _busy=false,_oldVerified=false,_newVerified=false;DateTime? _last;
 String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
 @override void dispose(){_new.dispose();_oldCode.dispose();_newCode.dispose();super.dispose();}
 Future<void> _start()async{
 if(_busy||(_last!=null&&DateTime.now().difference(_last!).inSeconds<60))return;
 final n=_new.text.trim();if(!n.contains('@')||n.toLowerCase()==_old.toLowerCase()){setState(()=>_message=tr('أدخل بريدًا جديدًا صالحًا.','Nouvelle adresse valide requise.','Enter a different valid email.'));return;}
 setState(()=>_busy=true);_last=DateTime.now();
 try{await _auth.updateUser(UserAttributes(email:n));if(mounted)setState((){_target=n;_message=tr('تحقق من البريد القديم والجديد.','Vérifiez les deux boîtes e-mail.','Check both inboxes.');});}
 catch(_){if(mounted)setState(()=>_message=releaseError(widget.language,null));}finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _verify(bool old)async{
 if(_busy||_target.isEmpty)return;
 final code=(old?_oldCode:_newCode).text.trim();
 if(!RegExp(r'^\d{6}$').hasMatch(code)){setState(()=>_message=tr('أدخل 6 أرقام.','Saisissez 6 chiffres.','Enter 6 digits.'));return;}
 setState(()=>_busy=true);
 try{
 await _auth.verifyOTP(email:old?_old:_target,token:code,type:OtpType.emailChange);
 final user=(await _auth.getUser()).user;
 if(!mounted)return;
 if(user?.email?.toLowerCase()==_target.toLowerCase()){
 releaseNotice(context,tr('تأكد البريد الجديد','Nouvel e-mail confirmé','New email confirmed'));Navigator.pop(context);
 }else{setState((){if(old){_oldVerified=true;}else{_newVerified=true;}_message=tr('لا يزال التأكيد النهائي مطلوبًا.','Confirmation finale nécessaire.','Final confirmation still required.');});}
 }catch(_){if(mounted)setState(()=>_message=releaseError(widget.language,null));}finally{if(mounted)setState(()=>_busy=false);}
 }
 @override Widget build(BuildContext context)=>Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(appBar:AppBar(title:Text(tr('تغيير البريد','Changer d’e-mail','Change email'))),body:ListView(padding:const EdgeInsets.all(20),children:[
 TextField(controller:_new,enabled:!_busy&&_target.isEmpty,keyboardType:TextInputType.emailAddress,decoration:InputDecoration(labelText:tr('البريد الجديد','Nouvel e-mail','New email'))),
 FilledButton(onPressed:_busy||_target.isNotEmpty?null:_start,child:Text(tr('طلب التغيير','Demander','Request change'))),
 if(_target.isNotEmpty)...[
 TextField(controller:_oldCode,enabled:!_busy&&!_oldVerified,keyboardType:TextInputType.number,maxLength:6,decoration:InputDecoration(labelText:tr('رمز البريد القديم','Code ancien e-mail','Old email code'))),
 OutlinedButton(onPressed:_busy||_oldVerified?null:()=>_verify(true),child:Text(tr('تأكيد القديم','Confirmer ancien','Verify old'))),
 TextField(controller:_newCode,enabled:!_busy&&!_newVerified,keyboardType:TextInputType.number,maxLength:6,decoration:InputDecoration(labelText:tr('رمز البريد الجديد','Code nouvel e-mail','New email code'))),
 FilledButton(onPressed:_busy||_newVerified?null:()=>_verify(false),child:Text(tr('تأكيد الجديد','Confirmer nouveau','Verify new'))),
 ],
 Text(_message),
 ])));
}
