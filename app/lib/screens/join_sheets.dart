import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mesh_core/mesh_core.dart';

import '../services/models.dart';
import '../theme/tokens.dart';
import '../theme/typography.dart';
import '../ui/ui.dart';

class _Field extends StatelessWidget {
  const _Field(
      {required this.label,
      required this.controller,
      required this.hint,
      this.keyboard,
      this.formatters,
      this.onChanged,
      this.mono = false});
  final String label, hint;
  final TextEditingController controller;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: T.caption()),
      const SizedBox(height: 6),
      GlassSurface(
        radius: R.small + 4,
        shadow: false,
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Center(
          child: TextField(
            controller: controller,
            keyboardType: keyboard,
            inputFormatters: formatters,
            onChanged: onChanged,
            style: mono ? T.tabular(T.label15()) : T.body15(),
            cursorColor: C.ink,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration.collapsed(
                hintText: hint, hintStyle: T.body15(C.ink3)),
          ),
        ),
      ),
    ]);
  }
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue o, TextEditingValue n) =>
      n.copyWith(text: n.text.toUpperCase());
}

/// Turns host/port/code into an invite, fetching the mesh key when needed.
/// Returns an error sentence for the person, or null on success.
Future<(PairingInvite?, String?)> _resolve(
    {required String host, required int port, required String code,
    String name = '', String pub = '', String meshId = ''}) async {
  if (pub.isNotEmpty && meshId.isNotEmpty) {
    return (
      PairingInvite(
          meshId: meshId, host: host, port: port, name: name,
          coordinatorPub: pub, code: code),
      null
    );
  }
  try {
    final inv = await PairingInvite.resolve(
        host: host, port: port, code: code, name: name);
    return (inv, null);
  } on FormatException {
    return (null, 'That code looks wrong — check it on the coordinator.');
  } catch (_) {
    return (null, "Couldn't reach $host:$port. Same Wi-Fi? Is the mesh running?");
  }
}

/// Asks for the join code of a discovered mesh.
void showCodeSheet(BuildContext context, MeshTarget t,
    void Function(PairingInvite) onInvite) {
  showMeshSheet(context, builder: (ctx) {
    final code = TextEditingController();
    String? err;
    var busy = false;
    return StatefulBuilder(builder: (ctx, set) {
      Future<void> go() async {
        final n = JoinCode.normalize(code.text);
        if (n == null) {
          set(() => err = 'That code looks too short.');
          return;
        }
        set(() {
          busy = true;
          err = null;
        });
        final (inv, e) = await _resolve(
            host: t.host, port: t.port, code: JoinCode.format(n),
            name: t.name, pub: t.pub, meshId: t.meshId);
        if (!ctx.mounted) return;
        if (inv == null) {
          set(() {
            busy = false;
            err = e;
          });
          return;
        }
        Navigator.pop(ctx);
        onInvite(inv);
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Join ${t.name}', style: T.title22()),
        const SizedBox(height: 4),
        Text('${t.host}:${t.port}', style: T.tabular(T.caption())),
        const SizedBox(height: 16),
        _Field(
            label: 'Join code',
            controller: code,
            hint: 'XXXX-XXXX-XXXX-XXXX',
            mono: true,
            formatters: [_UpperCase()],
            // A message about the old text is wrong once it changes.
            onChanged: (_) => err == null ? null : set(() => err = null)),
        if (err != null) ...[
          const SizedBox(height: 8),
          Text(err!, style: T.caption(C.bad)),
        ],
        const SizedBox(height: 16),
        MeshButton(
            label: busy ? 'Joining…' : 'Join',
            kind: ButtonKind.accent,
            expand: true,
            onTap: busy ? null : go),
      ]);
    });
  });
}

/// Manual host / port / code entry (when Wi-Fi hides nearby phones).
void showManualSheet(BuildContext context, List<MeshTarget> known,
    void Function(PairingInvite) onInvite) {
  showMeshSheet(context, builder: (ctx) {
    final host = TextEditingController();
    final port = TextEditingController(text: '47800');
    final code = TextEditingController();
    String? err;
    var busy = false;
    return StatefulBuilder(builder: (ctx, set) {
      Future<void> go() async {
        final n = JoinCode.normalize(code.text);
        final p = int.tryParse(port.text.trim());
        final h = host.text.trim();
        if (h.isEmpty || p == null || n == null) {
          set(() => err = 'Enter the address, port and code.');
          return;
        }
        var name = '';
        for (final k in known) {
          if (k.host == h && k.port == p) name = k.name;
        }
        set(() {
          busy = true;
          err = null;
        });
        final (inv, e) =
            await _resolve(host: h, port: p, code: JoinCode.format(n), name: name);
        if (!ctx.mounted) return;
        if (inv == null) {
          set(() {
            busy = false;
            err = e;
          });
          return;
        }
        Navigator.pop(ctx);
        onInvite(inv);
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Enter manually', style: T.title22()),
        const SizedBox(height: 4),
        Text('Use this when your Wi-Fi hides nearby phones.', style: T.caption()),
        const SizedBox(height: 16),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              flex: 3,
              child: _Field(
                  label: 'Address',
                  controller: host,
                  hint: '192.168.1.23',
                  keyboard: TextInputType.number)),
          const SizedBox(width: 8),
          Expanded(
              flex: 2,
              child: _Field(
                  label: 'Port',
                  controller: port,
                  hint: '47800',
                  keyboard: TextInputType.number)),
        ]),
        const SizedBox(height: 12),
        _Field(
            label: 'Join code',
            controller: code,
            hint: 'XXXX-XXXX-XXXX-XXXX',
            mono: true,
            formatters: [_UpperCase()],
            // A message about the old text is wrong once it changes.
            onChanged: (_) => err == null ? null : set(() => err = null)),
        if (err != null) ...[
          const SizedBox(height: 8),
          Text(err!, style: T.caption(C.bad)),
        ],
        const SizedBox(height: 16),
        MeshButton(
            label: busy ? 'Joining…' : 'Join',
            kind: ButtonKind.accent,
            expand: true,
            onTap: busy ? null : go),
      ]);
    });
  });
}
