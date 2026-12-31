{{flutter_js}}
{{flutter_build_config}}

// Ohne Flutters (veralteten) Service Worker: Er würde unter "/" den Push-Worker (push-sw.js) verdrängen.
// Fonts for emojis and other scripts come from this server, not from fonts.gstatic.com (tool/local_fonts.sh).
_flutter.loader.load({config: {fontFallbackBaseUrl: "assets/fonts/fallback/"}});
