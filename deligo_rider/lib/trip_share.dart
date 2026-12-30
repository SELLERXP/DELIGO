import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ride_history_service.dart';

class TripShareButton extends StatelessWidget{
  const TripShareButton({super.key,required this.item,required this.language});
  final RiderHistoryItem item;final int language;
  String t(String a,String f,String e)=>[a,f,e][language];
  Future<void> copy(BuildContext context)async{
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:Text(t('نسخ معلومات الرحلة','Copier les détails','Copy trip details')),
      content:Text(t('تحتوي على نقطتي الرحلة ومعرفها. شاركها فقط مع شخص تثق به. ليست مشاركة حية أو خدمة طوارئ.','Contient les deux points et l’identifiant. Partagez uniquement avec une personne de confiance. Ni suivi en direct ni service d’urgence.','Includes trip endpoints and ID. Share only with someone you trust. Not live tracking or an emergency service.')),
      actions:[TextButton(onPressed:()=>Navigator.pop(c,false),child:Text(t('إلغاء','Annuler','Cancel'))),FilledButton(onPressed:()=>Navigator.pop(c,true),child:Text(t('نسخ','Copier','Copy')))]));
    if(ok!=true||!context.mounted)return;
    try{
      await Clipboard.setData(ClipboardData(text:'Deligo (test)\n${item.id}\n${t('الانطلاق','Départ','Pickup')}: https://www.openstreetmap.org/?mlat=${item.pickupLat}&mlon=${item.pickupLon}#map=16/${item.pickupLat}/${item.pickupLon}\n${t('الوجهة','Destination','Destination')}: https://www.openstreetmap.org/?mlat=${item.destinationLat}&mlon=${item.destinationLon}#map=16/${item.destinationLat}/${item.destinationLon}'));
      if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(t('تم النسخ','Copié','Copied'))));
    }catch(_){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(t('تعذر النسخ','Copie impossible','Copy failed'))));}
  }
  @override Widget build(BuildContext context)=>OutlinedButton.icon(onPressed:()=>copy(context),icon:const Icon(Icons.copy_outlined),label:Text(t('نسخ تفاصيل الرحلة','Copier la course','Copy trip details')));
}
