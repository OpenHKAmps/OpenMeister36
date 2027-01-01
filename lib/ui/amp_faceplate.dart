import 'package:material_ui/material_ui.dart';

import '../amp/parameters.dart';
import 'amp_help.dart';

/// Model-specific presentation and knob conversions for the shared layout.
/// The base profile is the Deluxe 40. Other editors provide their own profile
/// instead of changing behavior globally or inspecting a connected device.
class AmpFaceplate {
  const AmpFaceplate();

  Map<int, AmpParameter> get controls => byCc;
  int delayValue(int ms) => delayRawForMs(ms);
  int delayTime(int raw) => delayMsForRaw(raw);

  /// Travel around the 270° Delay Time dial, from GM36Remote 1.1.0.
  /// Only the pointer follows this curve. Preset codes and CC stay linear.
  /// See docs/research.md for the four (time, travel) coordinates.
  double delayPosition(double milliseconds) {
    final time = ((milliseconds - 51) / 1309).clamp(0.0, 1.0);
    if (time <= .533) return time * .820 / .533;
    if (time <= .965) {
      return .820 + (time - .533) * (.992 - .820) / (.965 - .533);
    }
    return .992 + (time - .965) * (1 - .992) / (1 - .965);
  }

  int selectModulation(int type, int speed) => modulationControl(type, speed);

  Color get ink => const Color(0xff3778bf);
  Color get rule => const Color(0xff146caf);
  Gradient? get background => null;
  bool get bottomRules => true;
  bool get showJackAtRest => true;
  bool get showChangeMarker => false;
  bool get grainyDisplay => false;
  AmpHelpCopy? get help => null;
}
