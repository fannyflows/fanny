import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:fanny/src/engine/fanny_actions.dart';
import 'package:fanny/src/engine/flow_token_resolver.dart';
import 'package:fanny/src/engine/ui_driver.dart';
import 'package:fanny/src/engine/ui_flow_config.dart';
import 'package:fanny/src/engine/ui_text_resolver.dart';

/// Turns one action issued from outside the app into a recordable flow step.
///
/// Finders are rewritten to the most stable name for the same control:
/// `ValueKey`, then semantics label or tooltip, then text. The rewritten
/// finder carries one literal selector and no `index`, which is the shape
/// `selectorRepair` can repair later.
abstract final class RecordedStep {
  /// Written instead of typed text when the field has `obscureText: true`.
  static const passwordVar = fannyPasswordVar;

  static const _stabilized = {
    'ui.tap',
    'ui.doubleTap',
    'ui.longPress',
    'ui.enterText',
    'ui.waitFor',
    'ui.readText',
    'ui.scrollUntilVisible',
    'ui.swipe',
  };

  static const _repairable = {'ui.tap', 'ui.waitFor', 'ui.readText'};

  static const _finderKeys = {
    'key',
    'text',
    'label',
    'identifier',
    'type',
    'icon',
    'l10n',
    'index',
    'withinKey',
    'withinType',
    'below',
    'above',
    'exactText',
    'ignoreCase',
  };

  static const _coordinateKeys = {
    'x',
    'y',
    'dx',
    'dy',
    'offset',
    'position',
    'coordinates',
  };

  static const _paramOrder = [
    'key',
    'identifier',
    'label',
    'l10n',
    'text',
    'type',
    'icon',
    'fromKey',
    'toKey',
    'thanKey',
    'flowId',
    'name',
    'direction',
    'placement',
    'withinKey',
    'withinType',
    'scopeType',
    'below',
    'above',
    'exactText',
    'ignoreCase',
    'enabled',
    'visible',
    'unique',
    'index',
    'textIndex',
    'holdMs',
    'settleMs',
    'timeoutSeconds',
  ];

  /// Why [action] with [params] cannot be recorded, or null when it can.
  static String? rejection(String action, Map<String, dynamic> params) {
    if (!fannyUiActions.contains(action) && !action.startsWith('app.')) {
      return '$action is neither a ui.* action nor an app.* handler.';
    }
    if (fannyHumanGatedActions.contains(action)) {
      return '$action waits for a person, so it is left out of the flow.';
    }
    if (_hasDisallowedToken(params)) {
      return 'A param contains a \$ token that a replay would substitute.';
    }
    return null;
  }

  /// Whether [value] holds a `$` token other than [passwordVar].
  static bool _hasDisallowedToken(Object? value) => switch (value) {
    final String text =>
      text != passwordVar && FlowTokenResolver.pattern.hasMatch(text),
    final Map<dynamic, dynamic> map => map.values.any(_hasDisallowedToken),
    final List<dynamic> list => list.any(_hasDisallowedToken),
    _ => false,
  };

  static bool _hasToken(Object? value) => switch (value) {
    final String text => FlowTokenResolver.pattern.hasMatch(text),
    final Map<dynamic, dynamic> map => map.values.any(_hasToken),
    final List<dynamic> list => list.any(_hasToken),
    _ => false,
  };

  /// Replaces typed text with [passwordVar] when [target] is obscure.
  static Map<String, dynamic> maskObscuredEnterText(
    Map<String, dynamic> params,
    Element target,
  ) {
    final editable = UiDriver.editableFor(target);
    if (editable == null || !editable.widget.obscureText) return params;
    if (params['text'] == passwordVar) return params;
    return {...params, 'text': passwordVar};
  }

  /// Whether [action] names its target with a finder worth rewriting.
  static bool stabilizes(String action, Map<String, dynamic> params) {
    if (!_stabilized.contains(action)) return false;
    return fannyFinderParams.any(
      (name) =>
          params[name] != null && !(action == 'ui.enterText' && name == 'text'),
    );
  }

  /// Params to record for [action], normalized and in a fixed order.
  static Map<String, dynamic> normalize(
    String action,
    Map<String, dynamic> params,
  ) {
    final out = <String, dynamic>{};
    final isUi = fannyUiActions.contains(action);
    for (final entry in params.entries) {
      final name = entry.key;
      var value = entry.value;
      if (isUi) {
        if (value == null || _coordinateKeys.contains(name)) continue;
        if ((name == 'index' || name == 'textIndex') && value is! int) {
          final parsed = value is num
              ? value.toInt()
              : int.tryParse('$value'.trim());
          if (parsed != null) value = parsed;
        }
        final allowed = fannyEnumParams[name];
        if (allowed != null && value is String) {
          final lower = value.trim().toLowerCase();
          if (allowed.contains(lower)) {
            value = lower;
          } else if (name == 'direction') {
            value = 'down';
          } else if (name == 'button') {
            value = 'primary';
          }
        }
      }
      out[name] = value;
    }
    if (action == 'ui.swipe') out.putIfAbsent('direction', () => 'down');
    if (isUi && out['index'] == 0) out.remove('index');
    return _ordered(out);
  }

  static Map<String, dynamic> _ordered(Map<String, dynamic> params) {
    final rest =
        params.keys.where((name) => !_paramOrder.contains(name)).toList()
          ..sort();
    return {
      for (final name in [..._paramOrder, ...rest])
        if (params.containsKey(name)) name: params[name],
    };
  }

  /// A readable step name.
  static String nameFor(String action, Map<String, dynamic> params) {
    final verb = switch (action) {
      'ui.tap' => 'Tap',
      'ui.doubleTap' => 'Double tap',
      'ui.longPress' => 'Long press',
      'ui.enterText' => 'Type into',
      'ui.waitFor' => 'Wait for',
      'ui.waitUntilGone' => 'Wait until gone',
      'ui.readText' => 'Read',
      'ui.scrollUntilVisible' => 'Scroll to',
      'ui.swipe' => 'Swipe',
      'ui.drag' => 'Drag',
      'ui.selectOption' => 'Select',
      'ui.back' => 'Back',
      'ui.hideKeyboard' => 'Hide keyboard',
      'ui.screenshot' => 'Screenshot',
      _ => action,
    };
    if (action == 'ui.drag') {
      return '$verb ${params['fromKey']} to ${params['toKey']}';
    }
    final target = [
      'key',
      'identifier',
      'label',
      'l10n',
      if (action != 'ui.enterText') 'text',
      'type',
      'icon',
      'name',
      'direction',
    ].map((name) => params[name]).whereType<String>().firstOrNull;
    if (target == null || target.trim().isEmpty) return verb;
    final flat = target.replaceAll(RegExp(r'\s+'), ' ').trim();
    final short = flat.length > 60 ? '${flat.substring(0, 60)}…' : flat;
    return '$verb $short';
  }

  /// Stable id prefix for [action].
  static String prefixFor(String action) => switch (action) {
    'ui.tap' => 'tap',
    'ui.doubleTap' => 'dbl',
    'ui.longPress' => 'press',
    'ui.enterText' => 'text',
    'ui.swipe' => 'swipe',
    'ui.waitFor' => 'wait',
    'ui.waitUntilGone' => 'gone',
    'ui.readText' => 'read',
    'ui.scrollUntilVisible' => 'scroll',
    'ui.drag' => 'drag',
    _ =>
      action
          .split('.')
          .last
          .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
          .toLowerCase(),
  };

  /// Rewrites the finder in [params] for the live [target].
  ///
  /// Returns the normalized original when no stable finder names exactly
  /// that control.
  static Map<String, dynamic> stabilize(
    String action,
    Map<String, dynamic> params,
    Element target,
  ) {
    final original = normalize(action, params);
    if (!stabilizes(action, params) || !target.mounted) {
      return action == 'ui.enterText'
          ? maskObscuredEnterText(original, target)
          : original;
    }
    if (UiDriver.finderShapeMatters(target)) {
      return action == 'ui.enterText'
          ? maskObscuredEnterText(original, target)
          : original;
    }

    final isText = action == 'ui.enterText';
    final isScroll = action == 'ui.scrollUntilVisible';
    final kept = <String, dynamic>{
      for (final entry in original.entries)
        if (!_finderKeys.contains(entry.key) ||
            (isText && entry.key == 'text') ||
            (isScroll &&
                (entry.key == 'withinKey' || entry.key == 'withinType')))
          entry.key: entry.value,
    };
    final scope = <String, dynamic>{
      if (isScroll && kept['withinKey'] != null) 'withinKey': kept['withinKey'],
      if (isScroll && kept['withinType'] != null)
        'withinType': kept['withinType'],
    };

    final region = _regionOf(target, field: isText);

    Element? uniqueMatch(Map<String, dynamic> finder) {
      final matches = UiDriver.matchesOnStage({...scope, ...finder});
      // A Text and the RichText it builds are one control.
      final outer = [
        for (final match in matches)
          if (!matches.any((other) => _contains(other, match))) match,
      ];
      if (outer.length != 1) return null;
      if (original['unique'] == true && matches.length > 1) return null;
      final match = matches.first;
      if (!_related(match, target)) return null;
      if (!_sameEffect(action, original, target, match)) return null;
      return match;
    }

    Map<String, dynamic>? finish(Map<String, dynamic> finder, Element match) {
      final result = {...kept, ...finder};
      if (_repairable.contains(action) && finder.containsKey('key')) {
        final type = UiDriver.registeredTypeName(match.widget);
        if (type != null && match.widget.key is ValueKey<String>) {
          result['type'] = type;
        }
      }
      return _ordered(result);
    }

    final candidates = <Map<String, dynamic>>[];
    final key = _keyIn(region, target);
    if (key != null) candidates.add({'key': key});
    final identifier = _identifierIn(region, target);
    if (identifier != null) candidates.add({'identifier': identifier});
    final label = _labelIn(region, target);
    if (label != null) candidates.add({'label': label});
    if (!isText) {
      final text = _textIn(region, target);
      if (text != null) {
        final l10n = original['l10n'];
        if (l10n is String &&
            UiTextResolver.lookup != null &&
            UiTextResolver.resolveKey(l10n.trim()).trim() == text) {
          candidates.add({'l10n': l10n});
        } else {
          candidates.add({'text': text});
        }
      }
    }

    // A wait on literal content checks that content; keep it when it is
    // already a single, unique selector.
    if (action == 'ui.waitFor') {
      final content = _contentSelector(original);
      if (content != null) {
        final match = uniqueMatch(content);
        if (match != null) return _ordered({...kept, ...content});
      }
    }

    for (final candidate in candidates) {
      if (_hasToken(candidate)) continue;
      final match = uniqueMatch(candidate);
      if (match != null) {
        return maskObscuredEnterText(finish(candidate, match)!, target);
      }
      final kind = candidate.keys.single;
      if (kind == 'label' || kind == 'text') {
        final exact = {...candidate, 'exactText': true};
        final exactMatch = uniqueMatch(exact);
        if (exactMatch != null) {
          return maskObscuredEnterText(finish(exact, exactMatch)!, target);
        }
      }
    }

    // Several controls share every name: scope by an ancestor key before
    // falling back to an index.
    if (!isScroll) {
      for (final ancestorKey in _ancestorKeys(region)) {
        for (final candidate in candidates) {
          if (_hasToken(candidate)) continue;
          final scoped = {...candidate, 'withinKey': ancestorKey};
          if (uniqueMatch(scoped) != null) {
            return maskObscuredEnterText(
              _ordered({...kept, ...scoped}),
              target,
            );
          }
        }
      }
    }
    return maskObscuredEnterText(original, target);
  }

  static Map<String, dynamic>? _contentSelector(Map<String, dynamic> params) {
    final present = _finderKeys.where(params.containsKey).toList();
    final selectors = present
        .where((name) => name != 'exactText' && name != 'ignoreCase')
        .toList();
    if (selectors.length != 1) return null;
    final name = selectors.single;
    if (name != 'text' && name != 'label' && name != 'l10n') return null;
    return {for (final key in present) key: params[key]};
  }

  static bool _sameEffect(
    String action,
    Map<String, dynamic> original,
    Element target,
    Element match,
  ) {
    if (original['enabled'] == true &&
        UiDriver.isActionablyEnabled(target) !=
            UiDriver.isActionablyEnabled(match)) {
      return false;
    }
    if (action == 'ui.enterText') {
      final before = UiDriver.editableFor(target);
      return before != null && identical(before, UiDriver.editableFor(match));
    }
    if (action == 'ui.readText') {
      final index = original['textIndex'] is int
          ? original['textIndex'] as int
          : 0;
      final before = UiDriver.textsOf(target);
      final after = UiDriver.textsOf(match);
      if (index < 0 || index >= before.length || index >= after.length) {
        return false;
      }
      if (before.length != after.length) return false;
      for (var i = 0; i < before.length; i++) {
        if (before[i] != after[i]) return false;
      }
    }
    return true;
  }

  static bool _related(Element a, Element b) =>
      identical(a, b) || _contains(a, b) || _contains(b, a);

  static bool _contains(Element ancestor, Element descendant) {
    var found = false;
    descendant.visitAncestorElements((current) {
      if (identical(current, ancestor)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  static bool _isHud(Widget widget) =>
      widget is MetaData &&
      identical(widget.metaData, UiFlowConfig.hudHitTestToken);

  static bool _isBoundary(Element element) {
    final widget = element.widget;
    if (_isHud(widget) ||
        widget is Navigator ||
        widget is ModalBarrier ||
        widget is Scrollable ||
        widget is Scaffold ||
        widget is Overlay) {
      return true;
    }
    final type = widget.runtimeType.toString();
    if (type.contains('ModalBarrier') || type.contains('_ModalScopeStatus')) {
      return true;
    }
    final rect = UiDriver.globalRectOf(element);
    if (rect == null) return false;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final screen = view.physicalSize / view.devicePixelRatio;
    return rect.width >= screen.width * 0.85 &&
        rect.height >= screen.height * 0.5;
  }

  static bool _isControl(Widget widget) =>
      widget is GestureDetector &&
          (widget.onTap != null ||
              widget.onLongPress != null ||
              widget.onDoubleTap != null) ||
      widget is InkResponse ||
      widget is ButtonStyleButton ||
      widget is IconButton ||
      widget is FloatingActionButton ||
      widget is CupertinoButton ||
      widget is ListTile ||
      widget is Checkbox ||
      widget is Switch ||
      widget is SwitchListTile ||
      widget is CheckboxListTile ||
      widget is RadioListTile ||
      widget is TextField ||
      widget is CupertinoTextField ||
      (UiDriver.controlTest?.call(widget) ?? false);

  static bool _sameSize(Element a, Element b) {
    final left = UiDriver.globalRectOf(a);
    final right = UiDriver.globalRectOf(b);
    if (left == null || right == null) return false;
    return (left.left - right.left).abs() <= 1 &&
        (left.top - right.top).abs() <= 1 &&
        (left.right - right.right).abs() <= 1 &&
        (left.bottom - right.bottom).abs() <= 1;
  }

  /// The outermost element that still stands for the control at [target].
  static Element _regionOf(Element target, {required bool field}) {
    var region = target;
    if (field) {
      final editable = UiDriver.editableFor(target);
      if (editable != null && editable.mounted) {
        final element = editable.context as Element;
        if (_contains(target, element)) region = target;
        Element? shell;
        element.visitAncestorElements((ancestor) {
          if (_isBoundary(ancestor)) return false;
          final widget = ancestor.widget;
          if (widget is TextField ||
              widget is CupertinoTextField ||
              widget is InputDecorator) {
            shell = ancestor;
            if (widget is! InputDecorator) return false;
          }
          return true;
        });
        final found = shell;
        if (found != null &&
            (identical(found, target) || _contains(found, target))) {
          region = found;
        }
      }
    } else if (!_isControl(target.widget)) {
      Element? shell;
      target.visitAncestorElements((ancestor) {
        if (_isBoundary(ancestor)) return false;
        if (_isControl(ancestor.widget)) {
          shell = ancestor;
          return false;
        }
        return true;
      });
      if (shell != null) region = shell!;
    }

    // Climb through wrappers around the same control: Semantics, Opacity,
    // Material, tap-target padding and design-system components.
    final base = region;
    base.visitAncestorElements((ancestor) {
      if (_isBoundary(ancestor)) return false;
      if (!_wraps(ancestor, base)) return false;
      region = ancestor;
      return true;
    });
    return region;
  }

  /// Whether [outer] is a wrapper of [inner] rather than a larger container.
  static bool _wraps(Element outer, Element inner) {
    if (_sameSize(outer, inner)) return true;
    final a = UiDriver.globalRectOf(outer);
    final b = UiDriver.globalRectOf(inner);
    if (a == null || b == null) return false;
    const slack = 24.0;
    final near =
        (a.left - b.left).abs() <= slack &&
        (a.top - b.top).abs() <= slack &&
        (a.right - b.right).abs() <= slack &&
        (a.bottom - b.bottom).abs() <= slack;
    if (!near) return false;
    // A wrapper holds no other control or text beside the one inside.
    var alone = true;
    void visitor(Element element) {
      if (!alone || identical(element, inner)) return;
      final widget = element.widget;
      if (!_contains(element, inner) &&
          (_isControl(widget) ||
              _textOf(widget) != null ||
              _keyOf(widget) != null)) {
        alone = false;
        return;
      }
      element.visitChildren(visitor);
    }

    outer.visitChildren(visitor);
    return alone;
  }

  /// [target] and its ancestors up to and including [region].
  static List<Element> _path(Element region, Element target) {
    final path = [target];
    if (identical(region, target)) return path;
    target.visitAncestorElements((ancestor) {
      path.add(ancestor);
      return !identical(ancestor, region);
    });
    return path;
  }

  static String? _keyOf(Widget widget) {
    final key = widget.key;
    if (key is! ValueKey) return null;
    final value = key.value?.toString();
    return value == null || value.isEmpty ? null : value;
  }

  static String? _keyIn(Element region, Element target) {
    for (final element in _path(region, target)) {
      final key = _keyOf(element.widget);
      if (key != null) return key;
    }
    String? inner;
    void visitor(Element element) {
      if (inner != null || !_sameSize(target, element)) return;
      inner = _keyOf(element.widget);
      if (inner == null) element.visitChildren(visitor);
    }

    target.visitChildren(visitor);
    return inner;
  }

  static String? _identifierOf(Widget widget) {
    if (widget is! Semantics) return null;
    final identifier = widget.properties.identifier?.trim();
    if (identifier == null || identifier.isEmpty) return null;
    return identifier;
  }

  static String? _identifierIn(Element region, Element target) {
    for (final element in _path(region, target)) {
      final identifier = _identifierOf(element.widget);
      if (identifier != null) return identifier;
    }
    final identifiers = <String>{};
    void visitor(Element element) {
      if (_isHud(element.widget)) return;
      final identifier = _identifierOf(element.widget);
      if (identifier != null) identifiers.add(identifier);
      element.visitChildren(visitor);
    }

    visitor(region);
    return identifiers.length == 1 ? identifiers.single : null;
  }

  static String? _labelOf(Widget widget) {
    if (widget is! Semantics) return null;
    final label = widget.properties.label?.trim();
    if (label != null && label.isNotEmpty) return label;
    final tooltip = widget.properties.tooltip?.trim();
    return tooltip == null || tooltip.isEmpty ? null : tooltip;
  }

  static String? _labelIn(Element region, Element target) {
    for (final element in _path(region, target)) {
      final label = _labelOf(element.widget);
      if (label != null) return label;
    }
    final labels = <String>{};
    void visitor(Element element) {
      if (_isHud(element.widget)) return;
      final label = _labelOf(element.widget);
      if (label != null) labels.add(label);
      element.visitChildren(visitor);
    }

    visitor(region);
    return labels.length == 1 ? labels.single : null;
  }

  static String? _textOf(Widget widget) {
    final raw = switch (widget) {
      Text(:final data, :final textSpan) => data ?? textSpan?.toPlainText(),
      RichText(:final text) => text.toPlainText(),
      _ => null,
    };
    final trimmed = raw?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String? _textIn(Element region, Element target) {
    final own = _textOf(target.widget);
    if (own != null) return own;
    Set<String> textsUnder(Element root) {
      final texts = <String>{};
      void visitor(Element element) {
        if (_isHud(element.widget)) return;
        final text = _textOf(element.widget);
        if (text != null) texts.add(text);
        element.visitChildren(visitor);
      }

      visitor(root);
      return texts;
    }

    final inside = textsUnder(target);
    if (inside.length == 1) return inside.single;
    final around = textsUnder(region);
    return around.length == 1 ? around.single : null;
  }

  static List<String> _ancestorKeys(Element region) {
    final keys = <String>[];
    region.visitAncestorElements((ancestor) {
      if (_isHud(ancestor.widget) || ancestor.widget is Navigator) {
        return false;
      }
      final key = _keyOf(ancestor.widget);
      if (key != null && !keys.contains(key)) keys.add(key);
      return keys.length < 3;
    });
    return keys;
  }
}
