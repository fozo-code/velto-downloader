import 'package:flutter/material.dart';

/// نفس بالِت Velto Code بالحرف: أسود غامق، رمادي فاتح للتأكيد، مفيش ألوان.
class C {
  static const bg = Color(0xFF0A0B0D);
  static const bgTop = Color(0xFF121318);
  static const surface = Color(0xFF141519);
  static const surface2 = Color(0xFF1C1D22);
  static const surface3 = Color(0xFF26272D);
  static const text = Color(0xFFF2F3F5);
  static const muted = Color(0xFF8C8F97);
  static const line = Color(0xFF212329);
  static const accent = Color(0xFFD9DAE0);
  static const accentSoft = Color(0xFFB9BBC2);
  static const onAccent = Color(0xFF141519);
  static const danger = Color(0xFFE06C75);

  static const double r = 20;
  static const double rBig = 24;
  static const double pad = 18;
}

const String kSans = 'VeltoSans';
const String kMono = 'VeltoMono';

class AppBackground extends StatelessWidget {
  final Widget child;
  const AppBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [C.bgTop, C.bg, C.bg],
          stops: [0.0, 0.42, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// زر كبسولة. light = التدرّج الرمادي الفاتح بتاع Velto Code.
class PillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool light;
  final Color bg;
  final Color fg;
  final double height;
  final bool expand;
  final EdgeInsetsGeometry padding;

  const PillButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.light = false,
    this.bg = C.surface2,
    this.fg = C.text,
    this.height = 56,
    this.expand = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 22),
  });

  @override
  Widget build(BuildContext context) {
    final Color content = light ? C.onAccent : fg;
    return Material(
      color: light ? Colors.transparent : bg,
      borderRadius: BorderRadius.circular(height / 2),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: light
              ? const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFD8D9DE), Color(0xFF74757C)],
                )
              : null,
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: height,
            alignment: Alignment.center,
            padding: padding,
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: content, size: 22),
                  const SizedBox(width: 10),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: content,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    fontFamily: kSans,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SoftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color? border;
  final double radius;

  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color = C.surface,
    this.border,
    this.radius = C.r,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border ?? C.line),
      ),
      child: child,
    );
  }
}

ThemeData veltoTheme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: kSans,
      scaffoldBackgroundColor: C.bg,
      canvasColor: C.bg,
      colorScheme: const ColorScheme.dark(
        surface: C.surface,
        primary: C.accent,
        onPrimary: C.onAccent,
        secondary: C.accentSoft,
        error: C.danger,
      ),
      textTheme: const TextTheme(
        bodyMedium: TextStyle(color: C.text, fontFamily: kSans),
        bodySmall: TextStyle(color: C.muted, fontFamily: kSans),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: C.surface),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: C.surface2,
        contentTextStyle: TextStyle(color: C.text, fontFamily: kSans),
      ),
    );
