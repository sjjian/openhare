import 'package:flutter/material.dart';

import 'controller.dart';

class SqlEditorContextMenuContext {
  const SqlEditorContextMenuContext({
    required this.controller,
    required this.hideToolbar,
    required this.copy,
    required this.cut,
    required this.paste,
    required this.selectAll,
    required this.undo,
    required this.redo,
  });

  final SqlEditorController controller;
  final VoidCallback hideToolbar;
  final Future<void> Function() copy;
  final Future<void> Function() cut;
  final Future<void> Function() paste;
  final VoidCallback selectAll;
  final VoidCallback undo;
  final VoidCallback redo;

  bool get canUndo => controller.canUndo;
  bool get canRedo => controller.canRedo;
  bool get hasSelection => !controller.selection.isCollapsed;
}

typedef SqlEditorContextMenuBuilder = Widget Function(
  BuildContext context,
  SqlEditorContextMenuContext menuContext,
);

Widget defaultSqlEditorContextMenuBuilder(
  BuildContext context,
  SqlEditorContextMenuContext menuContext,
) {
  final List<Widget> items = [
    TextButton(
      onPressed: menuContext.copy,
      child: const Text('Copy'),
    ),
    TextButton(
      onPressed: menuContext.paste,
      child: const Text('Paste'),
    ),
    TextButton(
      onPressed: menuContext.selectAll,
      child: const Text('Select all'),
    ),
    TextButton(
      onPressed: menuContext.canUndo ? menuContext.undo : null,
      child: const Text('Undo'),
    ),
    TextButton(
      onPressed: menuContext.canRedo ? menuContext.redo : null,
      child: const Text('Redo'),
    ),
  ];
  return Material(
    elevation: 4,
    borderRadius: BorderRadius.circular(6),
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: items),
    ),
  );
}
