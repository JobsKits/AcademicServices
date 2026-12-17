import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../Data/models.dart';
import '../Data/repository.dart' show ApiFailure;
import 'avatar_gallery.dart';
import 'media.dart';
import 'order_board.dart';
import 'repository.dart';

// 作用：在客服通讯录编辑老师资料，派单前重新加载服务器授权的付款人与老师。
typedef TeacherChat = void Function(Json teacher, Json? order);

bool _validNickname(String value) =>
    value.isNotEmpty &&
    value.runes.length <= 60 &&
    !RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(value);

bool _available(Json teacher) =>
    '${teacher['jobsim_number'] ?? ''}'.trim().isNotEmpty &&
    teacher['initial_password_required'] != true;

// 初始密码只从本次响应展示，不写入通讯录、待重试请求或本地设置。
Future<void> showTeacherCredentials(
  BuildContext context,
  ShopRepository repo,
  String Function(String) t,
  Json result,
) async {
  final teacher = object(result['teacher']);
  final account = result['account'] ?? teacher['jobsim_number'];
  final secret = result['initial_password'];
  final theme = Theme.of(context);
  await showTeacherForm(
    context,
    repo,
    t,
    title: 'teacherRegistered',
    acknowledge: 'closeReceipt',
    fields: [
      Text('${teacher['nickname']} · JobsIM ${t('account')}'),
      SelectionArea(
        child: Text('$account', style: theme.textTheme.titleMedium),
      ),
      const SizedBox(height: 16),
      if (secret is String && secret.isNotEmpty) ...[
        Text(t('initialPassword')),
        SelectionArea(
          child: Text(secret, style: theme.textTheme.titleMedium),
        ),
        const SizedBox(height: 12),
        Text(t('passwordOnce')),
      ] else
        Text(t('passwordUnavailable')),
      const SizedBox(height: 8),
      Text(t('jobsim_password_change_required')),
    ],
    submit: null,
  );
}

class TeacherDirectory extends StatefulWidget {
  const TeacherDirectory({
    super.key,
    required this.repo,
    required this.t,
    required this.chat,
    this.pickAvatar = pickShopAvatar,
  });
  final ShopRepository repo;
  final String Function(String) t;
  final TeacherChat chat;
  final Future<String?> Function() pickAvatar;

  @override
  State<TeacherDirectory> createState() => _TeacherDirectoryState();
}

class _TeacherDirectoryState extends State<TeacherDirectory> {
  bool _loading = true;
  String? _error;
  String t(String key) => widget.t(key);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.repo.loadTeachers();
    } catch (_) {
      _error = t('updateFailed');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addTeacher() async {
    final repo = widget.repo;
    final session = repo.chatSession;
    String account = '', nickname = '';
    var register = false;
    Json? result;
    final saved = await showTeacherForm(
      context,
      repo,
      t,
      title: 'newTeacher',
      fields: [
        FormField<bool>(
          initialValue: register,
          builder: (field) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                key: const ValueKey('teacher-register'),
                contentPadding: EdgeInsets.zero,
                title: Text(t('registerTeacher')),
                value: register,
                onChanged: (value) {
                  register = value;
                  field.didChange(value);
                },
              ),
              const SizedBox(height: 8),
              if (register)
                Text(t('jobsim_password_change_required'))
              else
                TextFormField(
                  key: const ValueKey('teacher-account'),
                  initialValue: account,
                  decoration: InputDecoration(labelText: t('teacherAccount')),
                  onChanged: (input) => account = input.trim(),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          key: const ValueKey('teacher-nickname'),
          decoration: InputDecoration(labelText: t('teacherNick')),
          onChanged: (input) => nickname = input.trim(),
        ),
      ],
      submit: () async {
        if (!register && account.isEmpty) throw ApiFailure('teacherAccount');
        if (!_validNickname(nickname)) throw ApiFailure('invalidTeacherNick');
        if (register) {
          result = await repo.registerTeacher(nickname);
        } else {
          await repo.saveTeacher(id: account, nickname: nickname);
        }
      },
    );
    if (saved && mounted && session == repo.chatSession && result != null) {
      await showTeacherCredentials(context, repo, t, result!);
    }
  }

  @override
  Widget build(BuildContext context) {
    final teachers = widget.repo.teachers;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(t('teachers'), style: theme.textTheme.headlineMedium),
              Wrap(
                spacing: 8,
                children: [
                  IconButton(
                    onPressed: _loading ? null : _load,
                    tooltip: t('reload'),
                    icon: const Icon(Icons.refresh),
                  ),
                  FilledButton.icon(
                    onPressed: _loading || widget.repo.token == null
                        ? null
                        : _addTeacher,
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                    label: Text(t('newTeacher')),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          Expanded(
            child: teachers.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.school_outlined, size: 46),
                        const SizedBox(height: 12),
                        Text(t('noTeachers')),
                        TextButton(
                          onPressed: _loading ? null : _load,
                          child: Text(t('reload')),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    itemCount: teachers.length,
                    itemBuilder: (_, index) {
                      final teacher = teachers[index];
                      return _TeacherRow(
                        key: ValueKey(teacher['id']),
                        teacher: teacher,
                        directory: widget,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _TeacherRow extends StatefulWidget {
  const _TeacherRow({
    super.key,
    required this.teacher,
    required this.directory,
  });
  final Json teacher;
  final TeacherDirectory directory;
  @override
  State<_TeacherRow> createState() => _TeacherRowState();
}

class _TeacherRowState extends State<_TeacherRow> {
  ShopRepository get repo => widget.directory.repo;
  Json get teacher => widget.teacher;
  String get id => teacher['id'];
  String t(String key) => widget.directory.t(key);
  late final _session = repo.chatSession;
  late final _name = TextEditingController(text: teacher['nickname']);
  final _focus = FocusNode();
  Future<void>? _saving;
  bool _assigning = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(_TeacherRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus &&
        _name.text == oldWidget.teacher['nickname'] &&
        teacher['nickname'] != oldWidget.teacher['nickname']) {
      _name.text = teacher['nickname'];
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _name.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus && _name.text != teacher['nickname']) {
      unawaited(_save(name: _name.text.trim()));
    }
  }

  Future<void> _save({String? name, String? avatar}) async {
    if (_saving != null || repo.chatSession != _session) return;
    if (name != null && !_validNickname(name)) {
      setState(() => _error = t('invalidTeacherNick'));
      return;
    }
    final old =
        repo.teachers.where((row) => row['id'] == id).firstOrNull ?? teacher;
    final account = repo;
    final update = () async {
      try {
        final result = await account.saveTeacher(
          id: old['id'],
          nickname: name,
          avatar: avatar,
          version: old['version'],
        );
        if (mounted && name != null) _name.text = result['teacher']['nickname'];
      } catch (error) {
        if (mounted) _error = _message(error, t);
      }
    }();
    setState(() {
      _saving = update;
      _error = null;
    });
    await update;
    if (mounted) setState(() => _saving = null);
  }

  Future<void> _pick() async {
    try {
      final image = await widget.directory.pickAvatar();
      await _saving;
      if (!mounted || image == null || _session != repo.chatSession) return;
      await _save(avatar: image);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error, t));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avatar = '${teacher['avatar_url'] ?? ''}';
    final bound = '${teacher['jobsim_number'] ?? ''}'.trim().isNotEmpty;
    final available = _available(teacher);
    final portrait = IconButton(
      key: ValueKey('teacher-avatar-$id'),
      tooltip: t('changeAvatar'),
      onPressed: _pick,
      icon: Stack(
        alignment: Alignment.bottomRight,
        children: [
          CircleAvatar(
            radius: 27,
            child: avatar.isEmpty
                ? const Icon(Icons.person_outline_rounded, size: 32)
                : ClipOval(
                    child: SizedBox.square(
                      dimension: 54,
                      child: ShopMedia(
                        path: avatar,
                        packaged: true,
                        fit: BoxFit.cover,
                        baseUrl: repo.baseUrl,
                        cacheWidth: 180,
                      ),
                    ),
                  ),
          ),
          CircleAvatar(
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: theme.colorScheme.onPrimary,
            radius: 11,
            child: const Icon(Icons.photo_camera_outlined, size: 14),
          ),
        ],
      ),
    );
    final nickname = TextField(
      key: ValueKey('teacher-name-$id'),
      controller: _name,
      focusNode: _focus,
      readOnly: _saving != null,
      onTapOutside: (_) => _focus.unfocus(),
      onSubmitted: (_) => _focus.unfocus(),
      onChanged: (text) {
        final message = _validNickname(text.trim())
            ? null
            : t('invalidTeacherNick');
        if (_error != message) {
          setState(() => _error = message);
        }
      },
      decoration: InputDecoration(
        labelText: t('teacherNick'),
        suffixIcon: _saving == null
            ? const Icon(Icons.edit_outlined, size: 18)
            : const Padding(
                padding: EdgeInsets.all(14),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
      ),
    );
    final chat = OutlinedButton.icon(
      key: ValueKey('teacher-chat-$id'),
      onPressed: available ? () => widget.directory.chat(teacher, null) : null,
      icon: const Icon(Icons.chat_bubble_outline, size: 18),
      label: Text(bound ? '${teacher['jobsim_number']}' : t('unbound')),
    );
    final send = FilledButton.icon(
      key: ValueKey('teacher-send-$id'),
      onPressed: !available || _assigning
          ? null
          : () async {
              setState(() => _assigning = true);
              try {
                await _saving;
                if (!context.mounted || _error != null) return;
                await assignTeacher(context, repo, t, teacher: teacher);
              } finally {
                if (mounted) setState(() => _assigning = false);
              }
            },
      icon: const Icon(Icons.send_outlined, size: 18),
      label: Text(t('chatSend')),
    );
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        child: LayoutBuilder(
          builder: (context, box) {
            final wide =
                box.maxWidth / MediaQuery.textScalerOf(context).scale(1) > 680;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    portrait,
                    const SizedBox(width: 10),
                    if (wide)
                      SizedBox(width: 242, child: nickname)
                    else
                      Expanded(child: nickname),
                    if (wide) ...[
                      const SizedBox(width: 20),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: chat,
                        ),
                      ),
                      const SizedBox(width: 12),
                      send,
                    ],
                  ],
                ),
                if (!wide) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [chat, send],
                  ),
                ],
                if (teacher['initial_password_required'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(t('jobsim_password_change_required')),
                  ),
                if (_error case final error?)
                  Text(error, style: TextStyle(color: theme.colorScheme.error)),
              ],
            );
          },
        ),
      ),
    );
  }
}

String _message(Object error, String Function(String) t) =>
    t(error is ApiFailure ? error.message : 'updateFailed');

Future<void> assignTeacher(
  BuildContext context,
  ShopRepository repo,
  String Function(String) t, {
  Json? teacher,
  Json? order,
}) async {
  final session = repo.chatSession;
  try {
    await Future.wait([repo.loadTeachers(), repo.reloadOrders()]);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_message(error, t))));
    }
    return;
  }
  if (!context.mounted || session != repo.chatSession) return;
  final teachers = repo.teachers
      .where(
        (row) =>
            _available(row) && (teacher == null || row['id'] == teacher['id']),
      )
      .toList();
  final orders = repo.orders
      .where(
        (row) =>
            (order == null || row['id'] == order['id']) &&
            canAssign(row, teacher?['id']),
      )
      .toList();
  if (order != null && orders.isNotEmpty) {
    teachers.removeWhere((row) => !canAssign(orders.first, row['id']));
  }
  final byBuyer = <String, List<Json>>{};
  for (final row in orders) {
    (byBuyer[row['owner_id']] ??= []).add(row);
  }

  final bool success;
  if (teacher == null && orders.isNotEmpty && teachers.isNotEmpty) {
    success = await _confirmAssignment(context, repo, t, teachers, orders);
  } else {
    bool sent = false;
    while (!sent) {
      if (!context.mounted || repo.chatSession != session) return;
      List<Json>? selection;
      await showTeacherForm(
        context,
        repo,
        t,
        title: 'sendTeacher',
        fields: [
          if (teachers.isEmpty)
            Text(t('noTeachers'))
          else ...[
            Text(
              "${teachers.first['nickname']} · JobsIM ${teachers.first['jobsim_number']}",
            ),
            const SizedBox(height: 16),
            Text(
              t('paidTrialUsers'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (byBuyer.isEmpty)
              Text(t('noRecipients'))
            else
              for (final entry in byBuyer.entries) ...[
                const Divider(height: 1),
                Padding(
                  key: ValueKey('trial-buyer-${entry.key}'),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              orderOwner(entry.value.first),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              entry.value
                                  .map(
                                    (item) =>
                                        '${item['product_snapshot']['name']}',
                                  )
                                  .join(' · '),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Builder(
                        builder: (dialog) => FilledButton(
                          key: ValueKey('trial-send-${entry.key}'),
                          onPressed: () {
                            selection = entry.value;
                            Navigator.pop(dialog);
                          },
                          child: Text(t('chatSend')),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
          ],
        ],
        submit: null,
      );
      if (selection == null ||
          !context.mounted ||
          repo.chatSession != session) {
        return;
      }
      sent = await _confirmAssignment(
        context,
        repo,
        t,
        teachers,
        selection!,
        fixedTeacher: true,
      );
    }
    success = sent;
  }
  if (success && context.mounted && repo.chatSession == session) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(t('sentTeacher'))));
  }
}

Future<bool> _confirmAssignment(
  BuildContext context,
  ShopRepository repo,
  String Function(String) t,
  List<Json> teachers,
  List<Json> orders, {
  bool fixedTeacher = false,
}) async {
  final options = fixedTeacher ? orders : teachers;
  Json? selected = options.length == 1 ? options.first : null;
  final minutes = TextEditingController(text: '15');
  var voice = true;

  final theme = Theme.of(context);
  Widget recipient(Json row) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          fixedTeacher
              ? "${orderOwner(row)} · ${row['product_snapshot']['name']}"
              : "${row['nickname']}",
        ),
        Text(
          fixedTeacher ? "#${row['id']}" : "JobsIM ${row['jobsim_number']}",
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
  final success = await showTeacherForm(
    context,
    repo,
    t,
    title: 'confirmTeacher',
    confirm: 'chatSend',
    fields: [
      Text(
        fixedTeacher
            ? "${teachers.first['nickname']} · JobsIM ${teachers.first['jobsim_number']}"
            : "${orderOwner(orders.first)} · ${orders.first['product_snapshot']['name']} · ${orders.first['id']}",
      ),
      const SizedBox(height: 18),
      if (fixedTeacher && options.length == 1)
        recipient(options.first)
      else
        DropdownButtonFormField<Json>(
          key: const ValueKey('teacher-recipient'),
          initialValue: selected,
          isExpanded: true,
          isDense: false,
          itemHeight: null,
          decoration: InputDecoration(
            labelText: t(fixedTeacher ? 'orderChoice' : 'teachers'),
          ),
          items: [
            for (final item in options)
              DropdownMenuItem(value: item, child: recipient(item)),
          ],
          onChanged: (value) => selected = value,
        ),
      StatefulBuilder(
        builder: (context, update) => Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t('trialVoice')),
              value: voice,
              onChanged: (value) => update(() => voice = value),
            ),
            if (voice)
              Row(
                children: [
                  IconButton(
                    key: const ValueKey('trial-less'),
                    tooltip: t('decreaseMinute'),
                    onPressed: (int.tryParse(minutes.text) ?? 15) > 15
                        ? () => update(
                            () =>
                                minutes.text = '${int.parse(minutes.text) - 1}',
                          )
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Expanded(
                    child: TextFormField(
                      key: const ValueKey('trial-minutes'),
                      controller: minutes,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                      onChanged: (_) => update(() {}),
                      decoration: InputDecoration(
                        labelText: t('callTime'),
                        helperText: '15 – 1440',
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('trial-more'),
                    tooltip: t('increaseMinute'),
                    onPressed: (int.tryParse(minutes.text) ?? 0) < 1440
                        ? () => update(
                            () => minutes.text =
                                '${(int.tryParse(minutes.text) ?? 14).clamp(14, 1439) + 1}',
                          )
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
          ],
        ),
      ),
    ],
    submit: () async {
      final duration = voice ? int.tryParse(minutes.text) : 15;
      final target = selected;
      if (duration == null || duration < 15 || duration > 1440) {
        throw ApiFailure('invalidMinutes');
      }
      if (target == null) {
        throw ApiFailure(fixedTeacher ? 'orderChoice' : 'chooseTeacher');
      }
      await repo.liveOrderAction(
        fixedTeacher ? target : orders.first,
        'send_teacher',
        {
          'teacher_id': fixedTeacher ? teachers.first['id'] : target['id'],
          'trial_minutes': duration,
          'voice_enabled': voice,
        },
      );
    },
  );
  minutes.dispose();
  return success;
}

Future<bool> showTeacherForm(
  BuildContext context,
  ShopRepository repo,
  String Function(String) t, {
  required String title,
  required List<Widget> fields,
  String confirm = 'save',
  String? acknowledge,
  required Future<void> Function()? submit,
}) async {
  final session = repo.chatSession;
  String? error;
  var busy = false;
  final route = DialogRoute<bool>(
    context: context,
    barrierDismissible: acknowledge == null,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => PopScope(
        canPop: !busy && acknowledge == null,
        child: AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.all(16),
          title: Text(t(title)),
          content: SizedBox(
            width: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AbsorbPointer(
                  absorbing: busy,
                  child: Form(
                    onChanged: () {
                      if (error != null) update(() => error = null);
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: fields,
                    ),
                  ),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context),
              child: Text(t(acknowledge ?? 'cancel')),
            ),
            if (submit != null)
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (busy || session != repo.chatSession) return;
                        FocusScope.of(context).unfocus();
                        update(() {
                          error = null;
                          busy = true;
                        });
                        try {
                          await submit();
                          if (context.mounted) Navigator.pop(context, true);
                        } catch (e) {
                          if (context.mounted) {
                            update(() {
                              error = _message(e, t);
                              busy = false;
                            });
                          }
                        }
                      },
                child: Text(t(confirm)),
              ),
          ],
        ),
      ),
    ),
  );
  void checkAccount() {
    if (repo.chatSession != session && route.isActive) {
      route.navigator?.removeRoute(route);
    }
  }

  repo.addListener(checkAccount);
  try {
    return await Navigator.of(context).push(route) == true;
  } finally {
    repo.removeListener(checkAccount);
    await route.completed;
  }
}
