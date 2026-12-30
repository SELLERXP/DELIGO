import 'dart:async';
import 'parcel_weight.dart';
import 'package:flutter/material.dart';
import 'ride_history_service.dart';
import 'trip_experience.dart';
import 'trip_chat.dart';
import 'pickup_pin.dart';
import 'trip_share.dart';
import 'support_center.dart';
import 'package:url_launcher/url_launcher.dart';
import 'rider_tracking.dart';
import 'ride_close_dialog.dart';

const _green = Color(0xFF075F54);
const _ink = Color(0xFF15332F);
const _muted = Color(0xFF52645E);
const _line = Color(0xFFE0E8E3);

/// Private test ride history. On a fresh login, the previous ride is recovered
/// from Supabase even if the booking form has been reset or the browser closed.
class RideHistoryPanel extends StatefulWidget {
  const RideHistoryPanel({
    super.key,
    required this.language,
    this.apiKey = '',
    this.latestSavedId,
    this.loadHistory,
    this.closeRide,
    this.onRideClosed,
    this.onRebook,
  });

  final int language;
  final String apiKey;
  final String? latestSavedId;
  // An injectable loader lets widget tests run offline; production uses RPC.
  final Future<List<RiderHistoryItem>> Function()? loadHistory;
  final Future<String> Function(String, String, bool)? closeRide;
  final ValueChanged<String>? onRideClosed;
  final ValueChanged<RiderHistoryItem>? onRebook;

  @override
  State<RideHistoryPanel> createState() => _RideHistoryPanelState();
}

class _RideHistoryPanelState extends State<RideHistoryPanel> with WidgetsBindingObserver {
  List<RiderHistoryItem>? _items;
  late final Timer _timer;
  bool _loading = false;
  bool _failed = false;
  bool _expanded = false;
  String? _trackingRideId;
  bool _active = true;
  bool _contactReady = false;
  bool _reloadPending = false;
  bool _closing = false;
  bool _submittingClose = false;
  String? _closeMessage;

  String tr(String ar, String fr, String en) => [ar, fr, en][widget.language];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _active = lifecycle == null || lifecycle == AppLifecycleState.resumed || lifecycle == AppLifecycleState.inactive;
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_active && !_loading && !_closing) _refresh();
    });
  }

  @override
  void didUpdateWidget(covariant RideHistoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.latestSavedId != null && widget.latestSavedId != oldWidget.latestSavedId) {
      // A new booking has just been confirmed by the server.
      _refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (!_active) _contactReady=false;
    if (_active && mounted && !_closing) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    if (_loading) {
      _reloadPending = true;
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final loader = widget.loadHistory ?? const RideHistoryService().load;
      final result = await loader();
      if (mounted) {
        setState(() {
          _items = result;
          _contactReady=_active;
          if (!result.any((item) => item.id == _trackingRideId &&
              (item.status == TestDispatchStatus.accepted || item.status == TestDispatchStatus.arrived ||
                  item.status == TestDispatchStatus.inProgress))) _trackingRideId = null;
        });
        for (final item in result) {
          if (item.id == widget.latestSavedId && !item.status.canClose) {
            widget.onRideClosed?.call(item.id);
            break;
          }
        }
      }
    } catch (_) {
      // Do not display unverified or stale private data after a failed refresh.
      if (mounted) {
        setState(() {
          _items = null;
          _failed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_reloadPending) {
          _reloadPending = false;
          unawaited(_refresh());
        }
      }
    }
  }

  Future<void> _confirmClose(RiderHistoryItem item) async {
    if (_loading || _closing || !item.status.canClose) return;
    setState(() { _closing = true; _closeMessage = null; });
    final early = item.status == TestDispatchStatus.inProgress;
    try {
      final reason = await confirmTestRideClose(context, language: widget.language,
        driver: false, early: early);
      if (!mounted || reason == null) return;
      setState(() {
        _submittingClose = true;
        if (_trackingRideId == item.id) _trackingRideId = null;
      });
      final action = widget.closeRide ?? const RideHistoryService().close;
      final result = await action(item.id, reason, early);
      if (!mounted) return;
      setState(() {
        _closeMessage = switch (result) {
          'test_cancelled' => tr('تم إلغاء الرحلة.', 'Course annulée.', 'Ride cancelled.'),
          'test_ended_early' => tr('تم إنهاء الرحلة مبكرًا.', 'Fin anticipée confirmée.', 'Ride ended early.'),
          'stage_changed' => tr('تغيرت حالة الرحلة. تحقق منها قبل المحاولة مجددًا.', 'Statut modifié. Vérifiez avant de réessayer.', 'Ride status changed. Review before retrying.'),
          _ => tr('لم يؤكد الخادم الإلغاء. تحقق من حالة الرحلة.', 'Annulation non confirmée. Vérifiez le statut.', 'Cancellation not confirmed. Check ride status.'),
        };
      });
      await _refresh();
    } catch (_) {
      if (!mounted) return;
      setState(() => _closeMessage = tr('تعذر تأكيد العملية. يتم تحديث الرحلات.', 'Opération non confirmée. Actualisation.', 'Unable to confirm. Refreshing rides.'));
      await _refresh();
    } finally {
      if (mounted) setState(() { _closing = false; _submittingClose = false; });
    }
  }

  String _date(DateTime value) {
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} · ${two(local.hour)}:${two(local.minute)}';
  }

  Widget _status(RiderHistoryItem item) {
    final waiting = item.status == TestDispatchStatus.requested;
    final cancelled = item.status == TestDispatchStatus.cancelled || item.status == TestDispatchStatus.endedEarly;
    final label = item.isDelivery?switch(item.status){
      TestDispatchStatus.requested=>tr('في انتظار السائق','En attente du chauffeur','Waiting for driver'),
      TestDispatchStatus.accepted=>tr('تم قبول التوصيل','Livraison acceptée','Delivery accepted'),
      TestDispatchStatus.arrived=>tr('وصل السائق للاستلام','Arrivé pour collecte','Driver at pickup'),
      TestDispatchStatus.inProgress=>item.isFood?tr('الطعام في الطريق','Repas en route','Food on the way'):tr('الطرد في الطريق','Colis en route','Parcel in transit'),
      TestDispatchStatus.completed=>item.isFood?tr('تم توصيل الطعام تجريبيًا','Repas livré (test)','Food delivered (test)'):tr('تم تسليم الطرد تجريبيًا','Colis livré (test)','Parcel delivered (test)'),
      TestDispatchStatus.cancelled=>tr('تم إلغاء التوصيل','Livraison annulée','Delivery cancelled'),
      TestDispatchStatus.endedEarly=>tr('توصيل منتهٍ دون تسليم','Livraison interrompue','Delivery ended without delivery'),
    }:switch (item.status) {
      TestDispatchStatus.requested => tr('في انتظار السائق', 'En attente du chauffeur', 'Waiting for a driver'),
      TestDispatchStatus.accepted => tr('تم قبول الرحلة', 'Course acceptée', 'Ride accepted'),
      TestDispatchStatus.arrived => tr('وصل السائق', 'Le chauffeur est arrivé', 'Driver arrived'),
      TestDispatchStatus.inProgress => tr('الرحلة جارية', 'Course en cours', 'Ride in progress'),
      TestDispatchStatus.completed => tr('تم إنهاء الرحلة', 'Course terminée', 'Ride completed'),
      TestDispatchStatus.cancelled => tr('تم إلغاء الرحلة', 'Course annulée', 'Ride cancelled'),
      TestDispatchStatus.endedEarly => tr('تم إنهاء الرحلة مبكرًا', 'Fin anticipée de course', 'Ride ended early'),
    };
    final icon = switch (item.status) {
      TestDispatchStatus.requested => Icons.schedule_rounded,
      TestDispatchStatus.arrived => Icons.location_on_rounded,
      TestDispatchStatus.inProgress => Icons.directions_car_rounded,
      TestDispatchStatus.cancelled || TestDispatchStatus.endedEarly => Icons.cancel_outlined,
      _ => Icons.check_circle_rounded,
    };
    final color = cancelled ? const Color(0xFF9C382C) : waiting ? const Color(0xFF805514) : _green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cancelled ? const Color(0xFFFBE8E5) : waiting ? const Color(0xFFFFF1D8) : const Color(0xFFDCEFE5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 19),
        const SizedBox(width: 7),
        Flexible(child: Text(label,
          style: TextStyle(color: color, fontWeight: FontWeight.w800),
        )),
      ]),
    );
  }

  Widget _driverContact(RiderHistoryItem item) {
    final phone=item.driverPhone;
    return Container(
      padding:const EdgeInsets.all(12),
      decoration:BoxDecoration(color:const Color(0xFFE5F2EC),borderRadius:BorderRadius.circular(12)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(widget.loadHistory==null)
          RiderDriverDetails(key:ValueKey('driver-details-${item.assignmentId}'),item:item,language:widget.language)
        else
          Text(item.driverName??tr('السائق المعيّن','Chauffeur assigné','Assigned driver'),
            style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16)),
        const SizedBox(height:12),
        if(phone==null)
          Text(tr('لم يشارك السائق رقم هاتف للتواصل.','Le chauffeur n’a pas partagé de numéro.','Driver has not shared a phone number.'))
        else ...[
          SelectableText(phone,textDirection:TextDirection.ltr,style:const TextStyle(fontWeight:FontWeight.w700)),
          Text(tr('رقم شاركه السائق؛ غير متحقق منه.','Numéro partagé par le chauffeur, non vérifié.','Driver-shared number; unverified.'),
            style:const TextStyle(fontSize:12,color:_muted)),
          OutlinedButton.icon(
            onPressed:!_active||_closing?null:()async{
              try{
                // Opens the dialer; never makes a call automatically.
                final opened=await launchUrl(Uri(scheme:'tel',path:phone));
                if(opened)return;
              }catch(_){}
              if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
                tr('تعذر فتح الاتصال. يمكنك نسخ الرقم.','Impossible d’ouvrir le téléphone. Copiez le numéro.','Could not open dialer. Copy the number instead.'))));
            },icon:const Icon(Icons.call_outlined),label:Text(tr('اتصل بالسائق','Appeler le chauffeur','Call driver'))),
        ],
      ]),
    );
  }

  Widget _compactRide(RiderHistoryItem item)=>Card(
    key:ValueKey('rider-card-${item.id}'),
    margin:EdgeInsets.zero,
    child:ExpansionTile(
      key:PageStorageKey('rider-summary-${item.id}'),
      leading:Icon(item.isFood?Icons.restaurant: item.isParcel?Icons.inventory_2_outlined:Icons.route_outlined,color:_green),
      title:Text('${item.fareDzd} DZD',textDirection:TextDirection.ltr,
        style:const TextStyle(fontWeight:FontWeight.w800)),
      subtitle:Wrap(spacing:6,children:[_status(item),
        Text('${(item.distanceMeters/1000).toStringAsFixed(1)} km')]),
      children:[_ride(item)],
    ),
  );

  Widget _ride(RiderHistoryItem item) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F8F5),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: _line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(item.isFood?Icons.restaurant:item.isParcel?Icons.inventory_2_outlined:Icons.route_rounded, color: _green, size: 21),
          const SizedBox(width: 8),
          Expanded(child: Text(
            '#${item.id.length > 8 ? item.id.substring(0, 8) : item.id}',
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.start,
            style: const TextStyle(fontWeight: FontWeight.w700, color: _ink),
          )),
          Text('${item.fareDzd} DZD', textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _green)),
        ]),
        const SizedBox(height: 8),
        Text(_date(item.createdAt), style: const TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 12),
        _status(item),
        const SizedBox(height: 10),
        Wrap(spacing: 12, runSpacing: 6, children: [
          Text('${(item.distanceMeters / 1000).toStringAsFixed(1)} ${tr('كم', 'km', 'km')}'),
          Text('${(item.durationSeconds / 60).ceil()} ${tr('دقيقة', 'min', 'min')}'),
          Text(item.isFood?tr('توصيل طعام — رسوم التوصيل فقط','Livraison repas — frais de livraison','Food delivery — delivery fee only'):item.isParcel?tr('طرد تجريبي','Colis test','Test parcel'):tr('رحلة تجريبية', 'Course de test', 'Test ride'),
            style: const TextStyle(color: _muted)),
        ]),
        if(item.isParcel)Text(tr('وزن الطرد','Poids du colis','Parcel weight')+': '+(item.parcelWeightG==null?
          tr('غير مسجل (طلب قديم)','Non enregistré (ancien colis)','Not recorded (legacy parcel)'):formatParcelWeight(item.parcelWeightG!))),
        if (item.status == TestDispatchStatus.cancelled || item.status == TestDispatchStatus.endedEarly) ...[
          const SizedBox(height: 8),
          if (item.closeReason != null)
            Text('${closeActorLabel(item.closedBy, widget.language)} · ${closeReasonLabel(item.closeReason, widget.language)}'),
          Text(tr('رسوم الإلغاء: 0 DZD — السعر أعلاه تقديري فقط.',
            'Frais d’annulation : 0 DZD — prix ci-dessus estimatif.', 'Cancellation fee: 0 DZD — estimate above only.'),
            style: const TextStyle(color: _muted)),
        ],
        if (item.driverAssigned && _active && _contactReady && !_closing) ...[
          const SizedBox(height:10),
          _driverContact(item),
        ],
        if(widget.loadHistory==null&&item.driverAssigned&&item.assignmentId!=null&&_active&&_contactReady&&!_closing)...[
          const SizedBox(height:8),
          TripChatButton(assignmentId:item.assignmentId!,language:widget.language),
          if(!item.isDelivery&&(item.status==TestDispatchStatus.accepted||item.status==TestDispatchStatus.arrived))
            RiderPinButton(assignmentId:item.assignmentId!,language:widget.language),
          if(item.hasEndpoints)TripShareButton(item:item,language:widget.language),
        ],
        if(widget.loadHistory==null&&item.status==TestDispatchStatus.completed&&item.assignmentId!=null&&_contactReady)...[
          const SizedBox(height:8),
          TripRatingButton(key:ValueKey('rating-${item.assignmentId}'),item:item,language:widget.language,onChanged:_refresh),
        ],
        if(_contactReady&&_active&&!_closing)Wrap(spacing:8,runSpacing:8,children:[
          if(widget.loadHistory==null)SupportCenterButton(language:widget.language,rideId:item.id),
          if(!item.isDelivery&&!item.status.canClose&&item.hasEndpoints&&widget.onRebook!=null)
            OutlinedButton.icon(onPressed:()=>widget.onRebook!(item),icon:const Icon(Icons.replay_outlined),
              label:Text(tr('استعادة المسار','Réutiliser le trajet','Reuse route'))),
        ]),
        if (item.status.canClose) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: ValueKey('cancel-${item.id}'),
            style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF9C382C)),
            onPressed: _closing || _loading ? null : () => _confirmClose(item),
            icon: const Icon(Icons.cancel_outlined),
            label: Text(item.status == TestDispatchStatus.inProgress
              ? (item.isDelivery?tr('إنهاء التوصيل دون تسليم','Interrompre la livraison','End delivery without handoff'):tr('إنهاء مبكر للرحلة', 'Fin anticipée de course', 'End ride early'))
              : (item.isDelivery?tr('إلغاء التوصيل','Annuler la livraison','Cancel delivery'):tr('إلغاء الرحلة', 'Annuler la course', 'Cancel ride'))),
          ),
        ],
        if (widget.loadHistory == null && (item.status == TestDispatchStatus.accepted ||
            item.status == TestDispatchStatus.arrived ||
            item.status == TestDispatchStatus.inProgress)) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: ValueKey('track-${item.id}'),
            onPressed: _closing ? null : () => setState(() => _trackingRideId = _trackingRideId == item.id ? null : item.id),
            icon: Icon(_trackingRideId == item.id ? Icons.expand_less_rounded : Icons.map_outlined),
            label: Text(_trackingRideId == item.id
                ? tr('إغلاق خريطة التتبع', 'Fermer le suivi', 'Close tracking map')
                : tr('تتبع موقع السائق', 'Suivre le chauffeur', 'Track driver location')),
          ),
          if (_trackingRideId == item.id) RiderTrackingPanel(
            key: ValueKey('tracking-panel-${item.id}'),
            rideId: item.id, apiKey: widget.apiKey, language: widget.language,approaching:item.status==TestDispatchStatus.accepted,
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items ?? const <RiderHistoryItem>[];
    // Put a current assigned ride first, even if a newer request is waiting.
    RiderHistoryItem? current;
    for(final item in items){
      if(item.driverAssigned){current=item;break;}
    }
    if(current==null){
      for(final item in items){
        if(item.status.canClose){current=item;break;}
      }
    }
    final shownCurrent=current;
    final remaining=items.where((item)=>item.id!=shownCurrent?.id).toList();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.history_rounded, color: _green, size: 25),
          const SizedBox(width: 9),
          Expanded(child: Text(tr('طلباتي (رحلاتي والطرود)', 'Mes demandes', 'My requests'),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink))),
          IconButton(
            key: const ValueKey('refresh-ride-history'),
            tooltip: tr('تحديث الرحلات', 'Actualiser les courses', 'Refresh rides'),
            onPressed: _loading || _closing ? null : () => _refresh(),
            icon: const Icon(Icons.refresh_rounded, color: _green),
          ),
        ]),
        if (_closeMessage != null)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_closeMessage!, style: const TextStyle(fontWeight: FontWeight.w700))),
        if (_submittingClose) const LinearProgressIndicator(),
        if (_loading && _items == null)
          const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator())
        else if (_failed)
          Text(tr(
            'تعذر التحقق من حالة الرحلات. تحقق من الاتصال ومن تنفيذ ملف SQL الجديد، ثم اضغط تحديث.',
            'Statut indisponible. Vérifiez la connexion et la nouvelle migration SQL, puis actualisez.',
            'Ride status unavailable. Check your connection and the new SQL migration, then refresh.',
          ), style: const TextStyle(color: Color(0xFF9C382C)))
        else if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(tr('لا توجد رحلات تجريبية محفوظة بعد.', 'Aucune course de test enregistrée.', 'No saved test rides yet.'),
              style: const TextStyle(color: _muted)),
          )
        else ...[
          if(shownCurrent!=null)...[const SizedBox(height:9),_ride(shownCurrent)],
          for (final item in (_expanded ? remaining : shownCurrent==null?remaining.take(1):const <RiderHistoryItem>[])) ...[
            const SizedBox(height:9),
            _compactRide(item),
          ],
          if (remaining.length > (shownCurrent==null?1:0))
            TextButton.icon(
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(_expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded),
              label: Text(_expanded
                  ? tr('إخفاء الطلبات السابقة', 'Masquer les anciennes demandes', 'Hide older requests')
                  : tr('آخر ${items.length} طلب', '${items.length} dernières demandes', 'Last ${items.length} requests')),
            ),
          const SizedBox(height: 8),
          Text(tr('الحالة تتحدث تلقائيًا كل 10 ثوانٍ أثناء فتح التطبيق. اختبار فقط؛ لا نقل أو دفع حقيقي.',
            'Actualisation toutes les 10 secondes lorsque l’application est ouverte. Test uniquement.',
            'Updates every 10 seconds while the app is open. Test only; no real transport or payment.'),
            style: const TextStyle(fontSize: 12, color: _muted)),
        ],
      ]),
    );
  }
}
