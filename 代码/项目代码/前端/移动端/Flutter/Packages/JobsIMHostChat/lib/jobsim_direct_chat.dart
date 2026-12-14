import 'package:flutter/widgets.dart';

import 'jobsim_host_chat.dart';

export 'jobsim_host_chat.dart';

class JobsIMDirectChatPanel extends StatelessWidget {
  const JobsIMDirectChatPanel({super.key, required this.target});

  final JobsIMChatTarget target;

  @override
  Widget build(BuildContext context) {
    if (target.kind != JobsIMConversationKind.direct) {
      throw ArgumentError('JobsIMDirectChatPanel requires a direct conversation');
    }
    return JobsIMChatPanel(key: ObjectKey(target), target: target);
  }
}
