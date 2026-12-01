import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../protocol/codec.dart';
import '../protocol/message.dart';
import 'identity.dart';

/// Security counters shared by all connections of one node.
class SecurityStats {
  /// Handshakes refused (unpaired, wrong proof, pin mismatch).
  int rejectedPeers = 0;

  /// Frames dropped because authentication/decryption failed.
  int badFrames = 0;

  /// Frames dropped as replays / out of order.
  int replays = 0;

  /// Cumulative encrypt time (microseconds) and plaintext bytes.
  int encryptUs = 0, encryptBytes = 0, encryptFrames = 0;

  /// Cumulative decrypt time (microseconds) and plaintext bytes.
  int decryptUs = 0, decryptBytes = 0, decryptFrames = 0;

  /// Snapshot as a map.
  Map<String, int> toMap() => {
        'rejectedPeers': rejectedPeers,
        'badFrames': badFrames,
        'replays': replays,
        'encryptUs': encryptUs,
        'encryptBytes': encryptBytes,
        'encryptFrames': encryptFrames,
        'decryptUs': decryptUs,
        'decryptBytes': decryptBytes,
        'decryptFrames': decryptFrames,
      };
}

/// Handshake primitives.
class MeshCrypto {
  static final _hmac = Hmac.sha256();
  static final _x = X25519();
  /// HMAC-SHA256 with [key].
  static Future<Uint8List> hmac(List<int> key, List<int> data) async =>
      Uint8List.fromList(
          (await _hmac.calculateMac(data, secretKey: SecretKey(key))).bytes);

  /// Constant-time equality.
  static bool constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a[i] ^ b[i];
    }
    return d == 0;
  }

  static List<int> _cat(List<List<int>> parts) =>
      [for (final p in parts) ...p];

  /// Worker proof: HMAC(code, workerPub || coordinatorPub || nodeId || nonce).
  static Future<Uint8List> proof({
    required String code,
    required List<int> workerPub,
    required List<int> coordinatorPub,
    required String nodeId,
    required List<int> nonce,
  }) =>
      hmac(utf8.encode(_canon(code)),
          _cat([workerPub, coordinatorPub, utf8.encode(nodeId), nonce]));

  /// Coordinator confirmation sent in PAIR_OK.
  static Future<Uint8List> confirm({
    required String code,
    required List<int> workerPub,
    required List<int> coordinatorPub,
    required List<int> nonceW,
    required List<int> nonceC,
    required bool enc,
  }) =>
      hmac(utf8.encode(_canon(code)), _cat([
        utf8.encode('confirm'),
        coordinatorPub,
        workerPub,
        nonceW,
        nonceC,
        [enc ? 1 : 0],
      ]));

  static String _canon(String code) => JoinCode.normalize(code) ?? code;

  /// Derives the two directional AES keys (coordinator->worker first).
  static Future<({SecretKey c2w, SecretKey w2c})> sessionKeys({
    required SimpleKeyPairData own,
    required List<int> remotePub,
    required String code,
    required List<int> nonceW,
    required List<int> nonceC,
  }) async {
    final shared = await _x.sharedSecretKey(
        keyPair: own,
        remotePublicKey: SimplePublicKey(remotePub, type: KeyPairType.x25519));
    final okm = await Hkdf(hmac: Hmac.sha256(), outputLength: 64).deriveKey(
      secretKey: shared,
      nonce: _cat([utf8.encode(_canon(code)), nonceW, nonceC]),
      info: utf8.encode('devicemesh v1'),
    );
    final b = await okm.extractBytes();
    return (c2w: SecretKey(b.sublist(0, 32)), w2c: SecretKey(b.sublist(32)));
  }

  /// Builds the codec for one side.
  static SecureCodec codecFor({
    required bool isCoordinator,
    required ({SecretKey c2w, SecretKey w2c}) keys,
    required SecurityStats stats,
  }) =>
      isCoordinator
          ? SecureCodec(
              sendKey: keys.c2w, recvKey: keys.w2c, sendDir: 1, recvDir: 2, stats: stats)
          : SecureCodec(
              sendKey: keys.w2c, recvKey: keys.c2w, sendDir: 2, recvDir: 1, stats: stats);
}

/// AES-256-GCM frame codec. Frame: `[marker(1)][seq(8)][ciphertext][tag(16)]`
/// where marker 0 = inner text frame, 1 = inner binary frame. The nonce is
/// `direction(4) || seq(8)`; marker+seq are the AAD. The whole envelope is
/// encrypted and its inner seq must equal the outer seq (the replay-guarded
/// one).
class SecureCodec extends AsyncFrameCodec {
  /// Creates a codec.
  SecureCodec({
    required this.sendKey,
    required this.recvKey,
    required this.sendDir,
    required this.recvDir,
    required this.stats,
  });

  /// Outgoing key / incoming key.
  final SecretKey sendKey, recvKey;

  /// Direction ids used in nonces.
  final int sendDir, recvDir;

  /// Shared counters.
  final SecurityStats stats;

  static final _aes = AesGcm.with256bits();
  static const _plain = PlainCodec();

  Uint8List _nonce(int dir, int seq) {
    final n = Uint8List(12);
    final bd = ByteData.sublistView(n);
    bd.setUint32(0, dir);
    bd.setUint64(4, seq);
    return n;
  }

  @override
  Future<Object> encodeAsync(Envelope e) async {
    final sw = Stopwatch()..start();
    final inner = _plain.encode(e);
    final isText = inner is String;
    final bytes = isText ? utf8.encode(inner) : inner as Uint8List;
    final aad = Uint8List(9);
    aad[0] = isText ? 0 : 1;
    ByteData.sublistView(aad).setUint64(1, e.seq);
    final box = await _aes.encrypt(bytes,
        secretKey: sendKey, nonce: _nonce(sendDir, e.seq), aad: aad);
    final out = Uint8List(9 + box.cipherText.length + 16);
    out.setRange(0, 9, aad);
    out.setRange(9, 9 + box.cipherText.length, box.cipherText);
    out.setRange(out.length - 16, out.length, box.mac.bytes);
    stats.encryptUs += sw.elapsedMicroseconds;
    stats.encryptBytes += bytes.length;
    stats.encryptFrames++;
    return out;
  }

  @override
  Future<Envelope> decodeAsync(Object frame) async {
    if (frame is! List<int>) {
      throw const AuthFailure('plaintext frame on secure channel');
    }
    final b = frame is Uint8List ? frame : Uint8List.fromList(frame);
    if (b.length < 9 + 16) throw const AuthFailure('short frame');
    final sw = Stopwatch()..start();
    final aad = Uint8List.sublistView(b, 0, 9);
    final seq = ByteData.sublistView(b).getUint64(1);
    final List<int> plain;
    try {
      plain = await _aes.decrypt(
        SecretBox(Uint8List.sublistView(b, 9, b.length - 16),
            nonce: _nonce(recvDir, seq),
            mac: Mac(Uint8List.sublistView(b, b.length - 16))),
        secretKey: recvKey,
        aad: aad,
      );
    } on SecretBoxAuthenticationError {
      throw const AuthFailure();
    }
    stats.decryptUs += sw.elapsedMicroseconds;
    stats.decryptBytes += plain.length;
    stats.decryptFrames++;
    final env = _plain.decode(
        b[0] == 0 ? utf8.decode(plain) : Uint8List.fromList(plain));
    if (env.seq != seq) throw const AuthFailure('seq mismatch');
    return env;
  }
}
