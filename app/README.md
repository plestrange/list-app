# App

The Flutter app, for Android and the web. `flutter test` runs the tests (`--platform chrome`
runs them in Chrome); `flutter analyze` the strict lints (see analysis_options.yaml).

On every push to main, CI publishes the web version to Firebase Hosting
(`tool/deploy_web.sh`, settings in `firebase.json` here) and sends the phone build to App
Distribution (`tool/distribute_phone.sh`).
