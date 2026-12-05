import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mesh_core/mesh_core.dart' as core;
import 'package:nsd/nsd.dart' as nsd;

import 'models.dart';

const kServiceType = '_devicemesh._tcp';

/// mesh_core Discovery over NSD (mDNS).
class NsdDiscovery implements core.Discovery {
  nsd.Registration? _reg;
  nsd.Discovery? _disc;
  final _found = StreamController<core.NodeAdvert>.broadcast();
  final _meshes = StreamController<List<MeshTarget>>.broadcast();
  final _errors = StreamController<String>.broadcast();
  final Map<String, MeshTarget> _byService = {};

  /// Coordinators currently visible.
  Stream<List<MeshTarget>> get meshes => _meshes.stream;
  Stream<String> get errors => _errors.stream;

  @override
  Stream<core.NodeAdvert> get found => _found.stream;

  String _txt(Map<String, Uint8List?>? m, String k) {
    final v = m?[k];
    return v == null ? '' : utf8.decode(v, allowMalformed: true);
  }

  (core.NodeAdvert, String, String)? _last;

  /// Registers the last advert again (after the phone's address changed, so
  /// the service is announced on the new network).
  Future<void> readvertise() async {
    final l = _last;
    if (l == null) return;
    final r = _reg;
    _reg = null;
    if (r != null) {
      try {
        await nsd.unregister(r);
      } catch (_) {}
    }
    try {
      await advertise(l.$1, name: l.$2, pub: l.$3);
    } catch (_) {}
  }

  @override
  Future<void> advertise(core.NodeAdvert a, {String name = '', String pub = ''}) async {
    _last = (a, name, pub);
    try {
      _reg = await nsd.register(nsd.Service(
        name: 'dm-${a.nodeId.substring(0, 8)}',
        type: kServiceType,
        port: a.port,
        txt: {
          'meshId': Uint8List.fromList(utf8.encode(a.meshId)),
          'nodeId': Uint8List.fromList(utf8.encode(a.nodeId)),
          'name': Uint8List.fromList(utf8.encode(name)),
          'role': Uint8List.fromList(utf8.encode(a.role.name)),
          'pub': Uint8List.fromList(utf8.encode(pub)),
        },
      ));
    } catch (e) {
      _errors.add('Advertising failed: $e');
      rethrow;
    }
  }

  Future<void> startBrowse() async {
    if (_disc != null) return;
    try {
      final d = await nsd.startDiscovery(kServiceType,
          autoResolve: true, ipLookupType: nsd.IpLookupType.v4);
      _disc = d;
      d.addServiceListener((service, status) {
        final key = service.name ?? '';
        if (status == nsd.ServiceStatus.lost) {
          _byService.remove(key);
        } else {
          final t = _toTarget(service);
          if (t != null) {
            _byService[key] = t;
          }
        }
        if (!_meshes.isClosed) _meshes.add(_byService.values.toList());
      });
    } catch (e) {
      _errors.add('$e');
    }
  }

  MeshTarget? _toTarget(nsd.Service s) {
    if (_txt(s.txt, 'role') != 'coordinator') return null;
    // Prefer a LAN address: a resolver on the same machine (iOS Simulator)
    // also reports 127.0.0.1, which other phones cannot use.
    final v4 = [
      for (final a in s.addresses ?? const <InternetAddress>[])
        if (a.type == InternetAddressType.IPv4) a
    ]..sort((a, b) => (a.isLoopback ? 1 : 0).compareTo(b.isLoopback ? 1 : 0));
    final ip = v4.map((a) => a.address).firstOrNull;
    final host = ip ?? s.host;
    final port = s.port;
    if (host == null || port == null) return null;
    final t = MeshTarget(
        meshId: _txt(s.txt, 'meshId'),
        host: host,
        port: port,
        pub: _txt(s.txt, 'pub'),
        nodeId: _txt(s.txt, 'nodeId'),
        name: _txt(s.txt, 'name').isEmpty ? (s.name ?? 'Mesh') : _txt(s.txt, 'name'));
    _found.add(core.NodeAdvert(
        nodeId: _txt(s.txt, 'nodeId'),
        meshId: t.meshId,
        host: host,
        port: port,
        role: core.NodeRole.coordinator));
    return t;
  }

  Future<void> stopBrowse() async {
    final d = _disc;
    _disc = null;
    _byService.clear();
    if (d != null) {
      try {
        await nsd.stopDiscovery(d);
      } catch (_) {}
    }
  }

  @override
  Future<void> stop() async {
    await stopBrowse();
    final r = _reg;
    _reg = null;
    if (r != null) {
      try {
        await nsd.unregister(r);
      } catch (_) {}
    }
  }
}
