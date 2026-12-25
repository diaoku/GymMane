// Pictures of the look, for the eye. Skipped unless LOOK_OUT names a folder:
//   LOOK_OUT=C:/some/folder flutter test test/look_samples_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/l10n/jalali.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_colors.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/widgets/look.dart';
import 'package:gymmane/widgets/ui_kit.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

final _out = Platform.environment['LOOK_OUT'];

String _n(String s) => faDigits(s);

const _t = AppTheme.f;

class _Phone extends StatelessWidget {
  const _Phone({required this.child, this.bottom});

  final List<Widget> child;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: LookPage(
          child: Stack(children: [
            Positioned.fill(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 58, 20, 120),
                children: [
                  for (final c in child)
                    Center(
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 640),
                            child: SizedBox(width: double.infinity, child: c))),
                ],
              ),
            ),
            if (bottom != null) Positioned(left: 0, right: 0, bottom: 0, child: bottom!),
          ]),
        ),
      );
}

final _stats = [LookStat(_n('6'), 'حرکت'), LookStat(_n('20'), 'ست'), LookStat(_n('60'), 'دقیقه')];

List<LookStat> _plan(String sets, String reps, String kg) => [
      LookStat(_n(sets), 'ست'),
      LookStat(_n(reps), 'تکرار'),
      kg.isEmpty ? const LookStat('', 'وزن بدن') : LookStat(_n(kg), 'کیلو'),
    ];

SetTable _table(List<SetEntry> sets) =>
    SetTable(setHead: 'ست', weightHead: 'وزنه (کیلو)', repsHead: 'تکرار', doneLabel: 'انجام شد', sets: sets);

SetEntry _set(String n, String kg, String reps,
        {SetKind kind = SetKind.normal, bool done = false, bool current = false}) =>
    SetEntry(number: _n(n), weight: _n(kg), reps: _n(reps), kind: kind, done: done, current: current);

Widget _today() => _Phone(
      bottom: LookBottomBar(
        current: 0,
        items: [
          LookNavItem('امروز', PhosphorIconsBold.sun, () {}),
          LookNavItem('تمرین', PhosphorIconsBold.barbell, () {}),
          LookNavItem('غذا', PhosphorIconsBold.forkKnife, () {}),
          LookNavItem('من', PhosphorIconsBold.user, () {}),
        ],
        middle: BlueRoundButton(
            icon: PhosphorIconsFill.play, onTap: () {}, semanticLabel: 'شروع', size: LookNav.middle),
      ),
      child: [
        LookTitle('امروز', subtitle: _n('سه‌شنبه 1 دی'), ring: ChatButton(onTap: () {}, semanticLabel: 'مربی')),
        const SizedBox(height: 16),
        HeroCard(
          above: _n('تمرین عصر، 17:30'),
          title: 'پا و شکم',
          stats: _stats,
          button: HeroButton('شروع تمرین', icon: PhosphorIconsFill.play, onTap: () {}),
        ),
        const LookSection('بعدی‌ها'),
        LookGroup([
          LookRow(
              tile: const IconTile(LookSubject.food),
              title: 'ناهار',
              subtitle: _n('جوجه و برنج، 650 کالری'),
              action: ActionPill('خوردم', onTap: () {})),
          LookRow(
              tile: const IconTile(LookSubject.water),
              title: 'آب',
              subtitle: _n('5 از 12 لیوان'),
              action: ActionPill('+ لیوان', onTap: () {})),
          LookRow(
              tile: const IconTile(LookSubject.supplement),
              title: 'کراتین',
              subtitle: _n('5 گرم'),
              action: ActionPill('خوردم', onTap: () {})),
        ]),
        const SizedBox(height: 12),
        PrimaryButton.secondary(label: 'امروز نمی‌تونم یا سختمه', onTap: () {}),
      ],
    );

Widget _planPage() => _Phone(
      bottom: LookFooter(
        child: PrimaryButton(label: 'شروع تمرین', glyph: PhosphorIconsFill.play, height: 56, onTap: () {}),
      ),
      child: [
        const LookTitle('پا و شکم', subtitle: 'سه‌شنبه عصر، باشگاه'),
        const SizedBox(height: 14),
        SoftCard(radius: 20, padding: const EdgeInsets.all(16), child: StatRow(_stats)),
        const LookSection('حرکت‌ها'),
        LookGroup([
          PlanRow(number: _n('1'), title: 'اسکات', values: _plan('4', '8', '100')),
          PlanRow(number: _n('2'), title: 'پرس پا', values: _plan('4', '10', '180')),
          PlanRow(number: _n('3'), title: 'ددلیفت رومانیایی', values: _plan('3', '10', '72.5')),
          PlanRow(number: _n('4'), title: 'جلو پا دستگاه', values: _plan('3', '12', '45')),
          PlanRow(number: _n('5'), title: 'کرانچ', values: _plan('3', '20', '')),
          PlanRow(number: _n('6'), title: 'ساق پا ایستاده', values: _plan('3', '15', '60')),
        ]),
      ],
    );

Widget _live() => _Phone(child: [
      LiveTopRow(step: _n('حرکت 1 از 6'), clock: _n('23:10'), endLabel: 'پایان', onEnd: () {}),
      LookTitle('اسکات', live: true, subtitle: _n('ست 3 از 4')),
      const SizedBox(height: 14),
      SoftCard(
        radius: 20,
        padding: const EdgeInsets.all(12),
        child: _table([
          _set('1', '100', '8', done: true),
          _set('2', '100', '8', done: true),
          _set('3', '100', '8', current: true),
          _set('4', '100', '8'),
        ]),
      ),
      const SizedBox(height: 12),
      SoftCard(
        radius: 20,
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          NumberStepper(
              label: 'کیلو', value: _n('100'), onMinus: () {}, onPlus: () {}, minusLabel: 'کمتر', plusLabel: 'بیشتر'),
          const SizedBox(height: 14),
          NumberStepper(
              label: 'تکرار', value: _n('8'), onMinus: () {}, onPlus: () {}, minusLabel: 'کمتر', plusLabel: 'بیشتر'),
        ]),
      ),
      const SizedBox(height: 12),
      PrimaryButton(label: _n('ثبت ست 3'), glyph: PhosphorIconsBold.check, height: 60, onTap: () {}),
      const SizedBox(height: 14),
      Builder(
          builder: (context) => Text(_n('بعدی: پرس پا، 4 ست، 10 تکرار، 180 کیلو'),
              textAlign: TextAlign.center,
              style: _t(14, weight: FontWeight.w400, color: context.gc.textSecondary, height: 1.5))),
    ]);

Widget _coach(BuildContext context) => _Phone(
      bottom: LookFooter(
        child: ComposerBar(
          button: BlueRoundButton(icon: PhosphorIconsBold.microphone, onTap: () {}, semanticLabel: 'بگو'),
          child: Text('هرچی می‌خوای بگو', style: _t(16, color: context.gc.textSecondary)),
        ),
      ),
      child: [
        LookTitle('مربی',
            size: 29,
            subtitle: 'برنامه‌ی هفته‌ات جلومه',
            leading: ClipRRect(
                borderRadius: BorderRadius.circular(15),
                child: Image.asset('assets/img/app_icon.png', width: 52, height: 52))),
        const SizedBox(height: 16),
        const ChatBubble.person('امروز حال ندارم پا بزنم'),
        const SizedBox(height: 12),
        ChatBubble.coach(_n('اوکیه. دیشب 5 ساعت خوابیدی. کدوم؟')),
        const SizedBox(height: 12),
        OptionCard(
            title: 'بالاتنه، پا پنجشنبه',
            detail: 'حجم هفته حفظ می‌شه',
            icon: PhosphorIconsBold.calendarBlank,
            actionLabel: 'انتخاب',
            onPick: () {}),
        const SizedBox(height: 12),
        OptionCard(
            title: 'پای سبک',
            detail: _n('3 حرکت، 25 دقیقه'),
            subject: LookSubject.supplement,
            icon: PhosphorIconsBold.leaf,
            actionLabel: 'انتخاب',
            onPick: () {}),
        const SizedBox(height: 12),
        OptionCard(
            title: 'استراحت فعال',
            detail: _n('30 دقیقه پیاده‌روی'),
            subject: LookSubject.recovery,
            actionLabel: 'انتخاب',
            onPick: () {}),
        const SizedBox(height: 16),
        DoneCard(title: 'هفته عوض شد', detail: 'پا رفت پنجشنبه', undoLabel: 'برگردون', onUndo: () {}),
      ],
    );

Widget _superset() => _Phone(
      bottom: LookFooter(
        child: PrimaryButton(label: _n('ثبت ست 2'), glyph: PhosphorIconsBold.check, height: 56, onTap: () {}),
      ),
      child: [
        LookTitle('سینه و پشت', live: true, subtitle: _n('دور 2 از 3')),
        const SizedBox(height: 14),
        SupersetGroup(
          label: 'سوپرست',
          detail: _n('90 ثانیه استراحت بعد از هر دور'),
          active: 0,
          children: [
            LookGroup([
              PlanRow(
                number: _n('1'),
                title: 'پرس سینه دستگاه',
                values: const [],
                below: _table([
                  _set('', '20', '12', kind: SetKind.warmup, done: true),
                  _set('1', '60', '10', done: true),
                  _set('2', '60', '10', current: true),
                  _set('3', '60', '8'),
                  _set('', '45', '8', kind: SetKind.drop),
                  _set('', '32.5', '10', kind: SetKind.drop),
                ]),
              ),
            ]),
            LookGroup([PlanRow(number: _n('2'), title: 'زیربغل سیم‌کش', values: _plan('3', '12', '55'))]),
          ],
        ),
        const SizedBox(height: 12),
        SoftCard(
          padding: const EdgeInsets.all(12),
          child: _table([
            _set('', '10', '15', kind: SetKind.warmup, done: true),
            _set('1', '15', '12', current: true),
            _set('2', '15', '12', kind: SetKind.restPause),
            _set('3', '15', '12', kind: SetKind.cluster),
            _set('', '12.5', '10', kind: SetKind.drop),
            _set('4', '15', '12', kind: SetKind.failure),
            _set('10', '102.5', '12'),
          ]),
        ),
      ],
    );

Widget _tiles() => _Phone(child: [
      const LookTitle('Subjects', subtitle: 'One colour each, left to right'),
      const SizedBox(height: 14),
      Wrap(spacing: 12, runSpacing: 12, children: [for (final s in LookSubject.values) IconTile(s, size: 52)]),
      const SizedBox(height: 14),
      HeroCard(
          above: 'Next, 17:30',
          title: 'Upper body strength and some easy cardio',
          below: '6 exercises',
          button: HeroButton('Start', icon: PhosphorIconsFill.play, onTap: () {})),
      const SizedBox(height: 14),
      PrimaryButton(label: 'Save', onTap: () {}),
      const SizedBox(height: 10),
      PrimaryButton.secondary(label: 'Later', onTap: () {}),
      const SizedBox(height: 10),
      PrimaryButton.danger(label: 'Delete', onTap: () {}),
      const SizedBox(height: 10),
      const PrimaryButton(label: 'Not yet', onTap: null),
      const SizedBox(height: 10),
      GhostButton(label: 'Import', icon: PhosphorIconsBold.downloadSimple, onTap: () {}),
      const SizedBox(height: 10),
      PrimaryButton(key: const ValueKey('held'), label: 'Under the finger', onTap: () {}),
      const SizedBox(height: 14),
      const ChatBubble.person('I have 30 minutes'),
      const SizedBox(height: 8),
      const ChatBubble.coach('Then we pair two exercises. Loads stay the same.'),
      const SizedBox(height: 14),
      SupersetGroup(label: 'Superset', active: 1, children: const [
        SoftCard(child: Text('A')),
        SoftCard(child: Text('B')),
        SoftCard(child: Text('C')),
      ]),
    ]);

void main() {
  if (_out == null) {
    test('look samples', () {}, skip: 'set LOOK_OUT to render the pictures');
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
    for (final family in ['Vazirmatn', 'Nunito']) {
      final loader = FontLoader(family);
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black']) {
        loader.addFont(file('assets/fonts/$family-$w.ttf'));
      }
      await loader.load();
    }
    final icons = Directory('C:/gmpub/hosted/pub.dev')
        .listSync()
        .firstWhere((d) => d.path.contains('phosphoricons_flutter'))
        .path;
    for (final (name, tail) in [('Regular', ''), ('Bold', '-Bold'), ('Fill', '-Fill'), ('Light', '-Light')]) {
      final loader = FontLoader('packages/phosphoricons_flutter/Phosphor$name')
        ..addFont(file('$icons/lib/fonts/Phosphor$tail.ttf'));
      await loader.load();
    }
  });

  Future<void> shoot(WidgetTester tester, String name) async {
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await tester.runAsync(() async {
      final image = await box.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  void size(WidgetTester tester, Size s) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = s;
    addTearDown(tester.view.reset);
  }

  Future<void> page(WidgetTester tester, String name, ThemeData theme, WidgetBuilder build,
      {Size at = const Size(390, 844), bool ltr = false, double text = 1}) async {
    size(tester, at);
    debugDisableShadows = false;
    AppTheme.useLanguage(ltr ? 'en' : 'fa');
    await tester.pumpWidget(RepaintBoundary(
      key: const ValueKey('shot'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: Directionality(textDirection: ltr ? TextDirection.ltr : TextDirection.rtl, child: child!),
        ),
        home: Builder(builder: build),
      ),
    ));
    await tester.runAsync(() => precacheImage(
        const AssetImage('assets/img/app_icon.png'), tester.element(find.byType(MaterialApp))));
    await tester.pump(const Duration(seconds: 1));
    final held = find.byKey(const ValueKey('held'));
    final finger = held.evaluate().isEmpty ? null : await tester.startGesture(tester.getCenter(held));
    await tester.pump(const Duration(milliseconds: 200));
    await shoot(tester, name);
    await finger?.cancel();
    debugDisableShadows = true;
    expect(tester.takeException(), isNull);
  }

  final themes = {'dark': () => AppTheme.dark, 'amoled': () => AppTheme.amoled, 'light': () => AppTheme.light};
  final pages = <String, WidgetBuilder>{
    'today': (_) => _today(),
    'plan': (_) => _planPage(),
    'live': (_) => _live(),
    'coach': _coach,
    'superset': (_) => _superset(),
  };
  for (final t in themes.entries) {
    for (final p in pages.entries) {
      testWidgets('${p.key} ${t.key}', (tester) async {
        AppTheme.useLanguage('fa');
        setAppLanguage('fa');
        await page(tester, '${t.key}-${p.key}', t.value(), p.value);
      });
    }
  }
  testWidgets('left to right', (tester) async {
    AppTheme.useLanguage('en');
    setAppLanguage('en');
    await page(tester, 'ltr-parts', AppTheme.dark, (_) => _tiles(), ltr: true, at: const Size(390, 1400));
    await page(tester, 'ltr-parts-light', AppTheme.light, (_) => _tiles(), ltr: true, at: const Size(390, 1400));
  });
  testWidgets('narrow with large text, and wide', (tester) async {
    AppTheme.useLanguage('fa');
    setAppLanguage('fa');
    for (final p in pages.entries) {
      await page(tester, 'narrow-${p.key}', AppTheme.dark, p.value, at: const Size(320, 1100), text: 1.6);
    }
    await page(tester, 'narrow-today-normal', AppTheme.dark, pages['today']!, at: const Size(320, 700));
    await page(tester, 'narrow-plan-normal', AppTheme.dark, pages['plan']!, at: const Size(320, 700));
    await page(tester, 'narrow-superset-normal', AppTheme.light, pages['superset']!, at: const Size(320, 700));
    await page(tester, 'narrow-superset-tall', AppTheme.dark, pages['superset']!, at: const Size(320, 1100));
    await page(tester, 'tall-superset', AppTheme.dark, pages['superset']!, at: const Size(390, 1100));
    await page(tester, 'wide-today', AppTheme.dark, pages['today']!, at: const Size(1200, 800));
  });

  for (final theme in ['dark', 'light']) {
    testWidgets('old pages $theme', (tester) async {
      size(tester, const Size(390, 844));
      debugDisableShadows = false;
      setAppLanguage('fa');
      fit.setLanguage('fa');
      fit.onboarded = true;
      fit.setThemePref(theme);
      fit.sessions
        ..clear()
        ..add(LoggedSession(DateTime.now(), 1800, [
          LoggedExercise('EIeI8Vf', 'Barbell Bench Press', 'chest', [LoggedSet(10, 60), LoggedSet(8, 65)]),
        ]));
      for (final route in ['home', 'settings', 'preferences', 'tools-detail', 'routines', 'train', 'progress', 'measures']) {
        fit.activeToolId = 'rm';
        fit.route = route;
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(const RepaintBoundary(key: ValueKey('shot'), child: GymManeApp()));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(seconds: 2));
        await shoot(tester, 'old-$theme-$route');
        final error = tester.takeException();
        if (error != null) debugPrint('old page $route: $error');
      }
      debugDisableShadows = true;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      tester.takeException();
    });
  }
}
