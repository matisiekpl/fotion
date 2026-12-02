import 'package:flutter_test/flutter_test.dart';
import 'package:fotion/fotion.dart';

import '../support.dart';

void main() {
  testWidgets('renders remote carets with the user name and device kind', (tester) async {
    final first = LocalSync.createLocalPeer(startTimer: false);
    final second = LocalSync.createLocalPeer(startTimer: false);
    final disconnect = LocalSync.connectLocalPeers([first, second]);
    addTearDown(disconnect);
    final anna = EditorConfig(
      collaboration: CollaborationOptions(document: first.document, awareness: first.awareness, field: 'test', user: const CollaborationUser(name: 'Anna', color: '#2383e2', kind: 'WEB')),
    ).createEditor();
    addTearDown(anna.destroy);
    final harness = await pumpEditor(
      tester,
      widget: FotionEditor(
        services: FotionTester.services,
        collaboration: CollaborationOptions(document: second.document, awareness: second.awareness, field: 'test', user: const CollaborationUser(name: 'Anna', color: '#d9730d', kind: 'PHONE')),
      ),
    );
    anna.focus();
    anna.dispatch(anna.state.transaction.insertText('Hello from web', 1));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('Hello from web', findRichText: true), findsOneWidget);
    expect(find.text('Anna · WEB'), findsOneWidget);
    expect(find.byKey(FotionKeys.remoteCaret(first.document.clientID)), findsOneWidget);
    await harness.tapText('Hello', offset: 5);
    await harness.typeText('!');
    expect(anna.state.doc.textContent, 'Hello! from web');
  });
}
