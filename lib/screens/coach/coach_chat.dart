import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../services/photo_upload.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
import 'coach_page.dart';
import 'coach_screen.dart';

/// Personal consultations: many conversations, each one knows the whole memory, the athlete's data and the
/// other conversations, so none starts from zero.
class CoachChat extends StatefulWidget {
  const CoachChat({super.key});

  @override
  State<CoachChat> createState() => _CoachChatState();
}

/// What was typed but not sent when the page was left, by conversation (null: one that is not started yet).
final Map<String?, String> _typed = {};

@visibleForTesting
void forgetTypedMessages() => _typed.clear();

class _CoachChatState extends State<CoachChat> {
  @override
  void initState() {
    super.initState();
    coach.loadThreads();
  }

  /// A conversation is open although nothing was sent in it yet, for a text that waits to be sent.
  bool _writing = _typed.containsKey(null);

  @override
  Widget build(BuildContext context) {
    if (coach.draft != null) _writing = true;
    if (!_writing && coach.threadId == null && coach.chat.isEmpty) return _ThreadList();
    return _Conversation(onList: () {
      coach.draft = null;
      setState(() => _writing = false);
      coach.openThread(null);
      coach.loadThreads();
    });
  }
}

class _ThreadList extends StatelessWidget {
  const _ThreadList();

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      Text('مشاوره‌ی شخصی', style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text)),
      const SizedBox(height: 4),
      Text(
          'برای هر موضوع یک گفتگوی جدا باز کنید (مثلاً کات برای عروسی، درد زانو، مکمل‌ها). مربی در همه‌ی گفتگوها حافظه، سوابق، برنامه‌ها و خلاصه‌ی گفتگوهای دیگر را می‌داند.',
          style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.7)),
      const SizedBox(height: 12),
      CoachButton(
        label: '+ گفتگوی جدید',
        busyKey: 'thread',
        onTap: () async {
          final title = await askCoachNote(context, title: 'موضوع گفتگو', hint: 'مثلاً: درد شانه موقع پرس');
          if (title == null) return;
          await coach.newThread(title: title);
        },
      ),
      const SizedBox(height: 12),
      for (final t in coach.threads)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Pressable(
            onTap: () => coach.openThread('${t['id']}'),
            child: SoftCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              child: Row(children: [
                Icon(PhosphorIconsRegular.chatsCircle, color: gc.ember),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${t['title']}', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: AppTheme.f(14.5, weight: FontWeight.w800, color: gc.text)),
                    if ('${t['last'] ?? ''}'.isNotEmpty)
                      Text('${t['last']}', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary)),
                    Text('${faNum((t['count'] as num?) ?? 0)} پیام · ${'${t['updated'] ?? ''}'.length >= 10 ? '${t['updated']}'.substring(0, 10) : ''}',
                        style: AppTheme.f(11, weight: FontWeight.w500, color: gc.textTertiary)),
                  ]),
                ),
                PopupMenuButton<String>(
                  icon: Icon(PhosphorIconsRegular.dotsThreeVertical, color: gc.textSecondary),
                  onSelected: (v) async {
                    if (v == 'rename') {
                      final title = await askCoachNote(context, title: 'نام جدید گفتگو');
                      if (title != null && title.isNotEmpty) await coach.renameThread('${t['id']}', title);
                    } else if (v == 'delete') {
                      await coach.deleteThread('${t['id']}');
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('تغییر نام')),
                    PopupMenuItem(value: 'delete', child: Text('حذف گفتگو')),
                  ],
                ),
              ]),
            ),
          ),
        ),
    ]);
  }
}

class _Conversation extends StatefulWidget {
  const _Conversation({required this.onList});

  final VoidCallback onList;

  @override
  State<_Conversation> createState() => _ConversationState();
}

class _ConversationState extends State<_Conversation> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final List<String> _photos = [];
  bool _picking = false;
  String? _thread = coach.threadId;

  /// The prepared text as it came. Unchanged it is not kept, or the next one would be put after it.
  String _prepared = '';

  @override
  void initState() {
    super.initState();
    _text.text = _typed.remove(_thread) ?? '';
    _takeDraft();
    _toEnd();
  }

  @override
  void didUpdateWidget(_Conversation old) {
    super.didUpdateWidget(old);
    _takeDraft();
  }

  /// Puts a text another page prepared into the field, after what was already typed.
  void _takeDraft() {
    final draft = coach.draft;
    if (draft == null) return;
    coach.draft = null;
    final typed = _text.text.trim();
    _text.text = typed.isEmpty ? draft : '$typed\n$draft';
    if (typed.isEmpty) _prepared = draft;
  }

  @override
  void dispose() {
    if (_text.text.trim().isNotEmpty && _text.text != _prepared) _typed[_thread] = _text.text;
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  Future<void> _attach() async {
    setState(() => _picking = true);
    try {
      final names = await pickOriginalPhotos('coach');
      if (names.isNotEmpty && mounted) setState(() => _photos.addAll(names));
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _send() async {
    var text = _text.text.trim();
    if (text.isEmpty && _photos.isNotEmpty) text = 'این عکس را ببین و نظرت را بگو.';
    if (text.isEmpty || coach.busy.contains('chat') || _picking) return;
    var consent = false;
    if (_photos.isNotEmpty) {
      consent = await askPhotoConsent(context);
      if (!consent || !mounted) return;
    }
    final photos = List<String>.of(_photos);
    _text.clear();
    setState(_photos.clear);
    _toEnd();
    await coach.send(text, photos: photos, consent: consent);
    if (mounted) _toEnd();
  }

  /// What the reply changed, with the way to it.
  Widget _changed(GymColors gc, Map<String, dynamic> m) {
    final list = (m['changed'] as List?) ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SoftCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(children: [
          for (final (key, text, label, go) in [
            ('week', 'برنامه‌ی هفته عوض شد', 'دیدن هفته', () => openCoachPage('week')),
            ('today', 'تمرین امروز عوض شد', 'دیدن امروز', fit.goHome),
            ('meals', 'منوی غذا عوض شد', 'دیدن منو', () => openCoachPage('menu')),
          ])
            if (list.contains(key))
              Row(children: [
                Icon(PhosphorIconsFill.checkCircle, size: 18, color: gc.sage),
                const SizedBox(width: 8),
                Expanded(child: Text(text, style: AppTheme.f(13, weight: FontWeight.w700, color: gc.text))),
                LinkButton(label, onTap: go),
              ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // A new conversation gets its name with the first message.
    _thread = coach.threadId ?? _thread;
    final gc = context.gc;
    final msgs = coach.chat;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
        child: Row(children: [
          Expanded(
            child: Text(coach.threadTitle.isEmpty ? 'گفتگوی تازه' : coach.threadTitle,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.f(15, weight: FontWeight.w800, color: gc.text)),
          ),
          LinkButton('گفتگوهای دیگر', onTap: widget.onList),
        ]),
      ),
      Expanded(
        child: msgs.isEmpty && coach.threadSummary.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'هر چیزی بپرس. مربی همه‌چیز را از سوابقت می‌داند: تمرین‌ها، رکوردها، وزن، چک‌این‌ها، آسیب‌ها، آزمایش‌ها، تحلیل‌های بدن و گفتگوهای قبلی.',
                    textAlign: TextAlign.center,
                    style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.8),
                  ),
                ),
              )
            : ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                itemCount: msgs.length + (coach.busy.contains('chat') ? 1 : 0) + (coach.threadSummary.isEmpty ? 0 : 1),
                itemBuilder: (context, i) {
                  if (coach.threadSummary.isNotEmpty) {
                    if (i == 0) {
                      return CoachBanner(text: 'خلاصه‌ی بخش‌های قبلی این گفتگو: ${coach.threadSummary}', icon: PhosphorIconsFill.notebook);
                    }
                    i--;
                  }
                  if (i == msgs.length) return _bubble(gc, '…', me: false);
                  final m = msgs[i];
                  final me = m['role'] == 'me';
                  final red = '${m['redFlag'] ?? ''}';
                  return Column(crossAxisAlignment: me ? CrossAxisAlignment.start : CrossAxisAlignment.end, children: [
                    _bubble(gc, '${m['text']}', me: me, photos: ((m['photos'] as List?) ?? const []).length),
                    if (red.isNotEmpty) CoachBanner(text: red, danger: true),
                    if (m['failed'] == true)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(PhosphorIconsFill.warningCircle, size: 16, color: gc.danger),
                        LinkButton('نرسید؛ دوباره بفرست', color: gc.danger, onTap: () => coach.resend(m)),
                      ]),
                    _changed(gc, m),
                  ]);
                },
              ),
      ),
      if (_photos.isNotEmpty || _picking)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Icon(PhosphorIconsRegular.image, size: 16, color: gc.textSecondary),
            const SizedBox(width: 6),
            Text(_picking ? 'آماده‌سازی عکس با کیفیت اصلی…' : '${faNum(_photos.length)} عکس پیوست شد',
                style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textSecondary)),
            const Spacer(),
            if (!_picking)
              GestureDetector(
                onTap: () => setState(_photos.clear),
                child: Text('حذف', style: AppTheme.f(12, weight: FontWeight.w700, color: gc.danger)),
              ),
          ]),
        ),
      Padding(
        padding: EdgeInsets.fromLTRB(12, 6, 12, 10 + MediaQuery.paddingOf(context).bottom),
        child: Row(children: [
          IconButton(onPressed: _picking ? null : _attach, icon: Icon(PhosphorIconsRegular.paperclip, color: gc.textSecondary)),
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 6,
              textInputAction: TextInputAction.newline,
              style: AppTheme.f(14, weight: FontWeight.w500, color: gc.text),
              decoration: InputDecoration(
                hintText: 'سوالت رو بپرس…',
                filled: true,
                fillColor: gc.bgRaised2,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            onPressed: _send,
            style: IconButton.styleFrom(backgroundColor: gc.ember),
            icon: Icon(PhosphorIconsFill.paperPlaneTilt, color: gc.onEmber),
          ),
        ]),
      ),
    ]);
  }

  Widget _bubble(GymColors gc, String text, {required bool me, int photos = 0}) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: me ? gc.ember.withValues(alpha: 0.16) : gc.bgRaised,
          border: Border.all(color: me ? Colors.transparent : gc.border),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (photos > 0) Text('📷 ${faNum(photos)}', style: AppTheme.f(11, weight: FontWeight.w600, color: gc.textSecondary)),
          SelectableText(text, style: AppTheme.f(14, weight: FontWeight.w500, color: gc.text, height: 1.75)),
        ]),
      );
}
