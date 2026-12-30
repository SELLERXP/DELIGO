import 'package:flutter/material.dart';

const _reasons = <String, List<String>>{
  'change_of_plan': ['تغيير الخطة', 'Changement de programme', 'Change of plans'],
  'waiting': ['مدة انتظار طويلة', 'Attente trop longue', 'Waiting too long'],
  'pickup': ['مشكلة في نقطة الالتقاء', 'Problème au point de départ', 'Pickup issue'],
  'vehicle': ['مشكلة في السيارة', 'Problème de véhicule', 'Vehicle issue'],
  'other': ['سبب آخر', 'Autre raison', 'Other reason'],
};

String closeReasonLabel(String? code, int language) =>
    _reasons[code]?[language] ?? ['غير محدد', 'Non précisé', 'Not specified'][language];

String closeActorLabel(String? code, int language) => switch (code) {
  'rider' => ['الزبون', 'Passager', 'Rider'][language],
  'driver' => ['السائق', 'Chauffeur', 'Driver'][language],
  _ => ['غير محدد', 'Non précisé', 'Not specified'][language],
};

/// A fixed reason code only; never send personal notes or location data.
Future<String?> confirmTestRideClose(BuildContext context, {
  required int language, required bool driver, required bool early,
}) {
  String tr(String ar, String fr, String en) => [ar, fr, en][language];
  String? reason;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(builder: (context, setDialogState) {
      return Directionality(
        textDirection: language == 0 ? TextDirection.rtl : TextDirection.ltr,
        child: AlertDialog(
          title: Text(early
            ? tr('تأكيد الإنهاء المبكر؟', 'Confirmer la fin anticipée ?', 'Confirm early end?')
            : driver
              ? tr('إلغاء قبول الرحلة؟', 'Annuler votre acceptation ?', 'Cancel acceptance?')
              : tr('إلغاء الرحلة؟', 'Annuler la course ?', 'Cancel ride?')),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(early
                ? tr('ستنتهي الرحلة التجريبية قبل اكتمالها وسيتوقف التتبع.', 'La course test se terminera avant son achèvement et le suivi cessera.', 'This test ride will end early and tracking will stop.')
                : driver
                  ? tr('سيتم إيقاف التتبع وسيعود طلب الزبون إلى قائمة الطلبات المتاحة.', 'Le suivi cessera et la demande redeviendra disponible.', 'Tracking will stop and the request will become available again.')
                  : tr('سيُلغى الطلب نهائيًا وسيتوقف التتبع.', 'La demande sera annulée définitivement et le suivi cessera.', 'The request will be cancelled and tracking will stop.')),
              const SizedBox(height: 14),
              Text(tr('اختر السبب', 'Choisissez un motif', 'Select a reason')),
              const SizedBox(height: 6),
              for (final entry in _reasons.entries)
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.value[language]),
                  value: entry.key,
                  groupValue: reason,
                  onChanged: (value) => setDialogState(() => reason = value),
                ),
              Text(tr('اختبار فقط — لا رسوم أو دفع حقيقي.', 'Test uniquement — aucun frais ni paiement réel.', 'Test only — no real fee or payment.')),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context),
              child: Text(tr('تراجع', 'Retour', 'Go back'))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9C382C),foregroundColor:Colors.white),
              onPressed: reason == null ? null : () => Navigator.pop(context, reason),
              child: Text(tr('تأكيد', 'Confirmer', 'Confirm')),
            ),
          ],
        ),
      );
    }),
  );
}
