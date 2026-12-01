/// Role of a node in the mesh.
enum NodeRole { coordinator, worker }

/// A node announcement found (or published) via discovery.
class NodeAdvert {
  /// Creates an advert.
  const NodeAdvert({
    required this.nodeId,
    required this.meshId,
    required this.host,
    required this.port,
    required this.role,
  });

  /// Unique node id.
  final String nodeId;

  /// Mesh this node belongs to.
  final String meshId;

  /// Reachable host / IP.
  final String host;

  /// WebSocket port.
  final int port;

  /// Coordinator or worker.
  final NodeRole role;

  /// WebSocket URI of this node.
  Uri get uri => Uri(scheme: 'ws', host: host, port: port);

  /// JSON form.
  Map<String, dynamic> toJson() => {
        'nodeId': nodeId,
        'meshId': meshId,
        'host': host,
        'port': port,
        'role': role.name,
      };
}

/// Pluggable discovery (the Flutter app implements this with NSD).
abstract class Discovery {
  /// Publishes this node.
  Future<void> advertise(NodeAdvert a);

  /// Stops advertising and browsing.
  Future<void> stop();

  /// Nodes discovered so far and subsequently.
  Stream<NodeAdvert> get found;
}

/// Discovery over a fixed list of adverts.
class StaticDiscovery implements Discovery {
  /// Creates discovery that reports [adverts].
  StaticDiscovery(List<NodeAdvert> adverts) : _adverts = List.of(adverts);

  final List<NodeAdvert> _adverts;

  /// Adverts published through [advertise].
  List<NodeAdvert> get advertised => List.unmodifiable(_advertised);
  final List<NodeAdvert> _advertised = [];

  @override
  Future<void> advertise(NodeAdvert a) async => _advertised.add(a);

  @override
  Future<void> stop() async => _advertised.clear();

  @override
  Stream<NodeAdvert> get found => Stream.fromIterable(_adverts);
}
