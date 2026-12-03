import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:eventhub_mobile/features/payment/domain/models/payment_attempt.dart';

/// Native plugin + return-policy smoke only. Loads local HTML, no API request,
/// merchant URL, payment creation, sandbox payment or auth credentials.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'native WebView local page intercepts return without loading backend',
      (tester) async {
    final loaded = Completer<void>();
    final intercepted = Completer<String>();
    final policy = PaymentNavigationPolicy();
    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller
        .setNavigationDelegate(NavigationDelegate(onPageFinished: (_) {
      if (!loaded.isCompleted) loaded.complete();
    }, onNavigationRequest: (request) {
      if (policy.isReturn(request.url)) {
        if (!intercepted.isCompleted) intercepted.complete(request.url);
        return NavigationDecision.prevent;
      }
      return request.url.startsWith('data:') || request.url == 'about:blank'
          ? NavigationDecision.navigate
          : NavigationDecision.prevent;
    }));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: WebViewWidget(controller: controller))));
    await controller.loadHtmlString(
        '<html><body><h1>EventHub local QA</h1><a id="return" href="http://localhost:5173/customer/payment-result?vnp_TxnRef=qa-txn&amp;x=a+b%2Bc">Return</a></body></html>');
    await loaded.future.timeout(const Duration(seconds: 30));
    await controller.runJavaScript('document.getElementById("return").click()');
    final raw = await intercepted.future.timeout(const Duration(seconds: 15));
    expect(policy.returnQuery(raw, 'qa-txn'), 'vnp_TxnRef=qa-txn&x=a+b%2Bc');
    expect(await controller.currentUrl(),
        isNot(startsWith('http://localhost:5173')));
    await tester.pumpWidget(const SizedBox());
  });
}
