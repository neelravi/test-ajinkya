import 'package:flutter_test/flutter_test.dart';

import 'package:face_id/main.dart';

void main() {
  testWidgets('shows guidance when no camera is available',
      (WidgetTester tester) async {
    await tester.pumpWidget(const FaceIdApp(cameras: []));
    expect(find.textContaining('No camera available'), findsOneWidget);
  });
}
