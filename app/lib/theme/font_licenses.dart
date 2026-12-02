// The bundled Noto fonts are under the SIL Open Font License 1.1, which asks that the licence
// ships with the fonts. This adds each one to Flutter's licence page. Owner: Dhruv.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'saaf_tokens.dart';

void registerFontLicenses([AssetBundle? bundle]) {
  LicenseRegistry.addLicense(() async* {
    for (final family in SaafFonts.all) {
      final text = await (bundle ?? rootBundle).loadString(
        'assets/fonts/OFL-$family.txt',
      );
      yield LicenseEntryWithLineBreaks([family], text);
    }
  });
}
