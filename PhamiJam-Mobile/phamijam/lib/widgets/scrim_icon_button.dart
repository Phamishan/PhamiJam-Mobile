import 'package:flutter/material.dart';
import 'package:phamijam/widgets/glass_surface.dart';

class ScrimIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const ScrimIconButton({super.key, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GlassIconButton(
      icon: icon,
      onPressed: onTap,
      overImage: true,
      size: 44,
    );
  }
}
