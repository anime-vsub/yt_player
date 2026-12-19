import 'package:material_ui/material_ui.dart';

import '../../l10n/gen/app_localizations.dart';

/// Looks up the player package's ARB-generated localizations.
///
/// Falls back to English when a host app/test has not installed the package's
/// [YtPlayerLocalizations.delegate], matching the app-level localization helper.
extension PlayerL10nContext on BuildContext {
  YtPlayerLocalizations get playerL10n =>
      Localizations.of<YtPlayerLocalizations>(this, YtPlayerLocalizations) ??
      lookupYtPlayerLocalizations(const Locale('en'));
}
