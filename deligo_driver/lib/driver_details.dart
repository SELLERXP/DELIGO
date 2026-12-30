import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class DriverDetailsButton extends StatelessWidget{
  const DriverDetailsButton({super.key,required this.language});
  final int language;
  String tr(String ar,String fr,String en)=>[ar,fr,en][language];
  @override Widget build(BuildContext context)=>OutlinedButton.icon(
    icon:const Icon(Icons.badge_outlined),
    label:Text(tr('صورتي وبيانات السيارة والتقييم','Photo, véhicule et note','Photo, vehicle and rating')),
    onPressed:(){
      final owner=Supabase.instance.client.auth.currentUser?.id;
      if(owner==null)return;
      showDialog<void>(context:context,builder:(ctx)=>Directionality(
        textDirection:language==0?TextDirection.rtl:TextDirection.ltr,
        child:_DriverDetails(owner:owner,language:language),
      ));
    });
}
class _DriverDetails extends StatefulWidget{
  const _DriverDetails({required this.owner,required this.language});
  final String owner;final int language;
  @override State<_DriverDetails> createState()=>_DriverDetailsState();
}
class _DriverDetailsState extends State<_DriverDetails>{
  final _client=Supabase.instance.client;
  final _model=TextEditingController(),_color=TextEditingController(),_plate=TextEditingController();
  Uint8List? _photo;
  MemoryImage? _provider;
  bool _busy=true,_loaded=false,_newPhoto=false;
  int _count=0;num? _average;String? _notice;
  bool get _owner=>_client.auth.currentUser?.id==widget.owner;
  String tr(String ar,String fr,String en)=>[ar,fr,en][widget.language];
  @override void initState(){super.initState();_load();}
  void _image(Uint8List? bytes,{bool chosen=false}){
    _provider?.evict();_photo=bytes;_provider=bytes==null?null:MemoryImage(bytes);_newPhoto=chosen;
  }
  Future<void> _load()async{
    if(!mounted||!_owner)return;
    setState(()=>_busy=true);
    try{
      final data=await _client.rpc('deligo_driver_get_card').timeout(const Duration(seconds:12));
      if(!mounted||!_owner)return;
      if(data is! Map||data['result']!='ok')throw const FormatException('card');
      Uint8List? image;
      final raw=data['photo'];
      if(raw is String&&raw.length<=220000){
        final bytes=base64Decode(raw.replaceAll(RegExp(r'\s'),''));
        if(bytes.length<=160000)image=bytes;
      }
      setState((){
        _loaded=true;_model.text=data['vehicle_model'] as String? ?? '';
        _color.text=data['vehicle_color'] as String? ?? '';_plate.text=data['vehicle_plate'] as String? ?? '';
        _count=data['rating_count'] is num?(data['rating_count'] as num).toInt():0;
        _average=data['rating_average'] is num?data['rating_average'] as num:null;
        _image(image);
      });
    }catch(_){if(mounted)setState(()=>_notice=tr('تعذر تحميل البيانات.','Chargement impossible.','Unable to load details.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<Uint8List> _thumbnail(XFile file)async{
    if(await file.length()>5*1024*1024)throw const FormatException('image size');
    final buffer=await ui.ImmutableBuffer.fromUint8List(await file.readAsBytes());
    try{
      final descriptor=await ui.ImageDescriptor.encoded(buffer);
      try{
        final scale=192/(descriptor.width>descriptor.height?descriptor.width:descriptor.height);
        final w=(descriptor.width*(scale<1?scale:1)).round().clamp(1,192).toInt();
        final h=(descriptor.height*(scale<1?scale:1)).round().clamp(1,192).toInt();
        final codec=await descriptor.instantiateCodec(targetWidth:w,targetHeight:h);
        try{
          final frame=await codec.getNextFrame();
          try{
            final png=await frame.image.toByteData(format:ui.ImageByteFormat.png);
            if(png==null||png.lengthInBytes>160000)throw const FormatException('thumbnail size');
            return png.buffer.asUint8List(png.offsetInBytes,png.lengthInBytes);
          }finally{frame.image.dispose();}
        }finally{codec.dispose();}
      }finally{descriptor.dispose();}
    }finally{buffer.dispose();}
  }
  Future<void> _choose()async{
    if(_busy||!_loaded)return;
    setState((){_busy=true;_notice=null;});
    try{
      final file=await ImagePicker().pickImage(source:ImageSource.gallery,maxWidth:512,maxHeight:512,imageQuality:80,requestFullMetadata:false);
      if(file==null)return;
      final bytes=await _thumbnail(file);
      if(mounted&&_owner)setState(()=>_image(bytes,chosen:true));
    }catch(_){if(mounted)setState(()=>_notice=tr('تعذر اختيار الصورة. اختر صورة أخرى.','Image indisponible. Essayez une autre.','Could not select image. Try another.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _save(String function,Map<String,dynamic> params)async{
    if(_busy||!_loaded||!_owner)return;
    setState((){_busy=true;_notice=null;});
    try{
      final result=await _client.rpc(function,params:params).timeout(const Duration(seconds:15));
      if(!mounted||!_owner)return;
      if(result!='updated')throw const FormatException('save');
      setState(()=>_notice=tr('تم الحفظ.','Enregistré.','Saved.'));
      await _load();
    }catch(_){if(mounted)setState(()=>_notice=tr('تعذر تأكيد الحفظ. أعد فتح الإعدادات للتحقق.',
      'Enregistrement non confirmé. Rouvrez les paramètres.','Save unconfirmed. Reopen settings to verify.'));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _vehicle({bool remove=false})async{
    final m=_model.text.trim(),c=_color.text.trim(),p=_plate.text.trim();
    if(!remove&&(m.length<2||c.length<2||p.length<3)){
      setState(()=>_notice=tr('أكمل بيانات السيارة.','Complétez le véhicule.','Complete vehicle details.'));return;
    }
    await _save('deligo_driver_set_vehicle',{'p_model':remove?null:m,'p_color':remove?null:c,'p_plate':remove?null:p});
  }
  Widget _field(TextEditingController controller,String label,int limit)=>TextField(
    controller:controller,enabled:!_busy&&_loaded,maxLength:limit,
    decoration:InputDecoration(labelText:label,border:const OutlineInputBorder(),counterText:''));
  @override void dispose(){_provider?.evict();_model.dispose();_color.dispose();_plate.dispose();super.dispose();}
  @override Widget build(BuildContext context)=>AlertDialog(scrollable:true,
    title:Text(tr('بطاقة السائق','Carte chauffeur','Driver card')),
    content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(_busy)const LinearProgressIndicator(),
      Center(child:CircleAvatar(radius:48,backgroundColor:const Color(0xFFE5F2EC),foregroundImage:_provider,
        onForegroundImageError:_provider==null?null:(_,__){},child:const Icon(Icons.person_outline,size:44,color:Color(0xFF075F54)))),
      const SizedBox(height:8),
      Center(child:Text(_count==0?tr('لا توجد تقييمات بعد','Aucune note','No ratings yet'):'★ ${_average?.toStringAsFixed(1)??"—"}  ($_count)')),
      Text(tr('تُشارك الصورة المصغّرة وبيانات السيارة التي تحفظها مع الزبون المعيّن فقط أثناء الطلب. البيانات غير موثقة، للتجربة.',
        'Photo miniature et véhicule visibles uniquement par le passager assigné. Données non vérifiées, test.',
        'Saved thumbnail and vehicle shown only to the assigned rider while active. Unverified, test only.'),style:const TextStyle(fontSize:12)),
      OutlinedButton.icon(onPressed:_busy||!_loaded?null:_choose,icon:const Icon(Icons.photo_library_outlined),
        label:Text(tr('اختر صورتي','Choisir ma photo','Choose my photo'))),
      if(_newPhoto&&_photo!=null)FilledButton(onPressed:_busy?null:()=>_save('deligo_driver_set_photo',{'p_png':base64Encode(_photo!)}),
        child:Text(tr('حفظ ومشاركة الصورة','Enregistrer et partager','Save and share photo'))),
      if(_photo!=null)TextButton(onPressed:_busy?null:()=>_save('deligo_driver_set_photo',{'p_png':null}),
        child:Text(tr('حذف الصورة','Supprimer la photo','Remove photo'))),
      const Divider(),
      _field(_model,tr('نوع / طراز السيارة','Modèle du véhicule','Vehicle model'),60),const SizedBox(height:8),
      _field(_color,tr('اللون','Couleur','Color'),30),const SizedBox(height:8),
      _field(_plate,tr('رقم اللوحة','Immatriculation','Registration plate'),24),
      const SizedBox(height:8),
      FilledButton(onPressed:_busy||!_loaded?null:()=>_vehicle(),child:Text(tr('حفظ ومشاركة السيارة','Enregistrer le véhicule','Save and share vehicle'))),
      TextButton(onPressed:_busy||!_loaded?null:()=>_vehicle(remove:true),child:Text(tr('حذف بيانات السيارة','Supprimer le véhicule','Remove vehicle details'))),
      if(_notice!=null)Text(_notice!,style:const TextStyle(fontSize:13)),
    ]),
    actions:[
      TextButton(onPressed:_busy?null:_load,child:Text(tr('تحديث','Actualiser','Refresh'))),
      TextButton(onPressed:_busy?null:()=>Navigator.pop(context),child:Text(tr('إغلاق','Fermer','Close'))),
    ],
  );
}
