import 'release_common.dart';

/// Public, localized diagnostics. Never expose the email, password, OTP, or raw server message.
String deligoAuthFeedback(int language, {String? code, String? statusCode, String message=''}) {
  String t(String ar,String fr,String en)=>releaseText(language,ar,fr,en);
  final c=code??'';
  final m=message.toLowerCase();
  String text;
  if(c=='signup_disabled'||c=='email_provider_disabled'||c=='otp_disabled'){
    text=t('التسجيل بالبريد غير متاح حاليًا. تواصل مع الدعم.','Inscription e-mail indisponible. Contactez le support.','Email signup is unavailable. Contact support.');
  }else if(c=='over_email_send_rate_limit'||c=='over_request_rate_limit'||statusCode=='429'){
    text=t('تم بلوغ حد المحاولات. انتظر قليلًا قبل إعادة المحاولة.','Trop de tentatives. Attendez avant de réessayer.','Too many attempts. Wait before trying again.');
  }else if(c=='email_address_not_authorized'||m.contains('smtp')||m.contains('sending confirmation email')||m.contains('sending recovery email')){
    text=t('تعذر إرسال رسالة التحقق. تواصل مع الدعم لمراجعة إعدادات البريد.','Envoi du code impossible. Contactez le support.','Could not send the verification email. Contact support.');
  }else if(c=='weak_password'){
    text=t('اختر كلمة مرور أقوى.','Choisissez un mot de passe plus fort.','Choose a stronger password.');
  }else if(c=='email_address_invalid'||c=='validation_failed'){
    text=t('تحقق من البريد والبيانات المدخلة.','Vérifiez les données saisies.','Check your email and entered details.');
  }else if(c=='otp_expired'||c=='otp_invalid'){
    text=t('الرمز غير صالح أو منتهي. اطلب رمزًا جديدًا.','Code invalide ou expiré. Demandez un nouveau code.','Invalid or expired code. Request a new code.');
  }else if(c=='captcha_failed'){
    text=t('لم ينجح التحقق من الحماية. تواصل مع الدعم.','Vérification de sécurité échouée. Contactez le support.','Security verification failed. Contact support.');
  }else if(c=='invalid_credentials'||c=='email_not_confirmed'||c=='user_already_exists'||c=='email_exists'){
    text=t('تعذر إتمام الطلب. تحقق من البيانات أو استخدم استعادة الحساب.','Action impossible. Vérifiez les données ou utilisez la récupération.','Unable to complete. Check your details or use account recovery.');
  }else if(statusCode==null||statusCode.isEmpty){
    text=t('تعذر الاتصال أو تأكيد العملية. تحقق من الإنترنت وحاول لاحقًا.','Connexion ou confirmation impossible. Réessayez plus tard.','Connection or confirmation failed. Try again later.');
  }else{
    text=t('تعذر إتمام الطلب. تواصل مع الدعم وأرسل رمز الخطأ فقط.','Action impossible. Communiquez uniquement le code erreur au support.','Unable to complete. Share only the error code with support.');
  }
  // Do not echo user-specific error classifications or arbitrary server text.
  const diagnosticCodes={'signup_disabled','email_provider_disabled','otp_disabled',
    'over_email_send_rate_limit','over_request_rate_limit','email_address_not_authorized',
    'weak_password','validation_failed','otp_expired','otp_invalid','captcha_failed',
    'unexpected_failure','request_timeout','internal_server_error'};
  final status=int.tryParse(statusCode??'');
  final safe=diagnosticCodes.contains(c)?c:(status!=null&&status>=400&&status<=599?'HTTP $status':'');
  return safe.isEmpty?text:'$text ($safe)';
}
