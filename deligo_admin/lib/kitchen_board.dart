import 'package:flutter/material.dart';
import 'deligo_design.dart';

/// Kitchen view for the restaurant: three lanes on wide screens, tabs on phones.
/// Presentation only. Every action is one the existing backend already accepts.
class KitchenBoard extends StatelessWidget {
  const KitchenBoard({super.key,required this.language,required this.orders,
    required this.statusText,required this.onAdvance,required this.onDetails,this.now});
  final int language;
  final List<Map<String,dynamic>> orders;
  final String Function(Map<String,dynamic>) statusText;
  /// Null while loading, saving or offline, which disables every action.
  final Future<void> Function(Map<String,dynamic> order,String target,bool confirm,String label)? onAdvance;
  final void Function(Map<String,dynamic>) onDetails;
  final DateTime? now;

  String _t(String a,String f,String e)=>language==1?f:language==2?e:a;

  static DateTime? _time(Object? v)=>DateTime.tryParse(v?.toString()??'')?.toLocal();
  static int _byTime(Map<String,dynamic> a,Map<String,dynamic> b,String key){
    final x=_time(a[key]),y=_time(b[key]);
    if(x==null||y==null)return x==null?(y==null?0:1):-1;
    return x.compareTo(y);
  }
  static bool _handedOver(Map<String,dynamic> o)=>const ['test_in_progress','test_completed',
    'test_cancelled','test_ended_early'].contains(o['delivery_state']);

  /// New (oldest first), in the kitchen (nearest due first), waiting for pickup.
  static List<List<Map<String,dynamic>>> lanes(List<Map<String,dynamic>> orders)=>[
    orders.where((o)=>o['status']=='submitted').toList()..sort((a,b)=>_byTime(a,b,'created_at')),
    orders.where((o)=>o['status']=='accepted'||o['status']=='preparing').toList()
      ..sort((a,b)=>_byTime(a,b,'prep_due_at')),
    orders.where((o)=>o['status']=='ready'&&!_handedOver(o)).toList(),
  ];
  static bool isActive(Map<String,dynamic> o)=>lanes([o]).any((l)=>l.isNotEmpty);

  @override Widget build(BuildContext context){
    final groups=lanes(orders);
    final titles=[_t('جديدة','Nouvelles','New'),_t('قيد التحضير','En cuisine','In kitchen'),
      _t('جاهزة للاستلام','Prêtes','Ready')];
    Widget list(int i)=>Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(groups[i].isEmpty)Padding(padding:const EdgeInsets.all(24),child:Text(
        _t('لا توجد طلبات هنا','Aucune commande ici','No orders here'),textAlign:TextAlign.center,
        style:const TextStyle(color:deligoMuted))),
      for(final o in groups[i])_KitchenTicket(key:ValueKey('ticket-${o['id']}'),board:this,order:o),
    ]);
    return LayoutBuilder(builder:(context,c){
      if(c.maxWidth>=840){
        return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          for(var i=0;i<3;i++)...[
            if(i>0)const SizedBox(width:12),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Container(padding:const EdgeInsets.all(12),
                decoration:BoxDecoration(color:deligoMidnight,borderRadius:BorderRadius.circular(12)),
                child:Text('${titles[i]} (${groups[i].length})',
                  style:const TextStyle(color:Colors.white,fontSize:18,fontWeight:FontWeight.w700))),
              const SizedBox(height:8),list(i),
            ])),
          ],
        ]);
      }
      return DefaultTabController(length:3,child:Builder(builder:(context){
        final tabs=DefaultTabController.of(context);
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          TabBar(isScrollable:true,tabAlignment:TabAlignment.start,tabs:[
            for(var i=0;i<3;i++)Tab(height:56,text:'${titles[i]} (${groups[i].length})'),
          ]),
          const SizedBox(height:8),
          AnimatedBuilder(animation:tabs,builder:(_,child)=>list(tabs.index)),
        ]);
      }));
    });
  }
}

class _KitchenTicket extends StatelessWidget {
  const _KitchenTicket({super.key,required this.board,required this.order});
  final KitchenBoard board;
  final Map<String,dynamic> order;

  List<Map> _maps(Object? v)=>v is List?v.whereType<Map>().toList():const [];

  @override Widget build(BuildContext context){
    final t=board._t;
    final status=order['status'];
    final id=order['id'].toString();
    final now=board.now??DateTime.now();
    final created=KitchenBoard._time(order['created_at']);
    final due=KitchenBoard._time(order['prep_due_at']);
    final late=due!=null&&status!='ready'&&now.isAfter(due);
    final minutes=due?.difference(now).inMinutes.abs();
    final String? clock=status=='submitted'&&created!=null
      ? t('وصل منذ ${now.difference(created).inMinutes} د','Reçue il y a ${now.difference(created).inMinutes} min',
          'Received ${now.difference(created).inMinutes} min ago')
      : status!='ready'&&due!=null
        ? (late?t('متأخر $minutes د','En retard de $minutes min','$minutes min late')
               :t('باقي $minutes د','$minutes min restantes','$minutes min left'))
        : null;

    Widget button(String target,String label,{bool confirm=false})=>Padding(
      padding:const EdgeInsets.only(top:8),
      child:FilledButton(
        style:FilledButton.styleFrom(minimumSize:const Size.fromHeight(60),
          textStyle:const TextStyle(fontSize:18,fontWeight:FontWeight.w700)),
        onPressed:board.onAdvance==null?null:()=>board.onAdvance!(order,target,confirm,label),
        child:Text(label,textAlign:TextAlign.center)));

    return Padding(padding:const EdgeInsets.only(bottom:12),
      child:Material(color:Theme.of(context).colorScheme.surface,clipBehavior:Clip.antiAlias,
        shape:const _TicketShape(),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Container(color:status=='submitted'?deligoApricot:late?const Color(0xFFFEE4E2):const Color(0xFFEAECF0),
            padding:const EdgeInsets.fromLTRB(16,10,16,10),
            child:Wrap(alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,spacing:8,children:[
              Text('#${id.length>8?id.substring(0,8):id}',textDirection:TextDirection.ltr,
                style:const TextStyle(color:deligoMidnight,fontSize:28,fontWeight:FontWeight.w700,
                  fontFeatures:[FontFeature.tabularFigures()])),
              if(clock!=null)Row(mainAxisSize:MainAxisSize.min,children:[
                Icon(late?Icons.warning_amber_rounded:Icons.schedule,size:20,color:late?deligoError:deligoMidnight),
                const SizedBox(width:4),
                Text(clock,style:TextStyle(fontWeight:FontWeight.w700,color:late?deligoError:deligoMidnight)),
              ]),
            ])),
          Padding(padding:const EdgeInsets.fromLTRB(16,12,16,16),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(board.statusText(order),style:const TextStyle(fontWeight:FontWeight.w700)),
              const Divider(height:20),
              for(final item in _maps(order['items']))Padding(padding:const EdgeInsets.only(bottom:8),
                child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  SizedBox(width:44,child:Text('${item['qty']}×',textDirection:TextDirection.ltr,
                    style:const TextStyle(fontSize:20,fontWeight:FontWeight.w700))),
                  Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text('${item['name']}',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w700)),
                    for(final extra in _maps(item['addons']))Text('+ ${extra['name']}',style:const TextStyle(fontSize:15)),
                  ])),
                ])),
              Row(children:[
                Expanded(child:Text('${order['total_dzd']} DZD',style:const TextStyle(fontWeight:FontWeight.w700))),
                TextButton(onPressed:()=>board.onDetails(order),child:Text(t('التفاصيل','Détails','Details'))),
              ]),
              if(status=='submitted')...[
                button('accepted',t('قبول الطلب','Accepter','Accept order')),
                const SizedBox(height:4),
                TextButton(
                  style:TextButton.styleFrom(foregroundColor:deligoError),
                  onPressed:board.onAdvance==null?null:()=>board.onAdvance!(order,'rejected',true,
                    t('رفض الطلب','Refuser','Decline')),
                  child:Text(t('رفض الطلب','Refuser','Decline'))),
              ],
              if(status=='accepted')button('preparing',t('بدء التحضير','Préparer','Start preparing')),
              if(status=='preparing')button('ready',t('جاهز، استدعِ السائق','Prête, appeler le chauffeur','Ready, request driver'),confirm:true),
            ])),
        ])));
  }
}

/// Order-slip outline with the diagonal cut taken from the Deligo "D".
class _TicketShape extends ShapeBorder {
  const _TicketShape();
  @override EdgeInsetsGeometry get dimensions=>EdgeInsets.zero;
  @override Path getOuterPath(Rect r,{TextDirection? textDirection}){
    const cut=18.0;
    final rtl=textDirection==TextDirection.rtl;
    final path=Path()..moveTo(r.left+(rtl?cut:0),r.top)..lineTo(r.right-(rtl?0:cut),r.top);
    if(!rtl)path.lineTo(r.right,r.top+cut);
    path..lineTo(r.right,r.bottom)..lineTo(r.left,r.bottom);
    if(rtl)path.lineTo(r.left,r.top+cut);
    return path..close();
  }
  @override Path getInnerPath(Rect rect,{TextDirection? textDirection})=>getOuterPath(rect,textDirection:textDirection);
  @override void paint(Canvas canvas,Rect rect,{TextDirection? textDirection}){
    canvas.drawPath(getOuterPath(rect,textDirection:textDirection),
      Paint()..style=PaintingStyle.stroke..color=deligoLine);
  }
  @override ShapeBorder scale(double t)=>this;
}
