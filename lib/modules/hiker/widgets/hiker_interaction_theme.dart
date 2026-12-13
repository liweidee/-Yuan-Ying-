import 'package:flutter/material.dart';

/// Hiker's compact list controls do not use Material desktop hover feedback.
///
/// Keeping this in one theme boundary prevents individual buttons from
/// inventing hover, splash or pressed backgrounds that Hiker never displays.
ThemeData hikerInteractionTheme(BuildContext context) {
  final theme = Theme.of(context);
  const transparent = WidgetStatePropertyAll<Color?>(Colors.transparent);

  ButtonStyle quietStyle(ButtonStyle? source) =>
      (source ?? const ButtonStyle()).copyWith(
        overlayColor: transparent,
        splashFactory: NoSplash.splashFactory,
      );

  return theme.copyWith(
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    focusColor: Colors.transparent,
    textButtonTheme: TextButtonThemeData(
      style: quietStyle(theme.textButtonTheme.style),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: quietStyle(theme.iconButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: quietStyle(theme.outlinedButtonTheme.style),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: quietStyle(theme.filledButtonTheme.style),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: quietStyle(theme.elevatedButtonTheme.style),
    ),
  );
}

class HikerInteractionTheme extends StatelessWidget {
  const HikerInteractionTheme({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Theme(data: hikerInteractionTheme(context), child: child);
  }
}
