import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_access.dart';
import 'deligo_design.dart';
import 'partner_workspace.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url=String.fromEnvironment('SUPABASE_URL');
  const key=String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  final uri=Uri.tryParse(url.trim());
  if(uri==null||uri.scheme!='https'||uri.host.isEmpty||!key.trim().startsWith('sb_publishable_')){
    runApp(const _SetupError());return;
  }
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(body: Center(child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text('جارٍ الاتصال بـ Deligo…'),
      ],
    ))),
  ));
  try{
    await Supabase.initialize(url:url.trim(),publishableKey:key.trim(),authOptions:const FlutterAuthClientOptions(authFlowType:AuthFlowType.pkce)).timeout(const Duration(seconds:25));
    runApp(const _PartnerApp());
  }catch(_){runApp(const _SetupError());}
}
class _SetupError extends StatelessWidget{
  const _SetupError();
  @override Widget build(BuildContext context)=>const MaterialApp(home:Scaffold(body:Center(child:Text('Deligo Partner: dev-config.json is required.'))));
}
class _PartnerApp extends StatefulWidget{
  const _PartnerApp();
  @override State<_PartnerApp> createState()=>_PartnerAppState();
}
class _PartnerAppState extends State<_PartnerApp>{
  int _language=0;
  late final Stream<AuthState> _auth=Supabase.instance.client.auth.onAuthStateChange;
  StreamSubscription<AuthState>? _recovery;
  @override void initState(){super.initState();_recovery=_auth.listen((event){if(event.event==AuthChangeEvent.passwordRecovery)deligoRecovering.value=true;});}
  @override void dispose(){_recovery?.cancel();super.dispose();}
  void _change(int v)=>setState(()=>_language=v);
  @override Widget build(BuildContext context)=>MaterialApp(
    title:'Deligo Partner',debugShowCheckedModeBanner:false,theme:deligoTheme(),
    home:Directionality(textDirection:_language==0?TextDirection.rtl:TextDirection.ltr,
      child:StreamBuilder<AuthState>(stream:_auth,builder:(context,snapshot){
        final session=Supabase.instance.client.auth.currentSession;
        if(session==null)return DeligoAccessPage(role:'partner',language:_language,onLanguage:_change);
        return DeligoRecoveryGate(language:_language,child:_RoleGate(key:ValueKey(session.user.id),language:_language,onLanguage:_change));
      })),
  );
}
class _RoleGate extends StatefulWidget{
  const _RoleGate({super.key,required this.language,required this.onLanguage});
  final int language;final ValueChanged<int> onLanguage;
  @override State<_RoleGate> createState()=>_RoleGateState();
}
class _RoleGateState extends State<_RoleGate>{
  Future<dynamic> _check()=>Supabase.instance.client.rpc('deligo_partner_portal_role').timeout(const Duration(seconds:18));
  late Future<dynamic> _role=_check();
  String t(String a,String f,String e)=>widget.language==0?a:widget.language==1?f:e;
  @override Widget build(BuildContext context)=>FutureBuilder<dynamic>(future:_role,builder:(context,snapshot){
    if(snapshot.connectionState!=ConnectionState.done)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(!snapshot.hasError&&snapshot.data=='partner')return DeligoPartnerWorkspace(language:widget.language,onLanguage:widget.onLanguage);
    return Scaffold(appBar:AppBar(title:const Text('Deligo Partner')),body:Center(child:Padding(padding:const EdgeInsets.all(24),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        const DeligoMark(size:62),const SizedBox(height:16),
        Text(snapshot.hasError?t('تعذر التحقق من دور الحساب.','Vérification impossible.','Role verification failed.'):t('استخدم حساب صاحب مطعم مستقل ومؤكد البريد.','Utilisez un compte restaurant distinct et confirmé.','Use a separate confirmed restaurant account.'),textAlign:TextAlign.center),
        if(snapshot.hasError)FilledButton(onPressed:()=>setState(()=>_role=_check()),child:Text(t('إعادة المحاولة','Réessayer','Retry'))),
        TextButton(onPressed:()=>Supabase.instance.client.auth.signOut(),child:Text(t('تسجيل الخروج','Déconnexion','Sign out'))),
      ]))));
  });
}
