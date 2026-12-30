import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'deligo_design.dart';
import 'release_common.dart';
import 'auth_feedback.dart';

final deligoRecovering=ValueNotifier<bool>(false);
class DeligoRecoveryGate extends StatelessWidget{
 const DeligoRecoveryGate({super.key,required this.language,required this.child});
 final int language;final Widget child;
 @override Widget build(BuildContext context)=>ValueListenableBuilder<bool>(valueListenable:deligoRecovering,builder:(c,recover,_)=>recover?DeligoResetPasswordPage(language:language):child);
}
class DeligoResetPasswordPage extends StatefulWidget{
 const DeligoResetPasswordPage({super.key,required this.language});final int language;
 @override State<DeligoResetPasswordPage> createState()=>_DeligoResetPasswordPageState();
}
class _DeligoResetPasswordPageState extends State<DeligoResetPasswordPage>{
 final _password=TextEditingController();final _confirm=TextEditingController();bool _busy=false;String _message='';
 String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
 @override void dispose(){_password.dispose();_confirm.dispose();super.dispose();}
 Future<void> _save() async{
 if(_busy)return;
 if(_password.text.length<10||_password.text!=_confirm.text){setState(()=>_message=tr('كلمة مرور من 10 أحرف على الأقل وتأكيد مطابق.','10 caractères minimum et confirmation identique.','Use at least 10 characters and matching confirmation.'));return;}
 setState(()=>_busy=true);
 try{await Supabase.instance.client.auth.updateUser(UserAttributes(password:_password.text));await Supabase.instance.client.auth.signOut();deligoRecovering.value=false;}
 catch(_){if(mounted)setState(()=>_message=releaseError(widget.language,null));}
 finally{if(mounted)setState(()=>_busy=false);}
 }
 @override Widget build(BuildContext context)=>Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(appBar:AppBar(title:Text(tr('استعادة الحساب','Récupération','Account recovery'))),body:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:460),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 TextField(controller:_password,obscureText:true,decoration:InputDecoration(labelText:tr('كلمة مرور جديدة','Nouveau mot de passe','New password'))),
 const SizedBox(height:12),TextField(controller:_confirm,obscureText:true,decoration:InputDecoration(labelText:tr('تأكيد كلمة المرور','Confirmation','Confirm password'))),
 if(_message.isNotEmpty)Padding(padding:const EdgeInsets.all(12),child:Text(_message)),
 FilledButton(onPressed:_busy?null:_save,child:Text(tr('حفظ','Enregistrer','Save'))),
 TextButton(onPressed:_busy?null:()async{try{await Supabase.instance.client.auth.signOut();deligoRecovering.value=false;}catch(_){if(mounted)setState(()=>_message=releaseError(widget.language,null));}},child:Text(tr('إلغاء وتسجيل الخروج','Annuler et déconnecter','Cancel and sign out'))),
 ]))))));
}

class DeligoAccessPage extends StatefulWidget{
 const DeligoAccessPage({super.key,required this.role,required this.language,required this.onLanguage});
 final String role;final int language;final ValueChanged<int> onLanguage;
 @override State<DeligoAccessPage> createState()=>_DeligoAccessPageState();
}
class _DeligoAccessPageState extends State<DeligoAccessPage>{
 final _email=TextEditingController();final _password=TextEditingController();final _otp=TextEditingController();
 final _auth=Supabase.instance.client.auth;
 Map<String,dynamic> _flags={};String _mode='login',_pending='',_message='',_pendingEmail='';
 bool _busy=false,_hidden=true,_flagsLoading=true,_flagsFailed=false;DateTime? _nextSend;
 String tr(String a,String f,String e)=>releaseText(widget.language,a,f,e);
 bool get _googleSupported=>kIsWeb||defaultTargetPlatform==TargetPlatform.android||defaultTargetPlatform==TargetPlatform.iOS;
 @override void initState(){super.initState();_load();}
 Future<void> _load()async{
   if(mounted)setState((){_flagsLoading=true;_flagsFailed=false;});
   try{
     final r=releaseMap(await releaseRpc('deligo_release_public'));
     if(r['email_registration'] is! bool)throw const FormatException('auth flags unavailable');
     if(mounted)setState(()=>_flags=r);
   }catch(_){if(mounted)setState(()=>_flagsFailed=true);}
   finally{if(mounted)setState(()=>_flagsLoading=false);}
 }
 @override void dispose(){_email.dispose();_password.dispose();_otp.dispose();super.dispose();}
 void _switch(String mode){setState((){_mode=mode;_pending='';_message='';_otp.clear();});}
 bool _canSend()=>_nextSend==null||DateTime.now().isAfter(_nextSend!);
 Future<void> _submit()async{
 if(_busy)return;
 final email=_email.text.trim();
 if(_pending.isEmpty&&(!email.contains('@')||email.length>254)){setState(()=>_message=tr('أدخل بريدًا صالحًا.','Adresse e-mail valide requise.','Enter a valid email.'));return;}
 if(_pending.isNotEmpty&&!RegExp(r'^\d{6}$').hasMatch(_otp.text.trim())){setState(()=>_message=tr('أدخل الرمز المكون من 6 أرقام.','Saisissez les 6 chiffres.','Enter the 6-digit code.'));return;}
 if(_pending.isEmpty&&_mode=='signup'&&_password.text.length<10){setState(()=>_message=tr('اختر كلمة مرور من 10 أحرف على الأقل.','10 caractères minimum.','Use at least 10 characters.'));return;}
 if(_pending.isEmpty&&_mode!='login'&&!_canSend()){setState(()=>_message=tr('انتظر دقيقة قبل الإرسال مجددًا.','Attendez une minute.','Wait a minute before resending.'));return;}
 setState((){_busy=true;_message='';});
 try{
 if(_pending.isNotEmpty){
 final recovery=_pending=='recover';
 if(recovery)deligoRecovering.value=true;
 try{await _auth.verifyOTP(email:_pendingEmail,token:_otp.text.trim(),type:recovery?OtpType.recovery:OtpType.email);}
 catch(_){if(recovery&&_auth.currentSession==null)deligoRecovering.value=false;rethrow;}
 if(_auth.currentSession==null&&mounted){if(recovery)deligoRecovering.value=false;setState(()=>_message=tr('لم يتم تأكيد الجلسة.','Session non confirmée.','Session not confirmed.'));}
 }else if(_mode=='login'){
 if(_password.text.isEmpty)throw StateError('empty');
 await _auth.signInWithPassword(email:email,password:_password.text);
 }else{
 _nextSend=DateTime.now().add(const Duration(seconds:60));
 if(_mode=='signup'&&_flags['email_registration']==true){
 await _auth.signUp(email:email,password:_password.text);
 }else if(_mode=='recover'&&_flags['recovery_enabled']==true){
 await _auth.resetPasswordForEmail(email);
 }else{throw StateError('disabled');}
 if(mounted)setState((){_pending=_mode;_pendingEmail=email;_message=tr('إذا كان الطلب مؤهلاً، سيصل رمز إلى البريد.','Si la demande est éligible, un code sera envoyé.','If eligible, a code will be sent to your inbox.');});
 }
 }on AuthException catch(error){
   if(mounted)setState(()=>_message=deligoAuthFeedback(widget.language,code:error.code,statusCode:error.statusCode,message:error.message));
 }catch(_){if(mounted)setState(()=>_message=tr('تعذر إتمام الطلب. تحقق من البيانات والاتصال أو حاول لاحقًا.','Action impossible. Vérifiez les données ou réessayez plus tard.','Unable to complete. Check the details or try later.'));}
 finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _google()async{
 if(_busy||_flags['google_login']!=true||!_googleSupported)return;
 setState((){_busy=true;_message='';});
 try{final ok=await _auth.signInWithOAuth(OAuthProvider.google,redirectTo:kIsWeb?'${Uri.base.origin}/':'dz.deligo.${widget.role}://login-callback',queryParams:{'prompt':'select_account'});
 if(!ok&&mounted)setState(()=>_message=releaseError(widget.language,null));
 }catch(_){if(mounted)setState(()=>_message=releaseError(widget.language,null));}finally{if(mounted)setState(()=>_busy=false);}
 }
 Future<void> _resend()async{
 if(_busy||!_canSend()){setState(()=>_message=tr('انتظر دقيقة قبل الإرسال مجددًا.','Attendez une minute.','Wait one minute.'));return;}
 setState(()=>_busy=true);_nextSend=DateTime.now().add(const Duration(seconds:60));
 try{if(_pending=='recover'){await _auth.resetPasswordForEmail(_pendingEmail);}else{await _auth.resend(type:OtpType.signup,email:_pendingEmail);}
 if(mounted)setState(()=>_message=tr('تم طلب إرسال رمز جديد.','Nouveau code demandé.','New code requested.'));
 }on AuthException catch(error){
   if(mounted)setState(()=>_message=deligoAuthFeedback(widget.language,code:error.code,statusCode:error.statusCode,message:error.message));
 }catch(_){if(mounted)setState(()=>_message=releaseError(widget.language,null));}finally{if(mounted)setState(()=>_busy=false);}
 }
 @override Widget build(BuildContext context)=>Directionality(textDirection:widget.language==0?TextDirection.rtl:TextDirection.ltr,child:Scaffold(
 appBar:AppBar(title:DeligoBrandTitle(driver:widget.role=='driver'),actions:[PopupMenuButton<int>(icon:const Icon(Icons.language),onSelected:widget.onLanguage,itemBuilder:(_)=>const [PopupMenuItem(value:0,child:Text('العربية')),PopupMenuItem(value:1,child:Text('Français')),PopupMenuItem(value:2,child:Text('English'))])]),
 body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:460),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
 Container(padding:const EdgeInsets.all(24),decoration:deligoHeroDecoration,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[DeligoMark(size:52,driver:widget.role=='driver',onDark:true),const SizedBox(height:20),Text(_pending.isNotEmpty?tr('تحقق من بريدك','Vérifiez votre e-mail','Check your email'):_mode=='signup'?tr('إنشاء حساب','Créer un compte','Create an account'):_mode=='recover'?tr('استعادة الحساب','Récupérer le compte','Recover account'):tr('مرحبًا بك في Deligo','Bienvenue chez Deligo','Welcome to Deligo'),style:const TextStyle(color:Colors.white,fontSize:25,fontWeight:FontWeight.w800)),const SizedBox(height:9),Text(tr('تنقّل وتوصيل. منصة اختبار خاصة.','Mobilité et livraison. Test privé.','Mobility and delivery. Private test.'),style:const TextStyle(color:Colors.white70))])),
 const SizedBox(height:20),
 if(_mode=='signup'&&widget.role=='admin')Padding(padding:const EdgeInsets.only(bottom:12),child:Text(tr('إنشاء حساب شريك مطعم لا يمنح صلاحيات المدير.','Un compte partenaire ne donne pas de droits admin.','A partner account does not grant admin permissions.'))),
 if(_pending.isEmpty)...[
 TextField(enabled:!_busy,controller:_email,keyboardType:TextInputType.emailAddress,autofillHints:const [AutofillHints.email],decoration:InputDecoration(prefixIcon:const Icon(Icons.mail_outline),labelText:tr('البريد الإلكتروني','E-mail','Email'))),
 if(_mode!='recover')...[
 const SizedBox(height:12),TextField(enabled:!_busy,controller:_password,obscureText:_hidden,autofillHints:const [AutofillHints.password],decoration:InputDecoration(prefixIcon:const Icon(Icons.lock_outline),labelText:tr('كلمة المرور','Mot de passe','Password'),suffixIcon:IconButton(onPressed:()=>setState(()=>_hidden=!_hidden),icon:Icon(_hidden?Icons.visibility_outlined:Icons.visibility_off_outlined))))],
 ]else TextField(enabled:!_busy,controller:_otp,keyboardType:TextInputType.number,maxLength:6,autofillHints:const [AutofillHints.oneTimeCode],decoration:InputDecoration(labelText:tr('رمز التأكيد','Code de confirmation','Verification code'))),
 if(_message.isNotEmpty)Padding(padding:const EdgeInsets.all(12),child:Text(_message)),
 const SizedBox(height:16),
 FilledButton(onPressed:_busy?null:_submit,child:Text(_busy?tr('انتظر…','Patientez…','Please wait…'):_pending.isNotEmpty?tr('تأكيد الرمز','Vérifier','Verify'):_mode=='signup'?tr('التسجيل','Inscription','Register'):_mode=='recover'?tr('إرسال الرمز','Envoyer le code','Send code'):tr('تسجيل الدخول','Connexion','Sign in'))),
 if(_pending.isNotEmpty)TextButton(onPressed:_busy?null:_resend,child:Text(tr('إعادة إرسال','Renvoyer','Resend'))),
 if(_mode!='login'||_pending.isNotEmpty)TextButton(onPressed:_busy?null:()=>_switch('login'),child:Text(tr('العودة للدخول','Retour à la connexion','Back to sign in'))),
 if(_mode=='login'&&_pending.isEmpty)...[
 if(_flagsLoading)const LinearProgressIndicator(),
 if(_flagsFailed)TextButton.icon(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh),label:Text(tr('تعذر تحميل إعدادات التسجيل — إعادة المحاولة','Paramètres indisponibles — réessayer','Signup settings unavailable — retry'))),
 if(_flags['google_login']==true&&_googleSupported)OutlinedButton.icon(onPressed:_busy?null:_google,icon:const Icon(Icons.account_circle_outlined),label:Text(tr('المتابعة بحساب Google','Continuer avec Google','Continue with Google'))),
 if(_flags['email_registration']==true)TextButton(onPressed:_busy?null:()=>_switch('signup'),child:Text(tr('إنشاء حساب جديد','Créer un compte','Create account'))),
 if(_flags['recovery_enabled']==true)TextButton(onPressed:_busy?null:()=>_switch('recover'),child:Text(tr('نسيت كلمة المرور','Mot de passe oublié','Forgot password'))),
 const SizedBox(height:8),Text(tr('التسجيل برقم الهاتف غير متاح حاليًا.','Inscription par téléphone indisponible.','Phone registration is not available.'),textAlign:TextAlign.center,style:Theme.of(context).textTheme.bodySmall),
 ],
 ])))))));
}
