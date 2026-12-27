import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:kover/riverpod/providers/server_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('router is recreated on active account change back to root', () async {
    var accountId = 1;
    var serverId = 1;
    final container = ProviderContainer.test(
      overrides: [
        activeLocalUserIdProvider.overrideWith((ref) => accountId),
        activeServerInstanceIdProvider.overrideWith((ref) => serverId),
      ],
    );
    final sub = container.listen(routerProvider, (_, _) {});
    addTearDown(sub.close);

    final first = container.read(routerProvider);
    expect(first.routeInformationProvider.value.uri.path, '/');
    first.go('/series/1');
    await pumpEventQueue();
    expect(first.routeInformationProvider.value.uri.path, '/series/1');

    accountId = 2;
    serverId = 2;
    container.invalidate(activeLocalUserIdProvider);
    container.invalidate(activeServerInstanceIdProvider);
    expect(container.read(activeLocalUserIdProvider), 2);
    await pumpEventQueue();

    final second = container.read(routerProvider);
    expect(identical(first, second), isFalse);
    expect(second.routeInformationProvider.value.uri.path, '/');
  });
}
