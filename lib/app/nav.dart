import 'package:flutter/widgets.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../l10n/l10n.dart';
import '../state/fit_state.dart';
import '../widgets/ui_kit.dart' show sentenceCase;

/// A place in the bottom bar and at the top of the sidebar.
class NavDest {
  const NavDest(this.route, this.label, this.icon, this.iconFill, this.go);

  final String route;
  final String label;
  final IconData icon;
  final IconData iconFill;
  final VoidCallback go;
}

/// The four places: the coach's with a server, the original ones without.
List<NavDest> navDests() {
  if (!fit.coachNav) {
    return [
      NavDest('home', t.home, PhosphorIconsRegular.house, PhosphorIconsFill.house, fit.goHome),
      NavDest('progress', t.progress, PhosphorIconsRegular.chartLineUp, PhosphorIconsFill.chartLineUp, fit.goProgress),
      NavDest('exercises', t.exercises, PhosphorIconsRegular.barbell, PhosphorIconsFill.barbell, fit.goExercises),
      NavDest('settings', t.profile.toUpperCase(), PhosphorIconsRegular.userCircle, PhosphorIconsFill.userCircle, fit.goSettings),
    ];
  }
  final fa = appLanguage == 'fa';
  return [
    NavDest('home', sentenceCase(t.today), PhosphorIconsRegular.sun, PhosphorIconsFill.sun, fit.goHome),
    NavDest('training', sentenceCase(t.train), PhosphorIconsRegular.barbell, PhosphorIconsFill.barbell, fit.goTraining),
    NavDest('nutrition', fa ? 'غذا' : t.nutrition, PhosphorIconsRegular.forkKnife, PhosphorIconsFill.forkKnife, fit.goFood),
    NavDest('settings', fa ? 'من' : t.profile, PhosphorIconsRegular.user, PhosphorIconsFill.user, fit.goSettings),
  ];
}

const _training = {
  'exercises', 'exercise-detail', 'routines', 'routine-edit', 'ai-plan', 'train', 'history', 'workout', 'tools',
  'tools-detail', 'recovery', 'routes', 'places', 'coach/week', 'coach/gyms',
};

/// The place a page belongs to; empty when none of the four is right.
String navParent(String route) {
  if (navDests().any((d) => d.route == route)) return route;
  if (!fit.coachNav || const {'session', 'coach/chat', 'coach/intake'}.contains(route)) return '';
  if (_training.contains(route)) return 'training';
  return route == 'coach/menu' ? 'nutrition' : 'settings';
}

/// Every page behind 'coach/'.
const coachPageIds = {
  'chat', 'week', 'menu', 'habits', 'report', 'body', 'health', 'notify', 'board', 'challenges', 'tests', 'exports',
  'memory', 'profile', 'settings', 'admin', 'intake', 'gyms',
};

/// Opens what a notification points to: 'today', 'food' or 'coach/' plus a page. Says whether it did.
/// An open workout, also its summary, and a note that is being written stay on the screen. Unknown names do nothing.
bool openCoachLink(String page) {
  if (!fit.coachNav || !fit.onboarded || fit.isSessionActive || fit.isSessionComplete || fit.route == 'note-edit') return false;
  final go = switch (page) {
    'today' => fit.goHome,
    'training' => fit.goTraining,
    'food' => fit.goFood,
    'me' => fit.goSettings,
    _ when page.startsWith('coach/') && coachPageIds.contains(page.substring(6)) => () => fit.goCoachPage(page.substring(6)),
    _ => null,
  };
  if (go == null) return false;
  go();
  return true;
}
