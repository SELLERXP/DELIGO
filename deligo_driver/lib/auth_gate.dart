import 'package:flutter/material.dart';
import 'deligo_design.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_access.dart';

const _green = Color(0xFF075F54);
const _ink = Color(0xFF15332F);
const _paper = Color(0xFFF6F8F5);

/// Uses a real Supabase Auth session. The database still enforces RLS.
class DriverAuthGate extends StatefulWidget {
  const DriverAuthGate({super.key, required this.signedInBuilder});

  final Widget Function(BuildContext context, int language) signedInBuilder;

  @override
  State<DriverAuthGate> createState() => _DriverAuthGateState();
}

class _DriverAuthGateState extends State<DriverAuthGate> {
  final _client = Supabase.instance.client;
  late final Stream<AuthState> _authChanges = _client.auth.onAuthStateChange;
  int _language = 0;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: _authChanges,
      builder: (context, snapshot) {
        // StreamBuilder handles refresh errors instead of leaving them uncaught.
        final session = _client.auth.currentSession;
        if (session != null) {
          return DeligoRecoveryGate(language:_language,child:KeyedSubtree(
            key: ValueKey(session.user.id),
            child: widget.signedInBuilder(context, _language),
          ));
        }
        return DeligoAccessPage(
          role:'driver',language: _language,
          onLanguage: (language) => setState(() => _language = language),
        );
      },
    );
  }
}

// ignore: unused_element
class _DriverLogin extends StatefulWidget {
  const _DriverLogin({required this.language, required this.onLanguageChanged});
  final int language;
  final ValueChanged<int> onLanguageChanged;

  @override
  State<_DriverLogin> createState() => _DriverLoginState();
}

class _DriverLoginState extends State<_DriverLogin> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  bool _failed = false;
  String? _signupNotice;

  String tr(String ar, String fr, String en) => [ar, fr, en][widget.language];
  TextDirection get _direction =>
      widget.language == 0 ? TextDirection.rtl : TextDirection.ltr;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _failed = false;
      _signupNotice = null;
    });
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      // AuthGate receives the session and opens the driver app.
    } catch (_) {
      // Do not log credentials, tokens, or raw network errors.
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _register() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (_password.text.length < 10) {
      setState(() => _signupNotice = tr('اختر كلمة مرور قوية من 10 أحرف على الأقل.',
        'Choisissez un mot de passe fort de 10 caractères minimum.','Choose a strong password of at least 10 characters.'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() { _busy=true; _failed=false; _signupNotice=null; });
    try {
      await Supabase.instance.client.auth.signUp(email:_email.text.trim(),password:_password.text);
      if(mounted)setState(()=>_signupNotice=tr(
        'أكّد بريدك ثم سجّل الدخول. في الاختبار يمكن للمدير إنشاء حساب مؤكد من Supabase.',
        'Confirmez votre e-mail puis connectez-vous. Pour le test, un admin peut créer un compte confirmé dans Supabase.',
        'Confirm your email then sign in. For testing, an admin may create a confirmed account in Supabase.'));
    }catch(_){
      if(mounted)setState(()=>_signupNotice=tr('لم يؤكد التسجيل. قد يكون إرسال البريد التجريبي محدودًا؛ تحقق من الحساب مع المدير.',
        'Inscription non confirmée. L’envoi test peut être limité ; vérifiez avec l’admin.',
        'Registration not confirmed. Test email delivery may be restricted; check with the admin.'));
    }finally{if(mounted)setState(()=>_busy=false);}
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _direction,
      child: Scaffold(
        backgroundColor: _paper,
        appBar: AppBar(
          backgroundColor: _paper,
          title: const DeligoBrandTitle(driver:true),
          actions: [
            PopupMenuButton<int>(
              tooltip: tr('اللغة', 'Langue', 'Language'),
              icon: const Icon(Icons.language_rounded, color: _green),
              initialValue: widget.language,
              onSelected: widget.onLanguageChanged,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 0, child: Text('العربية')),
                PopupMenuItem(value: 1, child: Text('Français')),
                PopupMenuItem(value: 2, child: Text('English')),
              ],
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: const EdgeInsets.all(17),
                        decoration: BoxDecoration(
                          color: _green, borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Icon(Icons.local_taxi_rounded, color: Colors.white, size: 38),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      tr('مرحبًا بك أيها السائق', 'Bienvenue, chauffeur', 'Welcome, driver'),
                      style: const TextStyle(color: _ink, fontSize: 32, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('سجّل الدخول بحساب السائق التجريبي المعتمد.', 'Connectez-vous avec votre compte chauffeur de test approuvé.', 'Sign in with your approved test driver account.'),
                      style: const TextStyle(color: Color(0xFF52645E), fontSize: 16),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: const Color(0xFFE0E8E3)),
                      ),
                      child: AutofillGroup(
                        child: Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                controller: _email,
                                enabled: !_busy,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.email],
                                textDirection: TextDirection.ltr,
                                textInputAction: TextInputAction.next,
                                decoration: InputDecoration(
                                  labelText: tr('البريد الإلكتروني', 'Adresse e-mail', 'Email address'),
                                  prefixIcon: const Icon(Icons.alternate_email_rounded),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                validator: (value) {
                                  final email = (value ?? '').trim();
                                  return email.isEmpty || !email.contains('@')
                                      ? tr('أدخل بريدًا صحيحًا', 'Saisissez un e-mail valide', 'Enter a valid email')
                                      : null;
                                },
                              ),
                              const SizedBox(height: 16),
                              TextFormField(
                                controller: _password,
                                enabled: !_busy,
                                obscureText: _hidePassword,
                                autofillHints: const [AutofillHints.password],
                                textDirection: TextDirection.ltr,
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _signIn(),
                                decoration: InputDecoration(
                                  labelText: tr('كلمة المرور', 'Mot de passe', 'Password'),
                                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                                  suffixIcon: IconButton(
                                    tooltip: _hidePassword
                                        ? tr('إظهار كلمة المرور', 'Afficher le mot de passe', 'Show password')
                                        : tr('إخفاء كلمة المرور', 'Masquer le mot de passe', 'Hide password'),
                                    onPressed: () => setState(() => _hidePassword = !_hidePassword),
                                    icon: Icon(_hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                  ),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                validator: (value) => (value ?? '').isEmpty
                                    ? tr('أدخل كلمة المرور', 'Saisissez le mot de passe', 'Enter your password')
                                    : null,
                              ),
                              if (_failed) ...[
                                const SizedBox(height: 12),
                                Text(
                                  tr('لم ينجح تسجيل الدخول. تحقق من الحساب وكلمة المرور والاتصال.',
                                      'Échec de connexion. Vérifiez le compte, le mot de passe et la connexion.',
                                      'Sign-in failed. Check your account, password and connection.'),
                                  style: const TextStyle(color: Color(0xFF9C382C)),
                                ),
                              ],
                              const SizedBox(height: 22),
                              FilledButton(
                                onPressed: _busy ? null : _signIn,
                                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                                child: _busy
                                    ? const SizedBox(
                                        width: 22, height: 22,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : Text(tr('تسجيل الدخول', 'Se connecter', 'Sign in')),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton(onPressed:_busy?null:_register,
                                child:Text(tr('إنشاء حساب سائق','Créer un compte chauffeur','Create driver account'))),
                              if(_signupNotice!=null)
                                Padding(padding:const EdgeInsets.only(top:8),child:Text(_signupNotice!)),

                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      tr('نسخة تطوير خاصة • الاعتماد التجريبي فقط.',
                          'Version de développement privée • Approbation test uniquement.',
                          'Private development version • Test approval only.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF52645E), fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

