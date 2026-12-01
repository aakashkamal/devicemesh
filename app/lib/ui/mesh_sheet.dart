import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'glass_surface.dart';

/// Shows a frosted bottom sheet.
Future<T?> showMeshSheet<T>(BuildContext context,
    {required WidgetBuilder builder, bool scrollable = true}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x2E141414),
    elevation: 0,
    useSafeArea: true,
    builder: (ctx) => MeshSheet(child: builder(ctx)),
  );
}

class MeshSheet extends StatelessWidget {
  const MeshSheet({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: GlassSurface(
        radius: R.sheet,
        topOnly: true,
        opacity: 0.78,
        shadow: false,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: C.ink3.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(2))),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                      Sp.screen, Sp.s16, Sp.screen, Sp.s24),
                  child: child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
