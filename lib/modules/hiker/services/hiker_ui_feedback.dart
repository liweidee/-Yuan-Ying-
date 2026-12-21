import 'package:flutter/foundation.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

String? _hikerLoadingOwner;

String hikerRuleLoadingOwner(String ruleTitle) =>
    'hiker-rule-loading:$ruleTitle';

@visibleForTesting
String? get debugHikerLoadingOwner => _hikerLoadingOwner;

@visibleForTesting
void resetHikerLoadingOwnerForTest() {
  _hikerLoadingOwner = null;
}

void showHikerToast(String message) {
  if (message.trim().isEmpty) return;
  try {
    SmartDialog.showToast(message);
  } catch (_) {
    // Background execution and integration audits may not mount an overlay.
  }
}

void showHikerLoading([String message = '加载中...']) {
  showOwnedHikerLoading(message);
}

void showOwnedHikerLoading(
  String message, {
  String? owner,
  bool canShow = true,
}) {
  if (!canShow) return;
  _hikerLoadingOwner = owner;
  try {
    SmartDialog.showLoading(msg: message).catchError((_) => null);
  } catch (_) {
    // Loading feedback is optional when no UI overlay is available.
  }
}

Future<void> hideHikerLoading({String? owner}) async {
  if (owner != null && _hikerLoadingOwner != owner) return;
  _hikerLoadingOwner = null;
  try {
    await SmartDialog.dismiss(status: SmartStatus.loading);
  } catch (_) {
    // There is nothing to dismiss for a headless execution.
  }
}

Future<void> dismissHikerLoadingForOwner(String owner) async {
  if (_hikerLoadingOwner != owner) return;
  _hikerLoadingOwner = null;
  try {
    await SmartDialog.dismiss(status: SmartStatus.loading, force: true);
  } catch (_) {
    // There is no SmartDialog overlay in background or headless contexts.
  }
}
