import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:flutter_test/flutter_test.dart';

class _GifGridHarness extends StatelessWidget {
  const _GifGridHarness({required this.controller});

  final ScrollController controller;

  Widget _section(String id, List<int> items) {
    final indexById = <String, int>{
      for (var index = 0; index < items.length; index++)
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
  testWidgets(
    'scrolling through consecutive masonry sections never resets to top',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(_GifGridHarness(controller: controller));
      await tester.pump(const Duration(milliseconds: 16));

      final initialExtent = controller.position.maxScrollExtent;
      expect(initialExtent, greaterThan(500));

      // Use controlled offsets and a fixed number of frames. This still forces
      // layout across both masonry slivers without waiting for a ballistic
      // animation to settle indefinitely in a widget test.
      controller.jumpTo(initialExtent * .78);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));

      final deepOffset = controller.offset;
      expect(deepOffset, greaterThan(initialExtent * .5));

      // The lazy masonry slivers may refine maxScrollExtent after the first
      // deep layout. Base the upward target on the offset actually reached.
      controller.jumpTo(deepOffset * .52);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));

      final upwardOffset = controller.offset;
      expect(upwardOffset, lessThan(deepOffset));
      expect(upwardOffset, greaterThan(0));

      final updatedExtent = controller.position.maxScrollExtent;
      controller.jumpTo(updatedExtent * .82);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));

      expect(controller.offset, greaterThan(upwardOffset));
      expect(controller.offset, greaterThan(updatedExtent * .65));
    },
  );
}
