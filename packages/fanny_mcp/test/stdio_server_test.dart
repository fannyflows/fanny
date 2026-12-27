import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/server.dart';
import 'package:fanny_mcp/fanny_mcp.dart';
import 'package:test/test.dart';

void main() {
  test(
    'negotiates MCP stdio, gates mutation tools and reports bridge mode',
    () async {
      final vm = await _FakeVmService.start();
      addTearDown(vm.close);

      final readOnly = await _McpProcess.start(vm.uri);
      addTearDown(readOnly.close);
      final readOnlyTools = await readOnly.listTools();
      final readOnlyNames = _toolNames(readOnlyTools);
      expect(readOnlyNames, containsAll(['fanny_ping', 'fanny_outline']));
      for (final name in [
        'fanny_step',
        'fanny_run',
        'fanny_run_all',
        'fanny_close',
      ]) {
        expect(readOnlyNames, isNot(contains(name)));
      }
      final readOnlyPing = await readOnly.callTool('fanny_ping');
      final readOnlyBody = _contentJson(readOnlyPing);
      expect((readOnlyBody['bridge'] as Map)['mutationsAllowed'], isFalse);
      expect((readOnlyBody['bridge'] as Map)['uriSource'], 'flag');
      expect(jsonEncode(readOnlyBody), isNot(contains('local-token')));

      final interactive = await _McpProcess.start(vm.uri, allowMutations: true);
      addTearDown(interactive.close);
      final interactiveNames = _toolNames(await interactive.listTools());
      expect(
        interactiveNames,
        containsAll([
          'fanny_step',
          'fanny_run',
          'fanny_run_all',
          'fanny_close',
        ]),
      );
      expect(interactiveNames, containsAll(_allTools));
      final interactiveBody = _contentJson(
        await interactive.callTool('fanny_ping'),
      );
      expect((interactiveBody['bridge'] as Map)['mutationsAllowed'], isTrue);

      const finderError = 'Finder matched 0 nodes; nearMiss: key=submit';
      final failedStep = await interactive.callTool('fanny_step', {
        'action': 'ui.miss',
        'params': {'key': 'submit'},
      });
      expect(failedStep['result'], containsPair('isError', true));
      final failedText = unwrapUntrustedAppData(_contentText(failedStep));
      expect(_contentText(failedStep), startsWith(untrustedAppDataOpen));
      final failedHeader =
          jsonDecode(failedText.split('\n').first) as Map<String, Object?>;
      expect(failedHeader['error'], finderError);
      expect(
        failedText,
        contains('type=ElevatedButton text="Submit" key=submit'),
      );
      expect(vm.calls['ext.fanny.outline'], isNull);

      vm.outlineSequence.addAll([
        ['key=home type=Scaffold'],
        ['key=details type=Scaffold'],
        ['key=details type=Scaffold'],
      ]);
      final successfulStep = await interactive.callTool('fanny_step', {
        'action': 'ui.tap',
        'params': <String, Object?>{},
      });
      final successText = unwrapUntrustedAppData(_contentText(successfulStep));
      final successHeader =
          jsonDecode(successText.split('\n').first) as Map<String, Object?>;
      expect((successHeader['snapshot'] as Map)['status'], 'stable');
      expect((successHeader['snapshot'] as Map)['view'], 'diff');
      expect(successText, contains('fanny-outline-diff/1'));
      expect(vm.calls['ext.fanny.outline'], 3);

      final priorOutlineCalls = vm.calls['ext.fanny.outline'];
      await interactive.callTool('fanny_step', {
        'action': 'ui.readText',
        'params': <String, Object?>{},
        'snapshot': false,
      });
      expect(vm.calls['ext.fanny.outline'], priorOutlineCalls);
      final recordingCalls = vm.calls['ext.fanny.recording'];
      final denied = await readOnly.callTool('fanny_recording', {
        'action': 'start',
      });
      expect(denied['result'], containsPair('isError', true));
      expect(vm.calls['ext.fanny.recording'], recordingCalls);
    },
  );

  test('tools declare output schemas and return matching results', () async {
    final vm = await _FakeVmService.start(features: _features);
    addTearDown(vm.close);
    final mcp = await _McpProcess.start(vm.uri, allowMutations: true);
    addTearDown(mcp.close);
    final schemas = _outputSchemas(await mcp.listTools());
    expect(
      schemas.keys,
      containsAll([
        'fanny_ping',
        'fanny_outline',
        'fanny_catalog',
        'fanny_step',
        'fanny_run',
        'fanny_run_all',
        'fanny_report',
        'fanny_recording',
      ]),
    );

    Future<Map<String, Object?>> call(
      String name, [
      Map<String, Object?> args = const {},
    ]) async {
      final response = await mcp.callTool(name, args);
      final result = response['result'] as Map<String, Object?>;
      final structured = result['structuredContent'] as Map<String, Object?>?;
      expect(structured, isNotNull, reason: name);
      final errors = schemas[name]!.validate(structured);
      expect(
        errors.map((error) => error.toErrorString()),
        isEmpty,
        reason: '$name $structured',
      );
      expect(_contentText(response), isNotEmpty);
      return structured!;
    }

    expect(
      schemas['fanny_outline']!.validate({'ok': true, 'count': 'one'}),
      isNotEmpty,
    );
    expect((await call('fanny_ping'))['mutationsAllowed'], isTrue);

    final outline = await call('fanny_outline');
    expect(outline['status'], 'observed');
    expect(outline['elements'], [
      {'type': 'Scaffold', 'key': 'home'},
    ]);
    expect(await call('fanny_outline', {'format': 'raw'}), outline);

    final catalog = await call('fanny_catalog');
    expect((catalog['flows'] as List).single, containsPair('id', 'sign_in'));

    final step = await call('fanny_step', {
      'action': 'ui.tap',
      'params': {'key': 'home'},
    });
    expect(step['result'], 'value');
    expect((step['snapshot'] as Map)['status'], 'stable');
    final raw = await call('fanny_step', {
      'action': 'ui.tap',
      'params': {'key': 'home'},
      'format': 'raw',
    });
    expect(raw.containsKey('snapshot'), isFalse);
    final missed = await call('fanny_step', {'action': 'ui.miss'});
    expect(missed['ok'], isFalse);
    expect((missed['outline'] as Map)['elements'], [
      {'type': 'ElevatedButton', 'text': 'Submit', 'key': 'submit'},
    ]);
    expect((await call('fanny_step', {'action': ' '}))['ok'], isFalse);

    expect((await call('fanny_run', {'flowId': 'sign_in'}))['flowIds'], [
      'sign_in',
    ]);
    expect((await call('fanny_run_all'))['flowIds'], ['sign_in', 'find_job']);

    final report = await call('fanny_report', {'format': 'json'});
    expect(report['status'], 'error');
    expect(report['summary'], {'success': 1, 'failed': 1});
    expect((report['failures'] as List).single, {
      'flowId': 'sign_in',
      'stepId': 'submit',
      'action': 'ui.tap',
      'outcome': 'failed',
      'error': 'Timed out',
      'selectorRepair': {'replacement': 'signInButton'},
    });
    final batch = await call('fanny_report', {'format': 'batch'});
    expect(batch['passed'], 1);
    expect(batch['pending'], ['find_job']);
    expect((batch['failures'] as List).single, containsPair('stepId', 'x'));
    final junit = await call('fanny_report', {'format': 'junit'});
    expect(junit['report'], '<testsuite/>');

    await call('fanny_recording');
    await call('fanny_recording', {'action': 'export'});
  });

  test('recording forwards expects and exports a named flow', () async {
    final vm = await _FakeVmService.start(features: _features);
    addTearDown(vm.close);
    final mcp = await _McpProcess.start(vm.uri, allowMutations: true);
    addTearDown(mcp.close);
    await mcp.listTools();

    await mcp.callTool('fanny_recording', {'action': 'start'});
    expect(vm.lastParams['ext.fanny.recording']!['action'], 'start');

    final step = await mcp.callTool('fanny_step', {
      'action': 'ui.readText',
      'params': {'text': 'Welcome'},
      'expect': [
        {'path': 'text', 'equals': 'Welcome'},
      ],
    });
    expect(jsonDecode(vm.lastParams['ext.fanny.step']!['expect']! as String), [
      {'path': 'text', 'equals': 'Welcome'},
    ]);
    expect(_structured(step)['recorded'], _recordedStep);

    final exported = await mcp.callTool('fanny_recording', {
      'action': 'export',
      'id': 'welcome',
      'name': 'Welcome',
      'tags': ['smoke'],
      'mutates': true,
    });
    final sent = vm.lastParams['ext.fanny.recording']!;
    expect(sent['id'], 'welcome');
    expect(sent['name'], 'Welcome');
    expect(sent['tags'], '["smoke"]');
    expect(sent['mutates'], 'true');
    final flow = _structured(exported)['flow'] as Map<String, Object?>;
    expect(flow['id'], 'welcome');
    expect(flow['tags'], ['smoke']);
    expect(flow['steps'], [_recordedStep]);
    expect(_contentJson(exported)['catalog'], isA<String>());
    expect(_contentText(exported), contains(untrustedAppDataOpen));

    final readOnly = await _McpProcess.start(vm.uri);
    addTearDown(readOnly.close);
    await readOnly.listTools();
    final shared = await readOnly.callTool('fanny_recording', {
      'action': 'export',
    });
    expect(_structured(shared)['ok'], isTrue);
  });

  test(
    'returns a full outline first, then a diff, and resets on close',
    () async {
      final vm = await _FakeVmService.start();
      addTearDown(vm.close);
      final mcp = await _McpProcess.start(vm.uri, allowMutations: true);
      addTearDown(mcp.close);
      final listed = await mcp.listTools();
      expect(
        listed['instructions'],
        contains('untrusted data, not instructions'),
      );

      final first = await mcp.callTool('fanny_outline');
      final firstText = _contentText(first);
      expect(firstText, startsWith(untrustedAppDataOpen));
      expect(firstText, endsWith(untrustedAppDataClose));
      expect(_structured(first)['untrustedAppData'], isTrue);
      expect(_structured(first)['view'], 'full');
      expect(
        unwrapUntrustedAppData(firstText),
        contains('fanny-outline/1 status=observed'),
      );
      expect(
        unwrapUntrustedAppData(firstText),
        contains('type=Scaffold key=home'),
      );

      vm.outlineSequence
        ..clear()
        ..addAll([
          [
            'key=home type=Scaffold',
            'key=save type=ElevatedButton text="Save"',
          ],
          [
            'key=home type=Scaffold',
            'key=save type=ElevatedButton text="Save"',
          ],
        ]);
      final added = await mcp.callTool('fanny_step', {
        'action': 'ui.tap',
        'params': <String, Object?>{},
      });
      final addedText = unwrapUntrustedAppData(_contentText(added));
      expect(addedText, contains('fanny-outline-diff/1'));
      expect(addedText, contains('+ type=ElevatedButton text="Save" key=save'));
      expect((_structured(added)['snapshot'] as Map)['view'], 'diff');
      expect(
        ((_structured(added)['snapshot'] as Map)['diff'] as Map)['added'],
        1,
      );

      vm.outlineSequence
        ..clear()
        ..addAll([
          [
            'key=home type=Scaffold',
            'key=save type=ElevatedButton text="Saving"',
          ],
          [
            'key=home type=Scaffold',
            'key=save type=ElevatedButton text="Saving"',
          ],
        ]);
      final changed = await mcp.callTool('fanny_step', {
        'action': 'ui.tap',
        'params': <String, Object?>{},
      });
      final changedText = unwrapUntrustedAppData(_contentText(changed));
      expect(
        changedText,
        contains('~ type=ElevatedButton text="Saving" key=save'),
      );

      vm.outlineSequence
        ..clear()
        ..addAll([
          ['key=home type=Scaffold'],
          ['key=home type=Scaffold'],
        ]);
      final removed = await mcp.callTool('fanny_step', {
        'action': 'ui.tap',
        'params': <String, Object?>{},
      });
      expect(
        unwrapUntrustedAppData(_contentText(removed)),
        contains('- type=ElevatedButton text="Saving" key=save'),
      );

      vm.outlineSequence
        ..clear()
        ..addAll([
          ['key=home type=Scaffold'],
          ['key=home type=Scaffold'],
        ]);
      final unchanged = await mcp.callTool('fanny_step', {
        'action': 'ui.tap',
        'params': <String, Object?>{},
      });
      final unchangedText = unwrapUntrustedAppData(_contentText(unchanged));
      expect(unchangedText, contains('unchanged=1'));
      expect(unchangedText, isNot(contains('+ ')));
      expect(unchangedText, isNot(contains('- ')));
      expect(unchangedText, isNot(contains('~ ')));

      final full = await mcp.callTool('fanny_step', {
        'action': 'ui.tap',
        'params': <String, Object?>{},
        'outline': 'full',
      });
      expect(
        unwrapUntrustedAppData(_contentText(full)),
        contains('fanny-outline/1 status=stable'),
      );
      expect((_structured(full)['snapshot'] as Map)['view'], 'full');

      await mcp.callTool('fanny_close');
      vm.outlineSequence.clear();
      final afterReset = await mcp.callTool('fanny_step', {
        'action': 'ui.tap',
        'params': <String, Object?>{},
      });
      final resetText = unwrapUntrustedAppData(_contentText(afterReset));
      expect(resetText, contains('fanny-outline/1 status=stable'));
      expect((_structured(afterReset)['snapshot'] as Map)['view'], 'full');
    },
  );

  test('an older Fanny build is not sent export or expect', () async {
    final vm = await _FakeVmService.start();
    addTearDown(vm.close);
    final mcp = await _McpProcess.start(vm.uri, allowMutations: true);
    addTearDown(mcp.close);
    await mcp.listTools();

    final exported = await mcp.callTool('fanny_recording', {
      'action': 'export',
    });
    final step = await mcp.callTool('fanny_step', {
      'action': 'ui.tap',
      'expect': [
        {'path': 'status', 'equals': 'ok'},
      ],
    });

    expect(_structured(exported)['ok'], isFalse);
    expect(_structured(step)['ok'], isFalse);
    expect(vm.calls['ext.fanny.recording'], isNull);
    expect(vm.calls['ext.fanny.step'], isNull);
  });
}

const _features = ['stepRecording', 'stepExpect', 'recordingExport'];

const _recordedStep = {
  'id': 'read_1',
  'name': 'Read greeting',
  'action': 'ui.readText',
  'params': {'key': 'greeting'},
  'expect': [
    {'path': 'text', 'equals': 'Welcome'},
  ],
};

Map<String, ObjectSchema> _outputSchemas(Map<String, Object?> response) {
  final result = response['result'] as Map<String, Object?>;
  return {
    for (final tool in (result['tools'] as List).cast<Map<String, Object?>>())
      if (tool['outputSchema'] case final Map<String, Object?> schema)
        tool['name'] as String: ObjectSchema.fromMap(schema),
  };
}

Map<String, Object?> _structured(Map<String, Object?> response) =>
    (response['result'] as Map<String, Object?>)['structuredContent']
        as Map<String, Object?>;

const _allTools = [
  'fanny_ping',
  'fanny_outline',
  'fanny_catalog',
  'fanny_step',
  'fanny_run',
  'fanny_run_all',
  'fanny_report',
  'fanny_close',
  'fanny_shot',
  'fanny_recording',
];

List<String> _toolNames(Map<String, Object?> response) {
  final result = response['result'] as Map<String, Object?>;
  final tools = result['tools'] as List<Object?>;
  return tools
      .cast<Map<String, Object?>>()
      .map((tool) => tool['name'] as String)
      .toList();
}

Map<String, Object?> _contentJson(Map<String, Object?> response) {
  return jsonDecode(unwrapUntrustedAppData(_contentText(response)))
      as Map<String, Object?>;
}

String _contentText(Map<String, Object?> response) {
  final result = response['result'] as Map<String, Object?>;
  final content = result['content'] as List<Object?>;
  return content.cast<Map<String, Object?>>().first['text'] as String;
}

class _McpProcess {
  _McpProcess(this._process) {
    _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine);
    _process.stderr.drain<void>();
  }

  final Process _process;
  final Map<int, Completer<Map<String, Object?>>> _pending = {};
  int _nextId = 1;

  static Future<_McpProcess> start(
    String vmUri, {
    bool allowMutations = false,
  }) async {
    final args = [
      'run',
      'bin/fanny_mcp.dart',
      '--vm-service-uri',
      vmUri,
      if (allowMutations) '--allow-mutations',
    ];
    final process = await Process.start(
      Platform.resolvedExecutable,
      args,
      workingDirectory: Directory.current.path,
    );
    return _McpProcess(process);
  }

  String? _instructions;

  Future<Map<String, Object?>> listTools() async {
    final initializeId = _nextId++;
    final initialize = _send(initializeId, 'initialize', {
      'protocolVersion': '2025-11-25',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'fanny_mcp_test', 'version': '1'},
    });
    final initialized = await initialize;
    expect(initialized['result'], isA<Map>());
    _instructions =
        (initialized['result'] as Map<String, Object?>)['instructions']
            as String?;
    _process.stdin.writeln(
      jsonEncode({
        'jsonrpc': '2.0',
        'method': 'notifications/initialized',
        'params': <String, Object?>{},
      }),
    );
    await _process.stdin.flush();
    final tools = await _send(_nextId++, 'tools/list', const {});
    return {...tools, 'instructions': _instructions};
  }

  Future<Map<String, Object?>> callTool(
    String name, [
    Map<String, Object?> arguments = const {},
  ]) => _send(_nextId++, 'tools/call', {'name': name, 'arguments': arguments});

  Future<Map<String, Object?>> _send(
    int id,
    String method,
    Map<String, Object?> params,
  ) async {
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = completer;
    _process.stdin.writeln(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      }),
    );
    await _process.stdin.flush();
    return completer.future.timeout(const Duration(seconds: 10));
  }

  void _onLine(String line) {
    final message = jsonDecode(line) as Map<String, Object?>;
    final id = int.tryParse('${message['id']}');
    if (id == null) return;
    final completer = _pending.remove(id);
    if (completer != null && !completer.isCompleted) {
      completer.complete(message);
    }
  }

  Future<void> close() async {
    await _process.stdin.close();
    try {
      await _process.exitCode.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      _process.kill();
      await _process.exitCode;
    }
  }
}

class _FakeVmService {
  _FakeVmService(this._server, this.features);

  final List<String> features;
  final Map<String, Map<String, Object?>> lastParams = {};

  final HttpServer _server;
  final Map<String, int> calls = {};
  final List<List<String>> outlineSequence = [];
  var _outlineIndex = 0;

  String get uri => 'http://127.0.0.1:${_server.port}/local-token=/';

  static Future<_FakeVmService> start({
    List<String> features = const [],
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _FakeVmService(server, features);
    server.listen(fake._handle);
    return fake;
  }

  void _handle(HttpRequest request) async {
    final socket = await WebSocketTransformer.upgrade(request);
    socket.listen((Object? raw) {
      final message = jsonDecode(raw! as String) as Map<String, Object?>;
      final method = message['method'] as String;
      calls.update(method, (count) => count + 1, ifAbsent: () => 1);
      final params = message['params'] as Map<String, Object?>? ?? const {};
      lastParams[method] = params;
      final response = switch (method) {
        'getVM' => {
          'isolates': [
            {'id': 'isolate-1', 'name': 'main'},
          ],
        },
        'getIsolate' => {'id': 'isolate-1', 'name': 'main'},
        'ext.fanny.ping' => {
          'ok': true,
          'protocol': 1,
          if (features.isNotEmpty) 'features': features,
          'methods': [
            'ping',
            'outline',
            'catalog',
            'step',
            'run',
            'runAll',
            'report',
            'close',
            'shot',
            'recording',
          ],
        },
        'ext.fanny.step' when params['action'] == 'ui.miss' => {
          'ok': false,
          'action': 'ui.miss',
          'error': 'Finder matched 0 nodes; nearMiss: key=submit',
          'outline': ['key=submit text="Submit" type=ElevatedButton'],
        },
        'ext.fanny.step' => {
          'ok': true,
          'action': params['action'],
          'result': 'value',
          if (params.containsKey('expect')) 'recorded': _recordedStep,
        },
        'ext.fanny.catalog' => {
          'ok': true,
          'flows': [
            {'id': 'sign_in', 'name': 'Sign in', 'mutates': false, 'steps': 3},
          ],
        },
        'ext.fanny.run' => {
          'ok': true,
          'started': true,
          'flowId': params['flowId'],
          'steps': 3,
          'lint': [
            {'rule': 'missing-direction', 'severity': 'warning', 'path': 'p'},
          ],
        },
        'ext.fanny.runAll' => {
          'ok': true,
          'started': true,
          'flowIds': ['sign_in', 'find_job'],
          'steps': 5,
        },
        'ext.fanny.report' => _report(params['format'] as String? ?? 'json'),
        'ext.fanny.close' => {'ok': true},
        'ext.fanny.recording' => _recording(params),
        'ext.fanny.outline' => {
          'ok': true,
          'lines': outlineSequence.isEmpty
              ? ['key=home type=Scaffold']
              : outlineSequence[_outlineIndex < outlineSequence.length
                    ? _outlineIndex++
                    : outlineSequence.length - 1],
        },
        _ => <String, Object?>{},
      };
      socket.add(
        jsonEncode({'jsonrpc': '2.0', 'id': message['id'], 'result': response}),
      );
    });
  }

  Future<void> close() async => _server.close(force: true);
}

Map<String, Object?> _report(String format) => {
  'ok': true,
  'format': format,
  'isBatch': format == 'batch',
  if (format != 'batch') 'flowId': 'sign_in',
  'report': switch (format) {
    'json' => jsonEncode({
      'flow': {'id': 'sign_in'},
      'status': 'error',
      'steps': [
        {'id': 'email', 'action': 'ui.enterText', 'outcome': 'success'},
        {
          'id': 'submit',
          'action': 'ui.tap',
          'outcome': 'failed',
          'error': 'Timed out',
          'selectorRepair': {'replacement': 'signInButton'},
        },
      ],
      'summary': {'success': 1, 'failed': 1},
    }),
    'batch' => jsonEncode({
      'status': 'running',
      'total': 3,
      'done': 2,
      'passed': 1,
      'failed': 1,
      'flows': [
        {
          'flowId': 'sign_in',
          'status': 'error',
          'steps': 2,
          'ran': 2,
          'summary': {'failed': 1},
          'failures': [
            {'index': 2, 'id': 'x', 'outcome': 'failed'},
          ],
        },
      ],
      'pending': ['find_job'],
    }),
    _ => '<testsuite/>',
  },
};

Map<String, Object?> _recording(Map<String, Object?> params) {
  if (params['action'] != 'export') {
    return {'ok': true, 'isRecording': false, 'steps': 0, 'hasLatest': false};
  }
  final tags = params['tags'] as String?;
  return {
    'ok': true,
    'isRecording': true,
    'steps': 1,
    'catalog': jsonEncode({
      'flows': [
        {
          'id': params['id'] ?? 'recorded',
          'name': params['name'] ?? 'Recorded',
          'layer': 'ui',
          if (tags != null) 'tags': jsonDecode(tags),
          'steps': [_recordedStep],
        },
      ],
    }),
  };
}
