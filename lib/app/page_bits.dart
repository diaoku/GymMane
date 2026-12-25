import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../services/local_store.dart';
import '../services/server/server_link.dart';
import '../state/coach_state.dart';
import '../state/fit_state.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/look.dart';
import '../widgets/ui_kit.dart';

/// Whether something that needs the AI can be asked for now.
bool get coachAiReady => coach.loaded && coach.hasKey && coach.aiBlocked == null && ServerLink.instance.online;

/// The pattern behind the pages. Dots are the original default and saved with every copy of the settings; with a
/// server they are only drawn for somebody who picked them, because the coach's look has a texture of its own.
String get shownPattern =>
    fit.coachNav && fit.bgPattern == 'dots' && Store.instance.note(_dotsPicked) != '1' ? 'none' : fit.bgPattern;

void pickPattern(String pattern) {
  Store.instance.setNote(_dotsPicked, pattern == 'dots' ? '1' : '');
  fit.setBgPattern(pattern);
}

const _dotsPicked = 'dots_picked';

/// Opens the chat, in the header of each of the four places.
class PageChatButton extends StatelessWidget {
  const PageChatButton({super.key, this.size = 46});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
        // Else a screen reader joins it with the title beside it.
        container: true,
        child: ChatButton(size: size, semanticLabel: 'گفتگو با مربی', onTap: () => fit.goCoachPage('chat')),
      );
}

/// Large title, a small line under it and the chat button.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.subtitle, this.actions = const []});

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => LookTitle(
        title,
        subtitle: subtitle,
        ring: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final a in actions) ...[a, const SizedBox(width: 8)],
          const PageChatButton(),
        ]),
      );
}

/// What a person should know about where their data is now.
enum SyncNote {
  /// Neither the phone nor the server has the last change yet.
  notSaved('این گوشی تغییر آخر را نگه نداشت. تا فرستاده نشده، اپ را نبند.'),
  signIn('برای فرستادن تغییرها دوباره وارد شو. همه‌چیز روی گوشی‌ات هست.'),
  refused('سرور آخرین تغییرها را قبول نکرد. همه‌چیز روی گوشی‌ات هست؛ به مدیر بگو.'),
  waiting('روی گوشی ذخیره شد؛ وقتی وصل شوی فرستاده می‌شود.'),
  offline('الان به سرور وصل نیستی. برنامه و ثبت‌ها کار می‌کنند.');

  const SyncNote(this.text);

  final String text;
}

/// Null when everything is fine. Being on its way for a moment while the server answers is fine too, also on a
/// phone that can keep nothing itself.
SyncNote? syncNote({
  required bool online,
  required bool unsent,
  required bool phoneSaveFailed,
  required bool needsSignIn,
  required bool refused,
}) {
  if (phoneSaveFailed && unsent && (!online || needsSignIn || refused)) return SyncNote.notSaved;
  if (needsSignIn) return SyncNote.signIn;
  if (refused) return SyncNote.refused;
  if (online) return null;
  return unsent ? SyncNote.waiting : SyncNote.offline;
}

SyncNote? get currentSyncNote {
  final link = ServerLink.instance;
  if (!link.available) return null;
  return syncNote(
    online: link.online,
    unsent: link.unsent,
    phoneSaveFailed: link.phoneSaveFailed,
    needsSignIn: link.needsSignIn,
    refused: link.refused,
  );
}

/// [currentSyncNote] in one calm line. Takes no room when there is nothing to say.
class SyncSign extends StatelessWidget {
  const SyncSign({super.key, this.padding = const EdgeInsets.only(top: 12)});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ServerLink.instance,
        builder: (context, _) {
          final gc = context.gc;
          final note = currentSyncNote;
          if (note == null) return const SizedBox.shrink();
          // While the phone holds nothing, opening another page would lose the change.
          final signIn = ServerLink.instance.needsSignIn && note != SyncNote.notSaved;
          return Padding(
            padding: padding,
            child: Row(children: [
              Icon(
                switch (note) {
                  SyncNote.notSaved || SyncNote.refused => PhosphorIconsRegular.warningCircle,
                  SyncNote.signIn => PhosphorIconsRegular.signIn,
                  SyncNote.waiting => PhosphorIconsRegular.deviceMobile,
                  SyncNote.offline => PhosphorIconsRegular.cloudSlash,
                },
                size: 18,
                color: note == SyncNote.notSaved ? gc.danger : gc.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(note.text,
                    textDirection: TextDirection.rtl,
                    style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary, height: 1.6)),
              ),
              if (signIn) LinkButton('ورود', onTap: ServerLink.instance.signIn),
            ]),
          );
        },
      );
}
