import 'dart:convert';

import 'package:mesh_core/mesh_core.dart';

/// Live status of a node as drawn in the UI.
enum NodeLive { alive, suspect, dead, left }

/// Immutable UI view of a [NodeRecord].
class NodeView {
  const NodeView({
    required this.id,
    required this.name,
    required this.caps,
    required this.consent,
    required this.status,
    this.rttMs = 0,
    this.completed = 0,
    this.score = 0,
    this.changedAtMs = -100000,
    this.rejoined = false,
    this.isLocal = false,
  });

  /// The coordinator's own compute (drawn as the centre orb, not the ring).
  final bool isLocal;

  final String id;
  final String name;
  final Capabilities caps;
  final Consent consent;
  final NodeLive status;
  final double rttMs;
  final int completed;
  final double score;

  /// MeshClock time of the last join / death.
  final int changedAtMs;
  final bool rejoined;

  bool get alive => status == NodeLive.alive || status == NodeLive.suspect;

  /// Short label that fits inside an orb.
  String get shortName => shortenName(name);

  NodeView copyWith({NodeLive? status, int? changedAtMs, bool? rejoined}) =>
      NodeView(
        id: id,
        name: name,
        caps: caps,
        consent: consent,
        status: status ?? this.status,
        rttMs: rttMs,
        completed: completed,
        score: score,
        changedAtMs: changedAtMs ?? this.changedAtMs,
        rejoined: rejoined ?? this.rejoined,
        isLocal: isLocal,
      );
}

String shortenName(String n, {int max = 9}) {
  final t = n.trim();
  if (t.length <= max) return t;
  final first = t.split(' ').first;
  if (first.length >= 3 && first.length <= max) return first;
  return '${t.substring(0, max - 1)}…';
}

/// Rolling mesh metrics.
class MeshMetrics {
  const MeshMetrics({this.throughput = 0, this.p50 = 0, this.p95 = 0});
  final double throughput;
  final int p50, p95;
}

enum LogKind { join, dead, info, job }

class LogLine {
  const LogLine(this.at, this.text, this.kind);
  final DateTime at;
  final String text;
  final LogKind kind;
}

/// One finished benchmark run.
class BenchRun {
  const BenchRun(this.chunks, this.nodes, this.report, this.at);
  final int chunks;
  final int nodes;
  final JobReport report;
  final DateTime at;
}

class BenchState {
  const BenchState({
    this.running = false,
    this.total = 0,
    this.done = 0,
    this.perNode = const {},
    this.last,
    this.history = const [],
    this.error,
    this.csvPath,
  });

  final bool running;
  final int total, done;
  final Map<String, int> perNode;
  final BenchRun? last;
  final List<BenchRun> history;
  final String? error;
  final String? csvPath;

  BenchState copyWith({
    bool? running,
    int? total,
    int? done,
    Map<String, int>? perNode,
    BenchRun? last,
    List<BenchRun>? history,
    String? error,
    bool clearError = false,
    String? csvPath,
  }) =>
      BenchState(
        running: running ?? this.running,
        total: total ?? this.total,
        done: done ?? this.done,
        perNode: perNode ?? this.perNode,
        last: last ?? this.last,
        history: history ?? this.history,
        error: clearError ? null : (error ?? this.error),
        csvPath: csvPath ?? this.csvPath,
      );
}

enum CoordPhase { idle, starting, running, error }

class SceneEntry {
  const SceneEntry(this.at, this.text, this.kind,
      {this.source, this.what, this.sensorName, this.computedName});
  final DateTime at;
  final String text;
  final LogKind kind;

  /// 'camera' or 'mic' when a live stream produced this entry, else null.
  final String? source;

  /// The bare event ("cup appeared", "Speech") without the phone suffix.
  final String? what;

  /// The phone whose sensor captured it and the phone that computed it,
  /// resolved to names when the entry was made (phones may leave later).
  final String? sensorName, computedName;
}

class PairedNode {
  const PairedNode(this.id, this.name, this.fingerprint);
  final String id, name, fingerprint;
}

class CoordinatorState {
  const CoordinatorState({
    this.phase = CoordPhase.idle,
    this.port = 0,
    this.ip,
    this.meshId = '',
    this.meshName = '',
    this.nodes = const [],
    this.log = const [],
    this.metrics = const MeshMetrics(),
    this.bench = const BenchState(),
    this.error,
    this.advertising = true,
    this.inviteUri = '',
    this.joinCode = '',
    this.secure = false,
    this.rejected = 0,
    this.badFrames = 0,
    this.replays = 0,
    this.paired = const [],
    this.localCompute = true,
    this.scene = const [],
    this.coordinatorPub = '',
    this.encryption = true,
    this.failover = false,
    this.takenOverBy,
  });

  final CoordPhase phase;
  final int port;
  final String? ip;
  final String meshId;
  final String meshName;
  final List<NodeView> nodes;
  final List<LogLine> log;
  final MeshMetrics metrics;
  final BenchState bench;
  final String? error;

  /// False when NSD advertising failed (QR still works).
  final bool advertising;

  /// `devicemesh://join?...` for the QR.
  final String inviteUri;
  final String joinCode, coordinatorPub;
  final bool secure;
  final int rejected, badFrames, replays;
  final List<PairedNode> paired;
  final bool localCompute;
  final List<SceneEntry> scene;
  final bool encryption, failover;

  /// Another phone now coordinates this same mesh (it took over while this
  /// one was gone). Set only while no phone is connected here.
  final MeshTarget? takenOverBy;

  /// Remote phones only (the ring in the topology).
  List<NodeView> get workers => [for (final n in nodes) if (!n.isLocal) n];
  int get online => workers.where((n) => n.alive).length;
  int get offline => workers.length - online;

  /// Whether any online phone (this one included) may run work. When false,
  /// live frames have nowhere to go and are dropped.
  bool get canCompute => nodes.any((n) => n.alive && n.consent.compute);

  String get invitePayload => inviteUri;

  CoordinatorState copyWith({
    CoordPhase? phase,
    int? port,
    String? ip,
    String? meshId,
    String? meshName,
    List<NodeView>? nodes,
    List<LogLine>? log,
    MeshMetrics? metrics,
    BenchState? bench,
    String? error,
    bool clearError = false,
    bool? advertising,
    String? inviteUri,
    String? joinCode,
    String? coordinatorPub,
    bool? secure,
    int? rejected,
    int? badFrames,
    int? replays,
    List<PairedNode>? paired,
    bool? localCompute,
    List<SceneEntry>? scene,
    bool? encryption,
    bool? failover,
    MeshTarget? takenOverBy,
    bool clearTakenOver = false,
  }) =>
      CoordinatorState(
        phase: phase ?? this.phase,
        port: port ?? this.port,
        ip: ip ?? this.ip,
        meshId: meshId ?? this.meshId,
        meshName: meshName ?? this.meshName,
        nodes: nodes ?? this.nodes,
        log: log ?? this.log,
        metrics: metrics ?? this.metrics,
        bench: bench ?? this.bench,
        error: clearError ? null : (error ?? this.error),
        advertising: advertising ?? this.advertising,
        inviteUri: inviteUri ?? this.inviteUri,
        joinCode: joinCode ?? this.joinCode,
        coordinatorPub: coordinatorPub ?? this.coordinatorPub,
        secure: secure ?? this.secure,
        rejected: rejected ?? this.rejected,
        badFrames: badFrames ?? this.badFrames,
        replays: replays ?? this.replays,
        paired: paired ?? this.paired,
        localCompute: localCompute ?? this.localCompute,
        scene: scene ?? this.scene,
        encryption: encryption ?? this.encryption,
        failover: failover ?? this.failover,
        takenOverBy: clearTakenOver ? null : (takenOverBy ?? this.takenOverBy),
      );
}

/// QR / manual join payload. `token` is reserved for Day 4 pairing.
class InvitePayload {
  const InvitePayload(
      {required this.meshId,
      required this.host,
      required this.port,
      required this.name,
      this.token});
  final String meshId, host, name;
  final int port;
  final String? token;
}

String encodeInvite(InvitePayload p) => jsonEncode({
      'v': 1,
      'meshId': p.meshId,
      'host': p.host,
      'port': p.port,
      'name': p.name,
      'token': p.token,
    });

/// Parses a scanned code; null when it is not a DeviceMesh invite.
InvitePayload? decodeInvite(String raw) {
  try {
    final j = jsonDecode(raw);
    if (j is! Map || j['v'] != 1) return null;
    final host = j['host'];
    final port = j['port'];
    if (host is! String || host.isEmpty || port is! int) return null;
    return InvitePayload(
      meshId: '${j['meshId'] ?? ''}',
      host: host,
      port: port,
      name: '${j['name'] ?? 'Mesh'}',
      token: j['token'] as String?,
    );
  } catch (_) {
    return null;
  }
}

/// A mesh found on the network or via QR.
class MeshTarget {
  const MeshTarget(
      {required this.meshId,
      required this.host,
      required this.port,
      required this.name,
      this.pub = '',
      this.nodeId = ''});
  final String meshId, host, name, pub;

  /// The advertising coordinator's node id ('' if unknown).
  final String nodeId;
  final int port;
  Uri get uri => Uri(scheme: 'ws', host: host, port: port);
}

/// Mutable bus the topology painter reads each frame.
enum PacketKind { assign, complete, requeue }

class TopoPacket {
  const TopoPacket(this.nodeId, this.kind, this.startMs);
  final String nodeId;
  final PacketKind kind;
  final int startMs;
}

class PacketBus {
  final List<TopoPacket> _p = [];
  final Map<String, int> _last = {};

  List<TopoPacket> get packets => _p;

  void add(String nodeId, PacketKind kind, int nowMs, {bool force = false}) {
    final key = '$nodeId/${kind.name}';
    final prev = _last[key];
    // At most one dot per edge and direction every 160 ms: at the 600 ms trip
    // that keeps dots evenly spaced (about a quarter of the edge apart)
    // instead of piling into uneven trains under load.
    if (!force && prev != null && nowMs - prev < 160) return;
    _last[key] = nowMs;
    _p.add(TopoPacket(nodeId, kind, nowMs));
    if (_p.length > 80) _p.removeRange(0, _p.length - 80);
  }

  void prune(int nowMs) => _p.removeWhere((e) => nowMs - e.startMs > 1400);
}
