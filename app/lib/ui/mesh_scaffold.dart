import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../theme/tokens.dart';
import 'mesh_background.dart';

/// Background + safe top padding + transparent system bars.
class MeshScaffold extends StatelessWidget {
  const MeshScaffold({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kSystemOverlay,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(children: [
          Positioned.fill(child: MeshBackground(child: child)),
          // Scrolled content fades out under the transparent status bar
          // instead of colliding with the clock and icons.
          if (top > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 14,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [0, top / (top + 14), 1],
                      colors: [C.bgTop, C.bgTop.withValues(alpha: 0.92), C.bgTop.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
