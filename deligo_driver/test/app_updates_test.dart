import 'package:flutter_test/flutter_test.dart';
import 'package:deligo_driver/app_updates.dart';
void main() {
  final entry={'url':'https://github.com/SELLERXP/DELIGO/releases/download/test/deligo.apk','version':'1.3.0','build':4,'bytes':123,'sha256':List.filled(64,'a').join()};
  Map<String,dynamic> manifest(Object? v)=>{'schema':1,'apps':{'rider':v}};
  test('only verified release metadata can advertise a build',(){
    expect(publishedBuild(manifest(entry),'rider'),4);
    expect(publishedBuild(manifest(null),'rider'),isNull);
    expect(publishedBuild(manifest({...entry,'url':'https://not-deligo.example/rider.apk'}),'rider'),isNull);
    expect(publishedBuild(manifest({...entry,'sha256':'bad'}),'rider'),isNull);
    expect(publishedBuild(manifest({...entry,'build':'4'}),'rider'),isNull);
    expect(publishedBuild(manifest(entry),'driver'),isNull);
  });
}
