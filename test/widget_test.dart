import 'package:flutter_test/flutter_test.dart';

import 'package:tinta/main.dart';
import 'package:tinta/services/note_storage_service.dart';

void main() {
  testWidgets('smoke test: Tinta app boots', (WidgetTester tester) async {
    await tester.pumpWidget(
      TintaApp(storage: NoteStorageService()),
    );

    await tester.pumpAndSettle();

    expect(find.text('Tinta'), findsOneWidget);
  });
}
