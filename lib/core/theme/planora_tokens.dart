import 'package:material_ui/material_ui.dart';

/// 4dp spacing scale used consistently across mobile, tablet, and web layouts.
abstract final class PlanoraSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Soft modern rounded corner radii matching the Planora UI design boards.
abstract final class PlanoraRadii {
  static const double tag = 8;
  static const double sm = 12;
  static const double md = 14;
  static const double card = 18;
  static const double sheet = 26;
  static const double pill = 999;

  static const BorderRadius tagBorder = BorderRadius.all(Radius.circular(tag));
  static const BorderRadius smBorder = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdBorder = BorderRadius.all(Radius.circular(md));
  static const BorderRadius cardBorder =
      BorderRadius.all(Radius.circular(card));
  static const BorderRadius sheetBorder = BorderRadius.vertical(
    top: Radius.circular(sheet),
  );
  static const BorderRadius pillBorder =
      BorderRadius.all(Radius.circular(pill));
}

/// Hairline border widths.
abstract final class PlanoraStrokes {
  static const double hairline = 1.0;
  static const double emphasis = 1.5;
}

/// Soft cool ambient shadows matching the floating crisp cards in the UI boards.
abstract final class PlanoraShadows {
  static const List<BoxShadow> card = [
    BoxShadow(
      color: Color(0x0A1B2B3A),
      blurRadius: 12,
      offset: Offset(0, 3),
    ),
  ];

  static const List<BoxShadow> floating = [
    BoxShadow(
      color: Color(0x1E1B2B3A),
      blurRadius: 24,
      offset: Offset(0, 10),
    ),
  ];
}

/// Snappy motion timings.
abstract final class PlanoraDurations {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration normal = Duration(milliseconds: 220);
  static const Duration sheet = Duration(milliseconds: 280);
}
