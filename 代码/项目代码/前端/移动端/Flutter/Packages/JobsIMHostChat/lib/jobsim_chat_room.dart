import 'package:flutter/widgets.dart';

import 'jobsim_host_chat.dart';

export 'jobsim_host_chat.dart';

class JobsIMChatRoom extends StatelessWidget {
  const JobsIMChatRoom({super.key, required this.target});

  final JobsIMChatTarget target;

  @override
  Widget build(BuildContext context) {
    if (target.kind != JobsIMConversationKind.group) {
      throw ArgumentError('JobsIMChatRoom requires a group conversation');
    }
    return JobsIMChatPanel(key: ObjectKey(target), target: target);
  }
}
