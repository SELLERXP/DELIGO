import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class RiderPinButton extends StatelessWidget{
  const RiderPinButton({super.key,required this.assignmentId,required this.language});
  final String assignmentId;final int language;
  @override Widget build(BuildContext context)=>OutlinedButton.icon(
    onPressed:()=>showDialog<void>(context:context,builder:(_)=>_RiderPinDialog(assignmentId:assignmentId,language:language)),
    icon:const Icon(Icons.lock_outline),label:Text(['رمز بدء الرحلة (اختياري)','Code de départ (facultatif)','Start PIN (optional)'][language]));
}
class _RiderPinDialog extends StatefulWidget{
  const _RiderPinDialog({required this.assignmentId,required this.language});
  final String assignmentId;final int language;
  @override State<_RiderPinDialog> createState()=>_RiderPinDialogState();
}
class _RiderPinDialogState extends State<_RiderPinDialog>{
  bool busy=true,disabled=false,error=false;String? pin;
  late final owner=Supabase.instance.client.auth.currentUser?.id;
  String t(String a,String f,String e)=>[a,f,e][widget.language];
  @override void initState(){super.initState();load(false);}
  Future<void> load(bool enable)async{
    if(owner==null||owner!=Supabase.instance.client.auth.currentUser?.id)return;
    setState((){busy=true;error=false;disabled=false;pin=null;});
    try{
      final r=await Supabase.instance.client.rpc(enable?'deligo_rider_enable_pickup_pin':'deligo_rider_pickup_pin',
        params:{'p_assignment':widget.assignmentId}).timeout(const Duration(seconds:12));
      if(!mounted||owner!=Supabase.instance.client.auth.currentUser?.id)return;
      if(r is Map&&r['result']=='enabled'&&r['pin'] is String&&RegExp(r'^[0-9]{6}$').hasMatch(r['pin'] as String)){setState(()=>pin=r['pin'] as String);}
      else if(r is Map&&r['result']=='disabled'){setState(()=>disabled=true);}
      else{setState(()=>error=true);}
    }catch(_){if(mounted)setState(()=>error=true);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(t('رمز بدء الرحلة','Code de départ','Start PIN')),
    content:Column(mainAxisSize:MainAxisSize.min,children:[
      if(busy)const LinearProgressIndicator()
      else if(pin!=null&&owner==Supabase.instance.client.auth.currentUser?.id)...[
        Text(pin!,textDirection:TextDirection.ltr,style:const TextStyle(fontSize:32,fontWeight:FontWeight.bold,letterSpacing:5)),
        Text(t('أعط الرمز للسائق عند صعودك فقط.','Communiquez le code uniquement en montant.','Give the PIN to the driver only when boarding.')),
      ]else if(disabled)Text(t('إذا فعّلت الرمز، لن تبدأ هذه الرحلة إلا بعد إدخاله من طرف السائق.','Une fois activé, le chauffeur doit saisir le code pour démarrer.','Once enabled, the driver must enter the PIN to start this ride.'))
      else if(error)Text(t('تعذر تأكيد الرمز. حدّث حالة الرحلة.','Code non confirmé. Actualisez la course.','PIN not confirmed. Refresh the ride.')),
    ]),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إغلاق','Fermer','Close'))),
      if(disabled&&!busy)FilledButton(onPressed:()=>load(true),child:Text(t('تفعيل لهذه الرحلة','Activer pour cette course','Enable for this ride'))),
      if(error&&!busy)TextButton(onPressed:()=>load(false),child:Text(t('إعادة المحاولة','Réessayer','Retry')))]);
}

Future<String?> askStartPin(BuildContext context,String assignmentId,int language)async{
  String t(String a,String f,String e)=>[a,f,e][language];
  final client=Supabase.instance.client,owner=Supabase.instance.client.auth.currentUser?.id;
  if(owner==null)return null;
  try{
    final r=await client.rpc('deligo_driver_pickup_pin_required',params:{'p_assignment':assignmentId}).timeout(const Duration(seconds:12));
    if(!context.mounted||owner!=client.auth.currentUser?.id)return null;
    if(r is! Map||r['result']!='ok'||r['required'] is! bool)throw const FormatException('pin');
    return await showDialog<String>(context:context,builder:(_)=>_DriverPinDialog(requiredPin:r['required'] as bool,language:language));
  }catch(_){
    if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(t('تعذر تأكيد رمز الرحلة','Code non confirmé','Could not verify PIN requirement'))));
    return null;
  }
}
class _DriverPinDialog extends StatefulWidget{
  const _DriverPinDialog({required this.requiredPin,required this.language});
  final bool requiredPin;final int language;
  @override State<_DriverPinDialog> createState()=>_DriverPinDialogState();
}
class _DriverPinDialogState extends State<_DriverPinDialog>{
  String value='';
  String t(String a,String f,String e)=>[a,f,e][widget.language];
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(t('بدء الرحلة','Démarrer la course','Start ride')),
    content:widget.requiredPin?TextField(keyboardType:TextInputType.number,textDirection:TextDirection.ltr,
      inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(6)],maxLength:6,obscureText:true,
      autofocus:true,onChanged:(v)=>setState(()=>value=v),decoration:InputDecoration(labelText:t('رمز الزبون المكون من 6 أرقام','Code passager à 6 chiffres','Rider’s 6-digit PIN')))
      :Text(t('هل تؤكد بدء الرحلة التجريبية؟','Confirmer le départ de test ?','Confirm start of test ride?')),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:Text(t('إلغاء','Annuler','Cancel'))),
      FilledButton(onPressed:widget.requiredPin&&value.length!=6?null:()=>Navigator.pop(context,value),child:Text(t('تأكيد','Confirmer','Confirm')))]);
}
