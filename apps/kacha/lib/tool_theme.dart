import 'package:flutter/material.dart';

/// Shared appearance for capture tools, independent of the dashboard theme.
abstract final class ToolStyle {
  static const surface = Color(0xFF202923);
  static const field = Color(0xFF18201B);
  static const border = Color(0xFF405047);
  static const accent = Color(0xFF8AE1B7);
  static const primary = Color(0xFF277B62);
  static const text = Colors.white;
  static const secondary = Color(0xFFB3C2B8);
  static const error = Color(0xFFFFB5A4);
  static const radius = 13.0;

  static ThemeData theme(BuildContext context) {
    final base = Theme.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        onPrimary: surface,
        primaryContainer: primary,
        onPrimaryContainer: text,
        secondary: accent,
        surface: surface,
        onSurface: text,
        onSurfaceVariant: secondary,
        outline: border,
        error: error,
      ),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text),
      scaffoldBackgroundColor: surface,
      iconTheme: const IconThemeData(color: text, size: 19),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: shape.copyWith(side: const BorderSide(color: border)),
        titleTextStyle: base.textTheme.titleLarge?.copyWith(
          color: text,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: base.textTheme.bodyMedium?.copyWith(color: secondary),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: text,
          disabledBackgroundColor: Colors.white10,
          disabledForegroundColor: Colors.white38,
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          shape: shape,
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          side: const BorderSide(color: border),
          shape: shape,
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          enabledMouseCursor: SystemMouseCursors.click,
          disabledMouseCursor: SystemMouseCursors.basic,
        ),
      ),
      switchTheme: const SwitchThemeData(
        mouseCursor: WidgetStateMouseCursor.clickable,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: field,
        labelStyle: const TextStyle(color: secondary),
        hintStyle: const TextStyle(color: secondary),
        contentPadding: const EdgeInsets.all(14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: accent, width: 2),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        textStyle: base.textTheme.bodySmall?.copyWith(color: text),
      ),
      dividerColor: border,
    );
  }
}

Future<T?> showToolDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  builder: (dialogContext) => Theme(
    data: ToolStyle.theme(dialogContext),
    child: Builder(builder: builder),
  ),
);
