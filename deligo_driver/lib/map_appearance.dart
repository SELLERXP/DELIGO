import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:url_launcher/url_launcher.dart';

/// OpenFreeMap uses public vector tiles. No Geoapify tile key or Google billing.
enum DeligoMapStyle { liberty, bright, positron, dark }
/// One explicit in-app choice for all maps in the running app. No location
/// permission, camera, routing or GPS state is touched.
final deligoSelectedMapStyle = ValueNotifier<DeligoMapStyle?>(null);
String deligoMapStyleUrl({bool bright = false, DeligoMapStyle? style}) =>
    'https://tiles.openfreemap.org/styles/${(style ?? (bright ? DeligoMapStyle.bright : DeligoMapStyle.liberty)).name}';
String deligoMapStyleName(DeligoMapStyle style,int language)=> (switch(style){
  DeligoMapStyle.liberty=>['طرق ومعالم','Rues et lieux','Streets & places'],
  DeligoMapStyle.bright=>['تفاصيل وألوان','Détails et couleurs','Detailed color'],
  DeligoMapStyle.positron=>['هادئة وبسيطة','Carte épurée','Minimal map'],
  DeligoMapStyle.dark=>['ليلية (تجريبية)','Nuit (test)','Night (test)'],
})[language.clamp(0,2).toInt()];

String deligoMapLoadCode(Object error) {
  final type = error.runtimeType.toString().toLowerCase();
  final status = RegExp(
    r'\b(?:http(?:\s+status)?|status(?:\s*code)?)\s*[:=]?\s*([45][0-9]{2})\b',
    caseSensitive: false,
  ).firstMatch(error.toString())?.group(1);
  if (status != null) return 'HTTP $status';
  if (type.contains('timeout')) return 'TIMEOUT';
  if (type.contains('handshake') || type.contains('tls')) return 'TLS';
  if (type.contains('socket') || type.contains('client') ||
      type.contains('network')) return 'NETWORK';
  if (type.contains('format')) return 'STYLE FORMAT';
  return 'STYLE LOAD';
}

/// A disposable loaded basemap. The optional scope permits deterministic
/// offline widget tests without replacing the real FlutterMap, its markers,
/// or its address-selection callbacks.
class DeligoLoadedMapLayer {
  const DeligoLoadedMapLayer({required this.layer, this.dispose});
  final Widget layer;
  final VoidCallback? dispose;
}

typedef DeligoMapLoader = Future<DeligoLoadedMapLayer> Function(bool bright);

class DeligoMapLoaderScope extends InheritedWidget {
  const DeligoMapLoaderScope({super.key, required this.loader, required super.child});
  final DeligoMapLoader loader;

  static DeligoMapLoader of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeligoMapLoaderScope>()?.loader ??
      _loadOpenFreeMap;

  @override
  bool updateShouldNotify(DeligoMapLoaderScope oldWidget) => oldWidget.loader != loader;
}

Future<DeligoLoadedMapLayer> _loadOpenFreeMap(bool bright) =>
    _loadNamedOpenFreeMap(bright ? DeligoMapStyle.bright : DeligoMapStyle.liberty);
Future<DeligoLoadedMapLayer> _loadNamedOpenFreeMap(DeligoMapStyle selection) async {
  final style = await vt.StyleReader(uri: deligoMapStyleUrl(style: selection)).read();
  try {
    return DeligoLoadedMapLayer(
      layer: vt.VectorTileLayer(
        theme: style.theme,
        tileProviders: style.providers,
        rasterSources: style.rasterSources,
        sprites: style.sprites,
        glyphs: style.glyphs,
      ),
      dispose: style.dispose,
    );
  } catch (_) {
    style.dispose();
    rethrow;
  }
}

/// The camera and overlays are still normal FlutterMap widgets. Only the
/// basemap loader can be supplied by a test or another explicit environment.
Widget deligoTileLayer({
  required String geoapifyKey,
  required String packageName,
  required VoidCallback onError,
  bool bright = false,
  DeligoMapStyle? preferredStyle,
  int revision = 0,
  ValueChanged<String>? onDiagnostic,
}) => ValueListenableBuilder<DeligoMapStyle?>(
  valueListenable: deligoSelectedMapStyle,
  builder: (context, selected, _) {
    final selection=selected ?? preferredStyle ?? (bright?DeligoMapStyle.bright:DeligoMapStyle.liberty);
    final testScope=context.dependOnInheritedWidgetOfExactType<DeligoMapLoaderScope>();
    return _DeligoVectorLayer(
      key: ValueKey('openfreemap-${selection.name}-$revision'),
      bright: selection==DeligoMapStyle.bright,
      loader: testScope?.loader ?? ((_) => _loadNamedOpenFreeMap(selection)),
      onError:(){
        if(selection==DeligoMapStyle.dark&&testScope==null&&deligoSelectedMapStyle.value==DeligoMapStyle.dark){
          WidgetsBinding.instance.addPostFrameCallback((_){
            if(deligoSelectedMapStyle.value==DeligoMapStyle.dark){
              deligoSelectedMapStyle.value=DeligoMapStyle.liberty;
            }
          });
          return;
        }
        onError();
      },onDiagnostic:onDiagnostic,
    );
  },
);

class _DeligoVectorLayer extends StatefulWidget {
  const _DeligoVectorLayer({
    super.key,
    required this.bright,
    required this.loader,
    required this.onError,
    this.onDiagnostic,
  });
  final bool bright;
  final DeligoMapLoader loader;
  final VoidCallback onError;
  final ValueChanged<String>? onDiagnostic;

  @override
  State<_DeligoVectorLayer> createState() => _DeligoVectorLayerState();
}

class _DeligoVectorLayerState extends State<_DeligoVectorLayer> {
  Widget? _layer;
  VoidCallback? _releaseStyle;
  Timer? _deadline;
  String? _error;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _deadline = Timer(const Duration(seconds: 30), () => _reportFailure('TIMEOUT'));
    unawaited(_load());
  }

  void _reportFailure(String code) {
    if (!mounted || _finished) return;
    _finished = true;
    _deadline?.cancel();
    debugPrint('DELIGO_OPENFREEMAP_ERROR $code');
    setState(() => _error = code);
    widget.onDiagnostic?.call(code);
    widget.onError();
  }

  Future<void> _load() async {
    try {
      final loaded = await widget.loader(widget.bright);
      // A request arriving after timeout or disposal cannot replace this
      // instance or leak the style resources.
      if (!mounted || _finished) {
        loaded.dispose?.call();
        return;
      }
      _finished = true;
      _deadline?.cancel();
      _releaseStyle = loaded.dispose;
      setState(() {
        _layer = loaded.layer;
        _error = null;
      });
    } catch (error) {
      _reportFailure(deligoMapLoadCode(error));
    }
  }

  @override
  void dispose() {
    _finished = true;
    _deadline?.cancel();
    _releaseStyle?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layer = _layer;
    if (layer != null) return layer;
    // Static loading state: the rest of the UI remains usable and does not
    // schedule an endless animation when the network cannot answer.
    return IgnorePointer(
      child: ColoredBox(
        color: const Color(0xFFE7EFEA),
        child: Center(
          child: Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_error != null) ...[
                    const Icon(Icons.map_outlined, color: Color(0xFF9C382C)),
                    const SizedBox(height: 6),
                    Text('OpenFreeMap • $_error'),
                  ] else ...[
                    const Icon(Icons.hourglass_top_rounded, color: Color(0xFF075443)),
                    const SizedBox(height: 8),
                    const Text('OpenFreeMap • …'),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String deligoTileError(int language) => [
  'تعذر تحميل الخريطة الجديدة. اضغط إعادة التحميل أو اختر النمط الآخر.',
  'Carte indisponible. Rechargez ou changez le style.',
  'Map unavailable. Reload or switch the style.',
][language.clamp(0, 2).toInt()];

class DeligoMapAttribution extends StatelessWidget {
  const DeligoMapAttribution({
    super.key,
    this.language = 0,
    this.bright = false,
    this.preferredStyle,
    this.diagnostic,
    this.onRetry,
    this.onToggleStyle,
  });
  final int language;
  final bool bright;
  final DeligoMapStyle? preferredStyle;
  final String? diagnostic;
  final VoidCallback? onRetry, onToggleStyle;
  String tr(String ar, String fr, String en) =>
      [ar, fr, en][language.clamp(0, 2).toInt()];

  @override
  Widget build(BuildContext context) {
    final linkStyle = TextButton.styleFrom(
      foregroundColor: const Color(0xFF15332F),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      minimumSize: const Size(0, 27),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 10, decoration: TextDecoration.underline),
    );
    final buttonStyle = TextButton.styleFrom(
      foregroundColor: const Color(0xFF075443),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      minimumSize: const Size(0, 34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
    );
    Widget link(String title, String url) => TextButton(
      style: linkStyle,
      onPressed: () => launchUrl(Uri.parse(url)),
      child: Text(title),
    );
    return Material(
      color: const Color(0xF5FFFFFF),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onRetry != null || onToggleStyle != null)
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (onRetry != null)
                  TextButton.icon(
                    style: buttonStyle,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: Text(tr('إعادة تحميل', 'Recharger', 'Reload')),
                    onPressed: onRetry,
                  ),
                if (onToggleStyle != null)
                  ValueListenableBuilder<DeligoMapStyle?>(
                    valueListenable:deligoSelectedMapStyle,
                    builder:(context,selected,_)=>PopupMenuButton<DeligoMapStyle>(
                      tooltip:tr('اختر نمط الخريطة','Choisir la carte','Choose map style'),
                      initialValue:selected ?? preferredStyle ?? (bright?DeligoMapStyle.bright:DeligoMapStyle.liberty),
                      onSelected:(value){
                        if(deligoSelectedMapStyle.value==value)return;
                        deligoSelectedMapStyle.value=value;
                        onToggleStyle?.call();
                      },
                      itemBuilder:(context)=>[
                        for(final style in DeligoMapStyle.values)
                          PopupMenuItem(value:style,child:ListTile(
                            dense:true,contentPadding:EdgeInsets.zero,
                            leading:Icon(style==DeligoMapStyle.dark?Icons.dark_mode_outlined:Icons.map_outlined),
                            title:Text(deligoMapStyleName(style,language)))),
                      ],
                      child:ConstrainedBox(constraints:const BoxConstraints(minHeight:48),
                        child:Row(mainAxisSize:MainAxisSize.min,children:[
                          const Icon(Icons.layers_outlined,size:20,color:Color(0xFF075443)),
                          const SizedBox(width:6),
                          Text(deligoMapStyleName(selected??preferredStyle??(bright?DeligoMapStyle.bright:DeligoMapStyle.liberty),language),
                            style:const TextStyle(fontSize:12,color:Color(0xFF075443),fontWeight:FontWeight.w700)),
                          const Icon(Icons.expand_more,size:18),
                        ])),
                    ),
                  ),
                if (diagnostic != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Text(diagnostic!,
                      style: const TextStyle(fontSize: 10,
                        color: Color(0xFF9C382C), fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              link('OpenFreeMap', 'https://openfreemap.org/'),
              link('© OpenMapTiles', 'https://openmaptiles.org/'),
              link('© OpenStreetMap contributors', 'https://www.openstreetmap.org/copyright'),
            ],
          ),
        ],
      ),
    );
  }
}
