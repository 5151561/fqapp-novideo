// 在宿主机（flutter_tester）上跑 `integration_test/app_smoke_test.dart` 的同一份
// 流程。CI 和没有设备的机器靠它守住核心链路；上设备的入口见那个文件的文件头。

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/api_client.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:hive_ce/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../integration_test/app_smoke_test.dart';

void main() {
  // 单例的回退传输在构造时抓住当时的 `http.Client`：先在记录器里把它建出来，
  // 之后任何绕过 provider 的请求都会留下路径。
  final singletonRequests = <String>[];
  http.runWithClient(
    () => ApiClient.instance,
    () => MockClient((request) async {
      singletonRequests.add(request.url.path);
      return http.Response.bytes(
        utf8.encode(jsonEncode({'code': 0, 'data': const <String, Object>{}})),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );

  Directory? directory;
  tearDownAll(() async {
    await Hive.close();
    final created = directory;
    if (created != null && created.existsSync()) {
      await created.delete(recursive: true);
    }
  });

  smokeMain(
    singletonRequests: singletonRequests,
    // 宿主机没有 path_provider：把 Hive 指到临时目录，只开链路上用得到的库。
    initializer: () async {
      SharedPreferences.setMockInitialValues({});
      directory = await Directory.systemTemp.createTemp('fqapp-smoke-');
      Hive.init(directory!.path);
      await LibraryStore.instance.init();
      await ShelfStore.instance.init();
      await ShelfGroupStore.instance.init();
      await ShelfViewStore.instance.load();
    },
  );
}
