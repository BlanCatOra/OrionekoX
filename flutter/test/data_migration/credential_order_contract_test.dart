import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
class GateVault implements OxVaultClient {
 final started = Completer<void>(); final release = Completer<void>();
 int calls = 0;
 @override Future<Map<String,String>> wrapBatch(Map<String,String> entries) async {
   calls++; if(calls==1) { started.complete(); await release.future; }
   return entries.map((k,v)=>MapEntry(k, 'ox1:${base64Encode(utf8.encode(v))}'));
 }
 @override Future<Map<String,OxUnwrapItem>> unwrapBatch(Map<String,String> entries) async => entries.map((k,v)=>MapEntry(k, OxUnwrapItem(status:OxUnwrapStatus.ok,value:utf8.decode(base64Decode(v.substring(4))))));
}
class FailingVault implements OxVaultClient {
 @override Future<Map<String,String>> wrapBatch(Map<String,String> entries) async => throw const OxVaultException('Synthetic unavailable');
 @override Future<Map<String,OxUnwrapItem>> unwrapBatch(Map<String,String> entries) async => {};
}
void main() {
 test('confirmed credential save preserves newer draft and preferences', () async {
  final dir = await Directory.systemTemp.createTemp('credential_order_');
  final vault = GateVault();
  final path = '${dir.path}/state.json';
  final persistence = OxPersistenceService(filePath:path,vaultClient:vault);
  addTearDown(() async {if(!vault.release.isCompleted)vault.release.complete();await persistence.flush();await dir.delete(recursive:true);});
  final first = <String,dynamic>{'providers':[{'id':'p','apiKey':'synthetic-credential'}],'preference':'before','chatDrafts':<String,String>{}};
  final saving = persistence.saveConfirmed(first);
  await vault.started.future.timeout(const Duration(seconds:5));
  persistence.saveSync({...first,'preference':'after','chatDrafts':{'s':'new draft'}});
  vault.release.complete();
  await saving; await persistence.flush(throwOnError:true);
  final disk = jsonDecode(await File(path).readAsString()) as Map;
  expect(disk['preference'],'after');
  expect(disk['chatDrafts'],{'s':'new draft'});
  expect(await File(path).readAsString(),isNot(contains('synthetic-credential')));
 });
 test('failed legacy migration preserves credentials during preference save', () async {
  final dir=await Directory.systemTemp.createTemp('credential_legacy_');
  final path='${dir.path}/state.json';
  final initial={'providers':[{'id':'p','apiKey':'legacy-synthetic-credential'}],'preference':'before'};
  await File(path).writeAsString(jsonEncode(initial));
  final p=OxPersistenceService(filePath:path,vaultClient:FailingVault());
  addTearDown(() async {await p.flush();await dir.delete(recursive:true);});
  await p.initializeVault();
  final logical=p.loadSync();
  try { p.saveSync({...logical,'preference':'after'}); } on OxVaultException { /* Preserve the prior file when migration cannot complete. */ }
  await p.flush();
  final disk=jsonDecode(await File(path).readAsString()) as Map;
  expect((disk['providers'] as List).single['apiKey'],'legacy-synthetic-credential');
 });

 test('concurrent provider saves retain both records', () async {
  final dir=await Directory.systemTemp.createTemp('credential_providers_');
  final vault=GateVault();final path='${dir.path}/state.json';
  final persistence=OxPersistenceService(filePath:path,vaultClient:vault);
  final providers=OxAppProviders(persistence:persistence);
  addTearDown(() async {if(!vault.release.isCompleted)vault.release.complete();await persistence.flush();providers.dispose();await dir.delete(recursive:true);});
  OxProviderConfig config(String id)=>OxProviderConfig(id:id,name:id,endpoint:'http://127.0.0.1/v1',models:const ['test'],selectedModel:'test',apiKey:'synthetic-$id');
  final a=providers.saveProvider(config('provider_first'));
  await vault.started.future.timeout(const Duration(seconds:5));
  final b=providers.saveProvider(config('provider_second'));
  vault.release.complete();
  expect(await a,isTrue);expect(await b,isTrue);
  expect(providers.providers.map((p)=>p.id),containsAll(['provider_first','provider_second']));
  final disk=jsonDecode(await File(path).readAsString()) as Map;
  expect((disk['providers'] as List).map((p)=>p['id']),containsAll(['provider_first','provider_second']));
 });

}
