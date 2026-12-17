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
    this.caption = '',
  });

  final Uint8List bytes;
  final String filename;
  final String contentType;
  final String caption;
}

final class JobsIMMessage {
  const JobsIMMessage({
    required this.id,
    required this.own,
    required this.text,
    required this.hasImage,
    this.senderName = '',
    this.clientId = '',
  });

  final String id;
  final bool own;
  final String text;
  final bool hasImage;
  final String senderName;
  final String clientId;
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
    this.selfName = '',
    this.actions,
  }) : kind = JobsIMConversationKind.direct;

  const JobsIMChatTarget.room({
    required this.label,
    required this.transport,
    required this.pickImage,
    required this.text,
    this.selfName = '',
    this.actions,
  }) : kind = JobsIMConversationKind.group;

  final JobsIMConversationKind kind;
  final String label;
  final String selfName;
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
  bool _hovered = false;
  bool _focused = false;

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
                  child: Focus(
                    canRequestFocus: false,
                    onFocusChange: (value) => setState(() => _focused = value),
                    child: MouseRegion(
                      onEnter: (_) => setState(() => _hovered = true),
                      onExit: (_) => setState(() => _hovered = false),
                      child: Material(
                        color: const Color(0xff407fe2),
                        shape: const StadiumBorder(),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FloatingActionButton(
                              key: const ValueKey('jobsim-contact-launcher'),
                              heroTag: null,
                              backgroundColor: const Color(0xff407fe2),
                              foregroundColor: Colors.white,
                              shape: const CircleBorder(),
                              tooltip: widget.contactLabel,
                              onPressed: _opening ? null : _open,
                              child: _opening
                                  ? const SizedBox.square(
                                      dimension: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const CustomPaint(
                                      size: Size.square(56),
                                      painter: _SupportHeadset(),
                                    ),
                            ),
                            AnimatedSize(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 200),
                              alignment: Alignment.centerLeft,
                              curve: Curves.easeOutCubic,
                              child:
                                  (_hovered || _focused) &&
                                      maxX + offset.dx > 84
                                  ? ExcludeSemantics(
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: _open,
                                        child: Container(
                                          alignment: Alignment.centerLeft,
                                          constraints: BoxConstraints(
                                            maxWidth: math.min(
                                              180,
                                              maxX + offset.dx,
                                            ),
                                          ),
                                          padding: const EdgeInsets.only(
                                            right: 18,
                                          ),
                                          height: 56,
                                          child: Text(
                                            widget.contactLabel,
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 1,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : const SizedBox(width: 0, height: 56),
                            ),
                          ],
                        ),
                      ),
                    ),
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

final class _PendingMessage {
  _PendingMessage({required this.id, this.text = '', this.image});

  final String id;
  final String text;
  final JobsIMImage? image;
  String? serverId;
  bool failed = false;

  bool matches(JobsIMMessage message) {
    return message.own && (message.clientId == id || message.id == serverId);
  }
}

class _JobsIMChatPanelState extends State<JobsIMChatPanel> {
  final _composer = TextEditingController();
  final _images = <String, Future<Uint8List>>{};
  List<JobsIMMessage> _messages = [];
  String? _selectedImage;
  JobsIMImage? _attachment;
  String? _error;
  bool _loading = false;
  bool _submitting = false;
  bool _hasLoaded = false;
  bool _showActions = false;
  _PendingMessage? _pending;
  final _confirmed = <_PendingMessage>[];
  int _targetGeneration = 0;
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
  void didUpdateWidget(JobsIMChatPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.target.transport, widget.target.transport)) return;
    _targetGeneration++;
    _messages = [];
    _pending = null;
    _confirmed.clear();
    _error = null;
    _loading = false;
    _submitting = false;
    _hasLoaded = false;
    _showActions = false;
    _selectedImage = null;
    _attachment = null;
    _images.clear();
    _composer.clear();
    unawaited(_refresh(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _composer.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_loading) return;
    final generation = _targetGeneration;
    _loading = true;
    if (!silent) setState(() {});
    try {
      final messages = await widget.target.transport.messages();
      if (!mounted || generation != _targetGeneration) return;
      setState(() {
        _messages = messages;
        _hasLoaded = true;
        _error = null;
        if (_pending case final pending?) {
          if (messages.any(pending.matches)) _pending = null;
        }
        _confirmed.removeWhere((pending) => messages.any(pending.matches));
        final liveImageIds = messages
            .where((m) => m.hasImage)
            .map((m) => m.id)
            .toSet();
        _images.removeWhere((id, _) => !liveImageIds.contains(id));
      });
    } catch (error) {
      if (mounted &&
          generation == _targetGeneration &&
          (!silent || !_hasLoaded)) {
        setState(() => _error = t(error.toString()));
      }
    } finally {
      if (mounted && generation == _targetGeneration) {
        setState(() => _loading = false);
      }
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

  Future<void> _submit(_PendingMessage pending) async {
    if (_submitting) return;
    final target = widget.target;
    final generation = _targetGeneration;
    setState(() {
      _pending = pending;
      _submitting = true;
      _error = null;
      pending.failed = false;
    });
    try {
      final image = pending.image;
      final id = image == null
          ? await target.transport.sendText(pending.id, pending.text)
          : await target.transport.sendImage(pending.id, image);
      if (!mounted || generation != _targetGeneration) return;
      setState(() {
        pending.serverId = id;
        if (identical(_pending, pending)) {
          _pending = null;
          if (!_messages.any(pending.matches)) _confirmed.add(pending);
        }
        if (image != null && target.actions != null) {
          _selectedImage = id;
          _showActions = true;
        }
      });
      await _refresh();
    } catch (_) {
      if (mounted &&
          generation == _targetGeneration &&
          identical(_pending, pending)) {
        setState(() => pending.failed = true);
      }
    } finally {
      if (mounted && generation == _targetGeneration) {
        setState(() => _submitting = false);
      }
    }
  }

  void _send() {
    final text = _composer.text.trim();
    final file = _attachment;
    if ((text.isEmpty && file == null) || _submitting || _pending != null) {
      return;
    }
    final image = file == null
        ? null
        : JobsIMImage(
            bytes: file.bytes,
            filename: file.filename,
            contentType: file.contentType,
            caption: text,
          );
    _attachment = null;
    _composer.clear();
    unawaited(
      _submit(_PendingMessage(id: _clientId(), text: text, image: image)),
    );
  }

  Future<void> _pickImage() async {
    if (_submitting || _pending != null) return;
    final target = widget.target;
    final generation = _targetGeneration;
    setState(() => _submitting = true);
    JobsIMImage? image;
    try {
      image = await target.pickImage();
    } catch (error) {
      if (mounted && generation == _targetGeneration) {
        setState(() => _error = t(error.toString()));
      }
    } finally {
      if (mounted && generation == _targetGeneration) {
        setState(() => _submitting = false);
      }
    }
    if (!mounted || generation != _targetGeneration || image == null) return;
    setState(() => _attachment = image);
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

  Widget _message(
    BuildContext context,
    JobsIMMessage message, {
    _PendingMessage? delivery,
  }) {
    final colors = Theme.of(context).colorScheme;
    final foreground = message.own ? colors.onPrimary : colors.onSurface;
    return Align(
      alignment: message.own ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: message.own ? colors.primary : colors.surfaceContainerHighest,
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.senderName.isNotEmpty &&
                !message.senderName.toLowerCase().startsWith('debug_'))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  message.senderName,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            if (message.text.isNotEmpty)
              SelectableText(message.text, style: TextStyle(color: foreground)),
            if (message.text.isNotEmpty && message.hasImage)
              const SizedBox(height: 6),
            if (delivery?.image case final image?)
              Image.memory(image.bytes, height: 112, fit: BoxFit.contain)
            else if (message.hasImage)
              _image(message),
            if (delivery?.failed == true)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                widthFactor: 1,
                child: TextButton(
                  onPressed: _submitting ? null : () => _submit(delivery!),
                  style: TextButton.styleFrom(foregroundColor: foreground),
                  child: Text(t('retry')),
                ),
              ),
            if (delivery == null &&
                message.hasImage &&
                message.own &&
                widget.target.actions != null)
              TextButton(
                onPressed: () => setState(() {
                  _showActions = true;
                  _selectedImage = message.id;
                }),
                style: TextButton.styleFrom(foregroundColor: foreground),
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
    final local = [..._confirmed, if (_pending case final pending?) pending];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      elevation: widget.onClose == null ? 0 : 8,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            minTileHeight: 56,
            tileColor: colors.surfaceContainer,
            titleTextStyle: theme.textTheme.titleMedium,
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
                : _messages.isEmpty && local.isEmpty
                ? Center(
                    key: const ValueKey('jobsim-chat-empty'),
                    child: Text(
                      t(_hasLoaded ? 'empty' : 'loading'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.all(12),
                    itemCount: _messages.length + local.length,
                    itemBuilder: (context, index) {
                      if (index < local.length) {
                        final pending = local[local.length - 1 - index];
                        return _message(
                          context,
                          JobsIMMessage(
                            id: pending.serverId ?? pending.id,
                            own: true,
                            text: pending.text,
                            hasImage: pending.image != null,
                            senderName: target.selfName,
                            clientId: pending.id,
                          ),
                          delivery: pending,
                        );
                      }
                      final historyIndex =
                          _messages.length - 1 - index + local.length;
                      return _message(context, _messages[historyIndex]);
                    },
                  ),
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          if (!_showActions && _attachment != null)
            ListTile(
              dense: true,
              leading: Image.memory(
                _attachment!.bytes,
                width: 48,
                height: 48,
                fit: BoxFit.contain,
              ),
              title: Text(
                _attachment!.filename,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: t('close'),
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _attachment = null),
              ),
            ),
          if (!_showActions) const Divider(height: 1),
          if (!_showActions)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 14, 16),
              child: Row(
                children: [
                  IconButton(
                    onPressed: _submitting || _pending != null
                        ? null
                        : _pickImage,
                    tooltip: t('attach'),
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: TextField(
                      controller: _composer,
                      style: theme.textTheme.bodyMedium,
                      minLines: 1,
                      maxLines: 3,
                      maxLength: 2000,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: t('message'),
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: colors.surfaceContainerLowest,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconButton.filled(
                    key: const ValueKey('jobsim-chat-send'),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(44),
                      backgroundColor: colors.primary,
                      foregroundColor: colors.onPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _submitting || _pending != null ? null : _send,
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

// 与 Web createSupportIcon 共用 48 × 48 坐标。
class _SupportHeadset extends CustomPainter {
  const _SupportHeadset();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    final brush = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.1
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final frame = Path()
      ..moveTo(16, 23)
      ..lineTo(16, 21)
      ..arcToPoint(const Offset(32, 21), radius: const Radius.circular(8))
      ..lineTo(32, 23)
      ..moveTo(32, 29)
      ..lineTo(32, 30)
      ..arcToPoint(const Offset(28.5, 33.5), radius: const Radius.circular(3.5))
      ..lineTo(26, 33.5);
    canvas.drawPath(frame, brush);
    brush.style = PaintingStyle.fill;
    for (final x in [13.0, 29.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 22, 6, 8),
          const Radius.circular(2.3),
        ),
        brush,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(22, 32, 5, 2.8),
        const Radius.circular(1.4),
      ),
      brush,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SupportHeadset oldDelegate) => false;
}
