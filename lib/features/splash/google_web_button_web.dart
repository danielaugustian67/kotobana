import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart' as gsi;

/// Google's rendered "Continue with Google" button, as wide as the email button. A sign-in from it arrives through
/// [AuthApi.googleWebSignIns], so that stream must be listened to (it initializes Google sign-in) for it to appear.
Widget googleWebButton(double width) => gsi.renderButton(
  configuration: gsi.GSIButtonConfiguration(
    theme: gsi.GSIButtonTheme.outline,
    size: gsi.GSIButtonSize.large,
    text: gsi.GSIButtonText.continueWith,
    shape: gsi.GSIButtonShape.pill,
    minimumWidth: width.clamp(200, 400), // GIS accepts 200–400 px
  ),
);
