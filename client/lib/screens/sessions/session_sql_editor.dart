import 'package:client/models/sessions.dart';
import 'package:client/screens/sessions/session_operation_bar.dart';
import 'package:client/services/sessions/session_sql_editor.dart';
import 'package:client/services/sessions/sessions.dart';
import 'package:client/services/settings/settings.dart';
import 'package:client/widgets/const.dart';
import 'package:client/widgets/sql_editor_completion_adapter.dart';
import 'package:client/widgets/sql_editor_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:sql_editor/sql_editor.dart';

class SQLEditor extends ConsumerWidget {
  final SqlEditorController codeController;
  final ScrollController? scrollController;
  final ScrollController? horizontalScrollController;

  const SQLEditor({
    super.key,
    required this.codeController,
    this.scrollController,
    this.horizontalScrollController,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final SessionSQLEditorModel model = ref.watch(selectedSessionSQLEditorProvider);
    final SessionOpBarModel? barModel = ref.watch(sessionOpBarProvider);
    final settingService = ref.read(systemSettingServiceProvider.notifier);
    final completion = ref.watch(sessionSqlCompletionProvider);
    final completionCtrl = ref.read(sessionSqlCompletionProvider.notifier);

    final TextStyle textStyle = const TextStyle(fontSize: 13, height: 1.4).merge(
      GoogleFonts.robotoMono(
        textStyle: Theme.of(context).textTheme.bodyMedium,
        color: Theme.of(context).colorScheme.onSurface, // SQL 编辑器文字颜色
        letterSpacing: 0,
      ),
    );

    final SqlEditorCompletionProvider provider = buildSqlEditorCompletionProvider(
      catalog: completionCtrl.catalog,
      dialect: completionCtrl.dialect,
      objectProps: completion.objectProps,
    );

    Widget editor = SqlEditor(
      controller: codeController,
      dialect: completionCtrl.dialect,
      scrollController: scrollController,
      horizontalScrollController: horizontalScrollController,
      theme: SqlEditorTheme(
        textStyle: textStyle,
        contentPadding: const EdgeInsets.all(5),
        gutterSpacing: kSpacingTiny,
        gutterTextColor: Theme.of(context).colorScheme.onSurfaceVariant, // SQL 编辑器行号文字颜色
        gutterHighlightColor: Colors.green,
        cursorColor: Theme.of(context).colorScheme.primary,
      ),
      onSave: () {
        ref.read(sessionsServicesProvider.notifier).saveCode(model.sessionId);
      },
      completionProvider: provider,
      completionItemBuilder: buildSqlEditorCompletionItem,
      contextMenuBuilder: (context, menuContext) {
        return SqlEditorContextMenu(menuContext: menuContext);
      },
    );

    if (barModel != null) {
      final SingleActivator? execute = settingService
          .getShortcutModel(KeyboardShortcut.sqlExecute)
          .toSingleActivator();
      final SingleActivator? executeAdd = settingService
          .getShortcutModel(KeyboardShortcut.sqlExecuteAdd)
          .toSingleActivator();
      final SingleActivator? explain = settingService
          .getShortcutModel(KeyboardShortcut.sqlExplain)
          .toSingleActivator();
      final SingleActivator? export = settingService
          .getShortcutModel(KeyboardShortcut.sqlExport)
          .toSingleActivator();
      editor = CallbackShortcuts(
        bindings: {
          if (execute != null)
            execute: () => sessionOpBarRunExecute(
              context: context,
              ref: ref,
              model: barModel,
              codeController: codeController,
            ),
          if (executeAdd != null)
            executeAdd: () => sessionOpBarRunExecuteAdd(
              context: context,
              ref: ref,
              model: barModel,
              codeController: codeController,
            ),
          if (explain != null)
            explain: () {
              if (!sessionOpBarSupportsExplain(barModel)) {
                return;
              }
              sessionOpBarExplain(
                context: context,
                ref: ref,
                model: barModel,
                codeController: codeController,
              );
            },
          if (export != null)
            export: () => sessionOpBarExportDownload(
              context: context,
              model: barModel,
              codeController: codeController,
            ),
        },
        child: editor,
      );
    }

    return Column(
      children: [
        Expanded(child: editor),
      ],
    );
  }
}
