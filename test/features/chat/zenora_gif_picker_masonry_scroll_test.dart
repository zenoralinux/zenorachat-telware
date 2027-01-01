import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:flutter_test/flutter_test.dart';

class _GifGridHarness extends StatelessWidget {
  const _GifGridHarness({required this.controller});

  final ScrollController controller;

  Widget _section(String id, List<int> items) {
    final indexById = <String, int>{
      for (var index = 0; index < items.length; index)
        'gif-${items[index]}': index,
    };
    return SliverPadding(
      key: ValueKey<String>('padding-$id'),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
      sliver: SliverMasonryGrid.count(
        key: ValueKey<String>('grid-$id'),
        crossAxisCount: 3,
        mainAxisSpacing: 7,
        crossAxisSpacing: 7,
        childCount: items.length,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String>) return null;
          return indexById[key.value];
        },
        itemBuilder: (context, index) => SizedBox(
          key: ValueKey<String>('gif-${items[index]}'),
          height: 88 + (items[index] % 5) * 18,
          child: const ColoredBox(color: Colors.blueGrey),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recent = List<int>.generate(30, (index) => index);
    final saved = List<int>.generate(30, (index) => index + 100);
    return MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          controller: controller,
          slivers: [
            const SliverToBoxAdapter(
              child: SizedBox(height: 40, child: Center(child: Text('Recent'))),
            ),
            _section('recent', recent),
            const SliverToBoxAdapter(
              child: SizedBox(height: 40, child: Center(child: Text('Saved GIFs'))),
            ),
            _section('saved', saved),
          ],
        ),
      ),
    );
  }
}

void main() {
  testWidgets('scrolling through consecutive masonry sections never resets to top',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await tester.view.setDisplaySize(const Size(400, 760));
    await tester.pumpWidget(_GifGridHarness(controller: controller));
    await tester.pumpAndSettle();

    expect(controller.position.maxScrollExtent, greaterThan(900));
    var previousOffset = controller.offset;
    for (var step = 0; step < 5; step++) {
      await tester.drag(
        find.byType(CustomScrollView),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(previousOffset));
      previousOffset = controller.offset;
    }

    final beforeUpwardScroll = controller.offset;
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, 220),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, lessThan(beforeUpwardScroll));
    expect(controller.offset, greaterThan(0));

    final beforeDownwardScroll = controller.offset;
    await tester.drag(
      find.byType(CustomScrollView),
      const Offset(0, -220),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(beforeDownwardScroll));
  });
}
