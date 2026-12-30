import 'dart:async';
import 'package:flutter/material.dart';
import 'release_common.dart';
import 'special_services.dart';

/// Foreground-only refresh. Existing push registration stays mounted.
class SpecialInbox extends StatefulWidget {
  const SpecialInbox({super.key, required this.language});
  final int language;
  @override State<SpecialInbox> createState() => _SpecialInboxState();
}
class _SpecialInboxState extends State<SpecialInbox> with WidgetsBindingObserver {
  Timer? _timer;
  bool _busy=false, _failed=false;
  int _count=0;
  String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
  @override void initState(){super.initState(); WidgetsBinding.instance.addObserver(this); _refresh();
    _timer=Timer.periodic(const Duration(seconds:15),(_){
      final state=WidgetsBinding.instance.lifecycleState;
      if(state==null||state==AppLifecycleState.resumed)unawaited(_refresh());
    });
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed)unawaited(_refresh());}
  @override void dispose(){_timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  Future<void> _refresh()async{
    if(!mounted||_busy)return;_busy=true;
    try {
      final data=releaseMap(await releaseRpc('deligo_special_feed',{'p_role':'driver'}));
      if(data['allowed']!=true)throw StateError('denied');
      final n=releaseRows(data['jobs']).where((j)=>['offered','assigned','accepted','in_progress'].contains(j['status'])).length;
      if(mounted)setState((){_count=n;_failed=false;});
    }catch(_){if(mounted)setState(()=>_failed=true);}finally{_busy=false;}
  }
  @override Widget build(BuildContext context)=>_count==0?const SizedBox.shrink():Card(child:ListTile(
    minTileHeight:64, leading:const Icon(Icons.work_outline),
    title:Text(tr('طلبات الخدمات','Demandes de services','Service requests')),
    subtitle:Text(_failed?tr('تعذر التحديث','Actualisation impossible','Refresh unavailable'):
      tr('$_count طلب متاح أو نشط','$_count disponible(s) ou active(s)','$_count available or active')),
    trailing:const Icon(Icons.chevron_right),
    onTap:()async{await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>SpecialServicesPage(language:widget.language,role:'driver',showRequests:true)));if(mounted)await _refresh();},
  ));
}
