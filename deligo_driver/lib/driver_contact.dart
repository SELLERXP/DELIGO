import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A contact number is not taken from auth metadata. The driver actively
/// chooses whether to share a number with the currently assigned rider.
class DriverContactButton extends StatefulWidget{
  const DriverContactButton({super.key,required this.language});
  final int language;
  @override State<DriverContactButton> createState()=>_DriverContactButtonState();
}
class _DriverContactButtonState extends State<DriverContactButton>{
  bool _open=false;
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  Future<void> _edit()async{
    if(_open)return;
    setState(()=>_open=true);
    try{
      final client=Supabase.instance.client;
      final owner=client.auth.currentUser?.id;
      if(owner==null)return;
      final value=await client.rpc('deligo_driver_get_contact').timeout(const Duration(seconds:12));
      if(!mounted||client.auth.currentUser?.id!=owner)return;
      if(value is! Map||value['result']!='ok')throw StateError('contact_unavailable');
      final phone=value['phone'];
      await showDialog<void>(context:context,builder:(ctx)=>Directionality(
        textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,
        child:_ContactDialog(language:widget.language,owner:owner,phone:phone is String?phone:null),
      ));
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
        tr('تعذر تحميل إعدادات التواصل. حاول مجددًا.','Paramètres de contact indisponibles.','Contact settings unavailable. Try again.'))));
    }finally{if(mounted)setState(()=>_open=false);}
  }
  @override Widget build(BuildContext context)=>OutlinedButton.icon(
    onPressed:_open?null:_edit,icon:const Icon(Icons.phone_outlined),
    label:Text(tr('رقم التواصل مع الزبون','Téléphone de contact','Contact phone')),
  );
}
class _ContactDialog extends StatefulWidget{
  const _ContactDialog({required this.language,required this.owner,required this.phone});
  final int language;
  final String owner;
  final String? phone;
  @override State<_ContactDialog> createState()=>_ContactDialogState();
}
class _ContactDialogState extends State<_ContactDialog>{
  late final _text=TextEditingController(text:widget.phone??'');
  bool _saving=false;
  String? _error;
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  Future<void> _save({bool remove=false})async{
    if(_saving)return;
    final client=Supabase.instance.client;
    if(client.auth.currentUser?.id!=widget.owner)return;
    String? number;
    if(!remove){
      number=_text.text.trim().replaceAll(RegExp(r'[\s()-]'),'');
      if(RegExp(r'^0[567][0-9]{8}$').hasMatch(number))number='+213${number.substring(1)}';
      if(!RegExp(r'^\+213[567][0-9]{8}$').hasMatch(number)){
        setState(()=>_error=tr('أدخل رقم هاتف جزائري صالحًا.','Saisissez un numéro algérien valide.','Enter a valid Algerian mobile number.'));
        return;
      }
    }
    setState((){_saving=true;_error=null;});
    try{
      final result=await client.rpc('deligo_driver_set_contact',params:{'p_phone':number}).timeout(const Duration(seconds:12));
      if(!mounted)return;
      if(result!='updated'||client.auth.currentUser?.id!=widget.owner)throw StateError('contact_update');
      setState(()=>_saving=false);
      Navigator.of(context).pop();
    }catch(_){
      if(mounted)setState(()=>_error=tr('تعذر تأكيد الحفظ. أعد فتح الإعدادات للتحقق.',
          'Enregistrement non confirmé. Rouvrez les paramètres.',
          'Save not confirmed. Reopen settings to verify.'));
    }finally{if(mounted)setState(()=>_saving=false);}
  }
  @override void dispose(){_text.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>PopScope(canPop:!_saving,child:AlertDialog(
    scrollable:true,
    title:Text(tr('رقم التواصل','Téléphone de contact','Contact phone')),
    content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(tr('أدخل رقمًا تملكه وتوافق على مشاركته مع الزبون بعد قبول طلبه وحتى انتهاء الرحلة. الرقم غير متحقق منه. يمكنك حذف المشاركة. للاختبار فقط.',
        'Saisissez votre propre numéro. Il sera visible par le passager assigné pendant la course uniquement. Non vérifié. Supprimable. Test seulement.',
        'Enter your own number. It is shared only with the assigned rider during an active ride. Unverified; can be removed. Test only.')),
      const SizedBox(height:12),
      TextField(controller:_text,enabled:!_saving,keyboardType:TextInputType.phone,
        maxLength:32,textDirection:TextDirection.ltr,
        decoration:const InputDecoration(hintText:'05XXXXXXXX / +2135XXXXXXXX',border:OutlineInputBorder())),
      if(_error!=null)Text(_error!,style:const TextStyle(color:Color(0xFF9C382C))),
      if(_saving)const LinearProgressIndicator(),
    ]),
    actions:[
      TextButton(onPressed:_saving?null:()=>Navigator.pop(context),child:Text(tr('إغلاق','Fermer','Close'))),
      if(widget.phone!=null)TextButton(onPressed:_saving?null:()=>_save(remove:true),
        child:Text(tr('حذف الرقم','Supprimer','Remove'))),
      FilledButton(onPressed:_saving?null:()=>_save(),
        child:Text(tr('حفظ ومشاركة','Enregistrer et partager','Save and share'))),
    ],
  ));
}
