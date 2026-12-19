import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jingshuge_desktop/src/rust/api.dart' as rust;
import 'package:jingshuge_desktop/workspace/rust_book_inspection.dart';

void main() {
  test('branching uses the Rust code even when translated text changes', () {
    const error = rust.EngineError(code: 'output.exists', message: '请换个名字');
    expect(engineFailure(error).code, 'output.exists');
    expect(engineFailure(error).message, '请换个名字');
    expect(engineFailure('目标文件已存在。').code, 'engine.failed');
  });

  test('runtime details stay out of reader messages', () {
    expect(
      engineFailure(StateError('private details'), '读取失败').message,
      '读取失败',
    );
    final bridgeFailure = engineFailure(
      AnyhowException('private bridge details'),
      '读取失败',
    );
    expect(bridgeFailure.code, 'engine.failed');
    expect(bridgeFailure.message, '读取失败');
  });
}
