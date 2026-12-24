import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kover/riverpod/providers/router.dart';
import 'package:material_ui/material_ui.dart';

Future<(BuildContext, GoRouterState)> _captureState(
  WidgetTester tester,
  String location,
) async {
  late BuildContext capturedContext;
  late GoRouterState capturedState;
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/reader/:seriesId',
        builder: (context, state) {
          capturedContext = context;
          capturedState = state;
          return const SizedBox.shrink();
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  return (capturedContext, capturedState);
}

Key? _readerPageKey(
  ReaderRoute route,
  BuildContext context,
  GoRouterState state,
) => (route.buildPage(context, state) as MaterialPage<void>).child.key;

void main() {
  group('ReaderRoute', () {
    testWidgets('keeps route page key', (
      tester,
    ) async {
      final (context, state) = await _captureState(
        tester,
        '/reader/1?chapterId=2',
      );
      final page = const ReaderRoute(
        seriesId: 1,
        chapterId: 2,
        readingListId: null,
      ).buildPage(context, state);

      expect(page, isA<MaterialPage<void>>());
      expect(page.key, equals(state.pageKey));
    });

    testWidgets('uses distinct reader key for different chapters', (
      tester,
    ) async {
      final (context, state) = await _captureState(
        tester,
        '/reader/1?chapterId=2',
      );
      final page = const ReaderRoute(
        seriesId: 1,
        chapterId: 2,
        readingListId: null,
      );
      final otherChapter = const ReaderRoute(
        seriesId: 1,
        chapterId: 3,
        readingListId: null,
      );

      expect(
        _readerPageKey(page, context, state),
        isNot(equals(_readerPageKey(otherChapter, context, state))),
      );
    });

    testWidgets('uses equal reader key for identical route arguments', (
      tester,
    ) async {
      final (context, state) = await _captureState(
        tester,
        '/reader/1?chapterId=2',
      );
      final page = const ReaderRoute(
        seriesId: 1,
        chapterId: 2,
        readingListId: 7,
      );
      final same = const ReaderRoute(
        seriesId: 1,
        chapterId: 2,
        readingListId: 7,
      );

      expect(
        _readerPageKey(page, context, state),
        equals(_readerPageKey(same, context, state)),
      );
    });
  });
}
