import 'package:flutter/material.dart';
import 'deligo_design.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_access.dart';

const _green = Color(0xFF075F54);
const _ink = Color(0xFF15332F);
const _paper = Color(0xFFF6F8F5);

/// Uses a real Supabase Auth session. The database still enforces RLS.
class DeligoAuthGate extends StatefulWidget {
  const DeligoAuthGate({super.key, required this.signedInBuilder});

  final Widget Function(BuildContext context, int language) signedInBuilder;

  @override
  State<DeligoAuthGate> createState() => _DeligoAuthGateState();
}

class _DeligoAuthGateState extends State<DeligoAuthGate> {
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
          role:'rider',language: _language,
          onLanguage: (language) => setState(() => _language = language),
        );
      },
    );
  }
}

// ignore: unused_element
class _DeligoLogin extends StatefulWidget {
  const _DeligoLogin({required this.language, required this.onLanguageChanged});
  final int language;
  final ValueChanged<int> onLanguageChanged;

  @override
  State<_DeligoLogin> createState() => _DeligoLoginState();
}

class _DeligoLoginState extends State<_DeligoLogin> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  bool _failed = false;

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
    });
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      // AuthGate receives the session and opens the rider app.
    } catch (_) {
      // Do not log credentials, tokens, or raw network errors.
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _direction,
      child: Scaffold(
        backgroundColor: _paper,
        appBar: AppBar(
          backgroundColor: _paper,
          title: const DeligoBrandTitle(driver:false),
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
                        child: const Icon(Icons.route_rounded, color: Colors.white, size: 38),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      tr('مرحبًا بك مجددًا', 'Bon retour', 'Welcome back'),
                      style: const TextStyle(color: _ink, fontSize: 32, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('سجّل الدخول بحساب الاختبار للمتابعة.', 'Connectez-vous avec votre compte de test.', 'Sign in with your test account to continue.'),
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
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      tr('نسخة تطوير خاصة • التسجيل العام سيضاف لاحقًا.',
                          'Version de développement privée • Création de compte publique à venir.',
                          'Private development version • Public registration will be added later.'),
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

/// Queries only the signed-in user's own row to verify the profiles migration.
class AccountConnectionStatus extends StatefulWidget {
  const AccountConnectionStatus({
    super.key,
    required this.connected,
    required this.loading,
    required this.failed,
    required this.retry,
  });

  final String connected;
  final String loading;
  final String failed;
  final String retry;

  @override
  State<AccountConnectionStatus> createState() => _AccountConnectionStatusState();
}

class _AccountConnectionStatusState extends State<AccountConnectionStatus> {
  late Future<bool> _check = _load();

  Future<bool> _load() async {
    final client = Supabase.instance.client;
    final userId = client.auth.currentUser?.id;
    if (userId == null) return false;
    final row = await client.from('profiles').select('id').eq('id', userId).maybeSingle();
    return row != null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _check,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final connected = !loading && !snapshot.hasError && snapshot.data == true;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: connected ? const Color(0xFFE0F3EB) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE0E8E3)),
          ),
          child: Row(
            children: [
              Icon(connected ? Icons.cloud_done_outlined : Icons.cloud_outlined, color: _green),
              const SizedBox(width: 8),
              Expanded(child: Text(
                loading ? widget.loading : (connected ? widget.connected : widget.failed),
                style: const TextStyle(fontSize: 13),
              )),
              if (!connected && !loading)
                TextButton(
                  onPressed: () => setState(() { _check = _load(); }),
                  child: Text(widget.retry),
                ),
            ],
          ),
        );
      },
    );
  }
}
