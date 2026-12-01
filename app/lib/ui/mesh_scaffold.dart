import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'mesh_background.dart';

/// Background + safe top padding + transparent system bars.
class MeshScaffold extends StatelessWidget {
  const MeshScaffold({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kSystemOverlay,
      child: Material(
        type: MaterialType.transparency,
        child: MeshBackground(child: child),
      ),
    );
  }
}
