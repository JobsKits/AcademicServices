import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../Data/models.dart';
import '../Data/repository.dart' show ApiFailure;
import 'order_board.dart';
import 'teacher_directory.dart';
import 'repository.dart';

String? manualOrderRole(ShopRepository repo, Json order) {
  final id = repo.user?['id'];
  if (id == null) return null;
  if (id == order['owner_id']) return 'payer';
  if (id == order['coordinator_id']) return 'coordinator';
  if (id == order['course']?['teacher_id']) return 'teacher';
  return null;
}

Json? courseDetails(Json order) =>
    order['course'] is Map ? object(order['course']) : null;

bool canPayManually(Json order) {
  if (order['status'] != 'pending_payment' ||
      order['payment_status'] != 'pending_payment') {
    return false;
  }
  final course = courseDetails(order);
  return course == null ||
      ['trial_payment', 'course_payment'].contains(course['stage']);
}

int manualPaymentAmount(Json order) {
  final course = courseDetails(order);
  return course != null &&
          [
            'trial_payment',
            'trial',
            'trial_decision',
            'declined',
          ].contains(course['stage'])
      ? (course['trial_amount_minor'] as int? ?? 990)
      : order['amount_minor'] as int;
}

String manualStatusKey(Json order) => switch (order['payment_status']) {
  'paid' => 'paymentSubmitted',
  'received' => 'paymentReceived',
  _ => 'pending_payment',
};

Future<void> showShopPaymentQr({
  required BuildContext context,
  required Json order,
  required ShopRepository repo,
  required String Function(String) t,
  required VoidCallback openChat,
}) async {
  final debug = repo.jointDebug;
  final next = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(t(debug ? 'debugPayment' : 'checkout')),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                money(manualPaymentAmount(order)),
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(t(debug ? 'debugPaymentHelp' : 'paymentQrHelp')),
              const SizedBox(height: 12),
              Image.network(
                '${repo.baseUrl}/shop-payment-qr',
                semanticLabel: t(debug ? 'debugPayment' : 'wechat'),
                fit: BoxFit.contain,
                height: 314,
                errorBuilder: (_, _, _) => Text(t('resourceUnavailable')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(t('contactCoordinator')),
        ),
      ],
    ),
  );
  if (context.mounted && next == true) openChat();
}

class ManualOrderActions extends StatefulWidget {
  const ManualOrderActions({
    super.key,
    required this.repo,
    required this.order,
    required this.t,
    this.openChat,
    this.teacherChat,
    this.conversationId,
    this.selectedImageId,
    this.loadProof,
  });

  final ShopRepository repo;
  final Json order;
  final String Function(String) t;
  final VoidCallback? openChat;
  final TeacherChat? teacherChat;
  final String? conversationId;
  final String? selectedImageId;
  final Future<Uint8List> Function(String)? loadProof;

  @override
  State<ManualOrderActions> createState() => _ManualOrderActionsState();
}

class _ManualOrderActionsState extends State<ManualOrderActions> {
  bool _working = false;
  String? _error;

  ShopRepository get repo => widget.repo;
  Json get order => widget.order;
  String t(String key) => widget.t(key);

  Future<void> _run(Future<dynamic> Function() write) async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await write();
    } catch (error) {
      if (mounted) setState(() => _error = t(error.toString()));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _action(String action, [Json values = const {}]) =>
      _run(() => repo.liveOrderAction(order, action, values));

  Future<void> _confirm(
    String action,
    String title, {
    String? explanation,
  }) async {
    final version = order['version'];
    final confirmation = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t(title)),
        content: explanation == null ? null : Text(t(explanation)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t(title)),
          ),
        ],
      ),
    );
    if (mounted && confirmation == true && version == order['version']) {
      await _action(action);
    }
  }

  Future<void> _edit(
    String title,
    String field,
    String action,
    String initial,
  ) async {
    final version = order['version'];
    String value = initial;
    final entry = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t(title)),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          maxLength: 200,
          onChanged: (input) => value = input,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(value.trim()),
            child: Text(t('save')),
          ),
        ],
      ),
    );
    if (mounted &&
        entry != null &&
        entry.isNotEmpty &&
        order['version'] == version) {
      await _action(action, {field: entry});
    }
  }

  Future<void> _remark(Json? own) async {
    final version = order['version'];
    final initial = '${own?['text'] ?? ''}';
    var value = initial;
    var visible = own?['visible'] != false;
    final entry = await showDialog<Json>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, updateDialog) => AlertDialog(
          title: Text(t('ownRemark')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: initial,
                  maxLength: 1000,
                  maxLines: 3,
                  onChanged: (text) => value = text,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('remarkVisible')),
                  value: visible,
                  onChanged: (change) => updateDialog(() => visible = change),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context)
                      .pop({'text': value, 'visible': visible}),
              child: Text(t('save')),
            ),
          ],
        ),
      ),
    );
    if (mounted && entry != null && order['version'] == version) {
      await _action('save_remark', entry);
    }
  }

  Future<void> _showProof(String id) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(t('viewPaymentScreenshot')),
      content: SizedBox(
        width: 360,
        height: 320,
        child: FutureBuilder(
          future: widget.loadProof!(id),
          builder: (context, snapshot) {
            if (snapshot.hasData) {
              return InteractiveViewer(child: Image.memory(snapshot.data!));
            }
            if (snapshot.hasError) return Text(t('chatUnavailable'));
            return const Center(child: CircularProgressIndicator());
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t('dismiss')),
        ),
      ],
    ),
  );

  Future<void> _lessonForm(String action, String title) async {
    final target = order;
    final duration = action == 'confirm_duration';
    final settlement = action == 'record_teacher_settlement';
    String value = '', reference = '';
    await showTeacherForm(
      context,
      repo,
      t,
      title: title,
      fields: [
        Text("${target['product_snapshot']['name']} · ${target['id']}"),
        const SizedBox(height: 16),
        TextFormField(
          autofocus: true,
          keyboardType: TextInputType.numberWithOptions(decimal: !duration),
          decoration: InputDecoration(
            labelText: t(duration ? 'lessonMinutes' : 'price'),
          ),
          onChanged: (text) => value = text.trim(),
        ),
        if (settlement) ...[
          const SizedBox(height: 14),
          TextFormField(
            decoration: InputDecoration(labelText: t('transferReceipt')),
            maxLength: 200,
            onChanged: (text) => reference = text.trim(),
          ),
        ],
      ],
      submit: () async {
        final amount = duration ? int.tryParse(value) : parseShopPrice(value);
        if (amount == null ||
            amount < 1 ||
            duration && amount > 525600 ||
            settlement &&
                (reference.isEmpty || amount > target['amount_minor'])) {
          throw ApiFailure('required');
        }
        await repo.liveOrderAction(target, action, {
          if (duration) 'lesson_minutes': amount else 'amount_minor': amount,
          if (settlement) 'text': reference,
        });
      },
    );
  }

  Future<void> _call() => _run(() async {
    // 只传订单 ID，浏览器通过同源商城独立鉴权，不把登录凭据写进 URL。
    final client = Uri.parse(repo.baseUrl).resolve('/client/');
    final url = client.replace(
      fragment: 'orders/${Uri.encodeComponent(order['id'])}',
    );
    if (url.scheme != 'https' ||
        !await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw ApiFailure('launchFailed');
    }
  });

  List<Widget> _mentoring(Json course, bool payer, bool coordinator) {
    final stage = course['stage'];
    final replaced = course['replacements'] == 1;
    final teacher = !payer && !coordinator;
    final active =
        !['completed', 'cancelled'].contains(order['status']) &&
        ![
          'declined',
          'expired',
          'awaiting_replacement',
          'awaiting_assignment',
          'trial_payment',
        ].contains(stage);
    final delivered = order['fulfillment_status'] == 'delivered';
    return [
      if (coordinator && canAssign(order, null))
        FilledButton.tonal(
          onPressed: _working
              ? null
              : () => assignTeacher(context, repo, t, order: order),
          child: Text(t('sendTeacher')),
        ),
      if (!coordinator && active && widget.teacherChat != null)
        OutlinedButton.icon(
          onPressed: _working
              ? null
              : () => widget.teacherChat!({
                  'id': course['teacher_id'],
                  'nickname': teacher ? orderOwner(order) : course['teacher'],
                }, order),
          icon: const Icon(Icons.forum_outlined),
          label: Text(
            teacher ? orderOwner(order) : "JobsIM ${course['jobsim_number']}",
          ),
        ),
      if (active && stage == 'trial') ...[
        if (coordinator)
          FilterChip(
            selected: course['voice_enabled'] == true,
            label: Text(t('trialVoice')),
            onSelected: _working
                ? null
                : (enabled) =>
                      _action('set_trial_voice', {'voice_enabled': enabled}),
          )
        else if (course['voice_enabled'] == true)
          FilledButton.icon(
            onPressed: _working ? null : _call,
            icon: const Icon(Icons.call_outlined),
            label: Text(t('voiceLink')),
          ),
        if (payer) ...[
          FilledButton.tonal(
            onPressed: _working
                ? null
                : () => _confirm('accept_trial', 'requestLesson'),
            child: Text(t('requestLesson')),
          ),
          OutlinedButton(
            onPressed: _working
                ? null
                : () => _confirm(
                    'decline_trial',
                    replaced ? 'declineAgain' : 'changeTeacher',
                    explanation: replaced ? 'trialEnd' : null,
                  ),
            child: Text(t(replaced ? 'declineAgain' : 'changeTeacher')),
          ),
        ],
      ],
      if (teacher && stage == 'awaiting_duration')
        FilledButton(
          onPressed: _working
              ? null
              : () => _lessonForm('confirm_duration', 'lessonMinutes'),
          child: Text(t('lessonMinutes')),
        ),
      if (coordinator && stage == 'awaiting_quote')
        FilledButton(
          onPressed: _working
              ? null
              : () => _lessonForm('quote_course', 'quoteCourse'),
          child: Text(t('quoteCourse')),
        ),
      if (coordinator &&
          ['course_payment', 'course_confirmed'].contains(stage) &&
          order['fulfillment_status'] == 'pending')
        OutlinedButton(
          onPressed: _working
              ? null
              : () => _edit(
                  'courseSchedule',
                  'schedule',
                  'schedule_course',
                  '${course['schedule'] ?? ''}',
                ),
          child: Text(t('courseSchedule')),
        ),
      if (coordinator && stage == 'course_confirmed' && delivered) ...[
        if (course['followed_up_at'] == null)
          OutlinedButton(
            onPressed: _working
                ? null
                : () => _confirm('record_follow_up', 'recordFollowUp'),
            child: Text(t('recordFollowUp')),
          ),
        if (course['teacher_settled_at'] == null)
          OutlinedButton(
            onPressed: _working
                ? null
                : () => _lessonForm(
                    'record_teacher_settlement',
                    'recordTeacherSettlement',
                  ),
            child: Text(t('recordTeacherSettlement')),
          ),
      ],
    ];
  }

  List<Widget> _courseButtons(Json course, bool payer, bool coordinator) {
    if (course['workflow'] == 'mentoring') {
      return _mentoring(course, payer, coordinator);
    }
    final stage = course['stage'];
    return [
      if (coordinator && stage == 'awaiting_assignment')
        OutlinedButton(
          onPressed: _working
              ? null
              : () => _edit('assignTeacher', 'teacher', 'assign_teacher', ''),
          child: Text(t('assignTeacher')),
        ),
      if (coordinator && stage == 'trial')
        OutlinedButton(
          onPressed: _working ? null : () => _action('complete_trial'),
          child: Text(t('completeTrial')),
        ),
      if (payer && stage == 'trial_decision') ...[
        FilledButton(
          onPressed: _working ? null : () => _action('accept_trial'),
          child: Text(t('acceptTrial')),
        ),
        OutlinedButton(
          onPressed: _working
              ? null
              : () => _confirm('decline_trial', 'declineTrial'),
          child: Text(t('declineTrial')),
        ),
      ],
      if (coordinator &&
          ['course_payment', 'course_confirmed'].contains(stage) &&
          order['fulfillment_status'] == 'pending')
        OutlinedButton(
          onPressed: _working
              ? null
              : () => _edit(
                  'courseSchedule',
                  'schedule',
                  'schedule_course',
                  '${course['schedule'] ?? ''}',
                ),
          child: Text(t('courseSchedule')),
        ),
      if (coordinator && stage == 'course_confirmed') ...[
        if (course['followed_up_at'] == null || course['followed_up_at'] == '')
          OutlinedButton(
            onPressed: _working ? null : () => _action('record_follow_up'),
            child: Text(t('recordFollowUp')),
          ),
        if (course['teacher_settled_at'] == null ||
            course['teacher_settled_at'] == '')
          OutlinedButton(
            onPressed: _working
                ? null
                : () => _confirm(
                    'record_teacher_settlement',
                    'recordTeacherSettlement',
                  ),
            child: Text(t('recordTeacherSettlement')),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final role = manualOrderRole(repo, order);
    if (role == null) return const SizedBox.shrink();
    final payer = role == 'payer';
    final coordinator = role == 'coordinator';
    final course = courseDetails(order);
    final remarks = objects(order['remarks']);
    final own = remarks
        .where((remark) => remark['author_role'] == role)
        .firstOrNull;
    final other = remarks
        .where(
          (remark) =>
              remark['author_role'] != role && remark['visible'] == true,
        )
        .firstOrNull;
    final conversation = widget.conversationId;
    final selected = widget.selectedImageId;
    final hasProof =
        conversation != null && selected != null && selected.isNotEmpty;
    final product = object(order['product_snapshot']);
    final proof = order['payment_proof'] is Map
        ? object(order['payment_proof'])
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        if (conversation != null) Text('${product['name']} · ${order['id']}'),
        Text(
          '${t(manualStatusKey(order))} · ${money(manualPaymentAmount(order))}',
        ),
        if (course != null) ...[
          Text(
            t(
              course['workflow'] == 'mentoring' && course['stage'] == 'declined'
                  ? 'trialEnd'
                  : '${course['stage']}',
            ),
          ),
          if (course['dispatch_pending'] == true) Text(t('dispatchPending')),
          if (course['trial_minutes'] != null &&
              (course['stage'] != 'trial' || course['voice_enabled'] != false))
            Text(
              '${money(course['trial_amount_minor'])} · ${course['trial_minutes']} ${t('trialMinutes')}',
            ),
          if (course['teacher'] case final String teacher
              when teacher.isNotEmpty)
            Text('${t('courseTeacher')} · $teacher'),
          if (course['schedule'] case final String schedule
              when schedule.isNotEmpty)
            Text('${t('courseSchedule')} · $schedule'),
          if (course['stage'] == 'trial' && course['feedback_due_at'] != null)
            Text(
              "${t('feedbackDue')} · ${orderTime(course['feedback_due_at'])}",
            ),
          if (course['lesson_minutes'] != null)
            Text("${t('lessonMinutes')} · ${course['lesson_minutes']}"),
          if (course['settlement_due_at'] != null && !payer)
            Text(
              "${t('settlementDue')} · ${orderTime(course['settlement_due_at'])}",
            ),
          if (coordinator && course['followed_up_at'] != null)
            Text(
              "${t('recordFollowUp')} · ${orderTime(course['followed_up_at'])}",
            ),
          if (coordinator && course['teacher_settled_at'] != null)
            Text(
              "${t('recordTeacherSettlement')} · ${orderTime(course['teacher_settled_at'])} · ${money(course['settlement_minor'])} · ${course['settlement_reference'] ?? ''}",
            ),
        ],
        if (own?['text'] case final String note when note.isNotEmpty)
          Text('${t('ownRemark')} · $note'),
        if (other?['text'] case final String note when note.isNotEmpty)
          Text('${t('otherRemark')} · $note'),
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_working) const LinearProgressIndicator(),
        if (payer && canPayManually(order) && conversation != null)
          Text(t(hasProof ? 'selectedReceipt' : 'chooseReceipt')),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.openChat case final openChat?)
              OutlinedButton.icon(
                onPressed: _working ? null : openChat,
                icon: const Icon(Icons.chat_bubble_outline),
                label: Text(
                  coordinator ? orderOwner(order) : t('contactCoordinator'),
                ),
              ),
            if (conversation != null &&
                widget.loadProof != null &&
                proof?['conversation_id'] == conversation &&
                proof?['message_id'] is String)
              OutlinedButton(
                onPressed: _working
                    ? null
                    : () => _showProof(proof!['message_id']),
                child: Text(t('viewPaymentScreenshot')),
              ),
            if (payer && canPayManually(order) && conversation != null)
              FilledButton(
                onPressed: _working || !hasProof
                    ? null
                    : () => _action('mark_paid', {
                        'conversation_id': conversation,
                        'message_id': selected,
                      }),
                child: Text(t('markPaid')),
              ),
            if (coordinator && order['payment_status'] == 'paid')
              FilledButton(
                onPressed: _working
                    ? null
                    : () => _confirm(
                        'confirm_received',
                        'confirmReceived',
                        explanation: 'verifyReceipt',
                      ),
                child: Text(t('confirmReceived')),
              ),
            if (role != 'teacher')
              OutlinedButton(
                onPressed: _working ? null : () => _remark(own),
                child: Text(t('ownRemark')),
              ),
            IconButton(
              onPressed: _working
                  ? null
                  : () => _run(
                      role == 'teacher'
                          ? repo.loadTeachingOrders
                          : () => repo.refreshOrder('${order['id']}'),
                    ),
              tooltip: t('chatRefresh'),
              icon: const Icon(Icons.refresh),
            ),
            if (course != null) ..._courseButtons(course, payer, coordinator),
          ],
        ),
      ],
    );
  }
}
