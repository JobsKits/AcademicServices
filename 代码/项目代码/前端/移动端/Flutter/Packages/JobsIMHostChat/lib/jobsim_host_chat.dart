import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

enum JobsIMOpeningMode { samePage, newPage }
enum JobsIMConversationKind { direct, group }

final class JobsIMImage {
  const JobsIMImage({
    required this.bytes,
    required this.filename,
    required this.contentType,
  });

  final Uint8List bytes;
  final String filename;
  final String contentType;
}

final class JobsIMMessage {
  const JobsIMMessage({
    required this.id,
    required this.own,
    required this.text,
    required this.hasImage,
    this.senderName = '',
  });

  final String id;
  final bool own;
  final String text;
  final bool hasImage;
  final String senderName;
}

abstract interface class JobsIMTransport {
  Future<List<JobsIMMessage>> messages();
  Future<String> sendText(String clientId, String text);
  Future<String> sendImage(String clientId, JobsIMImage image);
  Future<Uint8List> loadImage(String messageId);
}

typedef JobsIMText = String Function(String key);

final class JobsIMChatTarget {
  const JobsIMChatTarget({
    required this.label,
    required this.transport,
    required this.pickImage,
    required this.text,
    this.actions,
  }) : kind = JobsIMConversationKind.direct;

  const JobsIMChatTarget.room({
    required this.label,
    required this.transport,
    required this.pickImage,
    required this.text,
    this.actions,
  }) : kind = JobsIMConversationKind.group;

  final JobsIMConversationKind kind;
  final String label;
  final JobsIMTransport transport;
  final Future<JobsIMImage?> Function() pickImage;
  final JobsIMText text;
  final Widget Function(BuildContext, String? selectedImageId)? actions;
}

final class JobsIMHostController extends ChangeNotifier {
  JobsIMChatTarget? _target;
  JobsIMChatTarget? get target => _target;

  Future<void> open(
    JobsIMChatTarget target, {
    JobsIMOpeningMode mode = JobsIMOpeningMode.samePage,
    Future<void> Function(JobsIMChatTarget)? onNavigate,
  }) async {
    if (mode == JobsIMOpeningMode.newPage) {
      final navigate = onNavigate;
      if (navigate == null) {
        throw StateError('New-page mode requires host navigation');
      }
      close();
      await navigate(target);
    } else {
      _target = target;
      notifyListeners();
    }
  }

  void close() {
    if (_target == null) return;
    _target = null;
    notifyListeners();
  }
}

class JobsIMHostChat extends StatefulWidget {
  const JobsIMHostChat({
    super.key,
    required this.controller,
    required this.child,
    required this.contactLabel,
    required this.resolveTarget,
    this.showLauncher = true,
    this.openingMode = JobsIMOpeningMode.samePage,
    this.onNavigate,
    this.onError,
  });

  final JobsIMHostController controller;
  final Widget child;
  final String contactLabel;
  final Future<JobsIMChatTarget?> Function() resolveTarget;
  final bool showLauncher;
  final JobsIMOpeningMode openingMode;
  final Future<void> Function(JobsIMChatTarget)? onNavigate;
  final void Function(Object)? onError;

  @override
  State<JobsIMHostChat> createState() => _JobsIMHostChatState();
}

class _JobsIMHostChatState extends State<JobsIMHostChat> {
  Offset _launcherOffset = Offset.zero;
  bool _opening = false;

  Future<void> _open() async {
    if (_opening || widget.controller.target != null) return;
    setState(() => _opening = true);
    try {
      final target = await widget.resolveTarget();
      if (mounted && target != null) {
        await widget.controller.open(
          target,
          mode: widget.openingMode,
          onNavigate: widget.onNavigate,
        );
      }
    } catch (error) {
      if (mounted) widget.onError?.call(error);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        const margin = 12.0;
        const iconSize = 56.0;
        final maxX = math.max(
          0.0,
          constraints.maxWidth - iconSize - 2 * margin,
        );
        final maxY = math.max(
          0.0,
          constraints.maxHeight - iconSize - 2 * margin,
        );
        final offset = Offset(
          _launcherOffset.dx.clamp(-maxX, 0).toDouble(),
          _launcherOffset.dy.clamp(-maxY, 0).toDouble(),
        );
        final target = widget.controller.target;
        return Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (widget.showLauncher && target == null)
              Positioned(
                right: margin - offset.dx,
                bottom: margin - offset.dy,
                child: GestureDetector(
                  onPanUpdate: (event) => setState(() {
                    final next = offset + event.delta;
                    _launcherOffset = Offset(
                      next.dx.clamp(-maxX, 0).toDouble(),
                      next.dy.clamp(-maxY, 0).toDouble(),
                    );
                  }),
                  child: FloatingActionButton(
                    key: const ValueKey('jobsim-contact-launcher'),
                    heroTag: null,
                    tooltip: widget.contactLabel,
                    onPressed: _opening ? null : _open,
                    child: _opening
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.chat_bubble_outline),
                  ),
                ),
              ),
            if (target != null)
              Positioned(
                right: margin,
                bottom: margin,
                width: math.min(
                  420,
                  math.max(0, constraints.maxWidth - 2 * margin),
                ),
                height: math.min(
                  560,
                  math.max(0, constraints.maxHeight - 2 * margin),
                ),
                child: JobsIMChatPanel(
                  key: ObjectKey(target),
                  target: target,
                  onClose: widget.controller.close,
                ),
              ),
          ],
        );
      },
    ),
  );
}

class JobsIMChatPanel extends StatefulWidget {
  const JobsIMChatPanel({super.key, required this.target, this.onClose});

  final JobsIMChatTarget target;
  final VoidCallback? onClose;

  @override
  State<JobsIMChatPanel> createState() => _JobsIMChatPanelState();
}

class _JobsIMChatPanelState extends State<JobsIMChatPanel> {
  final _composer = TextEditingController();
  final _images = <String, Future<Uint8List>>{};
  List<JobsIMMessage> _messages = [];
  String? _selectedImage;
  String? _error;
  bool _loading = false;
  bool _submitting = false;
  bool _hasLoaded = false;
  bool _showActions = false;
  Future<void> Function()? _retrySend;
  Timer? _timer;

  String t(String key) => widget.target.text(key);

  @override
  void initState() {
    super.initState();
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
    _composer.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_loading) return;
    _loading = true;
    if (!silent) setState(() {});
    try {
      final messages = await widget.target.transport.messages();
      if (!mounted) return;
      setState(() {
        _messages = messages;
        _hasLoaded = true;
        if (_retrySend == null) _error = null;
        final liveImageIds = messages
            .where((m) => m.hasImage)
            .map((m) => m.id)
            .toSet();
        _images.removeWhere((id, _) => !liveImageIds.contains(id));
      });
    } catch (error) {
      if (mounted && (!silent || !_hasLoaded)) {
        setState(() => _error = t(error.toString()));
      }
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  String _clientId() {
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = bytes[6] & 0x0f | 0x40;
    bytes[8] = bytes[8] & 0x3f | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ].join('-');
  }

  Future<void> _submit(Future<void> Function() send) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
      _retrySend = send;
    });
    try {
      await send();
      if (!mounted) return;
      _retrySend = null;
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = t(error.toString()));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _sendText() {
    final text = _composer.text.trim();
    if (text.isEmpty || _retrySend != null) return;
    final clientId = _clientId();
    unawaited(
      _submit(() async {
        await widget.target.transport.sendText(clientId, text);
        if (mounted && _composer.text.trim() == text) _composer.clear();
      }),
    );
  }

  Future<void> _sendImage() async {
    if (_submitting || _retrySend != null) return;
    setState(() => _submitting = true);
    JobsIMImage? image;
    try {
      image = await widget.target.pickImage();
    } catch (error) {
      if (mounted) setState(() => _error = t(error.toString()));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
    if (!mounted || image == null) return;
    final chosen = image;
    final clientId = _clientId();
    await _submit(() async {
      final id = await widget.target.transport.sendImage(clientId, chosen);
      if (mounted && widget.target.actions != null) {
        setState(() {
          _selectedImage = id;
          _showActions = true;
        });
      }
    });
  }

  Widget _image(JobsIMMessage message) => FutureBuilder<Uint8List>(
    future: _images.putIfAbsent(
      message.id,
      () => widget.target.transport.loadImage(message.id),
    ),
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => Dialog(
              child: InteractiveViewer(child: Image.memory(snapshot.data!)),
            ),
          ),
          child: Image.memory(snapshot.data!, height: 112, fit: BoxFit.contain),
        );
      }
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() => _images.remove(message.id)),
          child: Text(t('retryImage')),
        );
      }
      return const Center(
        child: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(),
        ),
      );
    },
  );

  Widget _message(BuildContext context, JobsIMMessage message) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: message.own ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: message.own
              ? colors.primaryContainer
              : colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.senderName.isNotEmpty && !message.own)
              Text(
                message.senderName,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            if (message.text.isNotEmpty) SelectableText(message.text),
            if (message.hasImage) _image(message),
            if (message.hasImage &&
                message.own &&
                widget.target.actions != null)
              TextButton(
                onPressed: () => setState(() {
                  _showActions = true;
                  _selectedImage = message.id;
                }),
                child: Text(t('selectImage')),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    return Material(
      elevation: 12,
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            dense: true,
            title: Text(target.label, overflow: TextOverflow.ellipsis),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: _loading ? null : () => _refresh(),
                  tooltip: t('refresh'),
                  icon: const Icon(Icons.refresh),
                ),
                if (target.actions != null)
                  IconButton(
                    onPressed: () =>
                        setState(() => _showActions = !_showActions),
                    tooltip: t('details'),
                    icon: Icon(
                      _showActions
                          ? Icons.chat_outlined
                          : Icons.receipt_long_outlined,
                    ),
                  ),
                if (widget.onClose != null)
                  IconButton(
                    onPressed: widget.onClose,
                    tooltip: t('close'),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (_loading && !_hasLoaded) const LinearProgressIndicator(),
          Expanded(
            child: _showActions && target.actions != null
                ? ListView(
                    padding: const EdgeInsets.all(12),
                    children: [target.actions!(context, _selectedImage)],
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: _messages.isEmpty ? 1 : _messages.length,
                    itemBuilder: (context, index) => _messages.isEmpty
                        ? Center(
                            child: Text(t(_hasLoaded ? 'empty' : 'loading')),
                          )
                        : _message(
                            context,
                            _messages[_messages.length - 1 - index],
                          ),
                  ),
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    if (_retrySend case final retry?)
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: _submitting
                                ? null
                                : () => _submit(retry),
                            child: Text(t('retry')),
                          ),
                          TextButton(
                            onPressed: _submitting
                                ? null
                                : () => setState(() {
                                    _retrySend = null;
                                    _error = null;
                                  }),
                            child: Text(t('cancel')),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          if (!_showActions)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _submitting || _retrySend != null
                        ? null
                        : _sendImage,
                    tooltip: t('attach'),
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _composer,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 2000,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendText(),
                      decoration: InputDecoration(
                        hintText: t('message'),
                        counterText: '',
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _submitting || _retrySend != null
                        ? null
                        : _sendText,
                    tooltip: t('send'),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
