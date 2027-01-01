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

/// Negative-space D: an open diagonal suggests movement, without a pin or car.
class DeligoMark extends StatelessWidget {
  const DeligoMark({super.key,this.driver=false,this.size=38,this.onDark=false});
  final bool driver,onDark;
  final double size;
  @override Widget build(BuildContext context) => SizedBox.square(dimension:size,
    child: DecoratedBox(decoration: BoxDecoration(color:onDark ? const Color(0xFF153A39) : deligoMidnight,
      borderRadius:BorderRadius.circular(size*.26)),
      child:CustomPaint(painter:_MotionMark(driver:driver))));
}
class _MotionMark extends CustomPainter {
  const _MotionMark({required this.driver});
  final bool driver;
  @override void paint(Canvas canvas,Size size) {
    canvas.save();canvas.scale(size.width/100,size.height/100);
    final path=Path()..moveTo(23,19)..lineTo(48,19)..cubicTo(68,19,81,32,81,50)
      ..cubicTo(81,68,68,81,48,81)..lineTo(23,81)..lineTo(23,63)..lineTo(48,63)
      ..cubicTo(57,63,63,58,63,50)..cubicTo(63,42,57,37,48,37)
      ..lineTo(40,37)..lineTo(23,54)..close();
    canvas.drawPath(path,Paint()..color=driver?Colors.white:deligoEmerald);
    canvas.restore();
  }
  @override bool shouldRepaint(covariant _MotionMark oldDelegate)=>oldDelegate.driver!=driver;
}
class DeligoBrandTitle extends StatelessWidget {
  const DeligoBrandTitle({super.key,this.driver=false,this.onDark=false});
  final bool driver,onDark;
  @override Widget build(BuildContext context)=>Row(mainAxisSize:MainAxisSize.min,children:[
    DeligoMark(driver:driver,size:36,onDark:onDark),const SizedBox(width:8),
    Flexible(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Deligo',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:22,height:1.1,letterSpacing:-.8,
        fontWeight:FontWeight.w700,color:onDark?Colors.white:deligoInk)),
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
