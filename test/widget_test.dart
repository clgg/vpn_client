import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rocket/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('shows rocket home page', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const RocketApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('clg 的小火箭'), findsWidgets);
    expect(find.text('配置入口'), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_scanner_rounded), findsOneWidget);
  });
}
