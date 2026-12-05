import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mesh_core/mesh_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

void main() {
  late MeshCoordinator coord;
  late PairingInvite invite;
  final workers = <MeshWorker>[];

  Future<void> boot({MeshConfig? config}) async {
    final r = await bootSecure(config: config);
    coord = r.$1;
    invite = r.$2;
  }

  MeshWorker mk(String id, {MeshConfig? config, NodeIdentity? identity}) {
    final w = MeshWorker(id, config ?? cfg(),
        capsProvider: () async => simCaps(), identity: identity);
    w.registerHandler('sim', (t) async => TaskOutput({'i': t.params['i'], 'by': id}));
    workers.add(w);
    return w;
  }

  Future<String?> rejection(MeshWorker w) async {
    final e = await w.events
        .firstWhere((e) => e.type == WorkerEventType.rejected)
        .timeout(const Duration(seconds: 5));
    return e.detail;
  }

  tearDown(() async {
    for (final w in workers) {
      w.simulateCrash();
    }
    workers.clear();
    await coord.stop();
  });

  test('invite URI round-trips; join code format', () async {
    await boot();
    final u = invite.toUri();
    expect(u.scheme, 'devicemesh');
    final back = PairingInvite.fromUri(Uri.parse(u.toString()));
    expect(back.code, invite.code);
    expect(back.coordinatorPub, invite.coordinatorPub);
    expect(back.port, invite.port);
    expect(RegExp(r'^[0-9A-Z]{4}(-[0-9A-Z]{4}){3}$').hasMatch(invite.code), isTrue);
  });

  test('secure pairing ok; encrypted job completes', () async {
    await boot();
    final w = mk('a');
    await w.connectInvite(invite);
    await waitFor(() => aliveCount(coord) == 1);
    final r = await coord.submitJob('sim', inputs(30));
    expect(r.lost, 0);
    expect(coord.securityStats.encryptFrames, greaterThan(0));
    expect(coord.securityStats.decryptFrames, greaterThan(0));
    expect(coord.securityStats.badFrames, 0);
    final csv = coord.metrics.toCsv();
    for (final s in ['chunks', 'nodes', 'failovers', 'battery', 'crypto', 'streams']) {
      expect(csv, contains('# $s'));
    }
  });

  test('worker sends nothing in plaintext while the secure handshake runs', () async {
    await boot();
    // A 5 ms caps timer fires many times while keys are being derived; any
    // plaintext send in that window would be rejected as a bad frame.
    final fast = MeshConfig(
      heartbeatInterval: fastConfig.heartbeatInterval,
      missedBeatsForDead: fastConfig.missedBeatsForDead,
      capsInterval: const Duration(milliseconds: 5),
      chunkTimeout: fastConfig.chunkTimeout,
      maxInflightPerNode: fastConfig.maxInflightPerNode,
      reconnectBackoffMin: fastConfig.reconnectBackoffMin,
      reconnectBackoffMax: fastConfig.reconnectBackoffMax,
    );
    for (final id in ['p', 'q', 'r']) {
      final w = mk(id, config: fast);
      w.setConsent(const Consent(camera: true));
      await w.connectInvite(invite);
      w.setConsent(const Consent(camera: true, mic: true));
    }
    await waitFor(() => aliveCount(coord) == 3);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(coord.securityStats.badFrames, 0);
    // A consent change made mid-handshake still reaches the coordinator.
    await waitFor(() => coord.nodes.every((n) => n.consent.mic));
  });

  test('manual join with host+port+code (no QR key) pairs and works', () async {
    await boot();
    final resolved = await PairingInvite.resolve(
        host: invite.host, port: invite.port, code: invite.code.toLowerCase());
    expect(resolved.coordinatorPub, invite.coordinatorPub);
    expect(resolved.meshId, invite.meshId);
    final w = mk('m');
    await w.connectInvite(resolved);
    await waitFor(() => aliveCount(coord) == 1);
    final r = await coord.submitJob('sim', inputs(20));
    expect(r.lost, 0);
  });

  test('manual join with wrong code is rejected', () async {
    await boot();
    final resolved = await PairingInvite.resolve(
        host: invite.host, port: invite.port, code: 'AAAA-AAAA-AAAA-AAAA');
    final w = mk('m2');
    final rej = rejection(w);
    await w.connectInvite(resolved);
    expect(await rej, isNotNull);
    expect(aliveCount(coord), 0);
  });

  test('resolve rejects malformed code and unreachable host', () async {
    expect(() => PairingInvite.resolve(host: '127.0.0.1', port: 1, code: 'nope'),
        throwsFormatException);
    await expectLater(
        PairingInvite.resolve(host: '127.0.0.1', port: 1, code: 'AAAA-AAAA-AAAA-AAAA',
            timeout: const Duration(seconds: 1)),
        throwsA(anything));
  });

  test('coordinator security survives a restart (serialised)', () async {
    final a = await CoordinatorSecurity.create();
    a.pins['n1'] = PinRecord('cHVi', a.code);
    final b = await CoordinatorSecurity.fromJson(await a.toJson());
    expect(b.identity.publicKeyB64, a.identity.publicKeyB64);
    expect(b.code, a.code);
    expect(b.pins['n1']!.pub, 'cHVi');
    expect(() => CoordinatorSecurity.fromJson({}), throwsFormatException);
  });

  test('wrong code is rejected as unpaired', () async {
    await boot();
    final w = mk('bad');
    final rej = rejection(w);
    await w.connectInvite(invite.copyWith(code: JoinCode.generate()));
    expect(await rej, 'unpaired');
    expect(coord.securityStats.rejectedPeers, 1);
    expect(aliveCount(coord), 0);
    expect(w.isConnected, isFalse);
  });

  test('HELLO without proof is rejected', () async {
    await boot();
    final ws = await WebSocket.connect('ws://127.0.0.1:${coord.port}');
    final conn = PeerConnection(ws, const PlainCodec(), selfId: 'raw');
    conn.sendMessage(MessageType.hello,
        {'caps': simCaps().toJson(), 'consent': const Consent().toJson()});
    final e = await conn.messages.first.timeout(const Duration(seconds: 3));
    expect(e.type, MessageType.reject);
    expect(e.payload['reason'], 'unpaired');
    expect(aliveCount(coord), 0);
  });

  test('pinned node id with a different key is rejected', () async {
    await boot();
    final a = mk('a');
    await a.connectInvite(invite);
    await waitFor(() => aliveCount(coord) == 1);
    a.simulateCrash();
    final imposter = mk('a');
    final rej = rejection(imposter);
    await imposter.connectInvite(invite);
    expect(await rej, 'unpaired');
    // the genuine key may come back
    final again = mk('a', identity: a.identity);
    await again.connectInvite(invite);
    await waitFor(() => aliveCount(coord) == 1);
  });

  test('replayed frame is dropped and counted', () async {
    await boot();
    final w = mk('a');
    await w.connectInvite(invite);
    await waitFor(() => aliveCount(coord) == 1);
    await waitFor(() => w.debugConnection?.debugLastSent is Uint8List);
    w.debugConnection!.debugResendLast();
    await waitFor(() => coord.securityStats.replays >= 1);
    expect(aliveCount(coord), 1);
  });

  test('tampered frame is dropped and counted', () async {
    await boot();
    final w = mk('a');
    await w.connectInvite(invite);
    await waitFor(() => aliveCount(coord) == 1);
    final conn = w.debugConnection!;
    conn.debugOutTransform = (f) {
      final b = Uint8List.fromList(f as Uint8List);
      b[b.length ~/ 2] ^= 0x01;
      return b;
    };
    w.setConsent(const Consent(compute: false));
    await waitFor(() => coord.securityStats.badFrames >= 1);
    conn.debugOutTransform = null;
    expect(coord.nodes.single.consent.compute, isTrue); // tampered update ignored
    w.setConsent(const Consent(compute: false));
    await waitFor(() => !coord.nodes.single.consent.compute);
  });

  test('worker refuses coordinator with wrong or unproven key', () async {
    await boot();
    final other = await NodeIdentity.generate();
    // 1. invite pins a different coordinator key: real coordinator rejects proof.
    final w1 = mk('w1');
    final r1 = rejection(w1);
    await w1.connectInvite(invite.copyWith(coordinatorPub: other.publicKeyB64));
    expect(await r1, 'unpaired');
    // 2. rogue server answering PAIR_OK with a different key / bogus confirm.
    for (final claimed in [other.publicKeyB64, invite.coordinatorPub]) {
      final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      srv.listen((req) async {
        final ws = await WebSocketTransformer.upgrade(req);
        final conn = PeerConnection(ws, const PlainCodec(), selfId: 'rogue');
        conn.messages.listen((e) {
          if (e.type == MessageType.hello) {
            conn.sendMessage(MessageType.pairOk, {
              'meshId': 'mesh',
              'coordinatorId': 'rogue',
              'coordinatorPub': claimed,
              'coordinatorNonce': b64(Uint8List(16)),
              'enc': true,
              'epoch': 0,
              'confirm': b64(Uint8List(32)),
            });
          }
        });
      });
      final w = mk('w-${claimed.substring(0, 4)}');
      final rej = rejection(w);
      await w.connectInvite(invite.copyWith(host: '127.0.0.1', port: srv.port));
      expect(await rej, anyOf('coordinator_mismatch', 'coordinator_unauthenticated'));
      await waitFor(() => !w.isConnected);
      await srv.close(force: true);
    }
  });

  test('rotateCode: old code rejected for new nodes, pinned node reconnects', () async {
    await boot();
    final a = mk('a');
    await a.connectInvite(invite);
    await waitFor(() => aliveCount(coord) == 1);
    final newCode = coord.rotateCode();
    expect(newCode, isNot(invite.code));
    final b = mk('b');
    final rej = rejection(b);
    await b.connectInvite(invite);
    expect(await rej, 'unpaired');
    // drop a's connection; it must come back by itself
    final joins = coord.events.where((e) => e is NodeJoined && e.nodeId == 'a').first;
    coord.debugConnection('a')!.close(4000);
    await joins.timeout(const Duration(seconds: 5));
    await waitFor(() => aliveCount(coord) == 1);
    // new node with the new code joins
    final c = mk('c');
    await c.connectInvite(invite.copyWith(code: newCode));
    await waitFor(() => aliveCount(coord) == 2);
  });

  for (final enc in [true, false]) {
    test('120-chunk job, encryption=$enc, lost 0', () async {
      await boot(config: cfg(encryption: enc));
      for (final id in ['a', 'b', 'c']) {
        await mk(id, config: cfg(encryption: enc)).connectInvite(invite);
      }
      await waitFor(() => aliveCount(coord) == 3);
      final r = await coord.submitJob('sim', inputs(120));
      expect(r.completed, 120);
      expect(r.lost, 0);
      expect(coord.securityStats.encryptFrames > 0, enc);
    });
  }

  test('unpaired peer sending a huge frame is cut off before it is buffered', () async {
    await boot();
    final ws = await WebSocket.connect('ws://127.0.0.1:${coord.port}');
    final closed = ws.done;
    ws.listen((_) {}, onError: (_) {});
    try {
      ws.add('{"type":"hello","payload":"${'A' * (8 * 1024 * 1024)}"}');
    } catch (_) {}
    await closed.timeout(const Duration(seconds: 5));
    // A real phone still pairs afterwards.
    final w = mk('ok');
    await w.connectInvite(invite);
    await waitFor(() => aliveCount(coord) == 1);
  });

  test('unpaired connections are capped; paired phones still join', () async {
    await boot();
    final idle = <WebSocket>[];
    for (var i = 0; i < MeshCoordinator.maxUnauthenticated; i++) {
      idle.add(await WebSocket.connect('ws://127.0.0.1:${coord.port}'));
    }
    // All slots are held by idle sockets: a real phone still gets in at once
    // (the oldest idle socket is dropped), it does not wait for the timeout.
    final sw = Stopwatch()..start();
    final w = mk('late');
    await w.connectInvite(invite);
    await waitFor(() => aliveCount(coord) == 1);
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    for (final s in idle) {
      await s.close();
    }
  });
}
