/// A small, product-agnostic AI agent layer.
///
/// Provider protocols, the agent loop, conversation storage shape, context
/// compaction, approval gating and the interactive ask tool live here.
/// Application specific concerns (persistence, UI, database tools) stay in
/// the host app.
library;

export 'src/agent_loop.dart';
export 'src/approval.dart';
export 'src/context_compact.dart';
export 'src/model.dart';
export 'src/openai_provider.dart';
export 'src/provider.dart';
export 'src/tools.dart';
