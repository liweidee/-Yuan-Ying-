import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/services/source_run_service.dart';

void main() {
  test('DR3 exposes all development methods and defaults', () {
    expect(
      SourceRunService.methodsFor(ManualSourceType.dr3),
      <String>[
        'home',
        'homeVod',
        'category',
        'search',
        'detail',
        'play',
        'action',
      ],
    );
    expect(
      SourceRunService.resolveArgs(ManualSourceType.dr3, 'category', null),
      <dynamic>['1', 1, false, <String, dynamic>{}],
    );
    expect(
      SourceRunService.resolveArgs(ManualSourceType.dr3, 'search', null),
      <dynamic>['测试', false, 1],
    );
  });

  test('DR2 only exposes methods supported by its runtime', () {
    expect(
      SourceRunService.methodsFor(ManualSourceType.dr2),
      <String>['home', 'homeVod', 'category', 'search', 'detail', 'play'],
    );
    expect(
      () => SourceRunService.resolveArgs(
        ManualSourceType.dr2,
        'action',
        null,
      ),
      throwsArgumentError,
    );
  });

  test('CAT/JS exposes standard CatVod methods and defaults', () {
    expect(
      SourceRunService.methodsFor(ManualSourceType.js),
      <String>['home', 'homeVod', 'category', 'search', 'detail', 'play'],
    );
    expect(
      SourceRunService.resolveArgs(ManualSourceType.js, 'home', null),
      <dynamic>[1],
    );
    expect(
      SourceRunService.resolveArgs(ManualSourceType.js, 'category', null),
      <dynamic>['1', 1, null, <String, dynamic>{}],
    );
    expect(
      SourceRunService.resolveArgs(ManualSourceType.js, 'search', null),
      <dynamic>['测试', 0, 1],
    );
  });

  test('accepts explicit args arrays and JSON-encoded arrays', () {
    expect(
      SourceRunService.resolveArgs(
        ManualSourceType.dr3,
        'detail',
        <dynamic>['123'],
      ),
      <dynamic>['123'],
    );
    expect(
      SourceRunService.resolveArgs(
        ManualSourceType.dr3,
        'play',
        '["url","flag",[]]',
      ),
      <dynamic>['url', 'flag', <dynamic>[]],
    );
    expect(
      () => SourceRunService.resolveArgs(
        ManualSourceType.dr3,
        'home',
        '{"bad":true}',
      ),
      throwsArgumentError,
    );
  });

  test('requires exactly one of sourceId and content', () async {
    await expectLater(
      SourceRunService.run(
        type: ManualSourceType.dr3,
        method: 'home',
        sourceId: 'source',
        content: 'export default {}',
      ),
      throwsArgumentError,
    );
    await expectLater(
      SourceRunService.run(
        type: ManualSourceType.dr3,
        method: 'home',
      ),
      throwsArgumentError,
    );
  });
}
