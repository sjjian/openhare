import 'package:client/models/ai_permission.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'permission.g.dart';

class AIPermissionRepoImpl implements AIPermissionRepo {
  const AIPermissionRepoImpl();

  @override
  Future<void> authorizeTool({
    required String toolName,
    required AIPermissionCapability capability,
    required AIPermissionPolicyModel permissions,
    required AIPermissionApprovalRequestModel Function() buildApprovalRequest,
    AIPermissionMode mode = AIPermissionMode.interactive,
    Future<bool> Function(AIPermissionApprovalRequestModel request)? requestApproval,
  }) async {
    final decision = resolveAIPermission(
      policy: permissions,
      capability: capability,
      target: toolName,
      mode: mode,
    );
    switch (decision) {
      case AIPermissionDecision.allow:
        return;
      case AIPermissionDecision.deny:
        throw AIPermissionDeniedException(
          toolName: toolName,
          capability: capability,
          message: 'Tool $toolName (${capability.name}) is not allowed by the current permission configuration.',
        );
      case AIPermissionDecision.ask:
        if (requestApproval == null) {
          throw AIPermissionDeniedException(
            toolName: toolName,
            capability: capability,
            message: 'Tool $toolName requires approval and is unavailable in static MCP mode.',
          );
        }
        final request = buildApprovalRequest();
        final approved = await requestApproval(request);
        if (!approved) {
          throw AIPermissionDeniedException(
            toolName: toolName,
            capability: capability,
            message: 'User denied $toolName.',
          );
        }
    }
  }
}

@Riverpod(keepAlive: true)
AIPermissionRepo aiPermissionRepo(Ref ref) {
  return const AIPermissionRepoImpl();
}
