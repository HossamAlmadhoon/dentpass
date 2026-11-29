{{flutter_js}}
{{flutter_build_config}}

// Starts the app. Flutter's own service worker is left out on purpose: DentPass has one service worker
// (push-sw.js) that both keeps the app on the phone and shows notifications. Two would replace each other.
_flutter.loader.load();
