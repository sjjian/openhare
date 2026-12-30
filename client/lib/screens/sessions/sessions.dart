import 'package:client/models/sessions.dart';
import 'package:client/screens/page_skeleton.dart';
import 'package:client/screens/sessions/session_add.dart';
import 'package:client/screens/sessions/session_body.dart';
import 'package:client/screens/sessions/session_operation_bar.dart';
import 'package:client/screens/sessions/session_status.dart';
import 'package:client/screens/sessions/session_tabs.dart';
import 'package:client/services/sessions/sessions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SessionsPage extends ConsumerWidget {
  const SessionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    SessionModel? session = ref.watch(selectedSessionProvider);
    if (session == null || session.instanceId == null) {
      return const PageSkeleton(
        key: Key("add_session"),
        topBar: SessionTabs(),
        bottomBar: SessionStatusTab(),
        child: AddSession(),
      );
    } else {
      return PageSkeleton(
        key: const Key("sessions"),
        topBar: const SessionTabs(),
        topBarTrailing: const SessionDrawerBar(),
        bottomBar: const SessionStatusTab(),
        child: const SessionBodyPage(),
      );
    }
  }
}
