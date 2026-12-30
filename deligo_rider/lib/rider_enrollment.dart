import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'deligo_design.dart';

/// Uses the signed-in account, never a client-provided user ID or role.
/// Existing disabled accounts are NOT re-enabled by self-enrollment.
class RiderEnrollmentGate extends StatefulWidget {
  const RiderEnrollmentGate({super.key, required this.language, required this.child});
  final int language;
  final Widget child;
  @override
  State<RiderEnrollmentGate> createState() => _RiderEnrollmentGateState();
}
class _RiderEnrollmentGateState extends State<RiderEnrollmentGate> {
  String _status = 'loading';
  bool _busy = false;
  String tr(String a, String f, String e) => [a,f,e][widget.language];
  @override
  void initState() { super.initState(); _check(); }
  Future<void> _check() async {
    if (_busy) return;
    setState(() { _status = 'loading'; _busy = true; });
    try {
      final auth = Supabase.instance.client.auth;
      final uid = auth.currentUser?.id;
      final result = await Supabase.instance.client.rpc('deligo_enroll_verified_rider').timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() => _status = uid != null && auth.currentUser?.id == uid ? '$result' : 'not_signed_in');
    } catch (_) {
      if (mounted) setState(() => _status = 'connection');
    } finally { if (mounted) setState(() => _busy = false); }
  }
  String get _description => switch (_status) {
    'loading' => tr('جارٍ تجهيز حسابك…','Préparation de votre compte…','Preparing your account…'),
    'email_unconfirmed' => tr('أكد بريدك الإلكتروني أولًا.','Confirmez votre e-mail.','Confirm your email first.'),
    'disabled' => tr('هذا الحساب معطل. تواصل مع الإدارة.','Compte désactivé. Contactez le support.','Account disabled. Contact support.'),
    'role_conflict' => tr('هذا الحساب مرتبط بدور آخر. استخدم حساب زبون مستقل.','Ce compte est associé à un autre rôle.','This account belongs to another role.'),
    'manual_review' => tr('حسابك ينتظر الاعتماد من المدير.','Votre compte attend la validation.','Your account is awaiting approval.'),
    _ => tr('تعذر تأكيد الحساب. تحقق من الاتصال وأعد المحاولة.','Vérification indisponible. Réessayez.','Unable to verify your account. Retry.'),
  };
  @override
  Widget build(BuildContext context) {
    if (_status == 'approved') return widget.child;
    return Directionality(textDirection: widget.language == 0 ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(appBar: AppBar(title: const DeligoBrandTitle()), body: SafeArea(child: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Padding(
          padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Center(child: DeligoMark(size: 72)), const SizedBox(height: 24),
              Text(_description, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16), if (_busy) const LinearProgressIndicator() else ...[
                FilledButton(onPressed: _check, child: Text(tr('إعادة المحاولة','Réessayer','Retry'))),
                TextButton(onPressed: () async { try { await Supabase.instance.client.auth.signOut(); } catch (_) { if (mounted) setState(() => _status = 'connection'); } },
                  child: Text(tr('تسجيل الخروج','Déconnexion','Sign out'))),
              ],
            ]),
        )),
      ))),
    );
  }
}
