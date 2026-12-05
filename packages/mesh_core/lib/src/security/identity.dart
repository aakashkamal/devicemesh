import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Base64 helpers.
String b64(List<int> b) => base64.encode(b);

/// Decodes base64 (throws [FormatException] on bad input).
Uint8List unb64(String s) => Uint8List.fromList(base64.decode(s));

/// Random bytes from a secure source.
Uint8List randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
}

/// An X25519 static identity (coordinator or worker).
class NodeIdentity {
  /// Wraps a key pair with its public bytes.
  NodeIdentity(this.keyPair, this.publicKey);

  /// The key pair.
  final SimpleKeyPairData keyPair;

  /// Raw 32-byte public key.
  final Uint8List publicKey;

  /// Base64 of [publicKey].
  String get publicKeyB64 => b64(publicKey);

  /// Generates a fresh identity.
  static Future<NodeIdentity> generate() async {
    final kp = await X25519().newKeyPair();
    final data = await kp.extract();
    final pub = await kp.extractPublicKey();
    return NodeIdentity(data, Uint8List.fromList(pub.bytes));
  }

  /// Restores an identity from [toJson] output (for persistence).
  static Future<NodeIdentity> fromJson(Map<String, dynamic> j) async {
    final priv = unb64(j['priv'] as String);
    final pub = unb64(j['pub'] as String);
    return NodeIdentity(
        SimpleKeyPairData(priv,
            publicKey: SimplePublicKey(pub, type: KeyPairType.x25519),
            type: KeyPairType.x25519),
        pub);
  }

  /// Serialises the identity. Contains the private key: store securely.
  Future<Map<String, dynamic>> toJson() async =>
      {'priv': b64(await keyPair.extractPrivateKeyBytes()), 'pub': publicKeyB64};
}

/// Join code utilities: 80 random bits as 16 Crockford base32 characters.
class JoinCode {
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// Generates `XXXX-XXXX-XXXX-XXXX`.
  static String generate() {
    final r = Random.secure();
    final s = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i > 0 && i % 4 == 0) s.write('-');
      s.write(_alphabet[r.nextInt(32)]);
    }
    return s.toString();
  }

  /// Canonical form: upper-case, no separators, I/L->1, O->0. Null if the
  /// input is not a valid 16-char code.
  static String? normalize(String input) {
    final s = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll('I', '1')
        .replaceAll('L', '1');
    if (s.length != 16 || s.split('').any((c) => !_alphabet.contains(c))) {
      return null;
    }
    return s;
  }

  /// Display form of a (possibly unnormalised) code.
  static String format(String code) {
    final n = normalize(code) ?? code;
    return [for (var i = 0; i + 4 <= n.length; i += 4) n.substring(i, i + 4)]
        .join('-');
  }
}

/// A coordinator's public descriptor (`GET /mesh`).
class MeshDescriptor {
  /// Creates a descriptor.
  const MeshDescriptor(
      {required this.meshId, required this.pub, this.nodeId = '', this.epoch = 0, this.online = 0});

  /// Mesh id.
  final String meshId;

  /// Coordinator public key (base64).
  final String pub;

  /// Coordinator node id ('' from older versions).
  final String nodeId;

  /// Coordinator generation.
  final int epoch;

  /// Remote phones online at that coordinator.
  final int online;

  /// Fetches `http://host:port/mesh`. Throws on network or format errors.
  static Future<MeshDescriptor> fetch(
      {required String host, required int port, Duration timeout = const Duration(seconds: 4)}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.get(host, port, '/mesh').timeout(timeout);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        throw HttpException('mesh descriptor: HTTP ${res.statusCode}');
      }
      final body = await utf8.decodeStream(res).timeout(timeout);
      final j = jsonDecode(body);
      if (j is! Map || j['pub'] is! String || j['meshId'] is! String) {
        throw const FormatException('bad mesh descriptor');
      }
      unb64(j['pub'] as String); // validates base64
      return MeshDescriptor(
        meshId: j['meshId'] as String,
        pub: j['pub'] as String,
        nodeId: j['nodeId'] is String ? j['nodeId'] as String : '',
        epoch: (j['epoch'] as num?)?.toInt() ?? 0,
        online: (j['online'] as num?)?.toInt() ?? 0,
      );
    } finally {
      client.close(force: true);
    }
  }
}

/// What a QR code carries: everything a phone needs to join a mesh.
class PairingInvite {
  /// Creates an invite. [code] is the display form (`XXXX-XXXX-XXXX-XXXX`).
  const PairingInvite({
    this.v = 1,
    required this.meshId,
    required this.host,
    required this.port,
    this.name = '',
    required this.coordinatorPub,
    required this.code,
  });

  /// Format version.
  final int v;

  /// Mesh id.
  final String meshId;

  /// Coordinator host.
  final String host;

  /// Coordinator port.
  final int port;

  /// Human-readable mesh name.
  final String name;

  /// Coordinator static public key (base64).
  final String coordinatorPub;

  /// Join code.
  final String code;

  /// WebSocket URI of the coordinator.
  Uri get wsUri => Uri.parse('ws://$host:$port');

  /// Copy with changes.
  PairingInvite copyWith(
          {String? host, int? port, String? coordinatorPub, String? code, String? name}) =>
      PairingInvite(
        v: v,
        meshId: meshId,
        host: host ?? this.host,
        port: port ?? this.port,
        name: name ?? this.name,
        coordinatorPub: coordinatorPub ?? this.coordinatorPub,
        code: code ?? this.code,
      );

  /// `devicemesh://join?...` URI (what the QR encodes).
  Uri toUri() => Uri(scheme: 'devicemesh', host: 'join', queryParameters: {
        'v': '$v',
        'meshId': meshId,
        'host': host,
        'port': '$port',
        'name': name,
        'pub': coordinatorPub,
        'code': code,
      });

  /// Builds an invite from what a person can type: host, port and join code.
  ///
  /// Fetches the coordinator's public key from `GET /mesh`. This is safe
  /// without a QR code: a server that does not know [code] cannot produce the
  /// PAIR_OK confirmation, and a relayed proof binds the key the worker saw,
  /// so a substituted key fails at the real coordinator. Throws
  /// [FormatException] for a malformed code and [IOException] /
  /// [TimeoutException]-like errors when the host is unreachable.
  static Future<PairingInvite> resolve({
    required String host,
    required int port,
    required String code,
    String name = '',
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final norm = JoinCode.normalize(code);
    if (norm == null) throw const FormatException('bad join code');
    final d = await MeshDescriptor.fetch(host: host, port: port, timeout: timeout);
    return PairingInvite(
      meshId: d.meshId,
      host: host,
      port: port,
      name: name,
      coordinatorPub: d.pub,
      code: JoinCode.format(norm),
    );
  }

  /// Same invite with the coordinator key refreshed from [host]'s public
  /// descriptor, if it serves the same mesh. Used when a saved "Rejoin"
  /// invite predates a takeover (new key) or a restart (old key). Safe: the
  /// code-keyed proof still has to match on both sides.
  Future<PairingInvite?> refreshed({Duration timeout = const Duration(seconds: 4)}) async {
    try {
      final d = await MeshDescriptor.fetch(host: host, port: port, timeout: timeout);
      if (d.meshId != meshId) return null;
      return copyWith(coordinatorPub: d.pub);
    } catch (_) {
      return null;
    }
  }

  /// Parses [toUri] output; throws [FormatException].
  factory PairingInvite.fromUri(Uri u) {
    if (u.scheme != 'devicemesh' || u.host != 'join') {
      throw const FormatException('not a devicemesh join uri');
    }
    final q = u.queryParameters;
    final port = int.tryParse(q['port'] ?? '');
    final code = JoinCode.normalize(q['code'] ?? '');
    if (q['meshId'] == null || q['host'] == null || port == null ||
        q['pub'] == null || code == null) {
      throw const FormatException('incomplete invite');
    }
    return PairingInvite(
      v: int.tryParse(q['v'] ?? '') ?? 1,
      meshId: q['meshId']!,
      host: q['host']!,
      port: port,
      name: q['name'] ?? '',
      coordinatorPub: q['pub']!,
      code: JoinCode.format(code),
    );
  }
}

/// A pinned worker: its public key and the code it paired with.
class PinRecord {
  /// Creates a pin.
  PinRecord(this.pub, this.code);

  /// Worker public key (base64).
  final String pub;

  /// Code the worker authenticated with.
  String code;
}

/// Coordinator-side security state (identity, current code, pins, epoch).
class CoordinatorSecurity {
  /// Creates state; [pins] maps nodeId to its pin.
  CoordinatorSecurity({
    required this.identity,
    required this.code,
    Map<String, PinRecord>? pins,
    this.epoch = 0,
  }) : pins = pins ?? {};

  /// Static X25519 identity.
  final NodeIdentity identity;

  /// Current join code (display form).
  String code;

  /// nodeId -> pin.
  final Map<String, PinRecord> pins;

  /// Coordinator generation (increments on failover).
  int epoch;

  /// Fresh identity and random code.
  static Future<CoordinatorSecurity> create() async => CoordinatorSecurity(
      identity: await NodeIdentity.generate(), code: JoinCode.generate());

  /// Serialises identity (incl. private key), code, epoch and pins so a
  /// restarted coordinator keeps its key and paired phones can reconnect
  /// without re-scanning. Store it only in app-private storage.
  Future<Map<String, dynamic>> toJson() async => {
        'v': 1,
        'identity': await identity.toJson(),
        'code': code,
        'epoch': epoch,
        'pins': {
          for (final e in pins.entries)
            e.key: {'pub': e.value.pub, 'code': e.value.code}
        },
      };

  /// Inverse of [toJson]; throws [FormatException] on bad input.
  static Future<CoordinatorSecurity> fromJson(Map<String, dynamic> j) async {
    final id = j['identity'];
    final code = j['code'];
    if (id is! Map || code is! String) {
      throw const FormatException('bad coordinator security');
    }
    final pins = <String, PinRecord>{};
    final raw = j['pins'];
    if (raw is Map) {
      for (final e in raw.entries) {
        final v = e.value;
        if (v is Map && v['pub'] is String && v['code'] is String) {
          pins['${e.key}'] = PinRecord(v['pub'] as String, v['code'] as String);
        }
      }
    }
    return CoordinatorSecurity(
      identity: await NodeIdentity.fromJson(Map<String, dynamic>.from(id)),
      code: code,
      epoch: (j['epoch'] as num?)?.toInt() ?? 0,
      pins: pins,
    );
  }
}
