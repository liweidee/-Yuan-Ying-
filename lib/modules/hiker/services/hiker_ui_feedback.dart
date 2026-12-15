import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

void showHikerToast(String message) {
  if (message.trim().isEmpty) return;
  try {
    SmartDialog.showToast(message);
  } catch (_) {
    // Background execution and integration audits may not mount an overlay.
  }
}

void showHikerLoading([String message = '加载中...']) {
  try {
    SmartDialog.showLoading(msg: message).catchError((_) => null);
  } catch (_) {
    // Loading feedback is optional when no UI overlay is available.
  }
}

Future<void> hideHikerLoading() async {
  try {
    await SmartDialog.dismiss(status: SmartStatus.loading);
  } catch (_) {
    // There is nothing to dismiss for a headless execution.
  }
}
