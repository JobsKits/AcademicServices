import 'dart:async';

import 'package:flutter/material.dart';
import 'package:jobsim_host_chat/jobsim_direct_chat.dart';

import 'admin_inbox_strings.dart';
import 'repository.dart';

// 收件箱只维护当前管理员的会话列表，消息、图片和发送重试由现有 JobsIM 面板处理。
class AdminInbox extends StatefulWidget {
  const AdminInbox({
    super.key,
    required this.repo,
    required this.language,
    required this.text,
    required this.pickImage,
  });

  final ShopRepository repo;
  final String language;
  final JobsIMText text;
  final Future<JobsIMImage?> Function() pickImage;

  @override
  State<AdminInbox> createState() => _AdminInboxState();
}

class _AdminInboxState extends State<AdminInbox> {
  late final int _session = widget.repo.chatSession;
  Timer? _timer;
  List<ShopInboxItem> _items = const [];
  JobsIMChatTarget? _target;
  String? _selectedId;
  bool _loading = false;
  bool _failed = false;
  bool _teachers = false;

  String _word(String key) => inboxText(widget.language, key);

  @override
  void initState() {
    super.initState();
    widget.repo.addListener(_checkSession);
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_refresh(silent: true));
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.repo.removeListener(_checkSession);
    super.dispose();
  }

  void _checkSession() {
    if (_session == widget.repo.chatSession && widget.repo.admin) return;
    _timer?.cancel();
    setState(() {
      _items = const [];
      _clearSelection();
    });
  }

  void _clearSelection() {
    _selectedId = null;
    _target = null;
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_loading || _session != widget.repo.chatSession || !widget.repo.admin) {
      return;
    }
    _loading = true;
    if (!silent) setState(() {});
    try {
      final items = await widget.repo.chatInbox();
      if (!mounted || _session != widget.repo.chatSession) return;
      _items = items;
      if (!_items.any(
        (item) => item.id == _selectedId && item.isTeacher == _teachers,
      )) {
        _clearSelection();
      }
      _failed = false;
    } catch (_) {
      if (!mounted || _session != widget.repo.chatSession) return;
      _failed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _select(ShopInboxItem item) {
    if (_selectedId == item.id) return;
    setState(() {
      _selectedId = item.id;
      _target = JobsIMChatTarget(
        label: item.name,
        selfName: widget.text('supportAgent'),
        transport: widget.repo.inboxChat(item),
        text: (key) => widget.text(key),
        pickImage: widget.pickImage,
      );
    });
  }

  Widget _tile(BuildContext context, ShopInboxItem item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pending = item.lastSender == 'customer';
    final label = _word(switch (item.lastSender) {
      'admin' => 'answered',
      'customer' => 'pendingReply',
      _ => 'newChat',
    });
    final time = item.updated;
    final local = MaterialLocalizations.of(context);
    final date = DateUtils.isSameDay(time, DateTime.now())
        ? local.formatTimeOfDay(TimeOfDay.fromDateTime(time))
        : local.formatShortDate(time);
    return ListTile(
      key: ValueKey(item.id),
      selected: _selectedId == item.id,
      selectedTileColor: colors.secondaryContainer,
      selectedColor: colors.onSecondaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: Icon(
        pending ? Icons.mark_chat_unread_outlined : Icons.chat_bubble_outline,
        color: pending ? colors.primary : colors.onSurfaceVariant,
      ),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        label,
        style: pending
            ? theme.textTheme.labelMedium?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.bold,
              )
            : null,
      ),
      trailing: Text(date, style: theme.textTheme.labelSmall),
      onTap: () => _select(item),
    );
  }

  Widget _section(bool teachers) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = teachers == _teachers;
    final items = _items.where((item) => item.isTeacher == teachers);
    final waiting = items.where((item) => item.lastSender == 'customer').length;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          key: ValueKey(teachers ? 'inbox-teachers' : 'inbox-customers'),
          onTap: () {
            if (selected) return;
            setState(() {
              _clearSelection();
              _teachers = teachers;
            });
          },
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: selected ? colors.primary : colors.outlineVariant,
                  width: selected ? 3 : 1,
                ),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    widget.text(
                      teachers ? 'teacherMessages' : 'customerMessages',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: selected
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      fontWeight: selected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                ),
                if (waiting > 0) ...[
                  const SizedBox(width: 6),
                  Badge.count(
                    count: waiting,
                    textColor: colors.onPrimary,
                    backgroundColor: colors.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _conversations(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items.where((item) => item.isTeacher == _teachers).toList();
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            title: Text(
              widget.text('messages'),
              style: theme.textTheme.titleLarge,
            ),
            trailing: IconButton(
              tooltip: widget.text('refresh'),
              onPressed: _loading ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [_section(false), _section(true)],
          ),
          if (_failed)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                widget.text('chatUnavailable'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: _loading
                        ? const CircularProgressIndicator()
                        : _failed
                        ? OutlinedButton(
                            onPressed: _refresh,
                            child: Text(widget.text('retry')),
                          )
                        : Text(
                            _word(
                              _teachers ? 'emptyTeacherInbox' : 'emptyInbox',
                            ),
                          ),
                  )
                : ListView.builder(
                    key: PageStorageKey('inbox-$_session-$_teachers'),
                    padding: const EdgeInsets.all(8),
                    itemCount: items.length,
                    itemBuilder: (context, index) =>
                        _tile(context, items[index]),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_session != widget.repo.chatSession || !widget.repo.admin) {
      return Center(child: Text(widget.text('signInFirst')));
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 700;
          final target = _target;
          if (narrow && target == null) return _conversations(context);
          return Row(
            children: [
              if (!narrow) ...[
                SizedBox(
                  width: (constraints.maxWidth * .29).clamp(304, 430),
                  child: _conversations(context),
                ),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: target == null
                    ? Card.outlined(
                        key: const ValueKey('inbox-empty-panel'),
                        margin: EdgeInsets.zero,
                        child: Center(
                          child: Text(
                            _word(
                              _teachers ? 'chooseTeacherChat' : 'chooseChat',
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          if (narrow)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                onPressed: () => setState(_clearSelection),
                                icon: const Icon(Icons.arrow_back),
                                label: Text(
                                  widget.text(
                                    _teachers
                                        ? 'teacherMessages'
                                        : 'customerMessages',
                                  ),
                                ),
                              ),
                            ),
                          Expanded(
                            child: JobsIMDirectChatPanel(target: target),
                          ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
