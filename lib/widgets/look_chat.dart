import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/look.dart';
import 'ui_kit.dart';

/// One message. The person's is blue at the end side, the coach's grey at the start side.
class ChatBubble extends StatelessWidget {
  const ChatBubble.person(this.text, {super.key, this.child}) : mine = true;
  const ChatBubble.coach(this.text, {super.key, this.child}) : mine = false;

  final String text;

  /// Below the text: a picture, a table, typing dots.
  final Widget? child;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    const big = Radius.circular(20), small = Radius.circular(6);
    return LayoutBuilder(
      builder: (context, box) => Align(
        alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: math.min(box.maxWidth * 0.86, 560)),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(
              gradient: mine ? gc.personBubble : gc.coachBubble,
              borderRadius: BorderRadiusDirectional.only(
                topStart: big,
                topEnd: big,
                bottomStart: mine ? big : small,
                bottomEnd: mine ? small : big,
              ).resolve(Directionality.of(context)),
              border: mine || gc.isDark ? null : Border.all(color: gc.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (text.isNotEmpty)
                  Text(text,
                      style: AppTheme.f(16.5,
                          weight: FontWeight.w400, color: mine ? gc.onPrimary : gc.text, height: 1.55)),
                if (child != null) ...[if (text.isNotEmpty) const SizedBox(height: 8), child!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the coach. Belongs into the page header (LookTitle.ring), never floating over the content,
/// where it would cover buttons of the page.
class ChatButton extends StatelessWidget {
  const ChatButton(
      {super.key, required this.onTap, required this.semanticLabel, this.unread = false, this.size = defaultSize});

  static const defaultSize = 46.0;

  final double size;

  final VoidCallback onTap;
  final String semanticLabel;
  final bool unread;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Pressable.builder(
        onTap: onTap,
        scale: 0.92,
        builder: (context, down) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: down ? gc.pressed(gc.buttonSecond) : gc.buttonSecond,
            shape: BoxShape.circle,
          ),
          child: Stack(alignment: Alignment.center, children: [
            Icon(PhosphorIconsBold.chat, size: 22, color: gc.pillText, textDirection: TextDirection.ltr),
            if (unread)
              PositionedDirectional(
                top: 8,
                end: 8,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: gc.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: gc.buttonSecond, width: 2),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Blue round button: microphone or send in the message field, start in the bottom bar.
class BlueRoundButton extends StatelessWidget {
  const BlueRoundButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
    this.size = 44,
    this.onLongPress,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String semanticLabel;
  final double size;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final off = onTap == null;
    return Semantics(
      button: true,
      enabled: !off,
      label: semanticLabel,
      child: Pressable.builder(
        onTap: onTap,
        onLongPress: onLongPress,
        scale: 0.92,
        builder: (context, down) => Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: off ? gc.buttonOff : (down ? gc.pressed(gc.buttonMain) : gc.buttonMain),
          ),
          child: Icon(icon, size: size * 0.48, color: off ? gc.textTertiary : gc.onPrimary, textDirection: TextDirection.ltr),
        ),
      ),
    );
  }
}

/// The frame around the message field: [child] is the text field, [button] the round one.
class ComposerBar extends StatelessWidget {
  const ComposerBar({super.key, required this.child, required this.button, this.leading});

  final Widget child;
  final Widget button;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: EdgeInsetsDirectional.fromSTEB(leading == null ? 18 : 5, 5, 5, 5),
      decoration: BoxDecoration(
        gradient: gc.coachBubble,
        borderRadius: BorderRadius.circular(27),
        border: gc.isDark ? gc.cardBorder : Border.all(color: gc.border),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (leading != null) ...[leading!, const SizedBox(width: 6)],
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: child)),
        const SizedBox(width: 8),
        button,
      ]),
    );
  }
}
