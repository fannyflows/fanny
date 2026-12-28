import 'package:fanny/fanny.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fanny/src/ui/flow_runner_scope.dart';

void main() {
  tearDown(FannyAssets.resetPrefixes);

  test('setPrefixes replaces the default list', () {
    expect(FannyAssets.prefixes, [FannyAssets.defaultPrefix]);
    FannyAssets.setPrefixes(['assets/qa_flows', 'packages/oz_checkout/flows']);
    expect(FannyAssets.prefixes, [
      'assets/qa_flows/',
      'packages/oz_checkout/flows/',
    ]);
  });

  test('UiFlowConfig.configure(flowFolders:) replaces prefixes', () {
    UiFlowConfig.configure(flowFolders: ['assets/qa_flows/']);
    expect(FannyAssets.prefixes, ['assets/qa_flows/']);
  });

  test('prefixes.add still appends for older hosts', () {
    FannyAssets.prefixes.add('assets/qa_flows/');
    expect(FannyAssets.prefixes, [
      FannyAssets.defaultPrefix,
      'assets/qa_flows/',
    ]);
  });

  test('emptyCatalogMessage names the folders searched', () {
    FannyAssets.setPrefixes([
      'assets/qa_flows/',
      'packages/oz_checkout/flows/',
    ]);
    final message = FannyAssets.emptyCatalogMessage;
    expect(message, contains('No flows found.'));
    expect(message, contains('assets/qa_flows'));
    expect(message, contains('packages/oz_checkout/flows'));
    expect(message, contains('FannyAssets.setPrefixes'));
    expect(message, contains('fanny: flows:'));
  });

  testWidgets('flow list empty state uses FannyAssets.emptyCatalogMessage', (
    tester,
  ) async {
    FannyAssets.setPrefixes(['assets/qa_flows/']);
    final cubit = FlowRunnerCubit();
    addTearDown(cubit.close);

    await tester.pumpWidget(
      MaterialApp(
        home: FlowRunnerScope(
          cubit: cubit,
          child: Scaffold(
            body: FlowListPanel(
              flows: const [],
              flowStatesById: const {},
              selectedFlow: null,
              onFlowSelected: (_) {},
              onRunAllFlows: (_) {},
              onResetAllData: () {},
              isRunningAllFlows: false,
              hasAnyFlowData: false,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('No flows found.'), findsOneWidget);
    expect(find.textContaining('assets/qa_flows'), findsOneWidget);
    expect(find.textContaining('FannyAssets.setPrefixes'), findsOneWidget);
  });
}
