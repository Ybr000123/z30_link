import 'package:flutter_test/flutter_test.dart';
import 'package:z30_link/main.dart';

void main() {
  testWidgets('Z30 Link home screen renders key tabs', (WidgetTester tester) async {
    await tester.pumpWidget(const Z30LinkApp());
    expect(find.text('监视器'), findsOneWidget);
    expect(find.text('相册传图'), findsOneWidget);
    expect(find.text('诊断日志'), findsOneWidget);
    expect(find.text('连接'), findsOneWidget);
  });
}
