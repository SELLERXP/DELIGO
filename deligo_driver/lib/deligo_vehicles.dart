import 'package:flutter/material.dart';

String vehicleText(int l,String ar,String fr,String en)=>[ar,fr,en][l.clamp(0,2).toInt()];

/// Canonical codes. They are validated again on the server; the UI is not an
/// authorization boundary.
class DeligoVehicle {
  const DeligoVehicle(this.code,this.group,this.icon,this.labels);
  final String code;
  final String group;
  final IconData icon;
  final List<String> labels;
  String name(int l)=>labels[l.clamp(0,2).toInt()];
}
const deligoVehicles=<DeligoVehicle>[
  DeligoVehicle('bicycle','two',Icons.pedal_bike_outlined,['دراجة هوائية','Vélo','Bicycle']),
  DeligoVehicle('electric_bicycle','two',Icons.electric_bike_outlined,['دراجة هوائية كهربائية','Vélo électrique','Electric bicycle']),
  DeligoVehicle('motorcycle','two',Icons.two_wheeler_outlined,['دراجة نارية','Moto','Motorcycle']),
  DeligoVehicle('electric_motorcycle','two',Icons.electric_moped_outlined,['دراجة نارية كهربائية','Moto électrique','Electric motorcycle']),
  DeligoVehicle('scooter','two',Icons.moped_outlined,['سكوتر','Scooter','Scooter']),
  DeligoVehicle('car','passenger',Icons.directions_car_outlined,['سيارة عادية','Voiture standard','Standard car']),
  DeligoVehicle('comfort_car','passenger',Icons.airline_seat_recline_extra,['سيارة مريحة','Confort','Comfort car']),
  DeligoVehicle('premium_car','passenger',Icons.diamond_outlined,['سيارة فاخرة','Premium','Premium car']),
  DeligoVehicle('minivan','passenger',Icons.airport_shuttle_outlined,['ميني فان','Monospace','Minivan']),
  DeligoVehicle('minibus','passenger',Icons.directions_bus_outlined,['حافلة صغيرة','Minibus','Minibus']),
  DeligoVehicle('pickup','cargo',Icons.local_shipping_outlined,['بيك أب','Pick-up','Pickup']),
  DeligoVehicle('cargo_van','cargo',Icons.airport_shuttle_outlined,['فورغون للبضائع','Fourgon','Cargo van']),
  DeligoVehicle('light_truck','cargo',Icons.local_shipping_outlined,['شاحنة صغيرة','Camion léger','Light truck']),
  DeligoVehicle('medium_truck','cargo',Icons.local_shipping_rounded,['شاحنة متوسطة','Camion moyen','Medium truck']),
  DeligoVehicle('heavy_truck','cargo',Icons.fire_truck_outlined,['شاحنة كبيرة','Poids lourd','Heavy truck']),
  DeligoVehicle('tow_truck','cargo',Icons.build_circle_outlined,['شاحنة ديباناج','Dépanneuse','Tow truck']),
  DeligoVehicle('boat','water',Icons.directions_boat_outlined,['قارب / نقل بحري','Bateau / transport maritime','Boat / marine transport']),
];
String vehicleName(int l,Object? code) {
  for(final v in deligoVehicles){if(v.code==code)return v.name(l);}
  return vehicleText(l,'غير محددة','Non renseigné','Not assigned');
}
String vehicleGroup(int l,String group)=>switch(group) {
  'two'=>vehicleText(l,'دراجات وسكوتر','Deux-roues','Two-wheelers'),
  'passenger'=>vehicleText(l,'مركبات الركاب','Transport de passagers','Passenger vehicles'),
  'cargo'=>vehicleText(l,'النقل والشحن','Fret et transport','Cargo & freight'),
  _=>vehicleText(l,'النقل البحري','Transport maritime','Marine transport'),
};
const vehicleGroups=['two','passenger','cargo','water'];

String vehicleBackendMessage(int language,String? code)=>switch(code){
  'PGRST202'||'42883'=>vehicleText(language,'خدمة اعتماد المركبات غير متوفرة في قاعدة البيانات. تواصل مع الإدارة.','Fonction véhicule absente. Contactez le gestionnaire.','Vehicle approval function is missing. Contact the administrator.'),
  '42501'||'PGRST301'=>vehicleText(language,'الحساب لا يملك صلاحية اعتماد المركبة.','Compte non autorisé pour cette opération.','Account is not authorized for vehicle approval.'),
  _=>vehicleText(language,'تعذر تأكيد طلب المركبة. حدّث الحالة وتحقق من الاتصال.','Demande non confirmée. Actualisez et vérifiez la connexion.','Vehicle request unconfirmed. Refresh and check your connection.'),
};

/// No default selection: a driver's vehicle must be explicitly chosen.
class DeligoVehiclePicker extends StatelessWidget {
  const DeligoVehiclePicker({super.key,required this.language,required this.value,required this.onChanged});
  final int language;
  final String? value;
  final ValueChanged<String>? onChanged;
  @override Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(vehicleText(language,'وسيلة النقل','Moyen de transport','Vehicle type'),style:Theme.of(context).textTheme.titleMedium),
      const SizedBox(height:8),
      OutlinedButton.icon(
        icon:const Icon(Icons.directions_car_outlined),
        label:Text(value==null?vehicleText(language,'اختر وسيلة النقل','Choisir le véhicule','Choose your vehicle'):vehicleName(language,value)),
        onPressed:onChanged==null?null:()async{
          FocusManager.instance.primaryFocus?.unfocus();
          final result=await showModalBottomSheet<String>(
            context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,
            builder:(sheet)=>Directionality(textDirection:language==0?TextDirection.rtl:TextDirection.ltr,
              child:FractionallySizedBox(heightFactor:.87,child:ListView(
                padding:const EdgeInsets.fromLTRB(16,0,16,24),children:[
                  Text(vehicleText(language,'اختر نوع المركبة','Type de véhicule','Vehicle type'),style:Theme.of(sheet).textTheme.headlineSmall),
                  for(final group in vehicleGroups)...[
                    const SizedBox(height:16),
                    Text(vehicleGroup(language,group),style:Theme.of(sheet).textTheme.titleMedium),
                    const SizedBox(height:6),
                    for(final vehicle in deligoVehicles.where((v)=>v.group==group))
                      Card(child:ListTile(key:ValueKey('vehicle-option-${vehicle.code}'),minTileHeight:56,leading:Icon(vehicle.icon),
                        title:Text(vehicle.name(language)),selected:value==vehicle.code,
                        trailing:Icon(value==vehicle.code?Icons.check_circle:Icons.circle_outlined),
                        onTap:()=>Navigator.pop(sheet,vehicle.code))),
                  ],
                ],
              ))),
          );
          if(result!=null&&context.mounted)onChanged?.call(result);
        },
      ),
    ],
  );
}
