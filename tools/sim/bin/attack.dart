// Security / robustness probes against a real DeviceMesh coordinator on the LAN.
// Usage: dart run bin/attack.dart <test> <inviteUri>
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:mesh_core/mesh_core.dart';

late PairingInvite inv;
String get host => inv.host;
int get port => inv.port;

Future<void> main(List<String> args) async {
  inv = PairingInvite.fromUri(Uri.parse(File(args[1]).readAsStringSync().trim()));
  switch (args[0]) {
    case 'wrongcode':
      await wrongCode(int.tryParse(args.elementAtOrNull(2) ?? '') ?? 5);
    case 'nohello':
      await noHello();
    case 'flood':
      await unpairedFlood(int.tryParse(args.elementAtOrNull(2) ?? '') ?? 40);
    case 'bigframe':
      await bigFrame();
    case 'garbage':
      await garbage();
    case 'halfopen':
      await halfOpenTcp(int.tryParse(args.elementAtOrNull(2) ?? '') ?? 300);
    case 'http':
      await httpProbe();
  }
  exit(0);
}

Future<void> wrongCode(int n) async {
  for (var i = 0; i < n; i++) {
    final w = MeshWorker('attacker-$i', const MeshConfig(),
        capsProvider: () async => const Capabilities(deviceModel: 'ATTACKER'));
    final rej = w.events
        .firstWhere((e) => e.type == WorkerEventType.rejected)
        .timeout(const Duration(seconds: 6), onTimeout: () => const WorkerEvent(WorkerEventType.disconnected));
    final sw = Stopwatch()..start();
    try {
      await w.connectInvite(inv.copyWith(code: JoinCode.generate()));
    } catch (e) {
      print('wrongcode $i: connect threw $e');
    }
    final e = await rej;
    print('wrongcode $i: ${e.type} ${e.detail ?? ''} in ${sw.elapsedMilliseconds}ms connected=${w.isConnected}');
    await w.leave();
  }
}

Future<void> noHello() async {
  final ws = await WebSocket.connect('ws://$host:$port');
  final sw = Stopwatch()..start();
  final done = Completer<void>();
  ws.listen((_) {}, onDone: () => done.complete());
  await done.future.timeout(const Duration(seconds: 20), onTimeout: () {
    print('nohello: still open after 20 s (BAD)');
  });
  print('nohello: closed after ${sw.elapsedMilliseconds}ms code=${ws.closeCode}');
}

Future<void> unpairedFlood(int n) async {
  final socks = <WebSocket>[];
  var refused = 0;
  for (var i = 0; i < n; i++) {
    try {
      final ws = await WebSocket.connect('ws://$host:$port').timeout(const Duration(seconds: 3));
      socks.add(ws);
      ws.listen((_) {}, onDone: () {});
    } catch (e) {
      refused++;
    }
  }
  await Future<void>.delayed(const Duration(milliseconds: 800));
  final open = socks.where((s) => s.readyState == WebSocket.open).length;
  print('flood: attempted=$n upgraded=${socks.length} refused=$refused stillOpenAfter0.8s=$open');
  // While flooded, can a legitimate (wrong-code) handshake still get an answer?
  final w = MeshWorker('probe', const MeshConfig(),
      capsProvider: () async => const Capabilities(deviceModel: 'PROBE'));
  final sw = Stopwatch()..start();
  final rej = w.events
      .firstWhere((e) => e.type == WorkerEventType.rejected)
      .timeout(const Duration(seconds: 8), onTimeout: () => const WorkerEvent(WorkerEventType.disconnected));
  try {
    await w.connectInvite(inv.copyWith(code: JoinCode.generate()));
  } catch (e) {
    print('flood: probe connect threw $e');
  }
  print('flood: probe got ${(await rej).type} in ${sw.elapsedMilliseconds}ms');
  await w.leave();
  await Future<void>.delayed(const Duration(seconds: 6));
  final open2 = socks.where((s) => s.readyState == WebSocket.open).length;
  print('flood: stillOpenAfter6s=$open2');
  for (final s in socks) {
    await s.close();
  }
}

Future<void> bigFrame() async {
  final ws = await WebSocket.connect('ws://$host:$port');
  final done = Completer<void>();
  ws.listen((_) {}, onDone: () => done.complete(), onError: (_) {});
  final big = Uint8List(8 * 1024 * 1024);
  final sw = Stopwatch()..start();
  try {
    ws.add(big);
  } catch (e) {
    print('bigframe: add threw $e');
  }
  await done.future.timeout(const Duration(seconds: 20), onTimeout: () {
    print('bigframe: not closed after 20 s (BAD)');
  });
  print('bigframe: closed after ${sw.elapsedMilliseconds}ms code=${ws.closeCode}');
}

Future<void> garbage() async {
  final cases = <String, Object>{
    'text-notjson': 'hello there',
    'json-array': '[1,2,3]',
    'json-hello-missing-fields': jsonEncode({'type': 'hello', 'from': 'x', 'seq': 1, 'ts': 0, 'payload': {}}),
    'json-huge-seq': jsonEncode({'type': 'hello', 'from': 'x', 'seq': 1 << 62, 'ts': 0, 'payload': {'caps': 5}}),
    'binary-random': Uint8List.fromList(List.generate(512, (_) => Random().nextInt(256))),
    'binary-empty': Uint8List(0),
  };
  for (final e in cases.entries) {
    final ws = await WebSocket.connect('ws://$host:$port');
    final msgs = <Object?>[];
    final done = Completer<void>();
    ws.listen(msgs.add, onDone: () => done.complete(), onError: (_) {});
    ws.add(e.value);
    await done.future.timeout(const Duration(seconds: 8), onTimeout: () {});
    print('garbage ${e.key}: closed=${ws.readyState == WebSocket.closed} code=${ws.closeCode} replies=${msgs.length}');
    await ws.close();
  }
  final r = await HttpClient().getUrl(Uri.parse('http://$host:$port/mesh')).then((q) => q.close());
  print('garbage: coordinator still answers /mesh -> ${r.statusCode}');
}

Future<void> halfOpenTcp(int n) async {
  final socks = <Socket>[];
  var failed = 0;
  for (var i = 0; i < n; i++) {
    try {
      final s = await Socket.connect(host, port, timeout: const Duration(seconds: 3));
      s.write('GET / HTTP/1.1\r\nHost: x\r\n'); // never finish the request
      socks.add(s);
    } catch (_) {
      failed++;
    }
  }
  print('halfopen: opened=${socks.length} failed=$failed');
  final sw = Stopwatch()..start();
  try {
    final r = await HttpClient()
        .getUrl(Uri.parse('http://$host:$port/mesh'))
        .then((q) => q.close())
        .timeout(const Duration(seconds: 8));
    print('halfopen: /mesh still answers ${r.statusCode} in ${sw.elapsedMilliseconds}ms');
  } catch (e) {
    print('halfopen: /mesh FAILED while flooded: $e');
  }
  await Future<void>.delayed(const Duration(seconds: 30));
  var alive = 0;
  for (final s in socks) {
    try {
      s.write('X-a: b\r\n');
      await s.flush();
      alive++;
    } catch (_) {}
  }
  print('halfopen: half-open sockets still accepted after 30 s: $alive/${socks.length}');
  for (final s in socks) {
    s.destroy();
  }
}

Future<void> httpProbe() async {
  for (final p in ['/mesh', '/', '/mesh?x=1', '/../', '/invite', '/code']) {
    try {
      final r = await HttpClient().getUrl(Uri.parse('http://$host:$port$p')).then((q) => q.close());
      final body = await r.transform(utf8.decoder).join();
      print('http $p -> ${r.statusCode} ${body.length > 120 ? body.substring(0, 120) : body}');
    } catch (e) {
      print('http $p -> $e');
    }
  }
}
