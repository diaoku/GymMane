import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/theme/app_colors.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/widgets/look.dart';
import 'package:gymmane/widgets/ui_kit.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

void main() {
  setUp(() => setAppLanguage('en'));

  Future<void> show(WidgetTester tester, Widget child,
      {double width = 390, double text = 1, bool rtl = false, bool still = false, ThemeData? theme}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.dark,
      builder: (context, page) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), disableAnimations: still),
        child: Directionality(textDirection: rtl ? TextDirection.rtl : TextDirection.ltr, child: page!),
      ),
      home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(18), child: child)),
    ));
  }

  const stats = [LookStat('6', 'exercises'), LookStat('20', 'sets'), LookStat('120', 'minutes')];

  SetTable table(VoidCallback? onTap) => SetTable(
        setHead: 'Set',
        weightHead: 'Weight (kg)',
        repsHead: 'Reps',
        doneLabel: 'done',
        sets: [
          SetEntry(weight: '20', reps: '12', kind: SetKind.warmup, done: true, onTap: onTap),
          SetEntry(number: '1', weight: '137.5', reps: '8', current: true, onTap: onTap),
          SetEntry(weight: '102.5', reps: '12', kind: SetKind.drop, onTap: onTap),
          SetEntry(number: '3', weight: '137.5', reps: '8', kind: SetKind.restPause, onTap: onTap),
        ],
      );

  List<Widget> everything() => [
        const LookTitle('A long page title that wraps', subtitle: 'Sub', ring: ProgressRing(0.4, text: '40', caption: 'Ready')),
        HeroCard(above: 'Next', title: 'Upper body strength', below: '60 minutes', button: HeroButton('Start now', onTap: () {})),
        HeroCard(above: 'Next', title: 'Legs', stats: stats, button: HeroButton('Start now', onTap: () {})),
        LookTitle('Today', subtitle: 'set 3 of 4', live: true, ring: ChatButton(onTap: () {}, semanticLabel: 'coach')),
        const LookSection('Next'),
        LiveTopRow(step: 'exercise 1 of 6', clock: '1:23:10', endLabel: 'Finish', onEnd: () {}),
        LookFooter(child: PrimaryButton(label: 'Start', onTap: () {})),
        StepperControl(value: '100 kg', onDec: () {}, onInc: () {}),
        const SoftCard(child: StatRow(stats)),
        SuggestionChip('I only have half an hour today', icon: PhosphorIconsBold.clock, onTap: () {}),
        LookGroup([
          LookRow(
              tile: const IconTile(LookSubject.water),
              title: 'Chicken with rice and a salad',
              subtitle: 'Lunch, 650 kcal',
              action: ActionPill('Eaten already', onTap: () {}),
              progress: 0.3),
          PlanRow(
            number: '12',
            title: 'Romanian deadlift with dumbbells',
            tag: const SetTag(SetKind.failure),
            values: const [LookStat('10', 'sets'), LookStat('8-12', 'reps'), LookStat('137.5', 'kg')],
            onTap: () {},
            below: table(() {}),
          ),
          const PlanRow(
              number: '2', title: 'Crunch', values: [LookStat('3', 'sets'), LookStat('20', 'reps'), LookStat('', 'body weight')]),
        ]),
        NumberStepper(label: 'Weight', value: '137.5', onMinus: () {}, onPlus: () {}, minusLabel: 'less', plusLabel: 'more'),
        const SetProgress([1, 1, 0.3, 0]),
        const ChatBubble.person('No legs today please, I am tired'),
        const ChatBubble.coach('Fine.'),
        OptionCard(title: 'Upper body, legs on Thursday', detail: 'Same volume', actionLabel: 'Choose', onPick: () {}),
        DoneCard(title: 'Week changed', undoLabel: 'Undo', onUndo: () {}),
        const SupersetGroup(label: 'Superset', detail: 'round 2 of 3, rest after the round', children: [Text('A'), Text('B')]),
        ComposerBar(
            button: BlueRoundButton(icon: PhosphorIconsBold.microphone, onTap: () {}, semanticLabel: 'talk'),
            child: const Text('Say anything')),
        LookBottomBar(
          current: 0,
          items: [for (final s in ['Today', 'Training', 'Food', 'Me']) LookNavItem(s, PhosphorIconsBold.sun, () {})],
          middle: BlueRoundButton(
              icon: PhosphorIconsFill.play, onTap: () {}, semanticLabel: 'start', size: LookNav.middle),
        ),
        PrimaryButton.secondary(label: 'Later', onTap: () {}),
        PrimaryButton.danger(label: 'Delete', onTap: () {}),
      ];

  for (final (width, text, rtl) in [(320.0, 1.0, true), (320.0, 2.0, true), (320.0, 2.0, false), (1200.0, 1.0, true)]) {
    testWidgets('fits $width px with text x$text, rtl $rtl', (tester) async {
      await show(tester, Column(children: everything()), width: width, text: text, rtl: rtl);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('everything that can be tapped is at least 44 px', (tester) async {
    await show(tester, Column(children: everything()));
    final taps = find.byWidgetPredicate((w) => w is GestureDetector && w.onTap != null);
    expect(taps, findsAtLeast(12));
    for (final e in taps.evaluate()) {
      final size = e.size!;
      expect(math.min(size.width, size.height), greaterThanOrEqualTo(44), reason: '${e.widget} $size');
    }
  });

  testWidgets('the words of the hero card stay readable over light and plate', (tester) async {
    for (final theme in [AppTheme.dark, AppTheme.light]) {
      for (final (width, numbers) in [for (final w in [320.0, 390.0, 800.0]) ...[(w, false), (w, true)]]) {
        await show(
          tester,
          RepaintBoundary(
            key: const ValueKey('hero'),
            child: HeroCard(
                above: '\u00a0', title: numbers ? '\u00a0' : '\u00a0\n\u00a0',
                below: numbers ? null : '\u00a0',
                stats: numbers ? const [LookStat('\u00a0', '\u00a0'), LookStat('\u00a0', '\u00a0')] : null,
                button: HeroButton('Go', onTap: () {})),
          ),
          width: width,
          theme: theme,
        );
        await tester.pumpAndSettle();
        final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('hero')));
        final worst = await tester.runAsync(() async {
          final image = await box.toImage();
          final px = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
          double lin(int v) {
            final c = v / 255;
            return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
          }

          var brightest = 0.0;
          final statsTop = image.height - 18 - 52 - 16 - 55;
          for (var y = 16; y < image.height - 86; y++) {
            final inStats = numbers && y >= statsTop;
            final end = image.width - 18 - (inStats ? 0 : HeroCard.wordless.toInt());
            // The line between the numbers is no background of words.
            final gap = inStats ? image.width ~/ 2 : -9;
            for (var x = 18; x < end; x++) {
              if ((x - gap).abs() < 4) continue;
              final i = (y * image.width + x) * 4;
              brightest = math.max(brightest,
                  0.2126 * lin(px.getUint8(i)) + 0.7152 * lin(px.getUint8(i + 1)) + 0.0722 * lin(px.getUint8(i + 2)));
            }
          }
          // #EAF2FF, the small lines of the card.
          final ink = 0.2126 * lin(0xEA) + 0.7152 * lin(0xF2) + 0.0722 * lin(0xFF);
          return (ink + 0.05) / (brightest + 0.05);
        });
        debugPrint('hero $width $numbers: ${worst!.toStringAsFixed(2)}');
        expect(worst, greaterThanOrEqualTo(4.5), reason: 'hero at $width');
      }
    }
  });

  testWidgets('progress fills from the reading side and stands still when asked', (tester) async {
    Future<Rect> fill(bool rtl) async {
      await show(tester, const LookBar(0.25), rtl: rtl, still: true);
      await tester.pump();
      return tester.getRect(find.descendant(of: find.byType(FractionallySizedBox), matching: find.byType(DecoratedBox)));
    }

    final ltr = await fill(false);
    expect(ltr.left, 18);
    expect(ltr.width, closeTo((390 - 36) * 0.25, 1));
    expect((await fill(true)).right, 390 - 18);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('minus stays left and plus right in Persian too', (tester) async {
    var weight = 100;
    await show(
        tester,
        NumberStepper(
            label: 'w', value: '100', onMinus: () => weight--, onPlus: () => weight += 5, minusLabel: 'less', plusLabel: 'more'),
        rtl: true);
    expect(tester.getCenter(find.bySemanticsLabel('less')).dx, lessThan(tester.getCenter(find.bySemanticsLabel('more')).dx));
    await tester.tap(find.bySemanticsLabel('more'));
    expect(weight, 105);
  });

  testWidgets('the raised half of the middle button of the bar takes taps', (tester) async {
    var started = 0;
    await show(
        tester,
        LookBottomBar(
          current: 1,
          items: [for (final s in ['a', 'b', 'c', 'd']) LookNavItem(s, PhosphorIconsBold.sun, () {})],
          middle: BlueRoundButton(
              icon: PhosphorIconsFill.play, onTap: () => started++, semanticLabel: 'start', size: LookNav.middle),
        ));
    await tester.tapAt(tester.getTopLeft(find.byType(BlueRoundButton)) + const Offset(28, 4));
    expect(started, 1);
  });

  testWidgets('old ways of asking for a button colour still pick the right form', (tester) async {
    final gc = GymColors.dark;
    Color of(String label) {
      final box = tester
          .widget<Container>(find.ancestor(of: find.text(label), matching: find.byType(Container)).first)
          .decoration! as BoxDecoration;
      expect(box.gradient, isNull);
      expect(box.boxShadow, isNull);
      expect(box.border, isNull);
      return box.color!;
    }

    await show(
        tester,
        Column(children: [
          PrimaryButton(label: 'Main', onTap: () {}),
          PrimaryButton(label: 'Ember', bg: gc.ember, fg: gc.onEmber, onTap: () {}),
          PrimaryButton(label: 'Grey', bg: gc.bgRaised2, fg: gc.text, onTap: () {}),
          PrimaryButton(label: 'Own', bg: const Color(0xFF00AA00), fg: Colors.white, onTap: () {}),
          const PrimaryButton(label: 'Off', onTap: null),
          PrimaryButton(label: 'Old off', bg: gc.bgRaised2, fg: gc.textTertiary, onTap: () {}),
        ]));
    expect(of('Main'), gc.buttonMain);
    expect(of('Ember'), gc.buttonMain);
    expect(of('Grey'), gc.buttonSecond);
    expect(of('Own'), const Color(0xFF00AA00));
    expect(of('Off'), gc.buttonOff);
    expect(of('Old off'), gc.buttonOff);
    expect(tester.widget<Text>(find.text('Grey')).style!.color, gc.pillText);
  });

  testWidgets('set numbers stand in one column, with or without a tag', (tester) async {
    for (final (width, rtl) in [(320.0, true), (390.0, true), (390.0, false)]) {
      await show(
          tester,
          const SetTable(setHead: 'Set', weightHead: 'kg', repsHead: 'Reps', doneLabel: 'done', sets: [
            SetEntry(weight: '20', reps: '12', kind: SetKind.warmup),
            SetEntry(number: '1', weight: '137.5', reps: '8'),
            SetEntry(number: '2', weight: '80', reps: '9', kind: SetKind.restPause),
            SetEntry(weight: '60', reps: '10', kind: SetKind.drop),
            SetEntry(number: '3', weight: '80', reps: '11', kind: SetKind.cluster),
          ]),
          width: width,
          rtl: rtl);
      double x(String s) => tester.getCenter(find.text(s)).dx;
      expect(x('2'), closeTo(x('1'), 0.5), reason: '$width $rtl');
      expect(x('3'), closeTo(x('1'), 0.5), reason: '$width $rtl');
      expect(x('137.5'), closeTo(x('60'), 0.5));
      expect(x('9'), closeTo(x('8'), 0.5));
    }
  });

  testWidgets('a set tag says its kind, a normal set has none', (tester) async {
    await show(tester, Column(children: [for (final k in SetKind.values) SetTag(k)]));
    expect(find.text(t.setTypeDrop), findsOneWidget);
    expect(find.text(t.setTypeNormal), findsNothing);
  });

  testWidgets('a held button turns one step darker, also without motion', (tester) async {
    final gc = GymColors.dark;
    await show(tester, PrimaryButton(label: 'Main', onTap: () {}), still: true);
    Color? fill() => (tester
            .widget<Container>(find.ancestor(of: find.text('Main'), matching: find.byType(Container)).first)
            .decoration! as BoxDecoration)
        .color;
    final finger = await tester.startGesture(tester.getCenter(find.text('Main')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(fill(), gc.pressed(gc.buttonMain));
    await finger.up();
    await tester.pump();
    expect(fill(), gc.buttonMain);
  });
}
