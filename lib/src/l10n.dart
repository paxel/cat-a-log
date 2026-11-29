import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'mode_l10n.dart';
import 'pet_mode.dart';

export '../l10n/app_localizations.dart';

/// The app's translations, then material_ui's own Material and Cupertino
/// ones: the generated list names only the SDK's, which material_ui's
/// widgets do not read.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  ...AppLocalizations.localizationsDelegates,
  ...GlobalMaterialLocalizations.delegates,
];

/// In-app language override; null follows the system locale. Set from
/// the language picker, initialized from local settings at startup.
final ValueNotifier<Locale?> localeOverride = ValueNotifier(null);

extension L10nContext on BuildContext {
  /// The app's translations for the ambient locale, with pet mode
  /// applied (#93).
  AppLocalizations get t => ModeLocalizations(
    AppLocalizations.of(this) ?? lookupAppLocalizations(const Locale('en')),
    petMode.value,
  );
}
