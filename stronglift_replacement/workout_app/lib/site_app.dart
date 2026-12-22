/// The public browser build (`scripts/build_site_app.sh`).
library;

/// True only in the web build made for strangers: no phone, no PC, no sync.
const bool siteApp = bool.fromEnvironment('SITE_APP');
