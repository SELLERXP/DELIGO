import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'deligo_design.dart';
import 'map_appearance.dart';

/// Overview only: no GPS permission request and no invented location marker.
/// The existing booking/dispatch map remains the interactive source of truth.
class FlowMapPreview extends StatefulWidget {
  const FlowMapPreview({super.key,required this.language,required this.onOpen,
    required this.apiKey,this.point,this.dark=false});
  final int language;
  final VoidCallback onOpen;
  final String apiKey;
  final LatLng? point;
  final bool dark;
  @override State<FlowMapPreview> createState()=>_FlowMapPreviewState();
}
class _FlowMapPreviewState extends State<FlowMapPreview>{
  bool _failed=false;
  @override Widget build(BuildContext context){
    final point=widget.point;
    final label=['فتح الخريطة','Ouvrir la carte','Open map'][widget.language];
    return Material(color:widget.dark?deligoMidnight:Colors.white,
      borderRadius:BorderRadius.circular(18),clipBehavior:Clip.antiAlias,
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        SizedBox(height:widget.dark?182:112,child:Stack(fit:StackFit.expand,children:[
          if(!_failed)IgnorePointer(child:FlutterMap(
            key:ValueKey('flow-map-${point?.latitude}-${point?.longitude}'),
            options:MapOptions(initialCenter:point??const LatLng(28.5,2.6),
              initialZoom:point==null?4.5:14,interactionOptions:const InteractionOptions(flags:InteractiveFlag.none)),
            children:[deligoTileLayer(geoapifyKey:widget.apiKey,packageName:'com.deligo.deligo_driver',
              bright:!widget.dark,preferredStyle:widget.dark?DeligoMapStyle.dark:null,onError:(){if(mounted) WidgetsBinding.instance.addPostFrameCallback((_) {if(mounted)setState(()=>_failed=true);});}),
              if(point!=null)MarkerLayer(markers:[Marker(point:point,width:38,height:38,
                child:const Icon(Icons.location_on,color:deligoGreen,size:38))])],
          ))else const Center(child:Icon(Icons.map_outlined,size:48,color:deligoMuted)),
          PositionedDirectional(end:10,bottom:10,child:FilledButton.icon(
            onPressed:widget.onOpen,icon:const Icon(Icons.map_outlined,size:17),
            label:Text(label),style:FilledButton.styleFrom(minimumSize:const Size(0,42)))),
        ])),
        DeligoMapAttribution(language:widget.language,bright:!widget.dark,preferredStyle:widget.dark?DeligoMapStyle.dark:null),
      ]),
    );
  }
}
