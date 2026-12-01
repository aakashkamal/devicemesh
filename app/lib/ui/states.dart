import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import '../theme/typography.dart';
import 'glass_surface.dart';
import 'mesh_button.dart';

/// Icon badge + one line + optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: compact ? 40 : 56,
          height: compact ? 40 : 56,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.8),
              border: Border.all(color: Colors.white)),
          child: Icon(icon, size: compact ? 20 : 24, color: C.ink),
        ),
        const SizedBox(height: 12),
        Text(title, style: T.title18(), textAlign: TextAlign.center),
        if (message != null) ...[
          const SizedBox(height: 4),
          Text(message!, style: T.body14(C.ink2), textAlign: TextAlign.center),
        ],
        if (actionLabel != null) ...[
          const SizedBox(height: 16),
          MeshButton(label: actionLabel!, onTap: onAction, height: 44),
        ],
      ],
    );
  }
}

/// Bad-coloured dot + plain sentence + retry.
class ErrorState extends StatelessWidget {
  const ErrorState(
      {super.key, required this.message, this.onRetry, this.retryLabel = 'Try again'});
  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      radius: R.small + 4,
      shadow: false,
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        Container(
            width: 10,
            height: 10,
            decoration:
                const BoxDecoration(color: C.bad, shape: BoxShape.circle)),
        const SizedBox(width: 12),
        Expanded(child: Text(message, style: T.body14())),
        if (onRetry != null) ...[
          const SizedBox(width: 12),
          MeshButton(
              label: retryLabel,
              onTap: onRetry,
              kind: ButtonKind.glass,
              height: 36),
        ],
      ]),
    );
  }
}
