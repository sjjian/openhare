import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:js_sandbox/js_sandbox.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final quickJsSkip = Platform.isMacOS
      ? null
      : 'the QuickJS bridge is not prebuilt for flutter test on this platform';

  ScriptRunner quickJsRunner({
    ScriptHostCallHandler? onCall,
    Duration timeout = const Duration(seconds: 10),
  }) {
    _linkQuickJsForTests();
    final runner = ScriptRunner(
      openTransport: () => LocalTransport(engineFactory: _quickJs),
      onCall: onCall ?? (_, _, _, _) async => null,
      timeout: timeout,
    );
    addTearDown(runner.dispose);
    return runner;
  }

  group('quickjs sandbox', () {
    test('evaluates expressions, top-level await and return', () async {
      final runner = quickJsRunner();
      final expression = await runner.run('1 + 1');
      expect(expression.ok, isTrue, reason: expression.error);
      expect(expression.value, 2);

      final awaited = await runner.run(
        'const v = await Promise.resolve(41); return v + 1;',
      );
      expect(awaited.ok, isTrue, reason: awaited.error);
      expect(awaited.value, 42);

      final thrown = await runner.run('throw new Error("nope")');
      expect(thrown.ok, isFalse);
      expect(thrown.error, contains('nope'));
      expect(thrown.errorCode, 'script_error');
    });

    test('host calls reach the handler and return JSON values', () async {
      final seen = <String>[];
      final runner = quickJsRunner(
        onCall: (scope, method, params, control) async {
          seen.add(method);
          return {
            'columns': [
              {'name': 'id', 'type': 'INT'},
            ],
            'rows': [
              ['s1'],
            ],
            'rowCount': 1,
          };
        },
      );
      final result = await runner.run('''
  const data = await getQueryResult('q1');
  return { first: data.rows[0][0], count: data.rowCount };
  ''');
      expect(result.ok, isTrue, reason: result.error);
      expect(result.value, {'first': 's1', 'count': 1});
      expect(seen, ['getQueryResult']);
    });

    test('host errors are catchable with structured code', () async {
      final runner = quickJsRunner(
        onCall: (scope, method, params, control) async {
          throw ScriptCallException(
            'permission_denied',
            'not allowed',
            data: {'method': method},
          );
        },
      );
      final caught = await runner.run('''
  try {
    await getQueryResult(1);
    return { ok: true };
  } catch (e) {
    return { ok: false, code: e.code, data: e.data };
  }
  ''');
      expect(caught.ok, isTrue, reason: caught.error);
      expect(caught.value, {
        'ok': false,
        'code': 'permission_denied',
        'data': {'method': 'getQueryResult'},
      });

      final uncaught = await runner.run('await getQueryResult(1);');
      expect(uncaught.ok, isFalse);
      expect(uncaught.errorCode, 'permission_denied');
      expect(uncaught.error, contains('not allowed'));
    });

    test('console output uses the bounded host log channel', () async {
      final logs = <Map<String, Object?>>[];
      final runner = quickJsRunner(
        onCall: (scope, method, params, control) async {
          if (method == 'console/log') {
            logs.add(params);
          }
          return null;
        },
      );
      final result = await runner.run(
        'console.log("hello", {a: 1}); return 1;',
      );
      expect(result.ok, isTrue, reason: result.error);
      expect(logs, isNotEmpty);
      expect(logs.first['message'], contains('hello'));
    });

    test('timeout returns failed result and next run starts fresh', () async {
      final runner = quickJsRunner(timeout: const Duration(milliseconds: 250));
      final stuck = await runner.run('await new Promise(() => {});');
      expect(stuck.ok, isFalse);
      expect(stuck.timedOut, isTrue);

      final next = await runner.run('return 7;');
      expect(next.ok, isTrue, reason: next.error);
      expect(next.value, 7);
    });

    test(
      'paused timeout during host approval wait does not expire the run',
      () async {
        final runner = quickJsRunner(
          timeout: const Duration(milliseconds: 200),
          onCall: (scope, method, params, control) async {
            control.pauseTimeout();
            await Future<void>.delayed(const Duration(milliseconds: 450));
            control.resumeTimeout();
            return {'approved': true};
          },
        );
        final result = await runner.run('''
  const reply = await getQueryResult(1);
  return reply.approved;
  ''');
        expect(result.ok, isTrue, reason: result.error);
        expect(result.value, isTrue);
      },
    );

    test('each run has an isolated engine', () async {
      final runner = quickJsRunner();
      final first = await runner.run('globalThis.leak = 1; return 2;');
      expect(first.ok, isTrue, reason: first.error);
      final second = await runner.run('return typeof globalThis.leak;');
      expect(second.ok, isTrue, reason: second.error);
      expect(second.value, 'undefined');
    });

    test('reset cancels a run waiting on a host call', () async {
      _linkQuickJsForTests();
      final started = Completer<void>();
      final release = Completer<Object?>();
      final runner = ScriptRunner(
        openTransport: () => IsolateTransport(),
        onCall: (scope, method, params, control) {
          if (!started.isCompleted) started.complete();
          return release.future;
        },
        timeout: const Duration(seconds: 5),
      );
      addTearDown(() async {
        if (!release.isCompleted) release.complete(null);
        await runner.dispose();
      });
      final runFuture = runner.run(
        'const v = await getQueryResult(1); return v;',
      );
      await started.future.timeout(const Duration(seconds: 2));
      await runner.reset();
      final result = await runFuture.timeout(const Duration(seconds: 2));
      expect(result.ok, isFalse);
      expect(result.cancelled, isTrue);
      release.complete({'late': true});
    });

    test(
      'worker isolate serves host calls and recovers from a tight loop timeout',
      () async {
        _linkQuickJsForTests();
        final runner = ScriptRunner(
          openTransport: () => IsolateTransport(),
          onCall: (scope, method, params, control) async => {
            'ok': true,
            'method': method,
          },
          timeout: const Duration(milliseconds: 500),
        );
        addTearDown(runner.dispose);
        final result = await runner.run(
          'const r = await getQueryResult(1); return r;',
        );
        expect(result.ok, isTrue, reason: result.error);
        expect(result.value, {'ok': true, 'method': 'getQueryResult'});

        final deniedRunner = ScriptRunner(
          openTransport: () => IsolateTransport(),
          onCall: (scope, method, params, control) async {
            throw ScriptCallException(
              'permission_denied',
              'denied over isolate',
              data: {'method': method},
            );
          },
          timeout: const Duration(seconds: 5),
        );
        addTearDown(deniedRunner.dispose);
        final denied = await deniedRunner.run('''
  try {
    await getQueryResult(1);
    return { ok: true };
  } catch (e) {
    return { ok: false, code: e.code, data: e.data };
  }
  ''');
        expect(denied.ok, isTrue, reason: denied.error);
        expect(denied.value, {
          'ok': false,
          'code': 'permission_denied',
          'data': {'method': 'getQueryResult'},
        });

        final stuck = await runner.run('while (true) {}');
        expect(stuck.ok, isFalse);
        expect(stuck.timedOut, isTrue);

        final next = await runner.run('return 3;');
        expect(next.ok, isTrue, reason: next.error);
        expect(next.value, 3);
      },
    );
  }, skip: quickJsSkip);
}

JsEngine _quickJs({required int memoryLimit, required int stackSize}) =>
    EngineRegistry.production().create(
      EngineRuntimes.quickjs,
      memoryLimit: memoryLimit,
      stackSize: stackSize,
    );

void _linkQuickJsForTests() {
  const name = 'libquickjs_c_bridge_plugin.dylib';
  final destDir = Directory('packages/quickjs_engine/native/build');
  final dest = File(p.join(destDir.path, name));
  if (dest.existsSync()) return;
  final source = _quickJsBridge();
  if (source == null) {
    throw StateError('quickjs bridge library was not found');
  }
  destDir.createSync(recursive: true);
  Link(dest.path).createSync(source);
  addTearDown(() async {
    if (dest.existsSync()) dest.deleteSync();
    var dir = destDir;
    while (p.basename(dir.path) != 'packages') {
      if (dir.listSync().isEmpty) dir.deleteSync();
      dir = dir.parent;
    }
    if (dir.existsSync() && dir.listSync().isEmpty) dir.deleteSync();
  });
}

String? _quickJsBridge() {
  final config =
      jsonDecode(File('.dart_tool/package_config.json').readAsStringSync())
          as Map<String, Object?>;
  for (final pkg in config['packages']! as List) {
    final entry = pkg as Map<String, Object?>;
    if (entry['name'] != 'quickjs_engine') continue;
    final rootUri = entry['rootUri']! as String;
    final root = rootUri.startsWith('file:')
        ? Uri.parse(rootUri).toFilePath()
        : p.normalize(p.join('.dart_tool', rootUri));
    final lib = File(
      p.join(root, 'macos', 'Frameworks', 'libquickjs_c_bridge_plugin.dylib'),
    );
    if (lib.existsSync()) return lib.path;
  }
  return null;
}
