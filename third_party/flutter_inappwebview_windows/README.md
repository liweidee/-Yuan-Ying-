# flutter\_inappwebview\_windows

The Windows WebView2 implementation of [`flutter_inappwebview`](https://pub.dev/packages/flutter_inappwebview).

## YuanYing maintenance

This is YuanYing's locally patched copy, not the untouched upstream package.
Read [`YUANYING_CHANGES.md`](YUANYING_CHANGES.md) before modifying or replacing
this directory. It records why the Windows override is required, the local
lifecycle fixes, regression evidence, and the required modification workflow.

## Usage

This package is [endorsed](https://flutter.dev/docs/development/packages-and-plugins/developing-packages#endorsed-federated-plugin),
which means you can simply use `flutter_inappwebview`
normally. This package will be automatically included in your app when you do,
so you do not need to add it to your `pubspec.yaml`.

However, if you `import` this package to use any of its APIs directly, you
should add it to your `pubspec.yaml` as usual.
