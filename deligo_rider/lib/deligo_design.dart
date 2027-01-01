import 'package:flutter/material.dart';

// DELIGO FLOW — shared, offline design tokens.
const deligoMidnight = Color(0xFF092D2B);
const deligoEmerald = Color(0xFF10DFA1);
const deligoGreen = Color(0xFF00634D);
const deligoInk = Color(0xFF10221F);
const deligoPaper = Color(0xFFF6F5F0);
const deligoLine = Color(0xFFE1E5DF);
const deligoMuted = Color(0xFF53655F);
const deligoGold = Color(0xFFC8A96B);
const deligoError = Color(0xFFB42318);
const deligoApricot = Color(0xFFFFB454);

/// Deligo's own D-road identity, bundled for offline use.
class DeligoMark extends StatelessWidget {
  const DeligoMark({super.key,this.driver=false,this.size=38,this.onDark=false});
  final bool driver,onDark;
  final double size;
  @override Widget build(BuildContext context) => SizedBox.square(
    dimension:size,
    child: Image.asset('assets/deligo_launch/mark-emerald.png',
      fit:BoxFit.contain, excludeFromSemantics:true,
      errorBuilder: (_, error, stack) => const Icon(Icons.route_rounded,color:deligoEmerald)),
  );
}
class DeligoBrandTitle extends StatelessWidget {
  const DeligoBrandTitle({super.key,this.driver=false,this.onDark=false});
  final bool driver,onDark;
  @override Widget build(BuildContext context)=>Row(mainAxisSize:MainAxisSize.min,children:[
    DeligoMark(driver:driver,size:36,onDark:onDark),const SizedBox(width:8),
    Flexible(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Deligo',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:22,height:1.1,letterSpacing:-.8,
        fontStyle:FontStyle.italic,fontWeight:FontWeight.w700,color:onDark?Colors.white:deligoInk)),
      Text(driver?'Driver · Flow':'Flow',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11,
        height:1.15,fontWeight:FontWeight.w700,color:onDark?deligoEmerald:deligoGreen)),
    ])),
  ]);
}
const deligoHeroDecoration=BoxDecoration(color:deligoMidnight,borderRadius:BorderRadius.all(Radius.circular(20)));

// The light theme remains the default until legacy hard-coded surfaces have
// been audited. Dark tokens are exposed for isolated new screens.
ThemeData deligoTheme({bool driver=false,bool admin=false,Brightness brightness=Brightness.light}) {
  final dark=brightness==Brightness.dark;
  final surface=dark?const Color(0xFF153A39):Colors.white;
  final ink=dark?Colors.white:deligoInk;
  final line=dark?const Color(0xFF53655F):deligoLine;
  final shape=RoundedRectangleBorder(borderRadius:BorderRadius.circular(16));
  final outline=OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide(color:line));
  return ThemeData(
    useMaterial3:true,
    fontFamily:'DeligoInter',fontFamilyFallback:const ['DeligoArabic'],
    colorScheme:ColorScheme.fromSeed(seedColor:deligoGreen,primary:dark?deligoEmerald:deligoGreen,
      onPrimary:dark?deligoMidnight:Colors.white,secondary:dark?deligoEmerald:deligoGreen,
      surface:surface,onSurface:ink,brightness:brightness,error:dark?const Color(0xFFFFB4AB):const Color(0xFFB42318)),
    scaffoldBackgroundColor:dark?deligoMidnight:deligoPaper,
    visualDensity:VisualDensity.standard,
    appBarTheme:AppBarTheme(backgroundColor:surface,foregroundColor:ink,surfaceTintColor:Colors.transparent,
      elevation:0,scrolledUnderElevation:1,toolbarHeight:64),
    filledButtonTheme:FilledButtonThemeData(style:FilledButton.styleFrom(
      backgroundColor:dark?deligoEmerald:deligoGreen,foregroundColor:dark?deligoMidnight:Colors.white,minimumSize:Size(0,driver?58:54),shape:shape,
      textStyle:const TextStyle(fontWeight:FontWeight.w700))),
    outlinedButtonTheme:OutlinedButtonThemeData(style:OutlinedButton.styleFrom(
      foregroundColor:ink,minimumSize:const Size(0,48),shape:shape,side:BorderSide(color:line),
      textStyle:const TextStyle(fontWeight:FontWeight.w600))),
    textButtonTheme:TextButtonThemeData(style:TextButton.styleFrom(minimumSize:const Size(0,48),shape:shape,
      foregroundColor:dark?deligoEmerald:deligoGreen,textStyle:const TextStyle(fontWeight:FontWeight.w600))),
    inputDecorationTheme:InputDecorationTheme(filled:true,fillColor:surface,
      contentPadding:const EdgeInsets.symmetric(horizontal:16,vertical:16),border:outline,enabledBorder:outline,
      focusedBorder:outline.copyWith(borderSide:BorderSide(color:dark?deligoEmerald:deligoGreen,width:2))),
    cardTheme:CardThemeData(elevation:0,margin:const EdgeInsets.symmetric(vertical:4),color:surface,
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16),side:BorderSide(color:line))),
    dividerTheme:DividerThemeData(color:line,space:24),
    navigationBarTheme:NavigationBarThemeData(backgroundColor:surface,indicatorColor:dark?const Color(0xFF21574D):const Color(0xFFD7F5E7),
      height:76,labelTextStyle:WidgetStatePropertyAll(TextStyle(fontSize:12,fontWeight:FontWeight.w700,color:ink))),
    snackBarTheme:SnackBarThemeData(behavior:SnackBarBehavior.floating,backgroundColor:deligoMidnight,
      contentTextStyle:const TextStyle(color:Colors.white),shape:shape),
    dialogTheme:DialogThemeData(backgroundColor:surface,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20))),
    bottomSheetTheme:BottomSheetThemeData(backgroundColor:surface,shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(24)))),
  );
}
